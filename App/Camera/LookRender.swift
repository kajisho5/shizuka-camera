import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO

/// 写り（F19）の Core Image カーネル（App/Camera/LookKernels.metal）。読めなければ nil（写りを当てずに知らせる）
final class LookKernels: @unchecked Sendable {
    static let shared: LookKernels? = try? LookKernels()

    let distort: CIWarpKernel
    let vignette, highlights, blend, grain: CIColorKernel
    let chroma, streak: CIKernel
    let boost, unboost, coc, layer, over, normalize, base, compose: CIColorKernel
    let refine, blur: CIKernel
    /// 年代の写り（F20）
    let eraLight, eraNoise, eraBlocks: CIColorKernel
    let eraTape: CIKernel

    private struct Missing: Error {}

    private init() throws {
        guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib") else { throw Missing() }
        let lib = try Data(contentsOf: url)
        func color(_ name: String) throws -> CIColorKernel { try CIColorKernel(functionName: name, fromMetalLibraryData: lib) }
        func general(_ name: String) throws -> CIKernel { try CIKernel(functionName: name, fromMetalLibraryData: lib) }
        distort = try CIWarpKernel(functionName: "lookDistort", fromMetalLibraryData: lib)
        vignette = try color("lookVignette")
        highlights = try color("lookHighlights")
        blend = try color("lookBlend")
        grain = try color("lookGrain")
        chroma = try general("lookChroma")
        streak = try general("lookStreak")
        boost = try color("bokehBoost")
        unboost = try color("bokehUnboost")
        coc = try color("bokehCoc")
        layer = try color("bokehLayer")
        over = try color("bokehOver")
        normalize = try color("bokehNormalize")
        base = try color("bokehBase")
        compose = try color("bokehCompose")
        refine = try general("bokehRefine")
        blur = try general("bokehBlur")
        eraLight = try color("eraLight")
        eraNoise = try color("eraNoise")
        eraBlocks = try color("eraBlocks")
        eraTape = try general("eraTape")
    }
}

/// 写りの計算（プレビュー・写真で同じものを通す）。
/// 順番：ゆがみ →（背景のボケ）→ にじみ・光の筋 → 色のずれ → 四隅の暗さ → 本体（色・明暗 → 輪郭 → 粒）。LUT は呼ぶ側が最後に当てる。
/// 大きさは画素の数ではなく、写真の枠（frame。縦横比で切り抜いたあとの形）の辺に対する割合から決める。
/// 途中で作れなかったら nil（呼ぶ側が、当てずに知らせる）
enum LookRender {
    /// 写真の枠の中心・対角の半分・短い辺・長い辺
    struct Frame {
        let rect: CGRect
        var center: CIVector { CIVector(x: rect.midX, y: rect.midY) }
        var halfDiagonal: Double { Double(hypot(rect.width, rect.height)) / 2 }
        var short: Double { Double(min(rect.width, rect.height)) }
        var long: Double { Double(max(rect.width, rect.height)) }
    }

    /// 画像を縮める（にじみ・光の筋のもとを小さい画像で作る）
    static func scaled(_ image: CIImage, by s: Double) -> CIImage? {
        let f = CIFilter.lanczosScaleTransform()
        f.inputImage = image
        f.scale = Float(s)
        f.aspectRatio = 1
        return f.outputImage
    }

    // MARK: レンズ

    /// ゆがみ（たる形）。写真と奥行きの両方に同じものを掛ける
    static func distort(_ image: CIImage, amount: Double, frame: Frame, k: LookKernels) -> CIImage? {
        guard amount > 0.0005 else { return image }
        let reach = CGFloat(amount * frame.halfDiagonal + 2)
        return k.distort.apply(extent: image.extent, roiCallback: { _, r in r.insetBy(dx: -reach, dy: -reach) },
                               image: image.clampedToExtent(), arguments: [frame.center, frame.halfDiagonal, amount])
    }

