import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

/// 確認の表示（F25）の 1 回分。プレビューに重ねるだけで、記録には写らない。
/// 見た目と計算は Pro の LP のファインダー（site/src/lp.js の Viewfinder）に合わせる
struct AssistFrame {
    /// ピントの縁取り（縦持ちの向き。透明の地）
    var overlay: CGImage?
    /// 白とびの縞を出す所（縦持ちの向き。出す所だけ不透明の白）。縞は画面の側で動かして描く（ZebraLayer）
    var zebraMask: CGImage?
    /// ヒストグラム（64 区切り。赤・緑・青・明るさの順。赤・緑・青の両端を除いたいちばん多い区切りを 1 にした割合。1 を超えることがある）
    var histogram: [[Float]] = []
    /// ウェーブフォーム（横が画面の左右、縦が明るさ。上が明るい。LP と同じ緑の濃さ。透明の地）
    var waveform: CGImage?
    /// 偽色（F34。縦持ちの向き。不透明）
    var falseColor: CGImage?
    /// 白とびの割合（%）。明るさ（Rec.709）が 97% 以上の画素（偽色の「白とび」と同じ）
    var clipPercent: Double?
    /// 色ごとの白とび（赤・緑・青。その色がいちばん上の値に届いた画素が 0.5% を超えた）。読み上げに使う
    var clipped: [Bool] = []
}

/// 明るさ（Rec.709 の重み。LP と同じ）
enum Luma {
    static let r: CGFloat = 0.2126, g: CGFloat = 0.7152, b: CGFloat = 0.0722

    /// 明るさだけの画（3 色とも同じ値）
    static func gray(_ image: CIImage) -> CIImage {
        let f = CIFilter.colorMatrix()
        f.inputImage = image
        let v = CIVector(x: r, y: g, z: b, w: 0)
        f.rVector = v
        f.gVector = v
        f.bVector = v
        f.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        f.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        return f.outputImage ?? image
    }
}

/// 偽色の段（F34）。明るさ（Rec.709、%）の範囲ごとの色。範囲の外は明るさに応じた灰（0.12＋明るさ×0.6）。
/// 段と色は Pro の LP（site/src/lp.js の falseColor）と同じ
enum FalseColorBand: CaseIterable {
    case crushed, dark, middle, skin, bright, clipped

    var name: String {
        switch self {
        case .crushed: return "黒つぶれ"
        case .dark: return "暗い"
        case .middle: return "18% の灰"
        case .skin: return "肌"
        case .bright: return "明るい"
        case .clipped: return "白とび"
        }
    }

    var colorName: String {
        switch self {
        case .crushed: return "紫"
        case .dark: return "青"
        case .middle: return "緑"
        case .skin: return "桃"
        case .bright: return "黄"
        case .clipped: return "赤"
        }
    }

    /// 明るさ（%）の範囲。下端を含み、上端を含まない（白とびは 100 まで）
    var range: (lo: Double, hi: Double) {
        switch self {
        case .crushed: return (0, 2.5)
        case .dark: return (2.5, 10)
        case .middle: return (40, 50)
        case .skin: return (60, 70)
        case .bright: return (90, 97)
        case .clipped: return (97, 100.01)
        }
    }

