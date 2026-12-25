import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import Vision
import simd

/// 夜（重ね撮り。F41）のカーネル（App/Camera/NightKernels.metal）。読めなければ nil（夜を出さない）
final class NightKernels: @unchecked Sendable {
    static let shared: NightKernels? = try? NightKernels()

    let warp: CIWarpKernel
    let gain, log, diff, weight, start, merge, tone: CIColorKernel

    private struct Missing: Error {}

    private init() throws {
        guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib") else { throw Missing() }
        let lib = try Data(contentsOf: url)
        func color(_ name: String) throws -> CIColorKernel { try CIColorKernel(functionName: name, fromMetalLibraryData: lib) }
        warp = try CIWarpKernel(functionName: "nightWarp", fromMetalLibraryData: lib)
        gain = try color("nightGain")
        log = try color("nightLog")
        diff = try color("nightDiff")
        weight = try color("nightWeight")
        start = try color("nightStart")
        merge = try color("nightMerge")
        tone = try color("nightTone")
    }
}

/// 重ね撮りの種類。夜（F41）と星空（F46）は動いた所を重ねずにざらつきを減らし、長時間露光（F43）は全部を平均して動きを流す
enum StackPlan: Equatable, Sendable {
    /// 夜（F41）：最大 12 枚・3 秒
    case night
    /// 星空（F46）：夜を三脚の上で長く集める。seconds 秒まで
    case astro(seconds: Double)
    /// 長時間露光（F43）：seconds 秒のコマを全部平均する。align は位置を合わせるか（手持ち）。止まっていれば合わせない
    case longExposure(seconds: Double, align: Bool)

    /// 重ねる最大の枚数（基準を含む）。重みの単位（1 ÷ この数）にも使う
    var target: Int {
        switch self {
        case .night: return 12
        // 星空：15 秒・30fps で 450 コマ届くが、1 コマの計算が間に合う分だけ使う（間に合わないコマは捨てられる）
        case .astro: return 300
        // 長時間露光：4 秒・60fps まで
        case .longExposure: return 240
        }
    }

    /// 集める時間の上限（秒）
    var timeLimit: Double {
        switch self {
        case .night: return 3
        case .astro(let s): return s
        // 向きを変えた直後のコマを捨てる分（約 0.1 秒）だけ足す
        case .longExposure(let s, _): return s + 0.1
        }
    }

    /// 位置を合わせるか
    var aligns: Bool {
        if case .longExposure(_, let align) = self { return align }
        return true
    }

    /// 基準と違う所（動いた物）を重ねないか。長時間露光は動いた物を流したいので全部重ねる
    var rejectsMotion: Bool {
        if case .longExposure = self { return false }
        return true
    }

    /// 暗い所を持ち上げる上限（倍）。長時間露光は明るさを変えない
    var maxGain: Float {
        switch self {
        case .night: return 4
        // 星空は枚数が多くざらつきが大きく減るので、3 段まで
        case .astro: return 8
        case .longExposure: return 1
        }
    }

    /// 知らせに使う名前
    var name: String {
        switch self {
        case .night: return "ナイトモード"
        case .astro: return "星空"
        case .longExposure: return "長時間露光"
        }
    }

    /// 位置を合わせたあとの違いの平均がこれ以上なら、そのコマは使わない。
    /// 長時間露光は流れる水・光など動く所が広いので、夜より広く受け入れる
    var maxScore: Float {
        if case .longExposure = self { return 0.2 }
        return 0.12
    }
}

/// 夜（重ね撮り）の結果
enum NightResult {
    /// 保存用の HEIF。frames は重ねた枚数、skipped は位置が合わずに使わなかったコマの数
    case done(CapturedPhoto, frames: Int, skipped: Int)
    case failure(String)
    case cancelled
}

