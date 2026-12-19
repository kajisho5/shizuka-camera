import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// フィルム（F70）。でき上がった画に色の表を当てるのではなく、ProRAW の線形の光を「フィルムに当たった光」として扱い、
/// 物理の性質（層ごとの感じ方の重なり・特性曲線・オレンジの地・粒・ハレーション）から仮想のネガを作って、
/// フィルムスキャナーのように反転して読む。リバーサルは反転せずに透かして見る。白黒は 1 つの層。
/// 名前は種類と特徴だけで付ける（メーカー・製品の名前は使わない。docs/02 F70）。
/// 数値はどれも、その種類のフィルムの一般的な性質に似せた自前の近似（実在の製品の測った値ではない）で、実機の写真を見て決め直す
struct FilmStock: Sendable, Equatable {
    enum Kind: Sendable, Equatable {
        /// カラーネガ（オレンジの地。スキャンで反転する）
        case negative
        /// リバーサル（ポジ。透かして見る）
        case reversal
        /// 白黒ネガ（1 つの層）
        case mono
    }

    var kind: Kind
    /// 露光の補正（段）。リバーサルは明るい所を守るため少し控える
    var exposure = 0.0
    /// 層ごとの感じ方（行が赤・緑・青の層。列がカメラの赤・緑・青の光）。行の和はほぼ 1。
    /// 0 以外の外の値が層の感じ方の重なり（色が濁る）、負の値は層どうしの抑え合い（色が締まる）
    var rows: [SIMD3<Double>]
    /// 地の濃度（未露光の所。カラーネガはオレンジの地なので青・緑の層が濃い）
    var dMin: SIMD3<Double>
    /// 地から最も濃い所までの濃度の幅
    var range: SIMD3<Double>
    /// 直線部の傾き（ガンマ。log10 の露光 1 あたりの濃度）
    var gamma: SIMD3<Double>
    /// 18% の灰色の露光での、地からの濃度（感度の目安。リバーサルは透過の濃度）
    var grayDensity = 0.75
    /// スキャナーの白（ネガ）：灰色より何段明るい所を白にするか（目安。撮った写真の濃い所で決め直す）
    var whiteStops = 4.5
    /// スキャンの S 字の強さと中心、黒の浮き、彩度、色の釣り合い（スキャナーの設定）
    var scanContrast = 5.0
    var scanPivot = 0.5
    var lift = 0.0
    var saturation = 1.0
    var balance = SIMD3<Double>(1, 1, 1)
    /// 粒の大きさ（長い辺に対する割合）と、濃度の中ほどでの粒ごとの濃度の揺れ
    var grainSize = 1.0 / 3000
    var grain = 0.025
    /// ハレーションの強さと広がり（短い辺に対する割合）。光のしきい値は灰色の何段上か
    var halation = 0.15
    var halationRadius = 0.004
    var halationStops = 2.5

    var isMono: Bool { kind == .mono }