    /// にじみ・うすくかぶる光・強い光の輪と筋・色のずれ・四隅の暗さ（ボケのあとに掛ける）。
    /// light は端末が熱いときのプレビュー用で、重いもの（にじみ・輪・筋・色のずれ）を外す
    static func optics(_ input: CIImage, spec: LensSpec, strength s: Double, frame: Frame, light: Bool, k: LookKernels) -> CIImage? {
        let extent = input.extent
        var image = input
        if !light {
            // にじみ：光の一部（scatter）が半径 scatterRadius の広さに散る（散らない分 + 散った分 = もとの光の量）
            if spec.scatter * s > 0.005 {
                let blurred = image.clampedToExtent().applyingGaussianBlur(sigma: max(spec.scatterRadius * frame.short, 0.5)).cropped(to: extent)
                let a = spec.scatter * s
                guard let out = k.blend.apply(extent: extent, arguments: [image, blurred, 1 - a, CIVector(x: a, y: a, z: a)]) else { return nil }
                image = out
            }
            if (spec.veil + spec.halo + spec.streak) * s > 0.005 {
                // 小さい画像（長い辺 720）で作って重ねる。画像の辺に対する割合なので、プレビューでも 48MP でも同じ見え方
                let f = min(1, 720 / frame.long)
                guard let smallAll = scaled(image, by: f) else { return nil }
                let small = smallAll.cropped(to: smallAll.extent.integral)
                func enlarge(_ img: CIImage) -> CIImage {
                    img.transformed(by: CGAffineTransform(scaleX: 1 / f, y: 1 / f)).cropped(to: extent)
                }
                if spec.veil * s > 0.005 {
                    let v = spec.veil * s
                    let wide = small.clampedToExtent().applyingGaussianBlur(sigma: 0.15 * frame.short * f).cropped(to: small.extent)
                    guard let out = k.blend.apply(extent: extent, arguments: [image, enlarge(wide), 1 - v, CIVector(x: v, y: v, z: v)]) else { return nil }
                    image = out
                }
                if (spec.halo + spec.streak) * s > 0.005 {
                    guard let lights = k.highlights.apply(extent: small.extent, arguments: [small, 0.85, 3.0]) else { return nil }
                    if spec.halo * s > 0.005 {
                        // 強い光のまわりの輪：ふちの明るい円で集める（半径は短い辺の 3%）
                        let r = 0.03 * frame.short * f
                        let c = CIVector(x: frame.rect.midX * f, y: frame.rect.midY * f)
                        let pad = CGFloat(r.rounded(.up) + 1)
                        guard let ring = k.blur.apply(extent: small.extent, roiCallback: { _, rect in rect.insetBy(dx: -pad, dy: -pad) },
                                                      arguments: [lights, r, c, frame.halfDiagonal * f, CIVector(x: 0, y: 1), CIVector(x: 8, y: 0)]) else { return nil }
                        let a = 0.25 * spec.halo * s
                        guard let out = k.blend.apply(extent: extent, arguments: [image, enlarge(ring), 1.0, CIVector(x: a, y: a * 0.9, z: a * 0.8)]) else { return nil }
                        image = out
                    }
                    if spec.streak * s > 0.005 {
                        // 横に伸びる青い筋：細かく集めてから広く集める（幅の 35% まで）
                        let r = 0.35 * Double(small.extent.width)
                        func pass(_ img: CIImage, _ radius: Double) -> CIImage? {
                            let pad = CGFloat(radius.rounded(.up) + 1)
                            return k.streak.apply(extent: small.extent, roiCallback: { _, rect in rect.insetBy(dx: -pad, dy: 0) }, arguments: [img, radius])
                        }
                        guard let fine = pass(lights, r / 9), let wide = pass(fine, r) else { return nil }
                        let a = 2.0 * spec.streak * s
                        guard let out = k.blend.apply(extent: extent, arguments: [image, enlarge(wide), 1.0, CIVector(x: 0.35 * a, y: 0.6 * a, z: a)]) else { return nil }
                        image = out
                    }
                }
            }
            if spec.chroma * s > 0.0001 {
                let a = spec.chroma * s
                let reach = CGFloat(a * frame.halfDiagonal + 2)
                guard let out = k.chroma.apply(extent: extent, roiCallback: { _, r in r.insetBy(dx: -reach, dy: -reach) },
                                               arguments: [image.clampedToExtent(), frame.center, a]) else { return nil }
                image = out
            }
        }
        return vignette(image, stops: spec.vignetteStops * s, frame: frame, k: k)
    }

    // MARK: 本体

