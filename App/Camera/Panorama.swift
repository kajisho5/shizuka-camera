import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Metal

/// パノラマ（F45）の結果
enum PanoramaResult {
    /// 保存用の HEIF と寸法。note は途中で終えた理由（速すぎた・上下に動いたなど。最後まで撮れたら nil）
    case done(CapturedPhoto, width: Int, height: Int, note: String?)
    case failure(String)
    case cancelled
}

/// パノラマを動かす向き（いまは左から右だけ）
enum PanoramaDirection: Sendable {
    case leftToRight
}

/// パノラマを撮っているあいだの様子
struct PanoramaStatus: Equatable, Sendable {
    /// つないだ幅の割合（上限の幅に対して 0〜1）
    var fraction: Double
    /// 注意（速すぎる・上下にずれている・向きが逆）。無ければ nil
    var warning: String?
    /// ここまでつないだ画を小さくしたもの（高さ previewHeight。画面の帯に出す）。まだ無ければ nil
    var preview: CGImage? = nil
    /// いまのコマの上下のずれ（始めた高さに対して。-1〜1。負が上、正が下。±1 を超えると終える）
    var drift: Double = 0
    var direction: PanoramaDirection = .leftToRight
}

/// パノラマ（F45）。縦に持って、押してから右へ動かす。プレビューと同じ流れのコマを AVCaptureVideoDataOutput で受け取り、
/// 最後に貼ったコマ（手本）とのずれ（平行移動）を、明るさの濃淡を粗い画から細かい画へ 3 段で照らし合わせて求め、
/// コマの中央の縦の帯を横に並べてつなぐ（つなぎ目は少し重ねて、なだらかに混ぜる）。
/// ずれは 1 つ前のコマではなく手本と比べるので、コマごとの誤差が積み重ならない。向きの読み違いも起きない（自前で測るため）。
/// 写真の出力（AVCapturePhotoOutput）は使わないので、シャッターの音の経路を通らない。
///
/// 中央の帯だけを使うのは、レンズの端のゆがみと、近い物と遠い物の見え方の差（視差）を小さくするため。
/// 回して撮った画を円筒に投影し直すことはしない（平らに並べる）ので、上下の直線は少し曲がることがある
final class PanoramaStitcher: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// つないだ画の高さ（縦持ちのコマの高さをここまで縮める）
    static let height = 1920
    /// つなぐ幅の上限（これに届いたら自動で終える）
    static let maxWidth = 10000
    /// 位置合わせに使う小さい画の高さ
    static let smallHeight = 360
    /// つなぎ目で重ねて混ぜる幅（画素）
    static let feather = 48
    /// 上下のずれの余白（高さに対する割合）。これを超えて上下に動いたら終える
    static let marginRatio = 0.1
    /// 位置が合わないコマが続いたら終える数
    static let maxMisses = 8
    /// 次の帯を貼るまでに進む最小の幅（作業の幅に対する割合）。細い帯を何度も重ねると、つなぎ目が増えてにじむ
    static let minAdvanceRatio = 0.1
    /// 照らし合わせの違いの上限（明るさ 0〜255 の平均の差）。これより大きければ位置が合わなかったとする
    static let maxMismatch = 24.0
    /// 画面の帯に出す、つないだ画の高さ（画素）と、作り直す間隔（秒。これより短い間隔では前のものを使い回す）
    static let previewHeight = 120
    static let previewInterval = 1.0 / 6
    /// つないだ画の置き場を広げる幅（画素）。上限の幅を最初から取ると、短いパノラマでも 70MB 以上を確保して 0 で埋めることになる（C9）
    static let growStep = 2000

    let output = AVCaptureVideoDataOutput()
    let queue = DispatchQueue(label: "shizuka.panorama", qos: .userInitiated, autoreleaseFrequency: .workItem)

    /// 作るのが重いので、初めて使うときに作る（起動のときに、使わない機能の分まで作らない）
    private static let sharedContext: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() { return CIContext(mtlDevice: device, options: [.cacheIntermediates: false]) }
        return CIContext(options: [.cacheIntermediates: false])
    }()
    private var context: CIContext { Self.sharedContext }
    private static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    private var job: Job?
    private var generation = 0
    private let collectingLock = NSLock()
    private var collectingValue = false

    /// 集めている（ほかのキューからも読める）
    var collecting: Bool { collectingLock.withLock { collectingValue } }

    /// 照らし合わせに使う明るさだけの画（上が 0 行目）
    fileprivate struct Gray {
        let w: Int
        let h: Int
        var p: [UInt8]
    }

    /// 手本：最後に貼ったコマの明るさの画（細かい順に 3 段）と、その位置
    private struct Anchor {
        let pyramid: [Gray]
        let position: SIMD2<Double>
    }

    private final class Job {
        let id: Int
        let progress: (PanoramaStatus) -> Void
        let finished: (PanoramaResult) -> Void
        var warmup = 2
        var finishing = false
        /// 作業の大きさ（縦持ちのコマを height まで縮めたもの）と、小さい画の大きさ
        var work = CGSize.zero
        var small = CGSize.zero
        var workPool: CVPixelBufferPool?
        var smallPool: CVPixelBufferPool?
        /// つないだ画（BGRA・Display P3。上が 0 行目）。幅は allocatedWidth（必要になったら growStep ずつ広げる。C9）
        var canvas: UnsafeMutableRawPointer?
        /// canvasWidth はつなぐ幅の上限、allocatedWidth はいま確保している幅（1 行のバイト数は allocatedWidth × 4）
        var canvasWidth = 0, canvasHeight = 0, margin = 0
        var allocatedWidth = 0
        /// 手本と、手本に対するいまのコマのずれ（小さい画の画素、右と下が正）・1 コマあたりの動き（次のコマの見当に使う）
        var anchor: Anchor?
        var relative = SIMD2<Double>(0, 0)
        var velocity = SIMD2<Double>(0, 0)
        /// いちばん最近に位置が合ったコマ（作業の大きさ）と、その位置（Core Image の向き：右と上が正。最初のコマの左下が原点）
        var last: CVPixelBuffer?
        var position = SIMD2<Double>(0, 0)
        /// つないだ右端（パノラマの x）
        var placed = 0
        /// どのコマも写っている行（上が 0）。最後にこの範囲で切り抜く
        var coveredTop = 0, coveredBottom = Int.max
        var misses = 0
        var note: String?
        /// カメラが止まった・組み直されたので、ここまでで終えた理由（「カメラが止まった」など）
        var stopped: String?
        var lastWarning: String?
        /// 画面の帯に出した小さい画と、作った時刻（作り直しを 1 秒に 6 回までにする）
        var preview: CGImage?
        var previewAt = 0.0
        var previewPlaced = 0

        init(id: Int, progress: @escaping (PanoramaStatus) -> Void, finished: @escaping (PanoramaResult) -> Void) {
            self.id = id
            self.progress = progress
            self.finished = finished
        }

        deinit { canvas?.deallocate() }
    }

    override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
        output.automaticallyConfiguresOutputBufferDimensions = false
        output.deliversPreviewSizedOutputBuffers = false
        output.setSampleBufferDelegate(self, queue: queue)
    }

    /// 出力をセッションにつないだあと（組み直しの中）で呼ぶ
    func configureFormat() {
        let available = output.availableVideoPixelFormatTypes
        if let t = [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange].first(where: available.contains) {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: t]
        }
    }

    /// 撮り始める。progress は様子が変わったとき、finished は終わったとき（どちらも queue の上で呼ぶ）
    func start(progress: @escaping (PanoramaStatus) -> Void, finished: @escaping (PanoramaResult) -> Void) {
        queue.async {
            guard self.job == nil else {
                finished(.failure("パノラマはもう撮っています"))
                return
            }
            self.generation &+= 1
            self.setJob(Job(id: self.generation, progress: progress, finished: finished))
            progress(PanoramaStatus(fraction: 0, warning: nil))
        }
    }

    /// 撮るのを終えて、ここまでをつないで保存する
    func finish() {
        queue.async {
            guard let job = self.job, !job.finishing else { return }
            self.complete(job)
        }
    }

    /// カメラが止まる・組み直されるとき：つないだ分が足りていれば、そこまでを保存する（撮った分を黙って捨てない）。
    /// 足りなければやめて、理由を伝える。because は理由（「カメラが止まった」など）
    func finish(because: String) {
        queue.async {
            guard let job = self.job, !job.finishing else { return }
            job.stopped = because
            self.complete(job)
        }
    }

    /// やめる（保存しない）
    func cancel() {
        queue.async {
            guard let job = self.job else { return }
            self.setJob(nil)
            job.finished(.cancelled)
        }
    }

    private func setJob(_ j: Job?) {
        job = j
        collectingLock.withLock { collectingValue = j != nil }
    }

    // MARK: - コマを受け取る

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let job, !job.finishing, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        if job.warmup > 0 {
            job.warmup -= 1
            return
        }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        guard h > w else {
            fail(job, "縦に持って撮ってください")
            return
        }
        if job.canvas == nil {
            guard prepare(job, width: w, height: h) else { return }
        }
        // カメラのバッファは作業の大きさに縮めて描いたら返す（つなぐ計算は描いたほうで、次の順番で行う）
        let scale = job.work.height / CGFloat(h)
        let frame = CIImage(cvPixelBuffer: pb)
        guard let scaled = LookRender.scaled(frame, by: Double(scale))?.cropped(to: CGRect(origin: .zero, size: job.work)),
              let work = render(scaled, pool: job.workPool, colorSpace: Self.displayP3),
              let small = render(scaled.transformed(by: CGAffineTransform(scaleX: job.small.width / job.work.width, y: job.small.height / job.work.height))
                                    .cropped(to: CGRect(origin: .zero, size: job.small)), pool: job.smallPool, colorSpace: Self.sRGB) else {
            fail(job, "メモリが足りず、撮影できませんでした")
            return
        }
        queue.async { [weak self] in
            guard let self, let current = self.job, current === job, !job.finishing else { return }
            self.process(work: work, small: small, job: job)
        }
    }

    /// 最初のコマで大きさを決め、つなぐ場所を用意する
    private func prepare(_ job: Job, width w: Int, height h: Int) -> Bool {
        let height = min(Self.height, h)
        let workWidth = Int((Double(w) * Double(height) / Double(h)).rounded(.down))
        let smallHeight = Self.smallHeight
        let smallWidth = Int((Double(workWidth) * Double(smallHeight) / Double(height)).rounded(.down))
        guard workWidth >= Self.feather * 4, smallWidth >= 32 else {
            fail(job, "撮影できませんでした。もう一度お試しください")
            return false
        }
        job.work = CGSize(width: workWidth, height: height)
        job.small = CGSize(width: smallWidth, height: smallHeight)
        job.workPool = Self.makePool(job.work, format: kCVPixelFormatType_32BGRA, count: 4)
        job.smallPool = Self.makePool(job.small, format: kCVPixelFormatType_32BGRA, count: 4)
        job.margin = Int((Double(height) * Self.marginRatio).rounded())
        job.canvasWidth = Self.maxWidth
        job.canvasHeight = height + job.margin * 2
        guard job.workPool != nil, job.smallPool != nil else {
            fail(job, "つなぐ場所を用意できませんでした（メモリが足りない可能性があります）")
            return false
        }
        // 置き場は最初のコマ 1 枚分から（足りなくなったら広げる）
        grow(job, toFit: workWidth)
        return true
    }

    /// つないだ画の置き場を、x が width までの列を置ける幅に広げる（growStep 単位。上限の幅まで）。広げた所は黒（0）
    private func grow(_ job: Job, toFit width: Int) {
        guard width > job.allocatedWidth else { return }
        let newWidth = min(job.canvasWidth, ((width + Self.growStep - 1) / Self.growStep) * Self.growStep)
        guard newWidth > job.allocatedWidth else { return }
        let newRow = newWidth * 4
        let bytes = newRow * job.canvasHeight
        let next = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16)
        next.initializeMemory(as: UInt8.self, repeating: 0, count: bytes)
        if let old = job.canvas {
            let oldRow = job.allocatedWidth * 4
            for y in 0..<job.canvasHeight {
                (next + y * newRow).copyMemory(from: old + y * oldRow, byteCount: oldRow)
            }
            old.deallocate()
        }
        job.canvas = next
        job.allocatedWidth = newWidth
    }

    // MARK: - つなぐ

    private func process(work: CVPixelBuffer, small: CVPixelBuffer, job: Job) {
        guard let pyramid = Self.pyramid(small) else {
            fail(job, "撮影できませんでした。もう一度お試しください")
            return
        }
        guard let anchor = job.anchor else {
            // 最初のコマ：左端から中央までを置き、手本にする
            let half = Int(job.work.width) / 2
            paste(work, job: job, from: 0, to: half)
            job.placed = half
            job.anchor = Anchor(pyramid: pyramid, position: .zero)
            job.last = work
            report(job, warning: nil)
            return
        }
        // 見当：手本に対する前のずれ＋前の 1 コマの動き
        guard let rel = Self.match(anchor.pyramid, pyramid, predict: job.relative + job.velocity) else {
            job.misses += 1
            if job.misses >= Self.maxMisses {
                job.note = "位置を合わせられなくなったので、そこで終えました"
                complete(job)
            } else {
                report(job, warning: "ゆっくり動かしてください")
            }
            return
        }
        job.misses = 0
        job.velocity = rel - job.relative
        job.relative = rel
        // 小さい画のずれを作業の大きさに直して、このコマの位置にする（Core Image の向きなので上下は逆）
        let k = Double(job.work.width / job.small.width)
        let position = anchor.position + SIMD2<Double>(rel.x * k, -rel.y * k)
        let step = position - job.position
        job.position = position
        job.last = work
        let w = Double(job.work.width)
        var warning: String?
        if abs(step.x) > w / 4 { warning = "速すぎます。ゆっくり動かしてください" }
        if job.position.x + w / 2 < Double(job.placed) - w / 8 { warning = "右へ動かしてください" }
        // 上下：余白の半分で注意、余白を超えたら終える
        if abs(job.position.y) > Double(job.margin) {
            job.note = "上下に動いたので、そこで終えました"
            complete(job)
            return
        }
        if abs(job.position.y) > Double(job.margin) / 2 { warning = "上下にずれています。まっすぐ動かしてください" }
        // このコマの中央の縦の線まで置く（前に置いた所から、決めた幅以上に進んだときだけ）
        let center = Int((job.position.x + w / 2).rounded())
        if center >= job.placed + Int(w * Self.minAdvanceRatio) {
            let start = job.placed - Self.feather
            if Double(start) < job.position.x {
                // 前に置いた所が、このコマの左端より左にある（速く動かしすぎて、間を埋めるコマが無い）
                job.note = "速く動かしたので、そこで終えました"
                complete(job)
                return
            }
            paste(work, job: job, from: start, to: min(center, job.canvasWidth))
            job.placed = min(center, job.canvasWidth)
            // 貼ったコマを次の手本にする（誤差を積み重ねない）
            job.anchor = Anchor(pyramid: pyramid, position: position)
            job.relative = .zero
            if job.placed >= job.canvasWidth - Int(w / 2) {
                // 上限の幅に届いた（最後のコマの右半分を置く分を残して終える）
                complete(job)
                return
            }
        } else if abs(rel.x) > Double(job.small.width) * 0.35 {
            // 貼らないまま手本から離れた（左へ戻ったなど）。重なりが減って合わせにくくなるので、手本を今のコマに替える
            job.anchor = Anchor(pyramid: pyramid, position: position)
            job.relative = .zero
        }
        report(job, warning: warning)
    }

    // MARK: - 照らし合わせ

    /// 小さい画（BGRA）から、明るさだけの画を細かい順に 3 段（元・1/2・1/4）作る
    private static func pyramid(_ pb: CVPixelBuffer) -> [Gray]? {
        guard CVPixelBufferLockBaseAddress(pb, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return nil }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), row = CVPixelBufferGetBytesPerRow(pb)
        let src = base.assumingMemoryBound(to: UInt8.self)
        var p = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            let r = src + y * row
            for x in 0..<w {
                let b = Int(r[x * 4]), g = Int(r[x * 4 + 1]), rr = Int(r[x * 4 + 2])
                p[y * w + x] = UInt8((rr * 77 + g * 150 + b * 29) >> 8)
            }
        }
        var levels = [Gray(w: w, h: h, p: p)]
        for _ in 0..<2 {
            let g = levels[levels.count - 1]
            let hw = g.w / 2, hh = g.h / 2
            guard hw >= 16, hh >= 16 else { break }
            var q = [UInt8](repeating: 0, count: hw * hh)
            for y in 0..<hh {
                for x in 0..<hw {
                    let i = (y * 2) * g.w + x * 2
                    q[y * hw + x] = UInt8((Int(g.p[i]) + Int(g.p[i + 1]) + Int(g.p[i + g.w]) + Int(g.p[i + g.w + 1]) + 2) >> 2)
                }
            }
            levels.append(Gray(w: hw, h: hh, p: q))
        }
        return levels
    }

    /// a と、(dx, dy) だけ動かした b の重なる所の、明るさの差の平均。重なりが小さすぎれば nil。
    /// b の (u, v) が a の (u + dx, v + dy) に重なる。step は数える画素の間かく（粗く数えて速くする）
    private static func cost(_ a: Gray, _ b: Gray, dx: Int, dy: Int, step: Int) -> Double? {
        let x0 = max(0, dx), x1 = min(a.w, b.w + dx)
        let y0 = max(0, dy), y1 = min(a.h, b.h + dy)
        guard x1 - x0 >= a.w * 2 / 5, y1 - y0 >= a.h * 3 / 5 else { return nil }
        var sum = 0, n = 0
        a.p.withUnsafeBufferPointer { ap in
            b.p.withUnsafeBufferPointer { bp in
                var y = y0
                while y < y1 {
                    let ar = y * a.w, br = (y - dy) * b.w - dx
                    var x = x0
                    while x < x1 {
                        let d = Int(ap[ar + x]) - Int(bp[br + x])
                        sum += d < 0 ? -d : d
                        n += 1
                        x += step
                    }
                    y += step
                }
            }
        }
        return n > 0 ? Double(sum) / Double(n) : nil
    }

    /// 手本 a に対する b のずれ（元の段の画素、右と下が正）。粗い段で広く探し、細かい段で詰め、最後に 1 画素より細かく補う。
    /// 手がかりの少ない場面（空・白い壁）では見当に近いものを選ぶ。違いが大きすぎれば nil
    private static func match(_ a: [Gray], _ b: [Gray], predict: SIMD2<Double>) -> SIMD2<Double>? {
        let top = min(a.count, b.count) - 1
        guard top >= 0 else { return nil }
        let scale = Double(1 << top)
        let ca = a[top], cb = b[top]
        let px = Int((predict.x / scale).rounded()), py = Int((predict.y / scale).rounded())
        // 粗い段：横は幅の 6 割、縦は高さの 1 割まで、見当からの距離に小さな重みを付けて探す
        let rx = max(ca.w * 3 / 5, 4), ry = max(ca.h / 10, 2)
        var best: (dx: Int, dy: Int, c: Double)?
        for dy in -ry...ry {
            for dx in -rx...rx {
                guard let c = cost(ca, cb, dx: dx, dy: dy, step: 1) else { continue }
                let penalty = 0.04 * Double(abs(dx - px) + abs(dy - py))
                if best == nil || c + penalty < best!.c { best = (dx, dy, c + penalty) }
            }
        }
        guard let coarse = best else { return nil }
        var cur = (dx: coarse.dx, dy: coarse.dy)
        var final = coarse.c
        // 細かい段へ：2 倍して ±2 で詰める
        for level in stride(from: top - 1, through: 0, by: -1) {
            let cx = cur.dx * 2, cy = cur.dy * 2
            var here: (dx: Int, dy: Int, c: Double)?
            for oy in -2...2 {
                for ox in -2...2 {
                    guard let c = cost(a[level], b[level], dx: cx + ox, dy: cy + oy, step: 1) else { continue }
                    if here == nil || c < here!.c { here = (cx + ox, cy + oy, c) }
                }
            }
            guard let h = here else { return nil }
            cur = (h.dx, h.dy)
            final = h.c
        }
        guard final <= maxMismatch else { return nil }
        // 1 画素より細かく：いちばん良い所と左右・上下の違いに放物線を当てはめる
        var sub = SIMD2<Double>(Double(cur.dx), Double(cur.dy))
        func vertex(_ l: Double?, _ c: Double, _ r: Double?) -> Double {
            guard let l, let r else { return 0 }
            let den = l - 2 * c + r
            return den > 1e-6 ? max(-0.5, min(0.5, 0.5 * (l - r) / den)) : 0
        }
        sub.x += vertex(cost(a[0], b[0], dx: cur.dx - 1, dy: cur.dy, step: 1), final, cost(a[0], b[0], dx: cur.dx + 1, dy: cur.dy, step: 1))
        sub.y += vertex(cost(a[0], b[0], dx: cur.dx, dy: cur.dy - 1, step: 1), final, cost(a[0], b[0], dx: cur.dx, dy: cur.dy + 1, step: 1))
        return sub
    }

    /// 作業の大きさのコマ（いまの位置）から、パノラマの x が from..<to の列を置く。
    /// 前に置いた所（placed）より左の feather 画素は、前の画となだらかに混ぜる
    private func paste(_ work: CVPixelBuffer, job: Job, from: Int, to: Int) {
        guard to > from else { return }
        grow(job, toFit: to)
        guard let canvas = job.canvas?.assumingMemoryBound(to: UInt8.self) else { return }
        guard CVPixelBufferLockBaseAddress(work, .readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(work, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(work) else { return }
        let src = base.assumingMemoryBound(to: UInt8.self)
        let srcRow = CVPixelBufferGetBytesPerRow(work)
        let w = Int(job.work.width), h = Int(job.work.height)
        let px = Int(job.position.x.rounded())
        // Core Image の上が正 → つないだ画の行（上が 0）。上に動いたコマは上（行が小さいほう）に置く
        let top = job.margin - Int(job.position.y.rounded())
        let blendEnd = job.placed
        let dstRow = job.allocatedWidth * 4
        for r in 0..<h {
            let cy = top + r
            guard cy >= 0, cy < job.canvasHeight else { continue }
            let srow = src + r * srcRow
            let drow = canvas + cy * dstRow
            var c = max(from, 0)
            while c < to {
                let fx = c - px
                guard fx >= 0, fx < w else { c += 1; continue }
                let s = srow + fx * 4, d = drow + c * 4
                if c < blendEnd {
                    // 混ぜる：左端 0 → 前に置いた右端で 1
                    let a = Double(c - (blendEnd - Self.feather)) / Double(Self.feather)
                    let t = min(max(a, 0), 1)
                    for i in 0..<4 { d[i] = UInt8((Double(d[i]) * (1 - t) + Double(s[i]) * t).rounded()) }
                    c += 1
                } else {
                    // 混ぜない所は行ごとまとめて写す
                    let n = min(to, px + w) - c
                    guard n > 0 else { break }
                    memcpy(d, s, n * 4)
                    c += n
                }
            }
        }
        job.coveredTop = max(job.coveredTop, max(top, 0))
        job.coveredBottom = min(job.coveredBottom, min(top + h, job.canvasHeight))
    }

    private func report(_ job: Job, warning: String?) {
        // 小さい画は、つないだ幅が伸びていて、前に作ってから間隔が空いたときだけ作り直す（このキューの上で。メインでは作らない）
        let now = ProcessInfo.processInfo.systemUptime
        if job.placed != job.previewPlaced, now - job.previewAt >= Self.previewInterval {
            job.preview = makePreview(job)
            job.previewAt = now
            job.previewPlaced = job.placed
        }
        // 上下のずれ：余白（これを超えると終える）を 1 にした割合。Core Image の上が正なので、画面の向き（下が正）に直す
        let drift = job.margin > 0 ? min(max(-job.position.y / Double(job.margin), -1), 1) : 0
        job.progress(PanoramaStatus(fraction: min(Double(job.placed) / Double(max(job.canvasWidth, 1)), 1), warning: warning,
                                    preview: job.preview, drift: drift))
    }

    /// ここまでつないだ画（どのコマも写っている行）を、高さ previewHeight に縮めて写す（近い画素を拾うだけの粗い縮小）
    private func makePreview(_ job: Job) -> CGImage? {
        guard let canvas = job.canvas?.assumingMemoryBound(to: UInt8.self), job.placed > 0 else { return nil }
        let top = max(job.coveredTop, 0)
        let bottom = min(job.coveredBottom, job.canvasHeight)
        let rows = bottom - top
        guard rows > 0 else { return nil }
        let outH = Self.previewHeight
        let outW = max(1, job.placed * outH / rows)
        let srcRow = job.allocatedWidth * 4
        var bytes = [UInt8](repeating: 0, count: outW * outH * 4)
        bytes.withUnsafeMutableBufferPointer { dst in
            guard let d = dst.baseAddress else { return }
            for y in 0..<outH {
                let srow = canvas + (top + y * rows / outH) * srcRow
                let drow = d + y * outW * 4
                for x in 0..<outW {
                    memcpy(drow + x * 4, srow + (x * job.placed / outW) * 4, 4)
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        return CGImage(width: outW, height: outH, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: outW * 4,
                       space: Self.displayP3, bitmapInfo: info, provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }

    // MARK: - 仕上げ

    private func fail(_ job: Job, _ message: String) {
        guard self.job === job else { return }
        setJob(nil)
        job.finished(.failure(message))
    }

    /// 最後のコマの右半分を置いてから、どのコマも写っている行で切り抜いて HEIF にする
    private func complete(_ job: Job) {
        guard self.job === job, !job.finishing else { return }
        job.finishing = true
        if let last = job.last {
            let w = Int(job.work.width)
            let end = min(Int(job.position.x.rounded()) + w, job.canvasWidth)
            let start = job.placed - Self.feather
            if end > job.placed, Double(start) >= job.position.x {
                paste(last, job: job, from: start, to: end)
                job.placed = end
            }
        }
        let width = job.placed
        let height = job.coveredBottom - job.coveredTop
        // 1 コマ半より短いものは、パノラマとして保存しない（1 枚の写真と変わらないため）
        guard let canvas = job.canvas, Double(width) >= job.work.width * 1.5, height > job.canvasHeight / 2 else {
            setJob(nil)
            job.finished(.failure(job.stopped.map { "\($0)ので、パノラマをやめました" } ?? job.note
                                    ?? "短すぎます。押したあと、右へもう少し長く動かしてください"))
            return
        }
        // つないだ画をそのまま読む画像にする（写しを作らない。C9）。置き場は画像が要らなくなったときに手放す（job からは外す）
        let rowBytes = job.allocatedWidth * 4
        let start = canvas + job.coveredTop * rowBytes
        let size = rowBytes * (height - 1) + width * 4
        guard let provider = CGDataProvider(dataInfo: canvas, data: start, size: size, releaseData: { info, _, _ in info?.deallocate() }) else {
            setJob(nil)
            job.finished(.failure("パノラマを仕上げられませんでした"))
            return
        }
        job.canvas = nil
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes,
                               space: Self.displayP3, bitmapInfo: info, provider: provider, decode: nil,
                               shouldInterpolate: false, intent: .defaultIntent) else {
            setJob(nil)
            job.finished(.failure("パノラマを仕上げられませんでした"))
            return
        }
        let note = job.stopped.map { "\($0)ので、ここまでを保存します" } ?? job.note
        // 撮り終えた（次のコマを受け取らない）
        setJob(nil)
        guard let data = NightStacker.heif(cg) else {
            job.finished(.failure("パノラマを HEIF にできませんでした"))
            return
        }
        job.finished(.done(CapturedPhoto(data: data, isProxy: false), width: width, height: height, note: note))
    }

    // MARK: - バッファ

    private static func makePool(_ size: CGSize, format: OSType, count: Int) -> CVPixelBufferPool? {
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: format,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
        ]
        let poolAttrs: [String: Any] = [kCVPixelBufferPoolMinimumBufferCountKey as String: count]
        var p: CVPixelBufferPool?
        guard CVPixelBufferPoolCreate(nil, poolAttrs as CFDictionary, attrs as CFDictionary, &p) == kCVReturnSuccess else { return nil }
        return p
    }

    private func render(_ image: CIImage, pool: CVPixelBufferPool?, colorSpace: CGColorSpace) -> CVPixelBuffer? {
        guard let pool else { return nil }
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let pb else { return nil }
        context.render(image, to: pb, bounds: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb)),
                       colorSpace: colorSpace)
        return pb
    }
}