    static func of(_ b: BodyLook) -> FilmStock? {
        // 白黒の感じ方（全色に感じる。赤をやや弱く）
        let pan = SIMD3<Double>(0.27, 0.60, 0.13)
        switch b {
        case .filmNatural:
            return FilmStock(kind: .negative,
                             rows: [[0.92, 0.06, 0.02], [0.05, 0.90, 0.05], [0.02, 0.08, 0.90]],
                             dMin: [0.22, 0.58, 0.88], range: [2.20, 2.25, 2.30], gamma: [0.60, 0.62, 0.64],
                             scanContrast: 5.0, saturation: 1.0,
                             grainSize: 1.0 / 3000, grain: 0.025, halation: 0.15)
        case .filmWarm:
            return FilmStock(kind: .negative,
                             rows: [[0.94, 0.05, 0.01], [0.04, 0.92, 0.04], [0.01, 0.07, 0.92]],
                             dMin: [0.24, 0.62, 0.92], range: [2.30, 2.25, 2.15], gamma: [0.66, 0.64, 0.60],
                             scanContrast: 5.4, saturation: 1.12, balance: [1.06, 1.0, 0.88],
                             grainSize: 1.0 / 2600, grain: 0.03, halation: 0.2)
        case .filmFast:
            return FilmStock(kind: .negative, exposure: 0.2,
                             rows: [[0.88, 0.09, 0.03], [0.07, 0.86, 0.07], [0.03, 0.10, 0.87]],
                             dMin: [0.30, 0.66, 0.95], range: [2.00, 2.05, 2.10], gamma: [0.55, 0.56, 0.57],
                             scanContrast: 4.0, lift: 0.035, saturation: 0.9,
                             grainSize: 1.0 / 1700, grain: 0.06, halation: 0.25)
        case .filmCinema:
            // 映画用のネガは裏の黒い層を外して使われることがあり、強い光のまわりに赤いにじみが広く出る（その状態をまねる）
            return FilmStock(kind: .negative,
                             rows: [[0.90, 0.08, 0.02], [0.05, 0.89, 0.06], [0.02, 0.09, 0.89]],
                             dMin: [0.20, 0.55, 0.85], range: [2.40, 2.40, 2.40], gamma: [0.58, 0.60, 0.60],
                             whiteStops: 5.0, scanContrast: 4.5, scanPivot: 0.48, saturation: 0.92, balance: [1.0, 1.0, 1.03],
                             grainSize: 1.0 / 2800, grain: 0.035, halation: 0.9, halationRadius: 0.007, halationStops: 2.0)
        case .slideVivid:
            return FilmStock(kind: .reversal, exposure: -0.3,
                             rows: [[1.10, -0.08, -0.02], [-0.05, 1.10, -0.05], [-0.02, -0.10, 1.12]],
                             dMin: [0.15, 0.15, 0.15], range: [3.2, 3.2, 3.2], gamma: [1.75, 1.80, 1.85], grayDensity: 0.72,
                             saturation: 1.15, balance: [1.0, 0.99, 1.02],
                             grainSize: 1.0 / 4000, grain: 0.015, halation: 0.08)
        case .slideNatural:
            return FilmStock(kind: .reversal, exposure: -0.2,
                             rows: [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]],
                             dMin: [0.15, 0.15, 0.15], range: [3.0, 3.0, 3.0], gamma: [1.55, 1.55, 1.55], grayDensity: 0.72,
                             saturation: 1.0, balance: [1.02, 1.0, 0.98],
                             grainSize: 1.0 / 3600, grain: 0.018, halation: 0.08)
        case .monoClassic:
            return FilmStock(kind: .mono, rows: [pan, pan, pan],
                             dMin: [0.25, 0.25, 0.25], range: [2.3, 2.3, 2.3], gamma: [0.65, 0.65, 0.65],
                             scanContrast: 5.0, saturation: 0,
                             grainSize: 1.0 / 2200, grain: 0.05, halation: 0.1)
        case .monoHard:
            let hard = SIMD3<Double>(0.33, 0.55, 0.12)
            return FilmStock(kind: .mono, rows: [hard, hard, hard],
                             dMin: [0.22, 0.22, 0.22], range: [2.4, 2.4, 2.4], gamma: [0.90, 0.90, 0.90],
                             scanContrast: 6.5, scanPivot: 0.52, saturation: 0,
                             grainSize: 1.0 / 1700, grain: 0.07, halation: 0.12)
        default:
            return nil
        }
    }

    // MARK: 特性曲線

    /// 18% の灰色の露光（log10）
    static let grayLog = log10(0.18)

    /// σ の傾き（直線部の傾きがガンマになる値：中央での傾き range × k / 4 = gamma）
    var k: SIMD3<Double> { SIMD3(4 * gamma.x / range.x, 4 * gamma.y / range.y, 4 * gamma.z / range.z) }

    /// 灰色が grayDensity になる σ の中心（log10 の露光）
    var x0: SIMD3<Double> {
        let kk = k
        func one(_ r: Double, _ k: Double) -> Double {
            var t = min(max(grayDensity / r, 0.02), 0.98)
            if kind == .reversal { t = 1 - t }
            return Self.grayLog - log(t / (1 - t)) / k
        }
        return SIMD3(one(range.x, kk.x), one(range.y, kk.y), one(range.z, kk.z))
    }

    /// 層 i の、log10 の露光 x での濃度
    func density(_ x: Double, layer i: Int) -> Double {
        let t = 1 / (1 + exp(-k[i] * (x - x0[i])))
        return dMin[i] + range[i] * (kind == .reversal ? 1 - t : t)
    }

    /// 灰色から s 段の露光での濃度（3 つの層）
    func density(stops s: Double) -> SIMD3<Double> {
        let x = Self.grayLog + s * log10(2.0)
        return SIMD3(density(x, layer: 0), density(x, layer: 1), density(x, layer: 2))
    }

    /// スキャンの黒（ネガ）：灰色より 7 段暗い所（ほぼ地）。リバーサルは地
    var scanBlack: SIMD3<Double> { kind == .reversal ? dMin : density(stops: -7) }

    /// スキャンの S 字のあとに掛ける乗数：灰色が画面の値 0.46（線形で約 18%）になるように決める（緑の層で）
    func shape(white: SIMD3<Double>) -> Double {
        let lo = scanBlack.y, hi = white.y
        let p = (density(stops: 0).y - lo) / max(hi - lo, 0.001)
        let c = scanContrast, m = scanPivot
        func sig(_ v: Double) -> Double { 1 / (1 + exp(-v)) }
        let y = (sig(c * (p - m)) - sig(-c * m)) / (sig(c * (1 - m)) - sig(-c * m))
        let target = (0.46 - lift) / (1 - lift)
        guard y > 0.001, y < 0.999 else { return 1 }
        return min(max(log(target) / log(y), 0.3), 3)
    }
}