    /// 凡例の範囲の文字（「0–2.5」）
    var rangeText: String {
        func t(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v) }
        return "\(t(range.lo))–\(t(min(range.hi, 100)))"
    }

    var rgb: (Double, Double, Double) {
        switch self {
        case .crushed: return (0.45, 0.2, 0.65)
        case .dark: return (0.12, 0.38, 0.9)
        case .middle: return (0.2, 0.72, 0.3)
        case .skin: return (0.95, 0.5, 0.65)
        case .bright: return (0.95, 0.85, 0.15)
        case .clipped: return (0.92, 0.15, 0.12)
        }
    }

    /// 明るさ（0〜1）の色
    static func color(_ y: Double) -> (Double, Double, Double) {
        let i = y * 100
        if let band = allCases.first(where: { i >= $0.range.lo && i < $0.range.hi }) { return band.rgb }
        let g = 0.12 + y * 0.6
        return (g, g, g)
    }

    /// 偽色の対応表（横 256×縦 1。左が暗い）。CIColorMap の gradientImage に使う
    static let gradient: CIImage? = {
        var data = [UInt8](repeating: 255, count: 256 * 4)
        for v in 0..<256 {
            let c = color(Double(v) / 255)
            data[v * 4] = UInt8((c.0 * 255).rounded())
            data[v * 4 + 1] = UInt8((c.1 * 255).rounded())
            data[v * 4 + 2] = UInt8((c.2 * 255).rounded())
        }
        return CIImage(bitmapData: Data(data), bytesPerRow: 256 * 4, size: CGSize(width: 256, height: 1), format: .RGBA8, colorSpace: nil)
    }()
}

