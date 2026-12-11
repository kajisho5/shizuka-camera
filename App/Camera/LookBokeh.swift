import AVFoundation
import CoreImage
import Foundation
import ImageIO
import Vision

/// 背景のボケ（F19 の段階 2）。ポートレートで取った奥行きから、レンズの式でボケの円の大きさを画素ごとに出し、
/// ボケの形で集めて重ねる。考え方と式は docs/03「F19 写り（写真）」。
///
/// 1. 薄いレンズの式：ピントの距離 s、物の距離 d、焦点距離 f、絞り値 N のとき、
///    ボケの円の直径 c = (f²/N) × s/(s−f) × |1/s − 1/d|。奥行きは視差（1/m）で届くので |1/s − 1/d| がそのまま引き算になる。
///    f は「35mm 判に換算した、いまの画角の焦点距離」。c を 35mm 判の対角（43.27mm）で割ると、画像の対角に対する割合になる。
/// 2. 明るい所を持ち上げてから（線形の光で）ぼかし、あとで戻す。明るい点が玉になる。
/// 3. 半径ごとの層に分け、層ごとにボケの形（丸・レモン形・輪・縦長の楕円）で集め、奥から順に重ねる。
///    ピントの合った所は元の画素をそのまま使い、手前のボケは不透明度つきでその上に重ねる。
/// 4. 重いので、長い辺 2016 画素に縮めた画像でボケを作り、仕上げで元の大きさの画像と合わせる。
enum LookBokeh {
    struct Request {
        var spec: LensSpec
        var strength: Double
        /// 35mm 判に換算した、いまの画角の焦点距離（mm）
        var focal35: Double
        var depth: AVDepthData
        /// 写真の向きの情報（奥行きも同じ向きで届く）
        var orientation: CGImagePropertyOrientation
        /// 向きを直した写真の全体の大きさと、縦横比で切り抜いた範囲
        var fullSize: CGSize
        var crop: CGRect
        /// タップでピントを合わせた点（カメラの座標 0〜1）
        var focus: CGPoint?
        /// 顔を探すのに使う、撮ったままの写真
        var photo: Data
    }

    /// 計算の細かさ。写真は細かく、プレビューは同じ式・同じ形のまま粗く（軽く）する
    struct Quality {
        /// ボケを作る画像の長い辺
        var workLong: Double
        /// 隣の層との半径の比と、片側の層の数の上限
        var ratio: Double
        var maxLayers: Int
        /// 1 回に集める半径の上限（画素）。これより大きい層は縮めてから集める
        var kernelRadius: Double

        static let photo = Quality(workLong: 2016, ratio: 1.33, maxLayers: 12, kernelRadius: 10)
        /// プレビュー用（仮の値。実機の速さを見て決め直す）
        static let live = Quality(workLong: 384, ratio: 1.6, maxLayers: 4, kernelRadius: 5)
    }

    /// いちばん小さい層の半径（作業用の画素）。ここまでは元の画素とぼかした画素を混ぜる
    static let firstRadius = 1.25
    /// ボケの半径の上限（対角に対する割合）
    static let maxRadius = 0.04
    /// 明るい所の持ち上げ：線形の光で 0.8 より上を、飛んだ所（1.0）で 6 倍になるように増やす
    static let boostStart = 0.8
    static let boostGain = 5.0
    /// 35mm 判の対角（mm）
    static let filmDiagonal = 43.27

    /// 奥行きを読んで分かったこと
    struct Analysis {
        /// 視差（1/m）の画像。撮ったままの向き
        var disparity: CIImage
        /// ピントを合わせた所の視差
        var focus: Double
        /// 画面の中の視差の範囲（遠い側・近い側。外れ値を除く）
        var far: Double
        var near: Double
    }

    enum Outcome {
        case image(CIImage)
        /// 奥行きが使えなかった（測れた所が少ない、など）。ボケなしで続ける
        case noDepth
        case failed
    }