/// フィルムのカーネル（App/Camera/FilmKernels.metal）。読めなければ nil（フィルムを使わせない）
final class FilmKernels: @unchecked Sendable {
    static let shared: FilmKernels? = try? FilmKernels()

    let glowSource, add, negative, scan, mix: CIColorKernel
    let grain: CIKernel

    private struct Missing: Error {}

    private init() throws {
        guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib") else { throw Missing() }
        let lib = try Data(contentsOf: url)
        func color(_ name: String) throws -> CIColorKernel { try CIColorKernel(functionName: name, fromMetalLibraryData: lib) }
        glowSource = try color("filmGlowSource")
        add = try color("filmAdd")
        negative = try color("filmNegative")
        scan = try color("filmScan")
        mix = try color("filmMix")
        grain = try CIKernel(functionName: "filmGrain", fromMetalLibraryData: lib)
    }
}

/// フィルムの計算（現像とプレビューで同じカーネルを通す）
enum FilmRender {
    enum Target {
        /// 撮った RAW の現像。context はスキャナーの白を写真の濃い所で決め直すのに使う
        case develop(CIContext)
        /// プレビュー（画面のコマ。カメラが明暗を整えたあとの光なので、結果とは違う目安）。light は端末が熱いとき（粒とにじみを外す）
        case preview(light: Bool)
    }

    private static func vec(_ v: SIMD3<Double>) -> CIVector { CIVector(x: v.x, y: v.y, z: v.z) }

