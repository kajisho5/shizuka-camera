import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Metal
import Vision

/// パノラマ（F45）の結果
enum PanoramaResult {
    /// 保存用の HEIF と寸法。note は途中で終えた理由（速すぎた・上下に動いたなど。最後まで撮れたら nil）
    case done(CapturedPhoto, width: Int, height: Int, note: String?)
    case failure(String)
    case cancelled
}

/// パノラマを撮っているあいだの様子
struct PanoramaStatus: Equatable, Sendable {
    /// つないだ幅の割合（上限の幅に対して 0〜1）
    var fraction: Double
    /// 注意（速すぎる・上下にずれている・向きが逆）。無ければ nil
    var warning: String?
}

/// パノラマ（F45）。縦に持って、押してから右へ動かす。プレビューと同じ流れのコマを AVCaptureVideoDataOutput で受け取り、
/// 前のコマとのずれ（平行移動）を Vision で求めて、コマの中央の縦の帯を横に並べてつなぐ（つなぎ目は少し重ねて、なだらかに混ぜる）。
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

    let output = AVCaptureVideoDataOutput()
    let queue = DispatchQueue(label: "shizuka.panorama", qos: .userInitiated)

    private let context: CIContext = {
        if let device = MTLCreateSystemDefaultDevice() { return CIContext(mtlDevice: device, options: [.cacheIntermediates: false]) }
        return CIContext(options: [.cacheIntermediates: false])
    }()
    private static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    private var job: Job?
    private var generation = 0
    private let collectingLock = NSLock()
    private var collectingValue = false

    /// 集めている（ほかのキューからも読める）
    var collecting: Bool { collectingLock.withLock { collectingValue } }

    /// Vision の平行移動の読み方（向き・単位）。Apple の説明に座標の取り方が書かれていないので、
    /// 夜（F41）と同じく組み合わせを試して、前のコマとの違いがいちばん小さいものを使い、はっきりしたら固定する
    private struct Reading: Hashable {
        var sx: Double
        var sy: Double
        var normalized: Bool
        static let all: [Reading] = [1.0, -1.0].flatMap { x in [1.0, -1.0].flatMap { y in [false, true].map { Reading(sx: x, sy: y, normalized: $0) } } }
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
        /// つないだ画（BGRA・Display P3。上が 0 行目）
        var canvas: UnsafeMutablePointer<UInt8>?
        var canvasWidth = 0, canvasHeight = 0, margin = 0
        /// 前のコマ（小さい画）
        var previous: CVPixelBuffer?
        var previousImage: CIImage?
        /// いちばん最近に位置が合ったコマ（作業の大きさ）と、その位置（Core Image の向き：右と上が正。最初のコマの左下が原点）
        var last: CVPixelBuffer?
        var position = SIMD2<Double>(0, 0)
        /// つないだ右端（パノラマの x）
        var placed = 0
        /// どのコマも写っている行（上が 0）。最後にこの範囲で切り抜く
        var coveredTop = 0, coveredBottom = Int.max
        var reading: Reading?
        var misses = 0
        var note: String?
        var lastWarning: String?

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

    /// やめる（保存しない）。because は理由（「カメラが止まった」など）
    func cancel(because: String? = nil) {
        queue.async {
            guard let job = self.job else { return }
            self.setJob(nil)
            job.finished(because.map { .failure("\($0)ので、パノラマをやめました") } ?? .cancelled)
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
            fail(job, "コマを縮められませんでした（メモリが足りない可能性があります）")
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
            fail(job, "コマが小さすぎてつなげません")
            return false
        }
        job.work = CGSize(width: workWidth, height: height)
        job.small = CGSize(width: smallWidth, height: smallHeight)
        job.workPool = Self.makePool(job.work, format: kCVPixelFormatType_32BGRA, count: 4)
        job.smallPool = Self.makePool(job.small, format: kCVPixelFormatType_32BGRA, count: 4)
        job.margin = Int((Double(height) * Self.marginRatio).rounded())
        job.canvasWidth = Self.maxWidth
        job.canvasHeight = height + job.margin * 2
        let bytes = job.canvasWidth * job.canvasHeight * 4
        guard job.workPool != nil, job.smallPool != nil else {
            fail(job, "つなぐ場所を用意できませんでした（メモリが足りない可能性があります）")
            return false
        }
        let canvas = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes)
        canvas.initialize(repeating: 0, count: bytes)
        job.canvas = canvas
        return true
    }

    // MARK: - つなぐ

    private func process(work: CVPixelBuffer, small: CVPixelBuffer, job: Job) {
        let smallImage = CIImage(cvPixelBuffer: small, options: [.colorSpace: NSNull()])
        guard let previous = job.previous, let previousImage = job.previousImage else {
            // 最初のコマ：左端から中央までを置く
            let half = Int(job.work.width) / 2
            paste(work, job: job, from: 0, to: half)
            job.placed = half
            job.previous = small
            job.previousImage = smallImage
            job.last = work
            report(job, warning: nil)
            return
        }
        guard let shift = translation(from: previous, previousImage: previousImage, to: small, image: smallImage, job: job) else {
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
        // 小さい画のずれを作業の大きさに直して、このコマの位置にする
        let k = job.work.width / job.small.width
        let step = SIMD2<Double>(shift.x * Double(k), shift.y * Double(k))
        job.position += step
        job.previous = small
        job.previousImage = smallImage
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
        // このコマの中央の縦の線まで置く（前に置いた所から先だけ）
        let center = Int((job.position.x + w / 2).rounded())
        if center > job.placed + 2 {
            let start = job.placed - Self.feather
            if Double(start) < job.position.x {
                // 前に置いた所が、このコマの左端より左にある（速く動かしすぎて、間を埋めるコマが無い）
                job.note = "速く動かしたので、そこで終えました"
                complete(job)
                return
            }
            paste(work, job: job, from: start, to: min(center, job.canvasWidth))
            job.placed = min(center, job.canvasWidth)
            if job.placed >= job.canvasWidth - Int(w / 2) {
                // 上限の幅に届いた（最後のコマの右半分を置く分を残して終える）
                complete(job)
                return
            }
        }
        report(job, warning: warning)
    }

    /// 前のコマ → このコマのずれ（小さい画の画素。このコマを動かすと前のコマに重なる量）。取れなければ nil
    private func translation(from previous: CVPixelBuffer, previousImage: CIImage, to current: CVPixelBuffer, image: CIImage, job: Job) -> SIMD2<Double>? {
        // VNTranslationalImageRegistrationRequest（iOS 11〜）。handler の画（前のコマ）に、targeted の画（このコマ）を合わせる平行移動
        // https://developer.apple.com/documentation/vision/vntranslationalimageregistrationrequest
        let handler = VNImageRequestHandler(cvPixelBuffer: previous, options: [:])
        let request = VNTranslationalImageRegistrationRequest(targetedCVPixelBuffer: current, options: [:])
        do {
            try handler.perform([request])
        } catch {
            // 手がかりの少ない場面（空・白い壁）で取れない。そのコマは位置が合わなかったものとして数える
            return nil
        }
        guard let t = request.results?.first?.alignmentTransform else { return nil }
        let size = job.small
        let candidates = job.reading.map { [$0] } ?? Reading.all
        var scored: [(reading: Reading, shift: SIMD2<Double>, score: Double)] = []
        for r in candidates {
            var v = SIMD2<Double>(Double(t.tx) * r.sx, Double(t.ty) * r.sy)
            if r.normalized { v *= SIMD2<Double>(Double(size.width), Double(size.height)) }
            // 1 コマで半分以上・上下に 1/4 以上は動かない（それより大きいのは読み違い）
            guard abs(v.x) < Double(size.width) / 2, abs(v.y) < Double(size.height) / 4,
                  let s = difference(previousImage, image, shift: v) else { continue }
            scored.append((r, v, s))
        }
        guard let best = scored.min(by: { $0.score < $1.score }), best.score < 0.12 else { return nil }
        if job.reading == nil {
            // 動きがはっきりしていて、向きを逆に読んだものより十分に違いが小さければ、その読み方に固定する
            let flipped = scored.filter { $0.reading.sx != best.reading.sx && $0.reading.normalized == best.reading.normalized }.map(\.score).min()
            if abs(best.shift.x) > 4, let flipped, best.score < flipped * 0.8 { job.reading = best.reading }
        }
        return best.shift
    }

    /// 前のコマと、shift だけ動かしたこのコマの、重なる所の違いの平均（0〜1）。重なりが小さすぎれば nil
    private func difference(_ previous: CIImage, _ current: CIImage, shift: SIMD2<Double>) -> Double? {
        let moved = current.transformed(by: CGAffineTransform(translationX: shift.x, y: shift.y))
        let overlap = previous.extent.intersection(moved.extent).insetBy(dx: 4, dy: 4).integral
        guard !overlap.isNull, overlap.width > previous.extent.width * 0.25, overlap.height > previous.extent.height * 0.5 else { return nil }
        let diff = CIFilter.differenceBlendMode()
        diff.inputImage = moved
        diff.backgroundImage = previous
        let avg = CIFilter.areaAverage()
        avg.inputImage = diff.outputImage
        avg.extent = overlap
        guard let out = avg.outputImage else { return nil }
        var px = SIMD4<Float>(repeating: 0)
        withUnsafeMutableBytes(of: &px) { buf in
            guard let base = buf.baseAddress else { return }
            context.render(out, toBitmap: base, rowBytes: 16, bounds: CGRect(x: out.extent.minX, y: out.extent.minY, width: 1, height: 1),
                           format: .RGBAf, colorSpace: nil)
        }
        let v = Double(px.x + px.y + px.z) / 3
        return v.isFinite ? v : nil
    }

    /// 作業の大きさのコマ（いまの位置）から、パノラマの x が from..<to の列を置く。
    /// 前に置いた所（placed）より左の feather 画素は、前の画となだらかに混ぜる
    private func paste(_ work: CVPixelBuffer, job: Job, from: Int, to: Int) {
        guard let canvas = job.canvas, to > from else { return }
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
        let dstRow = job.canvasWidth * 4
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
        job.progress(PanoramaStatus(fraction: min(Double(job.placed) / Double(max(job.canvasWidth, 1)), 1), warning: warning))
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
            job.finished(.failure(job.note ?? "短すぎます。押したあと、右へもう少し長く動かしてください"))
            return
        }
        let start = canvas + job.coveredTop * job.canvasWidth * 4
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(data: start, width: width, height: height, bitsPerComponent: 8, bytesPerRow: job.canvasWidth * 4,
                                  space: Self.displayP3, bitmapInfo: info),
              let cg = ctx.makeImage() else {
            setJob(nil)
            job.finished(.failure("パノラマを仕上げられませんでした"))
            return
        }
        let note = job.note
        // 撮り終えた（次のコマを受け取らない）。つないだ画（job.canvas）は、このメソッドを抜けるまで job が持つ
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
