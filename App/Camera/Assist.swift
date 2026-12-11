import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

/// 確認の表示（F25）の 1 回分。プレビューに重ねるだけで、記録には写らない
struct AssistFrame {
    /// ピントの縁取りと白とびの縞（縦持ちの向き。透明の地）
    var overlay: CGImage?
    /// 明るさの分布（暗→明の 64 区切り。いちばん多い区切りを 1 にした割合）
    var histogram: [Float] = []
    /// 波形（横が画面の左右、縦が明るさ。上が明るい。濃さが数）
    var waveform: CGImage?
    /// 偽色（F34。縦持ちの向き。不透明）
    var falseColor: CGImage?
    /// RGB の明るさの分布（F34。赤・緑・青の順に 64 区切り。3 色のいちばん多い区切りを 1 にした割合）
    var rgb: [[Float]] = []
    /// 色ごとの白とび（赤・緑・青。その色がいちばん上の値に届いた画素が 0.5% を超えた）
    var clipped: [Bool] = []
}

/// 偽色の段（F34）。明るさ（記録の値、0〜1）の範囲ごとの色。範囲の外は元の明るさの灰。
/// 段の境目は見本の目安で、実機で決め直す（design-spec §10 の 8）【推測】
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

    /// 0〜255 の範囲（両端を含む）
    var range: ClosedRange<Int> {
        switch self {
        case .crushed: return 0...6
        case .dark: return 7...25
        case .middle: return 97...117
        case .skin: return 143...168
        case .bright: return 230...249
        case .clipped: return 250...255
        }
    }

    var rgb: (Double, Double, Double) {
        switch self {
        case .crushed: return (0.55, 0.2, 0.85)
        case .dark: return (0.1, 0.35, 1)
        case .middle: return (0.2, 0.8, 0.3)
        case .skin: return (1, 0.5, 0.7)
        case .bright: return (1, 0.85, 0.1)
        case .clipped: return (1, 0.15, 0.1)
        }
    }

    /// 偽色の対応表（横 256×縦 1。左が暗い）。CIColorMap の gradientImage に使う
    static let gradient: CIImage? = {
        var data = [UInt8](repeating: 255, count: 256 * 4)
        for v in 0..<256 {
            var c = (Double(v) / 255, Double(v) / 255, Double(v) / 255)
            if let band = allCases.first(where: { $0.range.contains(v) }) { c = band.rgb }
            data[v * 4] = UInt8((c.0 * 255).rounded())
            data[v * 4 + 1] = UInt8((c.1 * 255).rounded())
            data[v * 4 + 2] = UInt8((c.2 * 255).rounded())
        }
        return CIImage(bitmapData: Data(data), bytesPerRow: 256 * 4, size: CGSize(width: 256, height: 1), format: .RGBA8, colorSpace: nil)
    }()
}