    /// 光（線形）からフィルムの画（線形）を作る。順番：露光 → ハレーション → ネガ → 粒 → スキャン → 強さ。作れなければ nil
    static func apply(_ input: CIImage, stock: FilmStock, strength s: Double, frame: LookRender.Frame, target: Target, k: FilmKernels) -> CIImage? {
        let extent = input.extent
        var light = input
        let gain = pow(2, stock.exposure)
        var preview = false, thermal = false
        if case .preview(let l) = target { preview = true; thermal = l }

        // ハレーション：強い光がフィルムの奥で跳ね返り、まわりの赤い層（白黒は全体）を露光する。小さい画像で作って重ねる
        if !thermal, stock.halation > 0.005 {
            let f = min(1, 720 / frame.long)
            guard let smallAll = LookRender.scaled(light, by: f) else { return nil }
            let small = smallAll.cropped(to: smallAll.extent.integral)
            // プレビューのコマは明るい所が 1 で頭打ちなので、しきい値を下げて量を補う（目安）
            let threshold = preview ? 0.8 : 0.18 * pow(2, stock.halationStops) / gain
            let boost = preview ? 3.0 : 1.0
            guard let src = k.glowSource.apply(extent: small.extent, arguments: [small, threshold, boost]) else { return nil }
            let glow = src.clampedToExtent().applyingGaussianBlur(sigma: max(stock.halationRadius * frame.short * f, 0.5)).cropped(to: small.extent)
            let big = glow.transformed(by: CGAffineTransform(scaleX: 1 / f, y: 1 / f)).cropped(to: extent)
            let h = stock.halation
            let w = stock.isMono ? SIMD3<Double>(h, h, h) * 0.6 : SIMD3<Double>(h, 0.25 * h, 0)
            guard let out = k.add.apply(extent: extent, arguments: [light, big, vec(w)]) else { return nil }
            light = out
        }

        let reversal: Double = stock.kind == .reversal ? 1 : 0
        guard let negative = k.negative.apply(extent: extent, arguments: [
            light, gain, vec(stock.rows[0]), vec(stock.rows[1]), vec(stock.rows[2]),
            vec(stock.dMin), vec(stock.range), vec(stock.k), vec(stock.x0), reversal,
        ]) else { return nil }

        // スキャナーの白（ネガ）：決めた目安と、写真のいちばん濃い所（細かい光は均してから）の間をとる
        var white = stock.density(stops: stock.whiteStops)
        if case .develop(let context) = target, stock.kind != .reversal {
            guard let measured = densest(negative, frame: frame, context: context) else { return nil }
            let lo = stock.density(stops: 2), hi = stock.density(stops: 6)
            for i in 0..<3 {
                let m = min(max(measured[i], lo[i]), hi[i])
                white[i] = (white[i] + m) / 2
            }
            if stock.isMono { white = SIMD3(repeating: white.y) }
        }

        // 粒：粒の大きさは長い辺に対する割合（プレビューでは 1 画素より小さくなるので 1 画素にして弱める）
        var film = negative
        if !thermal, stock.grain > 0.001 {
            let cell = max(stock.grainSize * frame.long, 1)
            let amount = stock.grain * (preview ? 0.5 : 1)
            let pad = CGFloat(cell * 2 + 2)
            guard let g = k.grain.apply(extent: extent, roiCallback: { _, r in r.insetBy(dx: -pad, dy: -pad) },
                                        arguments: [negative.clampedToExtent(), cell, vec(SIMD3(repeating: amount)),
                                                    vec(stock.dMin), vec(stock.range), stock.isMono ? 1.0 : 0.0]) else { return nil }
            film = g
        }

        guard let scanned = k.scan.apply(extent: extent, arguments: [
            film, vec(stock.scanBlack), vec(white), stock.scanContrast, stock.scanPivot, stock.shape(white: white),
            stock.lift, stock.saturation, vec(stock.balance), reversal,
        ]) else { return nil }
        if s >= 0.999 { return scanned }
        return k.mix.apply(extent: extent, arguments: [scanned, input, min(max(s, 0), 1)])
    }

    /// ネガのいちばん濃い所（層ごと）。小さくして均した画像の最大値を読む。読めなければ nil
    private static func densest(_ negative: CIImage, frame: LookRender.Frame, context: CIContext) -> SIMD3<Double>? {
        let f = min(1, 256 / frame.long)
        guard let smallAll = LookRender.scaled(negative, by: f) else { return nil }
        let small = smallAll.cropped(to: smallAll.extent.integral)
        let soft = small.clampedToExtent().applyingGaussianBlur(sigma: 2).cropped(to: small.extent)
        let f2 = CIFilter.areaMaximum()
        f2.inputImage = soft
        f2.extent = soft.extent
        guard let out = f2.outputImage else { return nil }
        var px = [Float](repeating: 0, count: 4)
        context.render(out, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: out.extent.minX, y: out.extent.minY, width: 1, height: 1),
                       format: .RGBAf, colorSpace: nil)
        let v = SIMD3<Double>(Double(px[0]), Double(px[1]), Double(px[2]))
        guard v.x.isFinite, v.y.isFinite, v.z.isFinite else { return nil }
        return v
    }

    /// プレビューの 1 コマ（LookRender.body から）
    static func preview(_ input: CIImage, stock: FilmStock, strength: Double, frame: LookRender.Frame, light: Bool) -> CIImage? {
        guard let k = FilmKernels.shared else { return nil }
        return apply(input, stock: stock, strength: strength, frame: frame, target: .preview(light: light), k: k)
    }
}

/// 撮った ProRAW を現像する仕事（別のスレッドへ渡す）
struct FilmJob: @unchecked Sendable {
    var dng: Data
    var stock: FilmStock
    var strength: Double
    /// 重ねるレンズの写り（奥行きの要らないもの：ゆがみ・にじみ・光の筋・色のずれ・四隅の暗さ）。フィルムに当たる前の光に当てる
    var lens: LensLook?
    var lensStrength = 1.0
    /// レンズ（計算）F71 の F 値と、写真の 35mm 判に換算した焦点距離（表の大きさを決める）
    var aperture: Double?
    var focal35 = 24.0
    var aspect: AspectRatio
}

/// 現像の失敗（利用者に出す文）
enum FilmError: Error, Sendable {
    case kernels, decode, lens, render, write