    /// 色・明暗（格子）→ 輪郭 → 粒。年代の写り（F20）は EraRender で当てる（era はその当て先：写真の保存・プレビュー・ビデオ）
    static func body(_ input: CIImage, look: BodyLook, strength s: Double, frame: Frame, light: Bool, era: EraTarget, k: LookKernels) -> CIImage? {
        // フィルム（F70）。ここを通るのはプレビュー（撮った写真は ProRAW から FilmDevelop で現像する）
        if let stock = look.film {
            return FilmRender.preview(input, stock: stock, strength: s, frame: frame, light: light)
        }
        if let spec = look.era {
            return EraRender.apply(input, look: look, spec: spec, strength: s, frame: frame, light: light, target: era, k: k)
        }
        var image = LUTApply.apply(look.cube, strength: s, to: input)
        if !light {
            guard let out = edge(image, amount: look.sharpen * s, sharpenRadius: max(frame.long * 0.0008, 1),
                                 softSigma: max(frame.long * 0.0007, 0.6), k: k) else { return nil }
            image = out
        }
        // 粒の大きさは長い辺の約 1/2000
        return grain(image, amount: look.grain * s, size: max(frame.long / 2000, 1), k: k)
    }

    /// 輪郭。amount が正なら強める（半径 sharpenRadius のアンシャープマスク）、負なら弱める（sigma のぼかしを混ぜる）
    static func edge(_ input: CIImage, amount edge: Double, sharpenRadius: Double, softSigma: Double, k: LookKernels) -> CIImage? {
        guard abs(edge) > 0.01 else { return input }
        let extent = input.extent
        if edge > 0 {
            let f = CIFilter.unsharpMask()
            f.inputImage = input.clampedToExtent()
            f.radius = Float(sharpenRadius)
            f.intensity = Float(edge)
            return f.outputImage?.cropped(to: extent)
        }
        let soft = input.clampedToExtent().applyingGaussianBlur(sigma: softSigma).cropped(to: extent)
        let a = min(-edge * 2, 1)
        return k.blend.apply(extent: extent, arguments: [input, soft, 1 - a, CIVector(x: a, y: a, z: a)])
    }

    /// 粒（明るさのむら）。amount はばらつきの大きさ（0.03 で約 3%）、size は粒の大きさ（画素）。コマごとに違う乱数（位置をずらす）
    static func grain(_ input: CIImage, amount: Double, size: Double, k: LookKernels) -> CIImage? {
        guard amount > 0.001 else { return input }
        guard let noise = CIFilter.randomGenerator().outputImage else { return nil }
        let shift = CGAffineTransform(translationX: -CGFloat.random(in: 0...512), y: -CGFloat.random(in: 0...512))
        let grains = noise.transformed(by: shift.concatenating(CGAffineTransform(scaleX: size, y: size)))
        // 2 つの乱数の和（山形の分布）のばらつきは約 0.41。拡大して混ざる分（約 2/3）を補う
        let a = amount / 0.41 * (size > 1.5 ? 1.5 : 1)
        return k.grain.apply(extent: input.extent, arguments: [input, grains, a])
    }

    /// 四隅の暗さ（cos⁴ 則の形）。四隅で stops 段落ちる
    static func vignette(_ input: CIImage, stops: Double, frame: Frame, k: LookKernels) -> CIImage? {
        guard stops > 0.01 else { return input }
        // 四隅（tanθ が最大）で 2^(−段) になるように tan²θ を決める
        let tan2 = pow(2, stops / 2) - 1
        return k.vignette.apply(extent: input.extent, arguments: [input, frame.center, frame.halfDiagonal, tan2])
    }

    // MARK: プレビュー