    /// 背景のボケを当てる。image は向きを直して切り抜き、ゆがみを掛けたあとの写真（左下が原点）
    static func render(_ image: CIImage, request: Request, frame: LookRender.Frame, context: CIContext, k: LookKernels) -> Outcome {
        guard request.strength > 0.01 else { return .image(image) }
        guard let a = analyze(request) else { return .noDepth }
        let place = Placement(orientation: request.orientation, fullSize: request.fullSize, crop: request.crop)
        guard let out = compose(image, spec: request.spec, strength: request.strength, focal35: request.focal35, place: place,
                                analysis: a, frame: frame, quality: .photo, stage: { Stage(size: $0, context: context) }, k: k) else { return .failed }
        return .image(out)
    }

    /// プレビューの 1 コマに背景のボケを当てる（写真と同じ式・同じ形を、粗い奥行きと小さい画像で計算する軽い近似）。
    /// image は見たときの向きに直して、ゆがみを掛けたあとのコマ（左下が原点）。upright はコマから見たときの向きへの回し方
    static func live(_ image: CIImage, spec: LensSpec, strength: Double, input: Live, upright: CGImagePropertyOrientation,
                     frame: LookRender.Frame, k: LookKernels) -> Outcome {
        guard strength > 0.01 else { return .image(image) }
        let a = Analysis(disparity: input.depth.image, focus: input.focus,
                         far: min(input.depth.far, input.focus), near: max(input.depth.near, input.focus))
        let place = Placement(orientation: upright, fullSize: image.extent.size, crop: image.extent)
        guard let out = compose(image, spec: spec, strength: strength, focal35: input.focal35, place: place,
                                analysis: a, frame: frame, quality: .live, stage: input.stage, k: k) else { return .failed }
        return .image(out)
    }

    /// プレビューのボケに要るもの（LUTPipeline が 1 コマごとに作る）
    struct Live {
        /// コマと同じ向きの、粗い奥行き
        var depth: DepthMap
        /// ピントを合わせた所の視差
        var focus: Double
        /// 35mm 判に換算した、いまの画角の焦点距離（mm）
        var focal35: Double
        /// 途中の画像を描くバッファ（大きさごとに使い回す）
        var stage: (CGSize) -> Stage?
    }

    /// 奥行きの画像を写真（コマ）に重ねるための情報
    struct Placement {
        /// 奥行きの向きを写真に合わせる回し方
        var orientation: CGImagePropertyOrientation
        /// 向きを直した写真の全体の大きさと、縦横比で切り抜いた範囲
        var fullSize: CGSize
        var crop: CGRect
    }