/// 夜（重ね撮り。F41）。プレビューと同じ流れのコマを AVCaptureVideoDataOutput で受け取り、
/// 位置を合わせて重ね、明るさを整えて 1 枚の HEIF にする。写真の出力（AVCapturePhotoOutput）は使わないので、シャッターの音の経路を通らない。
///
/// 流れ（コマごと。キューの上で 1 つずつ）：
/// 1. 受け取ったコマを自分のバッファに写してすぐ返す（カメラのバッファを長く持たない）
/// 2. 小さくした画で、基準（最初のコマ）との位置のずれを Vision で求める（射影変換）
/// 3. 求めた変換の向き・座標の取り方は、小さい画で基準との違いがいちばん小さくなるものを選ぶ（はっきり合うものが見つかったら、それに固定）
/// 4. 基準との違いから重みを決め（動いた物は重ねない）、元の大きさで「色×重み、重み」に足す
/// 5. 決めた枚数か時間の上限で、重みで割って平均にし、暗い所を持ち上げて HEIF にする
///
/// 露出はカメラの自動のまま（集めるあいだだけ固定する）。1 コマの露出は長くならないので、明るくなるのではなく、ざらつきが減る（docs/02 F41）
final class NightStacker: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// 夜で重ねる枚数（基準を含む）
    static let targetFrames = StackPlan.night.target
    /// これより少なければ保存しない（重ねた意味がほとんど無いので、1 枚の写真と偽らない）
    static let minFrames = 4
    /// 作業の長い辺の上限（これより大きいコマは縮める。重ねるバッファ 2 枚で約 200MB に収める）
    static let maxLongSide = 4032
    /// 位置合わせ・重みに使う小さい画の長い辺
    static let smallLongSide = 640

    let output = AVCaptureVideoDataOutput()
    let queue = DispatchQueue(label: "shizuka.night", qos: .userInitiated, autoreleaseFrequency: .workItem)

    /// 作るのが重いので、初めて使うときに作る（起動のときに、使わない機能の分まで作らない）
    private static let sharedContext: CIContext = {
        let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        let options: [CIContextOption: Any] = [.cacheIntermediates: false, .workingFormat: CIFormat.RGBAh.rawValue, .workingColorSpace: linear]
        if let device = MTLCreateSystemDefaultDevice() { return CIContext(mtlDevice: device, options: options) }
        return CIContext(options: options)
    }()
    private var context: CIContext { Self.sharedContext }
    private static let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!

    /// 集めているあいだの状態（queue の上だけで触る）
    private var job: Job? {
        didSet { collectingLock.withLock { collectingValue = job != nil } }
    }
    private var generation = 0
    private let collectingLock = NSLock()
    private var collectingValue = false

    /// コマを集めている（ほかのキューからも読める）
    var collecting: Bool { collectingLock.withLock { collectingValue } }

    private final class Job {
        let id: Int
        let plan: StackPlan
        let target: Int
        /// 縦長のコマを待つか（nil は問わない）。向きを変えた直後の、前の向きのコマを使わない
        let portrait: Bool?
        let progress: (Int, Int) -> Void
        let finished: (NightResult) -> Void
        /// 向きを変えた直後のコマを捨てる数
        var warmup = 2
        var frames = 0
        var skipped = 0
        var finishing = false
        // 元の大きさ
        var fullSize = CGSize.zero
        var fullScale: CGFloat = 1
        var copyPool: CVPixelBufferPool?
        var copyFormat: OSType = 0
        var copyWidth = 0, copyHeight = 0
        var accPool: CVPixelBufferPool?
        var acc: CVPixelBuffer?
        // 小さい画
        var smallSize = CGSize.zero
        var smallScale: CGFloat = 1
        var smallPool: CVPixelBufferPool?
        var visionPool: CVPixelBufferPool?
        var reference: CIImage?
        var referenceVision: CVPixelBuffer?
        /// 基準の明るさの目安（線形の光の対数平均）
        var key: Float = 0.18
        var visionGain: Float = 1
        /// 位置合わせの結果の読み方（はっきり合ったものに固定する）
        var convention: Convention?

        /// 重みの単位（1 ÷ 重ねる最大の枚数）。重ねた値を 1 以下に収める
        var unit: Double { 1 / Double(target) }

        init(id: Int, plan: StackPlan, portrait: Bool?, progress: @escaping (Int, Int) -> Void, finished: @escaping (NightResult) -> Void) {
            self.id = id
            self.plan = plan
            self.target = plan.target
            self.portrait = portrait
            self.progress = progress
            self.finished = finished
        }
    }

    /// Vision の変換の読み方。Apple の説明には座標の取り方（向き・原点・単位）が書かれていないので、
    /// 組み合わせを試して、基準との違いがいちばん小さくなるものを使う
    struct Convention: Hashable {
        var inverse: Bool
        var transpose: Bool
        var flipY: Bool
        var normalized: Bool

        static let all: [Convention] = [false, true].flatMap { i in [false, true].flatMap { t in [false, true].flatMap { f in
            [false, true].map { n in Convention(inverse: i, transpose: t, flipY: f, normalized: n) } } } }
    }

    override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
        // 元の大きさのコマを受け取る（自動のままだと画面の大きさに縮めて届くことがある。Apple の説明）
        output.automaticallyConfiguresOutputBufferDimensions = false
        output.deliversPreviewSizedOutputBuffers = false
        output.setSampleBufferDelegate(self, queue: queue)
    }

    /// 出力をセッションにつないだあと（組み直しの中）で呼ぶ。受け取る形式を 8bit の 4:2:0 にする
    func configureFormat() {
        let available = output.availableVideoPixelFormatTypes
        if let t = [kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange].first(where: available.contains) {
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: t]
        }
    }

    /// 受け取るコマの大きさ（出力の設定に出ていれば。縦横比の切り抜きの前、作業の上限で縮めたあと）。読めなければ nil
    var frameSize: (width: Int, height: Int)? {
        guard let s = output.videoSettings,
              let w = (s[kCVPixelBufferWidthKey as String] as? NSNumber)?.intValue,
              let h = (s[kCVPixelBufferHeightKey as String] as? NSNumber)?.intValue, w > 0, h > 0 else { return nil }
        return Self.capped(width: w, height: h)
    }

    /// 作業の上限（長い辺 maxLongSide）で縮めた大きさ。重ねる計算と同じ丸め方
    static func capped(width w: Int, height h: Int) -> (width: Int, height: Int) {
        let long = max(w, h)
        guard long > maxLongSide else { return (w, h) }
        let s = CGFloat(maxLongSide) / CGFloat(long)
        return (Int((CGFloat(w) * s).rounded(.down)), Int((CGFloat(h) * s).rounded(.down)))
    }

    /// 集め始める。plan は重ね方、portrait は縦長のコマを待つか（記録の向き。nil は問わない）。
    /// progress は 1 枚重ねるごと（重ねた数・目標の数）、finished は終わったとき（どちらも queue の上で呼ぶ）
    func start(plan: StackPlan, portrait: Bool?, progress: @escaping (Int, Int) -> Void, finished: @escaping (NightResult) -> Void) {
        queue.async {
            guard self.job == nil else {
                finished(.failure("\(plan.name)はもう撮っています"))
                return
            }
            guard NightKernels.shared != nil else {
                finished(.failure("\(plan.name)の計算を読み込めませんでした"))
                return
            }
            self.generation &+= 1
            let id = self.generation
            let job = Job(id: id, plan: plan, portrait: portrait, progress: progress, finished: finished)
            self.job = job
            progress(0, job.target)
            self.queue.asyncAfter(deadline: .now() + plan.timeLimit) {
                guard let job = self.job, job.id == id, !job.finishing else { return }
                self.complete(job)
            }
        }
    }

    /// カメラが止まる・組み直されるとき：重ねた分が足りていれば、そこまでで仕上げて保存する（撮った分を黙って捨てない）。
    /// 足りなければやめて、理由を伝える。because は理由（「カメラが止まった」など）
    func finish(because: String) {
        queue.async {
            guard let job = self.job, !job.finishing else { return }
            guard job.frames >= Self.minFrames else {
                self.job = nil
                job.finished(.failure("\(because)ので、\(job.plan.name)をやめました"))
                return
            }
            self.complete(job)
        }
    }

    /// やめる（保存しない）
    func cancel() {
        queue.async {
            guard let job = self.job else { return }
            self.job = nil
            job.finished(.cancelled)
        }
    }

    // MARK: - コマを受け取る

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let job, !job.finishing, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        if job.warmup > 0 {
            job.warmup -= 1
            return
        }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        if let p = job.portrait, (h > w) != p { return }
        if job.frames > 0, w != job.copyWidth || h != job.copyHeight { return }
        guard let copy = copyFrame(pb, job: job) else {
            fail(job, "撮影できませんでした。メモリ不足の可能性があります")
            return
        }
        // カメラのバッファはここで返す（このメソッドを抜けると戻る）。重ねる計算は写したほうで、次の順番で行う
        queue.async { [weak self] in
            guard let self, let current = self.job, current === job, !job.finishing else { return }
            self.process(copy, job: job)
        }
    }

    /// 受け取ったコマを自分のバッファに写す（色の情報も写す）
    private func copyFrame(_ src: CVPixelBuffer, job: Job) -> CVPixelBuffer? {
        let format = CVPixelBufferGetPixelFormatType(src)
        let w = CVPixelBufferGetWidth(src), h = CVPixelBufferGetHeight(src)
        if job.copyPool == nil || job.copyFormat != format || job.copyWidth != w || job.copyHeight != h {
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: format,
                kCVPixelBufferWidthKey as String: w,
                kCVPixelBufferHeightKey as String: h,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ]
            var p: CVPixelBufferPool?
            guard CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &p) == kCVReturnSuccess, let p else { return nil }
            job.copyPool = p
            job.copyFormat = format
            job.copyWidth = w
            job.copyHeight = h
        }
        guard let pool = job.copyPool else { return nil }
        var out: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out) == kCVReturnSuccess, let dst = out else { return nil }
        guard CVPixelBufferLockBaseAddress(src, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(src, .readOnly) }
        guard CVPixelBufferLockBaseAddress(dst, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(dst, []) }
        if CVPixelBufferIsPlanar(src) {
            let planes = CVPixelBufferGetPlaneCount(src)
            guard planes == CVPixelBufferGetPlaneCount(dst) else { return nil }
            for i in 0..<planes {
                guard let s = CVPixelBufferGetBaseAddressOfPlane(src, i), let d = CVPixelBufferGetBaseAddressOfPlane(dst, i) else { return nil }
                Self.copyRows(from: s, CVPixelBufferGetBytesPerRowOfPlane(src, i), to: d, CVPixelBufferGetBytesPerRowOfPlane(dst, i),
                              rows: CVPixelBufferGetHeightOfPlane(src, i))
            }
        } else {
            guard let s = CVPixelBufferGetBaseAddress(src), let d = CVPixelBufferGetBaseAddress(dst) else { return nil }
            Self.copyRows(from: s, CVPixelBufferGetBytesPerRow(src), to: d, CVPixelBufferGetBytesPerRow(dst), rows: h)
        }
        CVBufferPropagateAttachments(src, dst)
        return dst
    }

    private static func copyRows(from s: UnsafeMutableRawPointer, _ sRow: Int, to d: UnsafeMutableRawPointer, _ dRow: Int, rows: Int) {
        if sRow == dRow {
            memcpy(d, s, sRow * rows)
        } else {
            let n = min(sRow, dRow)
            for y in 0..<rows { memcpy(d + y * dRow, s + y * sRow, n) }
        }
    }

    // MARK: - 重ねる

    private func process(_ buffer: CVPixelBuffer, job: Job) {
        guard let k = NightKernels.shared else { return fail(job, "\(job.plan.name)の計算を読み込めませんでした") }
        // 小さい画は、位置合わせと「動いた所を重ねない」重みに使う。どちらもしない長時間露光（止まっている）では作らない
        let usesSmall = job.plan.aligns || job.plan.rejectsMotion
        var frame = CIImage(cvPixelBuffer: buffer)
        let raw = frame.extent.size
        if job.frames == 0 {
            // 最初のコマ：大きさを決め、基準を置く
            let long = max(raw.width, raw.height)
            job.fullScale = long > CGFloat(Self.maxLongSide) ? CGFloat(Self.maxLongSide) / long : 1
            job.fullSize = CGSize(width: (raw.width * job.fullScale).rounded(.down), height: (raw.height * job.fullScale).rounded(.down))
            job.smallScale = CGFloat(Self.smallLongSide) / max(job.fullSize.width, job.fullSize.height)
            job.smallSize = CGSize(width: (job.fullSize.width * job.smallScale).rounded(.down),
                                   height: (job.fullSize.height * job.smallScale).rounded(.down))
            guard job.fullSize.width >= 64, job.smallSize.width >= 16, job.smallSize.height >= 16 else {
                return fail(job, "コマが小さすぎて重ねられません")
            }
            // 重ねる枚数が多い（星空・長時間露光）ときは 32 ビットの浮動小数で重ねる。16 ビットでは足し続けると細かい差が丸められる（C8）
            let accFormat = job.plan.target > 12 ? kCVPixelFormatType_128RGBAFloat : kCVPixelFormatType_64RGBAHalf
            job.accPool = Self.makePool(job.fullSize, format: accFormat, count: 2)
            if usesSmall {
                job.smallPool = Self.makePool(job.smallSize, format: kCVPixelFormatType_64RGBAHalf, count: 3)
                job.visionPool = Self.makePool(job.smallSize, format: kCVPixelFormatType_32BGRA, count: 3)
            }
            guard job.accPool != nil, !usesSmall || (job.smallPool != nil && job.visionPool != nil) else {
                return fail(job, "撮影できませんでした。メモリ不足の可能性があります")
            }
        }
        let full = CGRect(origin: .zero, size: job.fullSize)
        if job.fullScale < 1 {
            guard let scaled = LookRender.scaled(frame, by: Double(job.fullScale)) else { return fail(job, "コマを縮められませんでした") }
            frame = scaled
        }
        frame = frame.cropped(to: full)
        var smallImage: CIImage?
        if usesSmall {
            guard let scaledSmall = LookRender.scaled(frame, by: Double(job.smallScale)),
                  let small = render(scaledSmall.cropped(to: CGRect(origin: .zero, size: job.smallSize)), pool: job.smallPool) else {
                return fail(job, "コマを縮められませんでした")
            }
            smallImage = small
        }

        if job.frames == 0 {
            guard let acc = renderBuffer(k.start.apply(extent: full, arguments: [frame, job.unit]), pool: job.accPool) else {
                return fail(job, "重ね始められませんでした")
            }
            job.acc = acc
            if let small = smallImage {
                job.reference = small
                job.key = logAverage(small, k: k) ?? 0.18
                job.visionGain = min(max(0.18 / max(job.key, 1e-4), 1), 16)
                job.referenceVision = visionBuffer(small, job: job, k: k)
            }
            job.frames = 1
            job.progress(job.frames, job.target)
            return
        }

        guard let accBuffer = job.acc else { return fail(job, "重ねる基準がありません") }
        // 止まっている長時間露光：位置を合わせず、重み 1 でそのまま足す
        guard let small = smallImage, let reference = job.reference else {
            if usesSmall { return fail(job, "重ねる基準がありません") }
            merge(frame, matrix: nil, weight: nil, into: accBuffer, job: job, k: k)
            return
        }
        // 位置合わせ（小さい画の座標で「基準の点 → このコマの点」。nil は動かさない）
        var best: (m: simd_float3x3?, score: Float, coverage: Float) = (nil, .infinity, 0)
        if let base = score(nil, frame: small, reference: reference, k: k) {
            best = (nil, base.score, base.coverage)
        }
        let identityScore = best.score
        if let refVision = job.referenceVision, let target = visionBuffer(small, job: job, k: k), let h = homography(reference: refVision, target: target) {
            let candidates = job.convention.map { [$0] } ?? Convention.all
            var winner: Convention?
            for c in candidates {
                guard let m = mapping(h, c, size: job.smallSize), plausible(m, size: job.smallSize),
                      let s = score(m, frame: small, reference: reference, k: k), s.coverage > 0.85, s.score < best.score else { continue }
                best = (m: Optional(m), score: s.score, coverage: s.coverage)
                winner = c
            }
            // はっきり合う読み方が見つかったら固定する（ずれがほとんど無いコマでは、どれも同じくらいなので決めない）
            if job.convention == nil, let winner, best.score < identityScore * 0.8, identityScore - best.score > 0.004 {
                job.convention = winner
            }
        }
        // 揺れが大きく、どう合わせても基準と大きく違うコマは使わない
        guard best.score.isFinite, best.score < job.plan.maxScore, best.coverage > 0.85 else {
            job.skipped += 1
            return
        }
        // 小さい画の変換を元の大きさに直す：M_full = D⁻¹ · M · D（D は元 → 小さいの縮小）
        let sx = Float(job.smallSize.width / job.fullSize.width), sy = Float(job.smallSize.height / job.fullSize.height)
        let d = simd_float3x3(diagonal: SIMD3<Float>(sx, sy, 1))
        let mFull = best.m.map { d.inverse * $0 * d }
        // 長時間露光：動いた物も流したいので、重みを付けずに全部足す
        guard job.plan.rejectsMotion else {
            merge(frame, matrix: mFull, weight: nil, into: accBuffer, job: job, k: k)
            return
        }
        // 重み：違いが揺らぎの範囲なら重ね、大きい所（動いた物）は重ねない。揺らぎの大きさはこのコマの違いの平均から決める
        let lo = min(max(best.score * 3, 0.02), 0.06)
        let alignedSmall = warp(small, best.m, extent: CGRect(origin: .zero, size: job.smallSize), k: k)
        let smallRect = CGRect(origin: .zero, size: job.smallSize)
        guard let diff = k.diff.apply(extent: smallRect, arguments: [reference, alignedSmall]) else { return fail(job, "違いを計算できませんでした") }
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = diff.clampedToExtent()
        blur.radius = 1.5
        guard let blurred = blur.outputImage?.cropped(to: smallRect),
              let weightSmall = k.weight.apply(extent: smallRect, arguments: [blurred, Double(lo), Double(lo * 3)]),
              let weightStage = render(weightSmall, pool: job.smallPool) else {
            return fail(job, "重みを計算できませんでした")
        }
        let up = CGAffineTransform(scaleX: job.fullSize.width / job.smallSize.width, y: job.fullSize.height / job.smallSize.height)
        let weightFull = weightStage.samplingLinear().transformed(by: up).clampedToExtent().cropped(to: full)
        merge(frame, matrix: mFull, weight: weightFull, into: accBuffer, job: job, k: k)
    }

    /// 合わせたコマを重ねるバッファに足す（もう 1 枚のバッファに描いて入れ替える）。weight が nil なら全部を重み 1 で足す
    private func merge(_ frame: CIImage, matrix: simd_float3x3?, weight: CIImage?, into accBuffer: CVPixelBuffer, job: Job, k: NightKernels) {
        let full = CGRect(origin: .zero, size: job.fullSize)
        let alignedFull = warp(frame, matrix, extent: full, k: k)
        let w = weight ?? CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: full)
        let accImage = CIImage(cvPixelBuffer: accBuffer, options: [.colorSpace: NSNull()])
        guard let merged = k.merge.apply(extent: full, arguments: [accImage, alignedFull, w, job.unit]),
              let next = renderBuffer(merged, pool: job.accPool) else {
            return fail(job, "重ねられませんでした")
        }
        job.acc = next
        job.frames += 1
        job.progress(job.frames, job.target)
        if job.frames >= job.target { complete(job) }
    }

    // MARK: - 位置合わせ

    /// 基準（Vision のリクエストハンドラーの画）と、このコマ（targeted）の射影変換。取れなければ nil
    private func homography(reference: CVPixelBuffer, target: CVPixelBuffer) -> simd_float3x3? {
        let handler = VNImageRequestHandler(cvPixelBuffer: reference, options: [:])
        let request = VNHomographicImageRegistrationRequest(targetedCVPixelBuffer: target, options: [:])
        do {
            try handler.perform([request])
        } catch {
            // 暗くて手がかりが少ないときなどに取れない。そのコマは位置合わせなし（ずれた所は重みで重ねない）で扱う
            return nil
        }
        return request.results?.first?.warpTransform
    }

    /// Vision の変換を、読み方に合わせて「基準の点 → このコマの点」（Core Image の座標、左下が原点）に直す
    private func mapping(_ h: simd_float3x3, _ c: Convention, size: CGSize) -> simd_float3x3? {
        var a = c.transpose ? h.transpose : h
        let w = Float(size.width), ht = Float(size.height)
        if c.normalized {
            let n = simd_float3x3(diagonal: SIMD3<Float>(w, ht, 1))
            a = n * a * n.inverse
        }
        if c.flipY {
            // y → 高さ − y（上が原点の座標との行き来）
            let f = simd_float3x3(rows: [SIMD3<Float>(1, 0, 0), SIMD3<Float>(0, -1, ht), SIMD3<Float>(0, 0, 1)])
            a = f * a * f
        }
        if c.inverse {
            guard abs(a.determinant) > 1e-9 else { return nil }
            a = a.inverse
        }
        return a
    }

    /// あり得る変換か（四隅が大きさの 1/4 以上動かない、裏返らない）
    private func plausible(_ m: simd_float3x3, size: CGSize) -> Bool {
        let w = Float(size.width), h = Float(size.height)
        let limit = max(w, h) / 4
        for p in [SIMD2<Float>(0, 0), SIMD2<Float>(w, 0), SIMD2<Float>(0, h), SIMD2<Float>(w, h)] {
            guard let q = Self.apply(m, p), simd_distance(q, p) < limit else { return false }
        }
        return true
    }

    private static func apply(_ m: simd_float3x3, _ p: SIMD2<Float>) -> SIMD2<Float>? {
        let v = m * SIMD3<Float>(p.x, p.y, 1)
        guard v.z > 1e-6, v.x.isFinite, v.y.isFinite else { return nil }
        return SIMD2<Float>(v.x / v.z, v.y / v.z)
    }

    /// m（基準の点 → このコマの点）で、コマを基準の位置に合わせる。枠の外は透明（重ねない）。m が nil なら動かさない
    private func warp(_ image: CIImage, _ matrix: simd_float3x3?, extent: CGRect, k: NightKernels) -> CIImage {
        guard let m = matrix else { return image.cropped(to: extent) }
        let rows = [0, 1, 2].map { r in CIVector(x: CGFloat(m[0][r]), y: CGFloat(m[1][r]), z: CGFloat(m[2][r])) }
        let source = image.extent
        let roi: CIKernelROICallback = { _, rect in
            // 描く範囲の四隅を写した範囲（と少しの余白）だけを読む
            let corners = [SIMD2<Float>(Float(rect.minX), Float(rect.minY)), SIMD2<Float>(Float(rect.maxX), Float(rect.minY)),
                           SIMD2<Float>(Float(rect.minX), Float(rect.maxY)), SIMD2<Float>(Float(rect.maxX), Float(rect.maxY))]
            let mapped = corners.compactMap { NightStacker.apply(m, $0) }
            guard mapped.count == 4 else { return source }
            let xs = mapped.map(\.x), ys = mapped.map(\.y)
            guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return source }
            return CGRect(x: CGFloat(x0), y: CGFloat(y0), width: CGFloat(x1 - x0), height: CGFloat(y1 - y0)).insetBy(dx: -3, dy: -3)
        }
        return k.warp.apply(extent: extent, roiCallback: roi, image: image, arguments: rows) ?? CIImage.empty().cropped(to: extent)
    }

    /// m で合わせたコマと基準の違いの平均（中央 80% の、写っている所だけ）と、写っている所の割合
    private func score(_ m: simd_float3x3?, frame: CIImage, reference: CIImage, k: NightKernels) -> (score: Float, coverage: Float)? {
        let rect = reference.extent
        let aligned = warp(frame, m, extent: rect, k: k)
        guard let diff = k.diff.apply(extent: rect, arguments: [reference, aligned]) else { return nil }
        let inner = rect.insetBy(dx: rect.width * 0.1, dy: rect.height * 0.1).integral
        guard let v = average(diff, in: inner), v.y > 1e-4 else { return nil }
        return (v.x / v.y, v.y)
    }

    /// 範囲の平均（RGBA）。読めなければ nil
    private func average(_ image: CIImage, in rect: CGRect) -> SIMD4<Float>? {
        let f = CIFilter.areaAverage()
        f.inputImage = image
        f.extent = rect
        guard let out = f.outputImage else { return nil }
        var px = SIMD4<Float>(repeating: 0)
        withUnsafeMutableBytes(of: &px) { buf in
            guard let base = buf.baseAddress else { return }
            context.render(out, toBitmap: base, rowBytes: 16, bounds: CGRect(x: out.extent.minX, y: out.extent.minY, width: 1, height: 1),
                           format: .RGBAf, colorSpace: nil)
        }
        guard px.x.isFinite, px.y.isFinite else { return nil }
        return px
    }

    /// 明るさの対数平均（線形の光）
    private func logAverage(_ image: CIImage, k: NightKernels) -> Float? {
        guard let l = k.log.apply(extent: image.extent, arguments: [image]), let v = average(l, in: image.extent) else { return nil }
        return exp(v.x)
    }

    /// 位置合わせに渡す 8bit の画（明るさを見やすくして、画面と同じ sRGB の階調で）
    private func visionBuffer(_ small: CIImage, job: Job, k: NightKernels) -> CVPixelBuffer? {
        guard let pool = job.visionPool, let lifted = k.gain.apply(extent: small.extent, arguments: [small, Double(job.visionGain)]) else { return nil }
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let pb else { return nil }
        context.render(lifted, to: pb, bounds: small.extent, colorSpace: Self.sRGB)
        return pb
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

    /// 線形の光のまま（色を変換せずに）バッファに描く
    private func renderBuffer(_ image: CIImage?, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        guard let image, let pool else { return nil }
        var pb: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let pb else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(pb), height: CVPixelBufferGetHeight(pb))
        context.render(image, to: pb, bounds: bounds, colorSpace: Self.linear)
        return pb
    }

    /// 描いて、同じ値で読み戻す（計算のつながりを短く保つ）
    private func render(_ image: CIImage, pool: CVPixelBufferPool?) -> CIImage? {
        renderBuffer(image, pool: pool).map { CIImage(cvPixelBuffer: $0, options: [.colorSpace: NSNull()]) }
    }

    // MARK: - 仕上げ

    private func fail(_ job: Job, _ message: String) {
        guard self.job === job else { return }
        self.job = nil
        // 細かい理由は記録にだけ残す（画面では直しようがない言葉のため）
        AppLog.note("重ね撮りの失敗：\(message)")
        job.finished(.failure("撮影できませんでした。もう一度お試しください"))
    }

    /// 集め終わった（枚数に届いたか、時間の上限）。足りていれば仕上げて渡す
    private func complete(_ job: Job) {
        guard self.job === job, !job.finishing else { return }
        job.finishing = true
        guard job.frames >= Self.minFrames, let acc = job.acc, let k = NightKernels.shared else {
            self.job = nil
            let message = job.frames == 0 && job.skipped == 0
                ? "撮影できませんでした。もう一度お試しください"
                : "ぶれが大きく、合成できませんでした。iPhone を固定してお試しください"
            job.finished(.failure(message))
            return
        }
        // 暗い場面では持ち上げる。持ち上げる量は重ねた枚数の平方根まで（ざらつきが 1 枚の写真より目立たない範囲）、
        // 夜は最大 4 倍（2 段）・星空は 8 倍（3 段）。長時間露光は 1 倍（明るさを変えない）
        let gainLimit = min(job.plan.maxGain, Float(job.frames).squareRoot())
        let gain = min(max(Self.targetKey / max(job.key, 1e-4), 1), gainLimit)
        let full = CGRect(origin: .zero, size: job.fullSize)
        let accImage = CIImage(cvPixelBuffer: acc, options: [.colorSpace: NSNull()])
        guard let toned = k.tone.apply(extent: full, arguments: [accImage, Double(gain)]),
              // アルファの面を持たない画像で書く（A10）。アプリを離れたあとは GPU で描けないので、CPU で仕上げる
              let cg = OpaqueImage.cgImage(toned, from: full, context: context, colorSpace: Self.displayP3)
                ?? Self.toneOnCPU(acc, gain: gain) else {
            self.job = nil
            job.finished(.failure("重ねた写真を仕上げられませんでした"))
            return
        }
        // 書き出しは次の順番で行う。ここで書くと、重ねたバッファ（約 200MB）をこの関数が持ったままになる
        let frames = job.frames, skipped = job.skipped
        let finished = job.finished
        self.job = nil
        queue.async {
            guard let data = Self.heif(cg) else {
                finished(.failure("重ねた写真を HEIF にできませんでした"))
                return
            }
            finished(.done(CapturedPhoto(data: data, isProxy: false), frames: frames, skipped: skipped))
        }
    }

    /// 重ねたバッファから、CPU で仕上げの画を作る（StackTone）
    private static func toneOnCPU(_ acc: CVPixelBuffer, gain: Float) -> CGImage? {
        guard CVPixelBufferLockBaseAddress(acc, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(acc, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(acc) else { return nil }
        let w = CVPixelBufferGetWidth(acc), h = CVPixelBufferGetHeight(acc), row = CVPixelBufferGetBytesPerRow(acc)
        let pixels: Data?
        switch CVPixelBufferGetPixelFormatType(acc) {
        case kCVPixelFormatType_64RGBAHalf:
            pixels = StackTone.displayP3(base, Float16.self, rowBytes: row, width: w, height: h, gain: gain)
        case kCVPixelFormatType_128RGBAFloat:
            pixels = StackTone.displayP3(base, Float.self, rowBytes: row, width: w, height: h, gain: gain)
        default:
            pixels = nil
        }
        guard let pixels, let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        AppLog.note("重ね撮りの仕上げを CPU で行った（GPU で描けなかった）")
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: displayP3,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// 仕上げの明るさの目安（線形の光の対数平均）。夜らしさを残すため、昼の標準（0.18）より暗め
    private static let targetKey: Float = 0.12

    /// HEIF に書く。撮った日時を Exif に入れる（向きはコマの時点で上が上）。ベストショット（F44）・パノラマ（F45）も使う
    static func heif(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.heic.identifier as CFString, 1, nil) else { return nil }
        let now = Date()
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let offset = DateFormatter()
        offset.locale = Locale(identifier: "en_US_POSIX")
        offset.dateFormat = "xxx"
        let exif: [CFString: Any] = [
            kCGImagePropertyExifDateTimeOriginal: date.string(from: now),
            kCGImagePropertyExifDateTimeDigitized: date.string(from: now),
            kCGImagePropertyExifOffsetTimeOriginal: offset.string(from: now),
            kCGImagePropertyExifPixelXDimension: image.width,
            kCGImagePropertyExifPixelYDimension: image.height,
        ]
        let props: [CFString: Any] = [
            kCGImagePropertyOrientation: CGImagePropertyOrientation.up.rawValue,
            kCGImagePropertyExifDictionary: exif,
            kCGImageDestinationLossyCompressionQuality: 0.92,
            // 縮小画像も入れる（写真アプリやサムネイルが全体を展開しなくてよい。C12）
            kCGImageDestinationEmbedThumbnail: true,
        ]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}