    /// プレビュー・ビデオの 1 コマに当てる。
    /// aspect は写真の縦横比（その枠に合わせて掛ける。ビデオは nil でコマの全体）。
    /// upright はコマを見たときの向きにする回し方（光の筋が、見た向きの横に伸びるように。写真と同じ）。
    /// live はポートレートのプレビューの粗い奥行き（あれば背景のボケの軽い近似を当てる。無ければボケは当てない）。
    /// clock は年代の写り（F20）の動き（ビデオのコマのゆれ・横線など）と乱数のもと。
    /// 返す bokehFailed は、ボケを当てようとして作れなかったとき true（そのコマはボケなしで続ける。呼ぶ側が利用者に知らせる）
    static func preview(_ input: CIImage, look: LookSelection, aspect: AspectRatio?, upright: CGImagePropertyOrientation = .up,
                        light: Bool, live: LookBokeh.Live? = nil, clock: EraClock, k: LookKernels) -> (image: CIImage, bokehFailed: Bool)? {
        let origin = input.extent.origin
        var image = LookPhoto.atOrigin(input.oriented(upright))
        let e = image.extent
        var rect = e
        if let aspect, let c = PhotoCrop.cropRect(width: Int(e.width), height: Int(e.height), aspect: aspect) {
            rect = c.offsetBy(dx: e.minX, dy: e.minY)
        }
        let frame = Frame(rect: rect)
        var bokehFailed = false
        if let lens = look.lens {
            // レンズ（計算）F71 のプレビューは、光線を追って求めた値を今のレンズの写りの計算に通す近似
            let spec = look.lensSpec ?? lens.spec
            guard var d = distort(image, amount: spec.distortion * look.lensStrength, frame: frame, k: k) else { return nil }
            if let live {
                switch LookBokeh.live(d, spec: spec, strength: look.lensStrength, input: live, upright: upright, frame: frame, k: k) {
                case .image(let out): d = out
                case .noDepth, .failed: bokehFailed = true
                }
            }
            guard let o = optics(d, spec: spec, strength: look.lensStrength, frame: frame, light: light, k: k) else { return nil }
            image = o
        }
        if let b = look.body {
            // 写真のモードは縦横比で切り抜く前の長い辺から縮める大きさを決める（保存と同じ見え方にする）。ビデオはコマの全体
            let era: EraTarget = aspect == nil ? .video(clock) : .photoPreview(fullLong: Double(max(e.width, e.height)), seed: clock.seed)
            guard let o = body(image, look: b, strength: look.bodyStrength, frame: frame, light: light, era: era, k: k) else { return nil }
            image = o
        }
        // 向きと位置を元に戻す
        let back = LookPhoto.atOrigin(image.oriented(LookPhoto.inverse(upright)))
        return (origin == .zero ? back : back.transformed(by: CGAffineTransform(translationX: origin.x, y: origin.y)), bokehFailed)
    }

    /// 日付の写し込み（F20）をプレビュー・ビデオの 1 コマに当てる（LUT のあと）。見たときの向きの右下、写真は縦横比で切り抜く枠の右下。
    /// 作れなかったら nil
    static func stampDate(_ input: CIImage, text: String, aspect: AspectRatio?, upright: CGImagePropertyOrientation) -> CIImage? {
        let origin = input.extent.origin
        let image = LookPhoto.atOrigin(input.oriented(upright))
        let e = image.extent
        var rect = e
        if let aspect, let c = PhotoCrop.cropRect(width: Int(e.width), height: Int(e.height), aspect: aspect) {
            rect = c.offsetBy(dx: e.minX, dy: e.minY)
        }
        guard let stamped = EraDate.stamp(image, text: text, frame: rect) else { return nil }
        let back = LookPhoto.atOrigin(stamped.oriented(LookPhoto.inverse(upright)))
        return origin == .zero ? back : back.transformed(by: CGAffineTransform(translationX: origin.x, y: origin.y))
    }
}

/// 撮った 1 枚に写りを当てる仕事（別のスレッドへ渡す）
struct LookJob: @unchecked Sendable {
    var data: Data
    var look: LookSelection
    var aspect: AspectRatio
    /// LUT も選んでいるとき（最後に当てる）
    var lut: LUTCube?
    var lutStrength = 1.0
    /// ポートレートで取った奥行き（無ければ背景のボケは当てない）
    var depth: AVDepthData?
    /// 背景のボケを当てたいか（ポートレートでレンズを選んでいる）
    var wantsBokeh = false
    /// タップでピントを合わせた点（カメラの座標 0〜1）。無ければ顔、顔も無ければ中央
    var focus: CGPoint?
    /// 写真に画角（35mm 判に換算した焦点距離）が書かれていないときに使う値
    var fallbackFocal35 = 24.0
    /// 写し込む日付（F20。`'26 12 11` の形）。写し込まないときは nil
    var dateText: String?
}

enum LookPhotoResult: Sendable {
    /// 書き直した写真。note は知らせること（奥行きが無くてボケを当てられなかった、など）
    case done(Data, note: String?)
    case failed
}