    private static func compose(_ image: CIImage, spec: LensSpec, strength: Double, focal35: Double, place: Placement,
                                analysis a: Analysis, frame: LookRender.Frame, quality q: Quality,
                                stage makeStage: (CGSize) -> Stage?, k: LookKernels) -> CIImage? {
        let full = image.extent
        let f = min(1, q.workLong / Double(max(full.width, full.height)))
        let work = CGRect(x: 0, y: 0, width: (Double(full.width) * f).rounded(.down), height: (Double(full.height) * f).rounded(.down))
        guard work.width >= 16, work.height >= 16, let stage = makeStage(work.size) else { return nil }
        let down = CGAffineTransform(scaleX: work.width / full.width, y: work.height / full.height)
        let up = down.inverted()
        let workFrame = LookRender.Frame(rect: frame.rect.applying(down))

        // 作業用の写真（縮めたもの）
        guard let small = LookRender.scaled(image, by: f), let sharp = stage.render(small.cropped(to: work)) else { return nil }

        // 奥行き：写真と同じ向き・同じ切り抜き・同じゆがみにして、作業用の大きさにする
        var disp = LookPhoto.atOrigin(a.disparity.oriented(place.orientation))
        disp = disp.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: place.fullSize.width / disp.extent.width, y: place.fullSize.height / disp.extent.height))
            .cropped(to: place.crop)
        disp = LookPhoto.atOrigin(disp)
        guard let warped = LookRender.distort(disp, amount: spec.distortion * strength, frame: frame, k: k) else { return nil }
        let dispWork = warped.clampedToExtent().transformed(by: down).cropped(to: work)
        // 奥行きの境目（粗い）を写真の境目に合わせる
        let step = max(Double(max(work.width, work.height)) / 800, 1)
        let reach = CGFloat((step * 4).rounded(.up) + 1)
        guard let refined = k.refine.apply(extent: work, roiCallback: { _, r in r.insetBy(dx: -reach, dy: -reach) },
                                           arguments: [dispWork.clampedToExtent(), sharp.clampedToExtent(), step, 0.1]) else { return nil }

        // 薄いレンズの式 → 視差 1（1/m）あたりのボケの半径（作業用の画素）
        let focal = focal35
        let magnification = 1 / (1 - min(focal / 1000 * a.focus, 0.5))
        let diameterMM = focal * focal / (spec.fNumber * 1000) * magnification
        let fullDiagonal = Double(hypot(place.fullSize.width, place.fullSize.height))
        let scale = 0.5 * diameterMM / filmDiagonal * fullDiagonal * f * strength
        let cap = maxRadius * fullDiagonal * f
        let maxBack = min(cap, scale * max(a.focus - a.far, 0))
        let maxFront = min(cap, scale * max(a.near - a.focus, 0))
        guard max(maxBack, maxFront) >= firstRadius * 0.6 else { return image }
        guard let cocImage = k.coc.apply(extent: work, arguments: [refined, a.focus, scale, maxBack, maxFront]),
              let coc = stage.render(cocImage) else { return nil }

        // 明るい所を持ち上げる
        let boostA = boostGain / ((1 - boostStart) * (1 - boostStart))
        guard let boosted = k.boost.apply(extent: work, arguments: [sharp, boostStart, boostA]) else { return nil }

        let shape = CIVector(x: spec.catEye, y: spec.squeeze)
        let profile = CIVector(x: spec.ring, y: spec.soft)

        /// 1 つの層をボケの形で集める
        func blurred(_ layer: CIImage, radius: Double) -> CIImage? {
            let s = max(1, radius / q.kernelRadius)
            var src = layer.clampedToExtent()
            var extent = work
            if s > 1.01 {
                // 大きいボケは縮めてから集める（集める画素の数を一定に保つ）
                src = src.applyingGaussianBlur(sigma: 0.45 * s).transformed(by: CGAffineTransform(scaleX: 1 / s, y: 1 / s))
                extent = CGRect(x: 0, y: 0, width: (Double(work.width) / s).rounded(.up), height: (Double(work.height) / s).rounded(.up))
            }
            let r = radius / s
            let pad = CGFloat(r.rounded(.up) + 1)
            let center = CIVector(x: workFrame.rect.midX / s, y: workFrame.rect.midY / s)
            guard var out = k.blur.apply(extent: extent, roiCallback: { _, rect in rect.insetBy(dx: -pad, dy: -pad) },
                                         arguments: [src, r, center, workFrame.halfDiagonal / s, shape, profile]) else { return nil }
            if s > 1.01 {
                out = out.clampedToExtent().transformed(by: CGAffineTransform(scaleX: s, y: s)).cropped(to: work)
            }
            return out
        }

        /// 片側（奥 +1、手前 −1）の層を、カメラから遠い順に重ねる。層が無ければ透明
        func side(_ sign: Double, maxR: Double) -> CIImage? {
            var acc = CIImage(color: .clear).cropped(to: work)
            let rs = radii(upTo: maxR, quality: q)
            // 奥は半径の大きい層がいちばん遠い。手前は半径の小さい層がいちばん遠い
            let order = sign > 0 ? Array(rs.indices.reversed()) : Array(rs.indices)
            for i in order {
                let prev = i > 0 ? rs[i - 1] : 0
                let next = i + 1 < rs.count ? rs[i + 1] : rs[i] + 1e6
                let ok: Bool = autoreleasepool {
                    guard let layer = k.layer.apply(extent: work, arguments: [boosted, coc, sign, prev, rs[i], next]),
                          let b = blurred(layer, radius: rs[i]),
                          let over = k.over.apply(extent: work, arguments: [acc, b]),
                          let done = stage.render(over) else { return false }
                    acc = done
                    return true
                }
                guard ok else { return nil }
            }
            return acc
        }

        guard let backAcc = side(1, maxR: maxBack), let frontAcc = side(-1, maxR: maxFront) else { return nil }
        // 持ち上げを戻す。奥は重みで割って色に戻す（何も届かなかった所は元の画素）
        guard let backU = k.unboost.apply(extent: work, arguments: [backAcc, boostStart, boostA]),
              let backN = k.normalize.apply(extent: work, arguments: [backU, sharp]),
              let back = stage.render(backN),
              let frontU = k.unboost.apply(extent: work, arguments: [frontAcc, boostStart, boostA]),
              let front = stage.render(frontU) else { return nil }
        // 手前の物の後ろは写っていないので、周りの色を広げて埋める
        guard let baseWork = k.base.apply(extent: work, arguments: [sharp, back, coc, firstRadius, firstRadius]),
              let fill = stage.render(baseWork.clampedToExtent().applyingGaussianBlur(sigma: maxFront * 0.9 + 2).cropped(to: work)) else { return nil }

        // 仕上げ（元の大きさ）：ピントの合った所は元の画素、奥は縮めた画像のボケ、その上に手前のボケ
        func enlarge(_ img: CIImage) -> CIImage { img.clampedToExtent().transformed(by: up).cropped(to: full) }
        guard let base = k.base.apply(extent: full, arguments: [image, enlarge(back), enlarge(coc), firstRadius, firstRadius]) else { return nil }
        return k.compose.apply(extent: full, arguments: [base, enlarge(fill), enlarge(front), image])
    }

    /// 層の半径（小さい順）。上限まで ratio 倍ずつ。多すぎるときは比を広げて maxLayers に収める
    static func radii(upTo maxR: Double, quality: Quality = .photo) -> [Double] {
        guard maxR >= firstRadius * 0.6 else { return [] }
        var q = quality.ratio
        let count = Int((log(max(maxR / firstRadius, 1)) / log(q)).rounded(.up)) + 1
        var n = count
        if count > quality.maxLayers {
            n = quality.maxLayers
            q = pow(maxR / firstRadius, 1 / Double(n - 1))
        }
        return (0..<n).map { firstRadius * pow(q, Double($0)) }
    }

    // MARK: 奥行きを読む

    private static func analyze(_ request: Request) -> Analysis? {
        guard let map = DepthMap(request.depth) else { return nil }
        // ピントの位置：タップした点 → いちばん大きい顔 → 中央
        var focus: Double?
        if let p = request.focus {
            focus = map.median(around: p, half: 0.03)
        }
        if focus == nil, let face = largestFace(in: request.photo, orientation: request.orientation) {
            let center = native(CGPoint(x: face.midX, y: 1 - face.midY), request.orientation)
            focus = map.median(around: center, half: Double(min(face.width, face.height)) * 0.25)
        }
        if focus == nil {
            focus = map.median(around: CGPoint(x: 0.5, y: 0.5), half: 0.05)
        }
        guard let focus else { return nil }
        return Analysis(disparity: map.image, focus: focus, far: min(map.far, focus), near: max(map.near, focus))
    }

    /// 奥行き（AVDepthData）を、視差（1/m）の画像と数値にしたもの。写真の奥行きと、プレビューの粗い奥行きの両方で使う
    struct DepthMap {
        /// 視差の画像（数でない値＝測れなかった所は 0＝遠い、に置き換えてある）
        let image: CIImage
        let width: Int
        let height: Int
        /// 画面の中の視差の範囲（遠い側・近い側。下と上の 1% は外れ値として除く）
        let far: Double
        let near: Double
        /// 視差の値（左上から行ごと。測れなかった所は数でない値）
        private let values: [Float]

        /// rotate は、地図を時計回りに 90 度回して読む（横向きで届いた奥行きを、縦持ちの向きのコマに合わせる）。
        /// 測れた所が半分に満たなければ nil
        init?(_ data: AVDepthData, rotate: Bool = false) {
            var depth = data
            if depth.depthDataType != kCVPixelFormatType_DisparityFloat32 {
                depth = depth.converting(toDepthDataType: kCVPixelFormatType_DisparityFloat32)
            }
            let map = depth.depthDataMap
            let sw = CVPixelBufferGetWidth(map), sh = CVPixelBufferGetHeight(map)
            guard sw > 1, sh > 1 else { return nil }
            let w = rotate ? sh : sw, h = rotate ? sw : sh

            // 値を読み出して、数でない値（測れなかった所）を「遠い」に置き換えた写しを作る
            // （届いた奥行きは持ち続けない。Apple の説明：持ち続けると次の奥行きが届かなくなる）
            var copy: CVPixelBuffer?
            let attrs: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]]
            guard CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_OneComponent32Float, attrs as CFDictionary, &copy) == kCVReturnSuccess,
                  let copy else { return nil }
            var values = [Float](repeating: 0, count: w * h)
            CVPixelBufferLockBaseAddress(map, .readOnly)
            CVPixelBufferLockBaseAddress(copy, [])
            defer {
                CVPixelBufferUnlockBaseAddress(copy, [])
                CVPixelBufferUnlockBaseAddress(map, .readOnly)
            }
            guard let srcBase = CVPixelBufferGetBaseAddress(map), let dstBase = CVPixelBufferGetBaseAddress(copy) else { return nil }
            let srcRow = CVPixelBufferGetBytesPerRow(map), dstRow = CVPixelBufferGetBytesPerRow(copy)
            var valid = 0
            for sy in 0..<sh {
                let src = (srcBase + sy * srcRow).assumingMemoryBound(to: Float.self)
                for sx in 0..<sw {
                    let v = src[sx]
                    let good = v.isFinite && v >= 0
                    if good { valid += 1 }
                    // 時計回りに 90 度：元の (sx, sy) は (高さ − 1 − sy, sx) へ
                    let x = rotate ? sh - 1 - sy : sx
                    let y = rotate ? sx : sy
                    (dstBase + y * dstRow).assumingMemoryBound(to: Float.self)[x] = good ? v : 0
                    values[y * w + x] = good ? v : .nan
                }
            }
            // 測れた所が少なすぎるときは使わない
            guard valid * 2 >= w * h else { return nil }

            // 視差の範囲（下と上の 1% は外れ値として除く）。数千点を拾って並べる
            let step = max(4, values.count / 4096)
            var sample: [Float] = []
            sample.reserveCapacity(values.count / step + 1)
            for i in stride(from: 0, to: values.count, by: step) where !values[i].isNaN { sample.append(values[i]) }
            guard !sample.isEmpty else { return nil }
            sample.sort()
            far = Double(sample[sample.count / 100])
            near = Double(sample[sample.count - 1 - sample.count / 100])
            width = w
            height = h
            self.values = values
            image = CIImage(cvPixelBuffer: copy, options: [.colorSpace: NSNull()])
        }

        /// 窓（地図の 0〜1 の座標、左上が原点）の中の視差の中央値。測れた所が無ければ nil
        func median(around p: CGPoint, half: Double) -> Double? {
            let w = width, h = height
            let x0 = max(Int(((Double(p.x) - half) * Double(w)).rounded(.down)), 0), x1 = min(Int(((Double(p.x) + half) * Double(w)).rounded(.up)), w - 1)
            let y0 = max(Int(((Double(p.y) - half) * Double(h)).rounded(.down)), 0), y1 = min(Int(((Double(p.y) + half) * Double(h)).rounded(.up)), h - 1)
            guard x0 <= x1, y0 <= y1 else { return nil }
            var window: [Float] = []
            for y in y0...y1 {
                for x in x0...x1 where !values[y * w + x].isNaN { window.append(values[y * w + x]) }
            }
            guard !window.isEmpty else { return nil }
            window.sort()
            return Double(window[window.count / 2])
        }
    }

    /// プレビューのコマから、いちばん大きい顔の中心を探す（コマの 0〜1 の座標、左上が原点）。見つからなければ nil。
    /// upright はコマから見たときの向きへの回し方（顔は見たときの向きで探す）
    static func faceCenter(in frame: CVPixelBuffer, upright: CGImagePropertyOrientation) -> CGPoint? {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: frame, orientation: upright, options: [:])
        guard (try? handler.perform([request])) != nil,
              let face = request.results?.map(\.boundingBox).max(by: { $0.width * $0.height < $1.width * $1.height }) else { return nil }
        return native(CGPoint(x: face.midX, y: 1 - face.midY), upright)
    }

    /// いちばん大きい顔の範囲（向きを直した写真の 0〜1 の座標、左下が原点）。見つからなければ nil
    private static func largestFace(in photo: Data, orientation: CGImagePropertyOrientation) -> CGRect? {
        let request = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(data: photo, orientation: orientation, options: [:])
        guard (try? handler.perform([request])) != nil else { return nil }
        return request.results?.map(\.boundingBox).max { $0.width * $0.height < $1.width * $1.height }
    }

    /// 向きを直した写真の点（0〜1、左上が原点）→ 撮ったままの向きの点（0〜1、左上が原点）
    static func native(_ p: CGPoint, _ o: CGImagePropertyOrientation) -> CGPoint {
        let u = p.x, v = p.y
        switch o {
        case .up: return CGPoint(x: u, y: v)
        case .upMirrored: return CGPoint(x: 1 - u, y: v)
        case .down: return CGPoint(x: 1 - u, y: 1 - v)
        case .downMirrored: return CGPoint(x: u, y: 1 - v)
        case .leftMirrored: return CGPoint(x: v, y: u)
        case .right: return CGPoint(x: v, y: 1 - u)
        case .rightMirrored: return CGPoint(x: 1 - v, y: 1 - u)
        case .left: return CGPoint(x: 1 - v, y: u)
        @unknown default: return p
        }
    }

    /// 途中の画像を作業用の大きさのバッファに描いて、次の計算の入力にする（計算のつながりを短く保ち、同じ計算を繰り返させない）
    final class Stage {
        private let pool: CVPixelBufferPool
        private let context: CIContext
        private let bounds: CGRect
        var size: CGSize { bounds.size }

        init?(size: CGSize, context: CIContext) {
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_64RGBAHalf,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ]
            var p: CVPixelBufferPool?
            guard CVPixelBufferPoolCreate(nil, nil, attrs as CFDictionary, &p) == kCVReturnSuccess, let p else { return nil }
            pool = p
            self.context = context
            bounds = CGRect(origin: .zero, size: size)
        }

        /// 線形の光のまま（色を変換せずに）描いて、同じ値で読み戻す
        func render(_ image: CIImage) -> CIImage? {
            var pb: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb) == kCVReturnSuccess, let pb else { return nil }
            context.render(image, to: pb, bounds: bounds, colorSpace: LookPhoto.linear)
            return CIImage(cvPixelBuffer: pb, options: [.colorSpace: NSNull()])
        }
    }
}