    var message: String {
        switch self {
        case .kernels: return "フィルムの計算を読み込めませんでした。"
        case .decode: return "ProRAW を読めませんでした。"
        case .lens: return "レンズの写りを当てられませんでした。"
        case .render: return "フィルムの現像に失敗しました。"
        case .write: return "現像した写真を書き出せませんでした。"
        }
    }
}

/// フィルムの現像を 1 枚ずつ順に行う（48MP を同時にいくつも展開しない）
actor FilmWorker {
    static let shared = FilmWorker()

    func develop(_ job: FilmJob) -> Result<Data, FilmError> {
        FilmDevelop.run(job)
    }
}

/// ProRAW（DNG）→ 線形の光 → フィルム → Display P3 の HEIF。
/// 計算は Core Image の流れ（タイルに分けて描く）にまとめ、最後の 1 回だけ全体を描く（48MP の作業の画像を何枚も持たない）
enum FilmDevelop {
    static let context = CIContext(options: [.cacheIntermediates: false, .workingFormat: CIFormat.RGBAh.rawValue,
                                             .workingColorSpace: LookPhoto.linear])
    static let displayP3 = CGColorSpace(name: CGColorSpace.displayP3)!

    static func run(_ job: FilmJob) -> Result<Data, FilmError> {
        guard let fk = FilmKernels.shared else { return .failure(.kernels) }
        // RAW を光の量のまま取り出す：明るさの持ち上げ（トーンカーブ）と部分ごとの明暗の整えを切る
        guard let raw = CIRAWFilter(imageData: job.dng, identifierHint: nil) else { return .failure(.decode) }
        raw.boostAmount = 0
        if raw.isLocalToneMapSupported { raw.localToneMapAmount = 0 }
        guard let decoded = raw.outputImage else { return .failure(.decode) }
        var image = LookPhoto.atOrigin(decoded)
        let full = image.extent
        if let c = PhotoCrop.cropRect(width: Int(full.width), height: Int(full.height), aspect: job.aspect) {
            image = LookPhoto.atOrigin(image.cropped(to: c))
        }
        let frame = LookRender.Frame(rect: image.extent)

        // レンズ（光がフィルムに届く前）。奥行きは無いので背景のボケは付かない
        if let lens = job.lens, let design = lens.computed {
            // レンズ（計算）F71：ProRAW に奥行きは無いので、ゆがみ・収差・周辺の明るさだけ
            switch ComputedLensRender.apply(image, lens: lens, aperture: job.aperture ?? design.maxAperture, strength: job.lensStrength,
                                            focal35: job.focal35, frame: frame, depth: nil, context: context) {
            case .image(let out), .noDepth(let out): image = out
            case .failed: return .failure(.lens)
            }
        } else if let lens = job.lens {
            guard let lk = LookKernels.shared else { return .failure(.lens) }
            let spec = lens.spec
            guard let d = LookRender.distort(image, amount: spec.distortion * job.lensStrength, frame: frame, k: lk),
                  let o = LookRender.optics(d, spec: spec, strength: job.lensStrength, frame: frame, light: false, k: lk) else {
                return .failure(.lens)
            }
            image = o
        }

        guard let out = FilmRender.apply(image, stock: job.stock, strength: job.strength, frame: frame,
                                         target: .develop(context), k: fk) else { return .failure(.render) }
        guard let cg = OpaqueImage.cgImage(out, from: out.extent.integral, context: context, colorSpace: displayP3) else {
            return .failure(.render)
        }

        // 撮影情報（Exif・機種・撮影場所）は DNG から引き継ぐ。画素はもう上向きなので向きは 1
        var props: [CFString: Any] = [:]
        if let src = CGImageSourceCreateWithData(job.dng as CFData, nil),
           let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            for key in [kCGImagePropertyExifDictionary, kCGImagePropertyTIFFDictionary, kCGImagePropertyGPSDictionary] {
                if let v = p[key] { props[key] = v }
            }
        }
        props[kCGImagePropertyOrientation] = 1
        if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            props[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = cg.width
            exif[kCGImagePropertyExifPixelYDimension] = cg.height
            props[kCGImagePropertyExifDictionary] = exif
        }
        props[kCGImageDestinationLossyCompressionQuality] = 0.92
        props[kCGImageDestinationEmbedThumbnail] = true
        let buf = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buf, UTType.heic.identifier as CFString, 1, nil) else { return .failure(.write) }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return .failure(.write) }
        return .success(buf as Data)
    }
}