/// プレビュー用のコマを受け取り、Core Image で確認の表示を描く（F25。docs/06 §3.3）。
/// 重さを抑えるため、コマは画面ほどの大きさで受け取り（deliversPreviewSizedOutputBuffers）、0.12 秒ごとに間引く
final class AssistAnalyzer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let output = AVCaptureVideoDataOutput()
    let queue = DispatchQueue(label: "shizuka.assist", qos: .userInitiated)
    /// 色の管理はしない（記録の値そのもの＝白とびを、そのまま測るため）
    private let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull(), .cacheIntermediates: false])
    private let lock = NSLock()
    private var options = AssistOptions()
    private var rotate = false
    private var running = false
    private var last = Date.distantPast

    /// 結果（メインスレッドで呼ぶ）。nil は「出すものがない」
    var onFrame: (@MainActor (AssistFrame?) -> Void)?

    override init() {
        super.init()
        output.alwaysDiscardsLateVideoFrames = true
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
        guard now.timeIntervalSince(last) >= 0.12 else { return }
        last = now
        let (o, rot, on) = lock.withLock { (options, rotate, running) }
        guard on, o.any, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        var image = CIImage(cvPixelBuffer: pb)
        if rot { image = image.oriented(.right) }
        image = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))

        var frame = AssistFrame()
        if o.peaking || o.zebra {
            frame.overlay = overlay(image, o)
        }
        if o.falseColor {
            frame.falseColor = falseColor(image)
        }
        if o.meter {
            if o.rgb && !o.waveform {
                measureRGB(image, into: &frame)
            } else {
                measure(image, waveform: o.waveform, into: &frame)
            }
        }
        let cb = onFrame
        Task { @MainActor in cb?(frame) }
    }

    /// 明るさだけの画（彩度 0）
    private static func gray(_ image: CIImage) -> CIImage {
        let f = CIFilter.colorControls()
        f.inputImage = image
        f.saturation = 0
        f.brightness = 0
        f.contrast = 1
        return f.outputImage ?? image
    }

    private static func scaled(_ image: CIImage, width: CGFloat) -> CIImage {
        let s = min(1, width / max(image.extent.width, 1))
        return image.transformed(by: CGAffineTransform(scaleX: s, y: s))
    }

    /// ピントの縁取り（輪郭の強い所を色で縁取る）と白とびの縞（白くとんだ所に斜めの黒い縞）
    private func overlay(_ image: CIImage, _ o: AssistOptions) -> CGImage? {
        let small = Self.scaled(image, width: 480)
        let extent = small.extent.integral
        let g = Self.gray(small)
        var layer = CIImage(color: .clear).cropped(to: extent)
        if o.zebra {
            let t = CIFilter.colorThreshold()
            t.inputImage = g
            // 100% は「いちばん上の値」だけ（8 ビットで 255）
            t.threshold = Float(min(o.zebraLevel, 0.996))
            let stripes = CIFilter.stripesGenerator()
            stripes.center = .zero
            stripes.color0 = CIColor(red: 0, green: 0, blue: 0, alpha: 0.85)
            stripes.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            stripes.width = 4
            stripes.sharpness = 1
            if let mask = t.outputImage, let s = stripes.outputImage {
                let diagonal = s.transformed(by: CGAffineTransform(rotationAngle: .pi / 4)).cropped(to: extent)
                let b = CIFilter.blendWithMask()
                b.inputImage = diagonal
                b.backgroundImage = layer
                b.maskImage = mask
                if let out = b.outputImage { layer = out.cropped(to: extent) }
            }
        }
        if o.peaking {
            let e = CIFilter.edges()
            e.inputImage = g
            e.intensity = 4
            let t = CIFilter.colorThreshold()
            t.inputImage = e.outputImage
            // 輪郭の強さのしきい値。実機で決め直す（docs/03「プロ」）
            t.threshold = 0.3
            let (r, gr, b) = o.color.rgb
            let color = CIImage(color: CIColor(red: r, green: gr, blue: b)).cropped(to: extent)
            if let mask = t.outputImage {
                let bl = CIFilter.blendWithMask()
                bl.inputImage = color
                bl.backgroundImage = layer
                bl.maskImage = mask
                if let out = bl.outputImage { layer = out.cropped(to: extent) }
            }
        }
        return context.createCGImage(layer, from: extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// 偽色（F34）：明るさ（記録の値）を段ごとの色に置き換えた画。CIColorMap は輝度（0.2125・0.7154・0.0721）で対応表を引く
    private func falseColor(_ image: CIImage) -> CGImage? {
        guard let gradient = FalseColorBand.gradient else { return nil }
        let small = Self.scaled(image, width: 480)
        let extent = small.extent.integral
        let f = CIFilter.colorMap()
        f.inputImage = small
        f.gradientImage = gradient
        guard let out = f.outputImage else { return nil }
        return context.createCGImage(out.cropped(to: extent), from: extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// RGB の明るさの分布（F34）。小さくした画を 8 ビットの RGBA で読み、色ごとに数える
    private func measureRGB(_ image: CIImage, into frame: inout AssistFrame) {
        let small = Self.scaled(image, width: 128)
        let extent = small.extent.integral
        let w = Int(extent.width), h = Int(extent.height)
        guard w > 0, h > 0 else { return }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        pixels.withUnsafeMutableBytes { buf in
            guard let base = buf.baseAddress else { return }
            context.render(small, toBitmap: base, rowBytes: w * 4, bounds: extent, format: .RGBA8, colorSpace: nil)
        }
        var bins = [[Int]](repeating: [Int](repeating: 0, count: 64), count: 3)
        var top = [Int](repeating: 0, count: 3)
        for i in 0..<(w * h) {
            for c in 0..<3 {
                let v = pixels[i * 4 + c]
                bins[c][Int(v) >> 2] += 1
                if v >= 254 { top[c] += 1 }
            }
        }
        let most = Float(max(1, bins.flatMap { $0 }.max() ?? 1))
        frame.rgb = bins.map { $0.map { Float($0) / most } }
        let limit = max(1, w * h / 200)
        frame.clipped = top.map { $0 >= limit }
    }

    /// 明るさの分布と波形。小さくした明るさの画を 8 ビットで読み、数を数える
    private func measure(_ image: CIImage, waveform: Bool, into frame: inout AssistFrame) {
        let small = Self.gray(Self.scaled(image, width: 128))
        let extent = small.extent.integral
        let w = Int(extent.width), h = Int(extent.height)
        guard w > 0, h > 0 else { return }
        var pixels = [UInt8](repeating: 0, count: w * h)
        pixels.withUnsafeMutableBytes { buf in
            guard let base = buf.baseAddress else { return }
            context.render(small, toBitmap: base, rowBytes: w, bounds: extent, format: .L8, colorSpace: nil)
        }
        if waveform {
            let levels = 64
            var counts = [Int](repeating: 0, count: w * levels)
            // CIImage の y は下が 0。画面の左右は x だけを使う
            for y in 0..<h {
                for x in 0..<w {
                    let level = Int(pixels[y * w + x]) * (levels - 1) / 255
                    counts[(levels - 1 - level) * w + x] += 1
                }
            }
            let full = max(1, h / 6)
            var data = [UInt8](repeating: 0, count: w * levels)
            for i in 0..<data.count { data[i] = UInt8(min(255, counts[i] * 255 / full)) }
            frame.waveform = Self.grayImage(data, width: w, height: levels)
        } else {
            var bins = [Int](repeating: 0, count: 64)
            for p in pixels { bins[Int(p) >> 2] += 1 }
            let top = Float(max(1, bins.max() ?? 1))
            frame.histogram = bins.map { Float($0) / top }
        }
    }

    private static func grayImage(_ data: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(data) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