/// 撮った写真の加工（写り・LUT・縦横比の切り抜き）を 1 枚ずつ順に行う
/// （48MP を同時にいくつも展開しない。連写でも順に仕上げる。ロック中の拡張のメモリを抑えるため）
actor LookWorker {
    static let shared = LookWorker()

    func run(_ job: LookJob) -> LookPhotoResult {
        LookPhoto.apply(job)
    }

    /// LUT（F15）を当てる。当てられなければ nil
    /// 縦横比（F14）の切り抜きも一緒に行う（A9）
    func applyLUT(_ data: Data, cube: LUTCube, strength: Double, aspect: AspectRatio) -> Data? {
        PhotoLUT.apply(data, cube: cube, strength: strength, aspect: aspect)
    }

    /// 中央を縦横比（F14）に切り抜く。切り抜けなければ nil
    func crop(_ data: Data, to aspect: AspectRatio) -> Data? {
        PhotoCrop.crop(data, to: aspect)
    }
}

/// 撮った写真に写りを当てて、同じ形式（HEIF など）で書き直す（PhotoLUT と同じ作り）。
/// 縦横比の切り抜き → レンズ → 本体 → LUT → 日付（F20）を 1 回で行う。
/// 補助データ（F49。PhotoAux）：レンズは画をゆがめ・ぼかすので何も引き継がない。小さく保存する年代の写り（平成デジカメ風・ガラケー風）も
/// 何も引き継がない（当時の写真に HDR・奥行きは無い）。そのほかの年代の写りは形が変わらないのでマット（と切り抜かないときの奥行き）を残し、
/// HDR のゲインマップは残さない（昔の写りなのに明るい所だけ HDR で光ってしまうため）。年代でない本体の写りは、ゲインマップも残す
enum LookPhoto {
    /// 線形の光・0〜1 を超える値をそのまま扱う（ボケの計算に要る）
    static let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
    static let context = CIContext(options: [.cacheIntermediates: false, .workingFormat: CIFormat.RGBAh.rawValue,
                                             .workingColorSpace: linear])

    static let noDepthNote = "奥行きを測れなかったため、背景をぼかさずに保存します"