/// プレビュー用のコマを受け取り、Core Image で確認の表示を描く（F25。docs/06 §3.3）。
/// 重さを抑えるため、コマは画面ほどの大きさで受け取り（deliversPreviewSizedOutputBuffers）、0.12 秒ごと（LUT・写りの録画中は 0.25 秒ごと）に間引く
final class AssistAnalyzer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let output = AVCaptureVideoDataOutput()
    let queue = DispatchQueue(label: "shizuka.assist", qos: .userInitiated, autoreleaseFrequency: .workItem)
    /// 色の管理はしない（記録の値そのもの＝白とびを、そのまま測るため）。
    /// GPU の順番は低くする（録画のコマを当てる処理より後に回す。P241〜）
    /// https://developer.apple.com/documentation/coreimage/cicontextoption/priorityrequestlow
    private static let sharedContext = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false,
                                              .priorityRequestLow: true])
    private var context: CIContext { Self.sharedContext }
    private let lock = NSLock()
    private var options = AssistOptions()
    private var rotate = false
    private var running = false
    private var last = Date.distantPast
    /// 前に描いた縁取り・縞・偽色（このキューの上だけで触る）。録画のコマを GPU で当てている途中は描き直さず、これを出し続ける
    private var lastFrame = AssistFrame()

    /// LUT・写りの録画中か、GPU で当てている途中の録画のコマがあるか（どのスレッドからでもよい）。
    /// 録画中は 0.25 秒ごとに減らし、当てている途中のコマがあるあいだは測らない（次のコマで測る）。録画のコマを先に通すため
    var recordingLoad: (@Sendable () -> (recording: Bool, busy: Bool))?
    /// 測る間隔（秒）：ふだんと、LUT・写りの録画中
    static let interval = 0.12
    static let recordingInterval = 0.25

    /// 結果（メインスレッドで呼ぶ）。nil は「出すものがない」
    var onFrame: (@MainActor (AssistFrame?) -> Void)?

    override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
        // 確認の表示は画面の大きさで足りるので、記録の大きさ（4K など）のコマは受け取らない。
        // 記録の大きさで受け取ると、LUT・写りの録画と取り合ってコマが落ちる（ビルド 69 の実機。2026-12-12）
        // https://developer.apple.com/documentation/avfoundation/avcapturevideodataoutput/deliverspreviewsizedoutputbuffers
        output.automaticallyConfiguresOutputBufferDimensions = false
        output.deliversPreviewSizedOutputBuffers = true
        output.setSampleBufferDelegate(self, queue: queue)
    }

    func set(options o: AssistOptions) {
        lock.withLock { options = o }
        if !o.any { clear() }
    }

    func setRotate(_ r: Bool) { lock.withLock { rotate = r } }

    func setRunning(_ r: Bool) {
        lock.withLock { running = r }
        if !r { clear() }
    }

    private func clear() {
        let cb = onFrame
        Task { @MainActor in cb?(nil) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date()
        let load = recordingLoad?() ?? (recording: false, busy: false)
        guard now.timeIntervalSince(last) >= (load.recording ? Self.recordingInterval : Self.interval), !load.busy else { return }
        last = now
        let (o, rot, on) = lock.withLock { (options, rotate, running) }
        guard on, o.any, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image = CIImage(cvPixelBuffer: pb)
        if rot { image = image.oriented(.right) }
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))

        // 録画中は小さく描き（画素の数は 0.56 倍）、1 つ描くごとに録画のコマが GPU を待っていないか見る。
        // 待っていたら残りは描き直さず前の画を出す（縁取り・縞・偽色を重ねると、4K 30 の LUT の録画で 3 コマ抜けた。ビルド 74 の報告）
        let width: CGFloat = load.recording ? 360 : 480
        let busy = { load.recording && (self.recordingLoad?().busy ?? false) }
        var frame = AssistFrame()
        if o.peaking {
            frame.overlay = busy() ? lastFrame.overlay : peaking(image, o.color, width: width)
        }
        if o.zebra {
            frame.zebraMask = busy() ? lastFrame.zebraMask : zebraMask(image, level: o.zebraLevel, width: width)
        }
        if o.falseColor {
            frame.falseColor = busy() ? lastFrame.falseColor : falseColor(image, width: width)
        }
        lastFrame = frame
        // 白とびの割合（数値の帯）は、どの表示のときも数える（128 幅の小さな画なので軽い）
        measure(image, histogram: o.histogram, waveform: o.waveform, into: &frame)
        let cb = onFrame
        Task { @MainActor in cb?(frame) }
    }

    private static func scaled(_ image: CIImage, width: CGFloat) -> CIImage {
        let s = min(1, width / max(image.extent.width, 1))
        return image.transformed(by: CGAffineTransform(scaleX: s, y: s))
    }

    /// ピントの縁取り（輪郭の強い所を色で縁取る）
    private func peaking(_ image: CIImage, _ color: PeakingColor, width: CGFloat) -> CGImage? {
        let small = Self.scaled(image, width: width)
        let extent = small.extent.integral
        let e = CIFilter.edges()
        e.inputImage = Luma.gray(small)
        e.intensity = 4
        let t = CIFilter.colorThreshold()
        t.inputImage = e.outputImage
        // 輪郭の強さのしきい値。実機で決め直す（docs/03「プロ」）
        t.threshold = 0.3
        let (r, g, b) = color.rgb
        let fill = CIImage(color: CIColor(red: r, green: g, blue: b)).cropped(to: extent)
        guard let mask = t.outputImage else { return nil }
        let bl = CIFilter.blendWithMask()
        bl.inputImage = fill
        bl.backgroundImage = CIImage(color: .clear).cropped(to: extent)
        bl.maskImage = mask
        guard let out = bl.outputImage?.cropped(to: extent) else { return nil }
        return context.createCGImage(out, from: extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// 白とびの縞を出す所：明るさ（Rec.709）が設定の値以上の所を不透明の白、ほかを透明に
    private func zebraMask(_ image: CIImage, level: Double, width: CGFloat) -> CGImage? {
        let small = Self.scaled(image, width: width)
        let extent = small.extent.integral
        let t = CIFilter.colorThreshold()
        t.inputImage = Luma.gray(small)
        // 100% は「いちばん上の値」だけ（8 ビットで 255）
        t.threshold = Float(min(level, 0.996))
        let a = CIFilter.maskToAlpha()
        a.inputImage = t.outputImage
        guard let out = a.outputImage?.cropped(to: extent) else { return nil }
        return context.createCGImage(out, from: extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// 偽色（F34）：明るさ（Rec.709）を段ごとの色に置き換えた画。先に明るさの灰にしてから対応表を引く
    private func falseColor(_ image: CIImage, width: CGFloat) -> CGImage? {
        guard let gradient = FalseColorBand.gradient else { return nil }
        let small = Self.scaled(image, width: width)
        let extent = small.extent.integral
        let f = CIFilter.colorMap()
        f.inputImage = Luma.gray(small)
        f.gradientImage = gradient
        guard let out = f.outputImage else { return nil }
        return context.createCGImage(out.cropped(to: extent), from: extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// 小さくした画を 8 ビットの RGBA で 1 回読み、白とびの割合・ヒストグラム（RGB と明るさ）・ウェーブフォームを数える（LP の scopes と同じ数え方）
    private func measure(_ image: CIImage, histogram: Bool, waveform: Bool, into frame: inout AssistFrame) {
        let small = Self.scaled(image, width: 128)
        let extent = small.extent.integral
        let w = Int(extent.width), h = Int(extent.height)
        guard w > 0, h > 0 else { return }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        pixels.withUnsafeMutableBytes { buf in
            guard let base = buf.baseAddress else { return }
            context.render(small, toBitmap: base, rowBytes: w * 4, bounds: extent, format: .RGBA8, colorSpace: nil)
        }
        let bins = 64, rows = 72
        var hist = [[Int]](repeating: [Int](repeating: 0, count: bins), count: 4)
        var wave = [Int](repeating: 0, count: waveform ? w * rows : 0)
        var top = [Int](repeating: 0, count: 3)
        var clip = 0
        for i in 0..<(w * h) {
            let r = Int(pixels[i * 4]), g = Int(pixels[i * 4 + 1]), b = Int(pixels[i * 4 + 2])
            let y = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
            // 97% 以上＝偽色の「白とび」と同じ
            if y >= 247.35 { clip += 1 }
            if r >= 254 { top[0] += 1 }
            if g >= 254 { top[1] += 1 }
            if b >= 254 { top[2] += 1 }
            if histogram {
                hist[0][r >> 2] += 1
                hist[1][g >> 2] += 1
                hist[2][b >> 2] += 1
                hist[3][min(bins - 1, Int(y / 4))] += 1
            }
            if waveform {
                wave[min(rows - 1, Int(y / 256 * Double(rows))) * w + i % w] += 1
            }
        }
        frame.clipPercent = Double(clip) / Double(w * h) * 100
        let limit = max(1, w * h / 200)
        frame.clipped = top.map { $0 >= limit }
        if histogram {
            // 両端（真っ黒・真っ白）の山で全体が潰れないよう、いちばん多い区切りは両端を除いて求める（LP と同じ）
            var most = 1
            for c in 0..<3 { for i in 1..<(bins - 1) { most = max(most, hist[c][i]) } }
            frame.histogram = hist.map { $0.map { Float($0) / Float(most) } }
        }
        if waveform {
            frame.waveform = Self.waveImage(wave, cols: w, rows: rows, sourceHeight: h)
        }
    }

    /// ウェーブフォームの画（LP の drawWave と同じ緑の濃さ。下が暗い）
    private static func waveImage(_ counts: [Int], cols: Int, rows: Int, sourceHeight: Int) -> CGImage? {
        let k = 3.2 / Double(max(sourceHeight, 1)) * Double(rows) / 6
        var data = [UInt8](repeating: 0, count: cols * rows * 4)
        for r in 0..<rows {
            for x in 0..<cols {
                let v = 1 - exp(-Double(counts[r * cols + x]) * k)
                let o = ((rows - 1 - r) * cols + x) * 4
                data[o] = UInt8(min(255, 150 * v + 40 * v * v))
                data[o + 1] = UInt8(min(255, 255 * v))
                data[o + 2] = UInt8(min(255, 160 * v + 60 * v * v))
                data[o + 3] = UInt8(min(255, 255 * min(1, v * 1.6)))
            }
        }
        guard let provider = CGDataProvider(data: Data(data) as CFData) else { return nil }
        return CGImage(width: cols, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: cols * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