    static func apply(_ job: LookJob) -> LookPhotoResult {
        guard let k = LookKernels.shared,
              let src = CGImageSourceCreateWithData(job.data as CFData, nil),
              let type = CGImageSourceGetType(src),
              let raw = CIImage(data: job.data, options: [.applyOrientationProperty: false]) else { return .failed }
        var props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
        let orientation = (props[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
        let space = raw.colorSpace ?? LUTApply.colorSpace

        // 見たときの向き（上が上）に直してから計算する。光の筋は見た向きの横、楕円のボケは見た向きの縦になる
        let upright = atOrigin(raw.oriented(orientation))
        let full = upright.extent
        var image = upright
        var crop = full
        if let c = PhotoCrop.cropRect(width: Int(full.width), height: Int(full.height), aspect: job.aspect) {
            crop = c
            image = atOrigin(upright.cropped(to: c))
        }
        let frame = LookRender.Frame(rect: image.extent)
        var note: String?

        if let lens = job.look.lens, let design = lens.computed {
            // レンズ（計算）F71：光線を追った表で、ゆがみ → 収差 → （奥行きがあれば）ボケ → 周辺の明るさ
            let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
            let focal = (exif?[kCGImagePropertyExifFocalLenIn35mmFilm] as? Double).flatMap { $0 > 1 ? $0 : nil } ?? job.fallbackFocal35
            var request: LookBokeh.Request?
            if job.wantsBokeh, let depth = job.depth {
                request = LookBokeh.Request(spec: lens.spec, strength: job.look.lensStrength, focal35: focal, depth: depth,
                                            orientation: orientation, fullSize: full.size, crop: crop, focus: job.focus, photo: job.data)
            }
            switch ComputedLensRender.apply(image, lens: lens, aperture: job.look.aperture ?? design.maxAperture,
                                            strength: job.look.lensStrength, focal35: focal, frame: frame, depth: request, context: context) {
            case .image(let out): image = out
            case .noDepth(let out):
                image = out
                if job.wantsBokeh { note = noDepthNote }
            case .failed: return .failed
            }
        } else if let lens = job.look.lens {
            let spec = lens.spec
            let s = job.look.lensStrength
            guard let distorted = LookRender.distort(image, amount: spec.distortion * s, frame: frame, k: k) else { return .failed }
            image = distorted
            if job.wantsBokeh {
                if let depth = job.depth {
                    let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
                    let focal = (exif?[kCGImagePropertyExifFocalLenIn35mmFilm] as? Double).flatMap { $0 > 1 ? $0 : nil } ?? job.fallbackFocal35
                    let request = LookBokeh.Request(spec: spec, strength: s, focal35: focal, depth: depth, orientation: orientation,
                                                    fullSize: full.size, crop: crop, focus: job.focus, photo: job.data)
                    switch LookBokeh.render(image, request: request, frame: frame, context: context, k: k) {
                    case .image(let out): image = out
                    case .noDepth: note = noDepthNote
                    case .failed: return .failed
                    }
                } else {
                    note = noDepthNote
                }
            }
            guard let o = LookRender.optics(image, spec: spec, strength: s, frame: frame, light: false, k: k) else { return .failed }
            image = o
        }
        if let b = job.look.body {
            // 年代の写り（F20）の平成デジカメ風・ガラケー風は、ここで当時の画素数に縮める
            var era = EraTarget.save(size: nil)
            if let long = b.era?.saveLong {
                era = .save(size: EraRender.saveSize(full: full.size, aspect: job.aspect, long: long))
            }
            guard let o = LookRender.body(image, look: b, strength: job.look.bodyStrength, frame: frame, light: false, era: era, k: k) else { return .failed }
            image = o
        }
        if let lut = job.lut {
            image = LUTApply.apply(lut, strength: job.lutStrength, to: image)
        }
        // 日付（F20）は最後（LUT のあと）。縮めたあとの画の右下
        if let text = job.dateText {
            guard let o = EraDate.stamp(image, text: text, frame: image.extent) else { return .failed }
            image = o
        }

        // 画素の向きを元に戻して書く（向きの情報は元のまま残す）
        let back = atOrigin(image.oriented(inverse(orientation)))
        // アルファの面を持たない画像で書く（A10）
        guard let cg = OpaqueImage.cgImage(back, from: back.extent, context: context, colorSpace: space) else { return .failed }
        props[kCGImagePropertyPixelWidth] = cg.width
        props[kCGImagePropertyPixelHeight] = cg.height
        if var exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = cg.width
            exif[kCGImagePropertyExifPixelYDimension] = cg.height
            props[kCGImagePropertyExifDictionary] = exif
        }
        props[kCGImageDestinationLossyCompressionQuality] = 0.92
        let buf = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buf, type, 1, nil) else { return .failed }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        let aux = PhotoAux.read(src, keep: auxKinds(job.look))
        if let c = PhotoCrop.cropRect(width: Int(raw.extent.width), height: Int(raw.extent.height), aspect: job.aspect) {
            // 切り抜きは画素の向きのままの座標で求め直す（中央を切るので向きによらず同じ範囲）
            PhotoAux.add(PhotoAux.cropped(aux, mainWidth: Int(raw.extent.width), mainHeight: Int(raw.extent.height), rect: c), to: dest)
        } else {
            PhotoAux.add(aux, to: dest)
        }
        guard CGImageDestinationFinalize(dest) else { return .failed }
        return .done(buf as Data, note: note)
    }

    /// 写りごとに引き継ぐ補助データ（F49。理由は LookPhoto の説明）
    static func auxKinds(_ look: LookSelection) -> Set<PhotoAux.Kind> {
        if look.lens != nil { return [] }
        guard let era = look.body?.era else { return [.gainMap, .depth, .matte] }
        return era.saveLong == nil ? [.depth, .matte] : []
    }

    /// 画像の左下を原点に置き直す
    static func atOrigin(_ image: CIImage) -> CIImage {
        let e = image.extent
        return e.origin == .zero ? image : image.transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
    }

    /// 向きを元に戻すときの向き（90 度の回転だけが逆になる。ほかは 2 回掛けると元に戻る）
    static func inverse(_ o: CGImagePropertyOrientation) -> CGImagePropertyOrientation {
        switch o {
        case .right: return .left
        case .left: return .right
        default: return o
        }
    }
}
