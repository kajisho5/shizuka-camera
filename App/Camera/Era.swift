import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 年代の写り（F20）。ある年代のカメラ・写真・ビデオの特徴をまねた疑似の効果。
/// 名前は「〜年代風」「〜風」まで（実在のメーカー・製品・フィルムを思わせる名前・色・形は使わない。docs/02 F20）。
/// 数値はどれも強さ 100% のときの設計の目安（docs/02 F20 の一覧）で、実機の画像を見て決め直す。
/// 色と明暗は BodyLook.transform（格子）、それ以外（四隅・粒・輪郭・画素・圧縮のあと・ビデオの動き）をここで持つ。
struct EraSpec: Sendable, Equatable {
    /// ビデオの動き
    enum Motion: Sendable { case none, film8, tape }

    /// 輪郭（正は強める、負は弱める。1 で 100%）。60〜90 は大きいまま粒の前に、平成・ガラケーは縮めたあとに当てる
    var edge = 0.0
    /// 弱めるときのぼかしの半径（短い辺に対する割合）
    var softRadius = 0.0
    /// 強めるときの半径（縮めたあとの画素）
    var sharpenRadius = 1.0
    /// 四隅の暗さ（段）
    var vignetteStops = 0.0
    /// 四隅が中央から急に落ちる（90年代風）。落ち始める位置（中心から四隅までを 1 とした距離）
    var vignetteStart: Double?
    /// フラッシュの硬さ：中央を何段明るくするか（90年代風。ビデオでは半分）
    var flashStops = 0.0
    /// 粒（明るさのむら。0.06 で約 6%）と、粒の大きさ（長い辺の 1/n）
    var grain = 0.0
    var grainDivisor = 2000.0
    /// 1 画素の明るさのノイズ・色のノイズ（平成・ガラケー。縮めたあとの画素で）
    var pixelNoise = 0.0
    var colorNoise = 0.0
    /// 白の色を緑・マゼンタへ揺らす量（ガラケー風。1 枚ごと・録画ごとに固定）
    var whiteShift = 0.0
    /// 写真の保存の長い辺（4:3 のとき。平成デジカメ風 2048、ガラケー風 640）。60〜90 は nil（F19 の本体と同じ大きさ）
    var saveLong: Int?
    /// 写真の保存：JPEG の品質（圧縮のあと）
    var jpegQuality = 1.0
    /// 写真：レンズとセンサーの甘さ。保存の長い辺に対して、細部をこの割合の画素までに落としてから保存の大きさにする（ガラケー風 0.6）。1 で落とさない
    var softness = 1.0
    /// ビデオ：中身を落とす長い辺（平成デジカメ風 640、ガラケー風 256）
    var videoLong: Int?
    /// ブロックの大きさ（縮めたあとの画素）：写真のプレビュー・ビデオ
    var photoBlock = 8.0
    var videoBlock = 16.0
    /// ブロックの強さと、色の細部をブロックの平均へ寄せる量（ビデオとプレビューの近似）
    var blockAmount = 0.0
    var blockChroma = 0.0
    var motion = Motion.none
    /// 15fps 相当に見せる（同じコマを 2 回ずつ。ガラケー風）
    var halfRate = false
    /// 日付を写し込める（80年代風・90年代風・平成デジカメ風）
    var allowsDate = false

    /// 小さく保存する（平成デジカメ風・ガラケー風）
    var isSmall: Bool { saveLong != nil }

    static func of(_ b: BodyLook) -> EraSpec? {
        switch b {
        case .skin, .press, .sky, .deep, .grain:
            return nil
        case .filmNatural, .filmWarm, .filmFast, .filmCinema, .slideVivid, .slideNatural, .monoClassic, .monoHard:
            return nil
        case .era60:
            return EraSpec(edge: -0.4, softRadius: 0.0015, vignetteStops: 1.0, grain: 0.06, grainDivisor: 1200, motion: .film8)
        case .era70:
            return EraSpec(edge: -0.2, softRadius: 0.0015, vignetteStops: 0.5, grain: 0.04, grainDivisor: 1600)
        case .era80:
            return EraSpec(edge: 0.1, grain: 0.02, grainDivisor: 2000, motion: .tape, allowsDate: true)
        case .era90:
            return EraSpec(vignetteStops: 1.2, vignetteStart: 0.35, flashStops: 0.3, grain: 0.03, grainDivisor: 1600, allowsDate: true)
        case .heisei:
            return EraSpec(edge: 1.2, sharpenRadius: 1.25, vignetteStops: 0.3, colorNoise: 0.015, saveLong: 2048, jpegQuality: 0.45,
                           videoLong: 640, photoBlock: 8, videoBlock: 16, blockAmount: 0.7, blockChroma: 0.3, allowsDate: true)
        case .keitai:
            return EraSpec(edge: 0.6, sharpenRadius: 1.0, vignetteStops: 0.5, pixelNoise: 0.10, colorNoise: 0.09, whiteShift: 0.03,
                           saveLong: 640, jpegQuality: 0.1, softness: 0.6, videoLong: 256, photoBlock: 8, videoBlock: 8,
                           blockAmount: 1.0, blockChroma: 0.7)
        }
    }

    /// 記録形式のボタンに出す写真の大きさ（「HEIF 3MP」「HEIF 0.3MP」）
    var photoLabel: String? {
        guard let long = saveLong else { return nil }
        let short = long * 3 / 4
        let mp = Double(long * short) / 1_000_000
        return mp >= 1 ? "HEIF \(Int(mp.rounded()))MP" : "HEIF \(String(format: "%.1f", mp))MP"
    }
}

/// 年代の写りの時刻と乱数のもと（ビデオのコマのゆれ・ちらつき・横線、ガラケー風の白の色）。
/// 録画では録画の始めからの秒とコマの番号、乱数のもとは録画ごとに決める（録画の途中で規則が変わらない）
struct EraClock: Sendable {
    var seconds: Double
    var frame: Int
    var seed: UInt32

    static func newSeed() -> UInt32 { UInt32.random(in: 0...UInt32.max) }

    /// seed と番号から決まる 0〜1 の値（同じ値からは同じ値）
    static func random(_ seed: UInt32, _ index: Int) -> Double {
        var x = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 &+ UInt64(bitPattern: Int64(index)) &* 0xBF58_476D_1CE4_E5B9
        x ^= x >> 31
        x = x &* 0x94D0_49BB_1331_11EB
        x ^= x >> 29
        return Double(x >> 11) / Double(1 << 53)
    }
}

/// 年代の写りを当てる先
enum EraTarget: Sendable {
    /// 写真の保存。size は縮めたあとの寸法（平成デジカメ風・ガラケー風）。60〜90 は nil
    case save(size: CGSize?)
    /// 写真のモードのプレビュー。fullLong は縦横比で切り抜く前のコマの長い辺（保存と同じ見え方にする）
    case photoPreview(fullLong: Double, seed: UInt32)
    /// ビデオ（記録・プレビュー）と前後同時撮影
    case video(EraClock)

    var isVideo: Bool {
        if case .video = self { return true }
        return false
    }
}

enum EraRender {
    /// 写真の保存の寸法：4:3 で長い辺 long の大きさ（向きは full と同じ）から、縦横比で中央を切り抜いた寸法（F14 と同じ切り抜き）
    static func saveSize(full: CGSize, aspect: AspectRatio, long: Int) -> CGSize {
        let fl = max(full.width, full.height), fs = min(full.width, full.height)
        // 撮った写真がもっと小さければ、大きくはしない
        let l = min(Double(long), Double(fl))
        let s = (l * Double(fs / fl)).rounded()
        let w = full.width >= full.height ? l : s
        let h = full.width >= full.height ? s : l
        if let c = PhotoCrop.cropRect(width: Int(w), height: Int(h), aspect: aspect) {
            return c.size
        }
        return CGSize(width: w, height: h)
    }

    /// 年代の写り。順番：色・明暗（格子）→（60〜90：輪郭）→ 四隅 → 粒 →（ビデオの動き）。
    /// 平成・ガラケー：色・明暗 → 白の揺れ → 四隅 → 縮める → ノイズ → 輪郭 → 圧縮のあと →（プレビュー・ビデオは引き伸ばす）。
    /// 途中で作れなかったら nil
    static func apply(_ input: CIImage, look: BodyLook, spec: EraSpec, strength s: Double, frame: LookRender.Frame,
                      light: Bool, target: EraTarget, k: LookKernels) -> CIImage? {
        var image = LUTApply.apply(look.cube, strength: s, to: input)
        if spec.whiteShift > 0 {
            let seed: UInt32
            switch target {
            case .save: seed = EraClock.newSeed()
            case .photoPreview(_, let sd): seed = sd
            case .video(let c): seed = c.seed
            }
            guard let out = whiteShift(image, amount: spec.whiteShift * s * (EraClock.random(seed, 7) * 2 - 1)) else { return nil }
            image = out
        }
        if spec.isSmall {
            guard let out = lighting(image, spec: spec, strength: s, frame: frame, video: target.isVideo, k: k),
                  let small = smallStage(out, spec: spec, strength: s, light: light, target: target, k: k) else { return nil }
            return small
        }
        if !light {
            guard let out = LookRender.edge(image, amount: spec.edge * s, sharpenRadius: max(frame.long * 0.0008, 1),
                                             softSigma: max(spec.softRadius * frame.short, 0.6), k: k) else { return nil }
            image = out
        }
        guard let lit = lighting(image, spec: spec, strength: s, frame: frame, video: target.isVideo, k: k),
              let grained = LookRender.grain(lit, amount: spec.grain * s, size: max(frame.long / spec.grainDivisor, 1), k: k) else { return nil }
        image = grained
        if case .video(let clock) = target {
            switch spec.motion {
            case .none: break
            case .film8:
                guard let out = film8(image, strength: s, frame: frame, clock: clock, k: k) else { return nil }
                image = out
            case .tape:
                guard let out = tape(image, strength: s, frame: frame, clock: clock, k: k) else { return nil }
                image = out
            }
        }
        return image
    }

    /// 四隅の暗さ（90年代風はフラッシュの硬さと、中央から急に落ちる四隅）
    private static func lighting(_ input: CIImage, spec: EraSpec, strength s: Double, frame: LookRender.Frame, video: Bool, k: LookKernels) -> CIImage? {
        guard let start = spec.vignetteStart else {
            return LookRender.vignette(input, stops: spec.vignetteStops * s, frame: frame, k: k)
        }
        // ビデオでは光らないので、中央だけ明るいと不自然。フラッシュの硬さは半分にする（docs/02 F20）
        let flash = spec.flashStops * s * (video ? 0.5 : 1)
        return k.eraLight.apply(extent: input.extent, arguments: [input, frame.center, frame.halfDiagonal, flash, spec.vignetteStops * s, start])
    }

    /// 白の色を緑（負）・マゼンタ（正）へ揺らす
    private static func whiteShift(_ input: CIImage, amount a: Double) -> CIImage? {
        let f = CIFilter.colorMatrix()
        f.inputImage = input
        f.rVector = CIVector(x: 1 + a, y: 0, z: 0, w: 0)
        f.gVector = CIVector(x: 0, y: 1 - a, z: 0, w: 0)
        f.bVector = CIVector(x: 0, y: 0, z: 1 + a, w: 0)
        f.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        return f.outputImage
    }

    // MARK: 平成デジカメ風・ガラケー風

    /// 縮める → ノイズ → 輪郭 → 圧縮のあと。保存はそのまま小さく、プレビューはなめらかに、ビデオは近い画素で元の大きさへ引き伸ばす
    private static func smallStage(_ input: CIImage, spec: EraSpec, strength s: Double, light: Bool, target: EraTarget, k: LookKernels) -> CIImage? {
        let origin = input.extent.origin
        let full = LookPhoto.atOrigin(input)
        let e = full.extent
        let long = Double(max(e.width, e.height))
        // work：縮めた画像。perSmall：当時の 1 画素が work の何画素にあたるか（プレビューで画面のほうが小さいときは 1 より小さい）
        var work: CIImage
        var perSmall = 1.0
        var block = spec.photoBlock
        switch target {
        case .save(let size):
            guard let size else { return nil }
            guard let out = soften(full, to: size, softness: spec.softness + (1 - spec.softness) * (1 - s)) else { return nil }
            work = out
        case .photoPreview(let fullLong, _):
            guard let saveLong = spec.saveLong else { return nil }
            // 画面のコマが当時の大きさより小さければ縮めない（画面では細かさが見えないので、輪郭とブロックの大きさだけ合わせる）。
            // コマごとに動くので、画面に要る大きさ（previewCap）より大きくは扱わない。縮めるのも広げるのも軽い方法にする（ビルド 42 の実機で重かった）
            let small = min(fullLong, Double(saveLong), Self.previewCap)
            let goal = small * long / fullLong
            perSmall = small / Double(saveLong)
            guard let shrunk = goal < long - 0.5 ? fastScaled(full, long: goal) : full else { return nil }
            guard let out = soften(shrunk, to: shrunk.extent.size, softness: spec.softness + (1 - spec.softness) * (1 - s), fast: true) else { return nil }
            work = out
        case .video:
            guard let videoLong = spec.videoLong else { return nil }
            block = spec.videoBlock
            let goal = min(Double(videoLong), long)
            guard let out = goal < long - 0.5 ? fastScaled(full, long: goal) : full else { return nil }
            work = out
        }
        let we = work.extent
        // ざらつき（1 画素のノイズ）を付ける。保存は JPEG の前（圧縮がならす）。
        // プレビューとビデオはブロックを作ったあと（ブロックの色は軽い縮小で拾うので、先に付けるとノイズの色がブロック全体の色になる。ビルド 54 の実機）
        func addNoise(_ img: CIImage) -> CIImage? {
            var work = img
            // 1 画素のノイズ（縮めたあとの画素で付けないと、縮めるときにならされて消えるため。docs/03 F20）
            // ビデオは小さく縮めた画素を近い画素のまま広げるので、1 画素のノイズが大きな色の砂嵐に見える（ビルド 44 の実機）。3 割にする
            let noiseScale = target.isVideo ? 0.3 : 1.0
            if (spec.pixelNoise + spec.colorNoise) * s * noiseScale > 0.0005 {
                guard let n = CIFilter.randomGenerator().outputImage else { return nil }
                // ずらす量は整数の画素にする（半端にずらすと隣の画素と混ぜて読まれ、ノイズが弱く・粗くなる）
                let n1 = n.transformed(by: CGAffineTransform(translationX: -CGFloat(Int.random(in: 0...512)), y: -CGFloat(Int.random(in: 0...512))))
                let n2 = n.transformed(by: CGAffineTransform(translationX: -CGFloat(Int.random(in: 600...1100)), y: -CGFloat(Int.random(in: 600...1100))))
                guard let out = k.eraNoise.apply(extent: we, arguments: [work, n1, n2, spec.pixelNoise * s * noiseScale, spec.colorNoise * s * noiseScale]) else { return nil }
                work = out
            }
            return work
        }
        if case .save = target {
            guard let out = addNoise(work) else { return nil }
            work = out
        }
        if !light {
            guard let out = LookRender.edge(work, amount: spec.edge * s, sharpenRadius: max(spec.sharpenRadius * perSmall, 0.5),
                                            softSigma: 0.6, k: k) else { return nil }
            work = out
        }
        if case .save = target {
            // 低い品質の JPEG に書いて読み戻す（8×8 のブロックの圧縮のあと）。強さで元と混ぜる
            guard let jpeg = jpegRoundTrip(work, quality: spec.jpegQuality) else { return nil }
            let a = min(max(s, 0), 1)
            guard let out = k.blend.apply(extent: we, arguments: [work, jpeg, 1 - a, CIVector(x: a, y: a, z: a)]) else { return nil }
            return out
        }
        guard let blockedClean = blocks(work, size: block * max(perSmall, 0.25), amount: spec.blockAmount * s, chroma: spec.blockChroma * s, k: k),
              let blocked = addNoise(blockedClean) else { return nil }
        // ここから先はプレビューとビデオだけ（保存は上で返している）
        // 元の大きさへ戻す
        let sx = e.width / we.width, sy = e.height / we.height
        let back: CIImage
        if abs(sx - 1) < 0.001 && abs(sy - 1) < 0.001 {
            back = blocked
        } else if target.isVideo {
            // ビデオはブロックが見えるように、近い画素をそのまま広げる（docs/02 F20）
            back = blocked.samplingNearest().transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: e)
        } else {
            // 写真のプレビューは、写真アプリで小さい写真を見たときと同じく、なめらかに広げる（線形の補間。コマごとなので軽くする）
            back = blocked.clampedToExtent().transformed(by: CGAffineTransform(scaleX: sx, y: sy)).cropped(to: e)
        }
        return origin == .zero ? back : back.transformed(by: CGAffineTransform(translationX: origin.x, y: origin.y))
    }

    /// プレビューで扱う長い辺の上限（画素）。画面の幅（大きい iPhone で約 1,290 画素）に近い大きさ
    private static let previewCap = 1280.0

    /// 細部を softness の割合の画素まで落としてから size にする（レンズとセンサーの甘さ。ガラケー風）。softness が 1 なら size に縮めるだけ。
    /// fast のときは軽い方法で縮めて広げる（プレビュー）。保存は Lanczos
    private static func soften(_ image: CIImage, to size: CGSize, softness: Double, fast: Bool = false) -> CIImage? {
        let scale: (CIImage, CGSize) -> CIImage? = fast ? { fastResize($0, to: $1) } : { resize($0, to: $1) }
        guard softness < 0.99 else {
            // 同じ大きさなら縮めない（平成デジカメ風のプレビューは画面のコマが保存より小さいので、コマごとに無駄な拡大縮小をしない）
            return image.extent.size == size ? image : scale(image, size)
        }
        let small = CGSize(width: max((size.width * softness).rounded(), 1), height: max((size.height * softness).rounded(), 1))
        guard let down = scale(image, small) else { return nil }
        return scale(down, size)
    }

    /// 長い辺が long になるように、軽い方法で縮める（プレビューとビデオ。コマごとに動くので Lanczos を使わない）
    private static func fastScaled(_ image: CIImage, long: Double) -> CIImage? {
        let e = image.extent
        let f = long / Double(max(e.width, e.height))
        let size = CGSize(width: max((Double(e.width) * f).rounded(), 1), height: max((Double(e.height) * f).rounded(), 1))
        return fastResize(image, to: size)
    }

    /// 軽い拡大・縮小。縮めるときは半分ずつ（線形の補間で 2×2 の平均になる）縮めてから寸法に合わせるので、
    /// 一度に大きく縮めたときのちらつきが出にくい。左下が原点の画像を受け取り、左下が原点の画像を返す
    static func fastResize(_ image: CIImage, to size: CGSize) -> CIImage? {
        guard image.extent.width > 0, image.extent.height > 0, size.width >= 1, size.height >= 1 else { return nil }
        var img = LookPhoto.atOrigin(image)
        while img.extent.width >= size.width * 2 && img.extent.height >= size.height * 2 {
            let half = CGRect(x: 0, y: 0, width: (img.extent.width / 2).rounded(.down), height: (img.extent.height / 2).rounded(.down))
            img = img.clampedToExtent().transformed(by: CGAffineTransform(scaleX: 0.5, y: 0.5)).cropped(to: half)
        }
        let e = img.extent
        let sx = size.width / e.width, sy = size.height / e.height
        if abs(sx - 1) < 0.0001 && abs(sy - 1) < 0.0001 { return img }
        return img.clampedToExtent().transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .cropped(to: CGRect(origin: .zero, size: size))
    }

    /// 長い辺が long になるように縮める（縦横の比は保つ）
    private static func scaled(_ image: CIImage, long: Double) -> CIImage? {
        let e = image.extent
        let f = long / Double(max(e.width, e.height))
        let size = CGSize(width: max((Double(e.width) * f).rounded(), 1), height: max((Double(e.height) * f).rounded(), 1))
        return resize(image, to: size)
    }

    /// 寸法どおりに縮める（Lanczos。左下が原点の画像を受け取り、左下が原点の画像を返す）
    static func resize(_ image: CIImage, to size: CGSize) -> CIImage? {
        let e = image.extent
        guard e.width > 0, e.height > 0, size.width >= 1, size.height >= 1 else { return nil }
        let sy = size.height / e.height
        let sx = size.width / e.width
        let f = CIFilter.lanczosScaleTransform()
        f.inputImage = image
        f.scale = Float(sy)
        f.aspectRatio = Float(sx / sy)
        guard let out = f.outputImage else { return nil }
        // ふちの画素は半端に透けることがあるので、内側の画素を外へ延ばしてから寸法どおりに切る
        let o = out.extent
        let inner = CGRect(x: o.minX.rounded(.up) + 1, y: o.minY.rounded(.up) + 1,
                           width: o.maxX.rounded(.down) - o.minX.rounded(.up) - 2, height: o.maxY.rounded(.down) - o.minY.rounded(.up) - 2)
        guard inner.width >= 1, inner.height >= 1 else { return nil }
        let rect = CGRect(x: o.minX.rounded(), y: o.minY.rounded(), width: size.width, height: size.height)
        return LookPhoto.atOrigin(out.cropped(to: inner).clampedToExtent().cropped(to: rect))
    }

    /// ブロックの圧縮のあと（近似）。ブロックの平均と 2 乗の平均を、近い画素で広げて重ねる
    private static func blocks(_ input: CIImage, size: Double, amount: Double, chroma: Double, k: LookKernels) -> CIImage? {
        guard amount > 0.01, size >= 1.5 else { return input }
        let e = input.extent
        let sq = CIFilter.multiplyCompositing()
        sq.inputImage = input
        sq.backgroundImage = input
        // ブロックの平均（コマごとに動くので軽い方法で縮める）
        let blockSize = CGSize(width: max((e.width / size).rounded(.up), 1), height: max((e.height / size).rounded(.up), 1))
        guard let squared = sq.outputImage,
              let mean = fastResize(input, to: blockSize),
              let meanSq = fastResize(squared, to: blockSize) else { return nil }
        func up(_ img: CIImage) -> CIImage {
            img.samplingNearest().transformed(by: CGAffineTransform(scaleX: size, y: size)).clampedToExtent().cropped(to: e)
        }
        return k.eraBlocks.apply(extent: e, arguments: [input, up(mean), up(meanSq), amount, chroma, 0.02])
    }

    /// 低い品質の JPEG に書いて読み戻す（ImageIO の kCGImageDestinationLossyCompressionQuality。docs/02 F20）
    private static func jpegRoundTrip(_ image: CIImage, quality: Double) -> CIImage? {
        guard let cg = LookPhoto.context.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: LUTApply.colorSpace) else { return nil }
        let buf = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buf, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest),
              let src = CGImageSourceCreateWithData(buf as CFData, nil),
              let back = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return CIImage(cgImage: back).cropped(to: image.extent)
    }

    // MARK: ビデオの動き

    /// 8 ミリフィルム風（60年代風）：コマごとのちらつき（明るさ ±4%）と、ゆっくりしたコマのゆれ（短い辺の約 0.3%）
    private static func film8(_ input: CIImage, strength s: Double, frame: LookRender.Frame, clock: EraClock, k: LookKernels) -> CIImage? {
        let e = input.extent
        let flicker = 1 + 0.04 * s * (EraClock.random(clock.seed, clock.frame) * 2 - 1)
        guard let lit = k.blend.apply(extent: e, arguments: [input, input, flicker, CIVector(x: 0, y: 0, z: 0)]) else { return nil }
        let t = clock.seconds
        let p = EraClock.random(clock.seed, 1) * 2 * .pi, q = EraClock.random(clock.seed, 2) * 2 * .pi
        let amp = 0.003 * frame.short * s
        let dx = amp * (0.6 * sin(2 * .pi * 0.7 * t + p) + 0.4 * sin(2 * .pi * 1.9 * t + q))
        let dy = amp * (0.6 * sin(2 * .pi * 0.5 * t + q) + 0.4 * sin(2 * .pi * 1.3 * t + p))
        return lit.clampedToExtent().transformed(by: CGAffineTransform(translationX: dx, y: dy)).cropped(to: e)
    }

    /// ビデオテープ風（80年代風）：色のにじみ（短い辺の約 0.6%）、細い明るい横線（濃さ 15%、ゆっくり上へ）、
    /// 行ごとの横のゆれ（短い辺の約 0.2%）、横方向の解像感の低下
    private static func tape(_ input: CIImage, strength s: Double, frame: LookRender.Frame, clock: EraClock, k: LookKernels) -> CIImage? {
        let e = input.extent
        let short = frame.short
        let wobble = 0.002 * short * s
        let shift = 0.006 * short * s
        let soften = 0.002 * short * s
        let phase = clock.seconds * 0.9 + EraClock.random(clock.seed, 3) * 2 * .pi
        // 横線は 7 秒で下から上へ 1 回通る
        let lineWidth = max(0.004 * short, 1)
        let period = 7.0
        let u = (clock.seconds / period + EraClock.random(clock.seed, 4)).truncatingRemainder(dividingBy: 1)
        let lineY = Double(e.minY) - lineWidth * 3 + u * (Double(e.height) + lineWidth * 6)
        let reach = CGFloat(wobble + shift * 2.5 + soften + 2)
        return k.eraTape.apply(extent: e, roiCallback: { _, r in r.insetBy(dx: -reach, dy: 0) },
                               arguments: [input.clampedToExtent(), wobble, phase, soften, shift, lineY, lineWidth, 0.15 * s])
    }
}

/// 日付の写し込み（F20）。オレンジ色の 7 セグメント風の数字（文字の書体は使わず、7 本の線を自前で描く）。
/// 書式は `'26 12 11`（年・月・日で固定。地域の設定では変えない）。撮った日付だけ（時刻・場所は入れない）
enum EraDate {
    /// 西暦で数える暦（端末の暦が和暦などでも、年は西暦の下 2 桁にする。docs/02 F20）。時間帯は端末の設定のまま
    static var gregorian: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    /// その場所の日付（端末の日付と時刻の設定のまま）
    static func text(for date: Date, calendar: Calendar = EraDate.gregorian) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "'%02d %02d %02d", (c.year ?? 0) % 100, c.month ?? 1, c.day ?? 1)
    }

    /// VoiceOver で読む形（「26 年 12 月 11 日」。書式の記号は読ませない）
    static func spoken(for date: Date, calendar: Calendar = EraDate.gregorian) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\((c.year ?? 0) % 100) 年 \(c.month ?? 1) 月 \(c.day ?? 1) 日"
    }

    /// 画像の frame（見たときの向きの座標）の右下に写し込む。数字の高さは短い辺の約 3.2%、右端と下端から短い辺の約 4% 内側。
    /// 作れなかったら nil
    static func stamp(_ image: CIImage, text: String, frame: CGRect) -> CIImage? {
        let short = Double(min(frame.width, frame.height))
        let height = max(short * 0.032, 6)
        guard let mark = render(text, height: height) else { return nil }
        let margin = short * 0.04
        let pad = mark.pad
        let x = Double(frame.maxX) - margin - mark.textWidth - pad
        let y = Double(frame.minY) + margin - pad
        let placed = CIImage(cgImage: mark.image).transformed(by: CGAffineTransform(translationX: x.rounded(), y: y.rounded()))
        return placed.composited(over: image).cropped(to: image.extent)
    }

    // MARK: 描く

    /// 画面に重ねる日付の画像（ビデオのプレビュー用。F20 design-spec：ビデオでは日付が下のボタンの列に隠れるので、
    /// 画面では下の行の上の右端に出す）。height は数字の高さ（画素）。作れなかったら nil
    static func screenImage(_ text: String, height: Double) -> CGImage? {
        render(text, height: height)?.image
    }

    private struct Mark {
        let image: CGImage
        /// 数字の並びの幅と、まわりの余白（にじみの分）
        let textWidth: Double
        let pad: Double
    }

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Mark] = [:]

    /// 7 本の線：a 上・b 右上・c 右下・d 下・e 左下・f 左上・g 中
    private static let segments: [Character: String] = [
        "0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc",
        "5": "afgcd", "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abcdfg",
    ]

    private static func render(_ text: String, height h: Double) -> Mark? {
        let key = "\(text)|\(Int((h * 4).rounded()))"
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let m = cache[key] { return m }
        let w = h * 0.56          // 数字の幅
        let t = h * 0.13          // 線の太さ
        let gap = h * 0.025       // 線と線のすき間
        let advance = w + h * 0.18
        let tick = h * 0.30       // アポストロフィ
        let space = h * 0.42
        var width = 0.0
        for ch in text {
            switch ch {
            case "'": width += tick
            case " ": width += space
            default: width += advance
            }
        }
        width -= h * 0.18
        // にじみ（光が漏れたような明るい縁）。半径は数字の高さの約 15%
        let glow = h * 0.15
        let pad = (glow * 2).rounded(.up) + 2
        let pw = Int((width + pad * 2).rounded(.up)), ph = Int((h + pad * 2).rounded(.up))
        guard let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0, space: LUTApply.colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // オレンジ（#FF8A1F 前後）。にじみは少し明るい色で
        let orange = CGColor(srgbRed: 1, green: 0x8A / 255.0, blue: 0x1F / 255.0, alpha: 1)
        ctx.setFillColor(orange)
        ctx.setShadow(offset: .zero, blur: glow * 2, color: CGColor(srgbRed: 1, green: 0.72, blue: 0.40, alpha: 0.85))

        func horizontal(_ x1: Double, _ x2: Double, _ y: Double) {
            ctx.move(to: CGPoint(x: x1, y: y))
            ctx.addLine(to: CGPoint(x: x1 + t / 2, y: y + t / 2))
            ctx.addLine(to: CGPoint(x: x2 - t / 2, y: y + t / 2))
            ctx.addLine(to: CGPoint(x: x2, y: y))
            ctx.addLine(to: CGPoint(x: x2 - t / 2, y: y - t / 2))
            ctx.addLine(to: CGPoint(x: x1 + t / 2, y: y - t / 2))
            ctx.closePath()
        }
        func vertical(_ x: Double, _ y1: Double, _ y2: Double) {
            ctx.move(to: CGPoint(x: x, y: y1))
            ctx.addLine(to: CGPoint(x: x + t / 2, y: y1 + t / 2))
            ctx.addLine(to: CGPoint(x: x + t / 2, y: y2 - t / 2))
            ctx.addLine(to: CGPoint(x: x, y: y2))
            ctx.addLine(to: CGPoint(x: x - t / 2, y: y2 - t / 2))
            ctx.addLine(to: CGPoint(x: x - t / 2, y: y1 + t / 2))
            ctx.closePath()
        }
        // 左下が原点（Core Image と同じ向き）
        var x = pad
        let y0 = pad
        for ch in text {
            switch ch {
            case "'":
                // 上の端の短い斜めの線
                let bx = x + tick * 0.35
                ctx.move(to: CGPoint(x: bx, y: y0 + h * 0.70))
                ctx.addLine(to: CGPoint(x: bx + t * 0.9, y: y0 + h * 0.70))
                ctx.addLine(to: CGPoint(x: bx + t * 1.4, y: y0 + h))
                ctx.addLine(to: CGPoint(x: bx + t * 0.5, y: y0 + h))
                ctx.closePath()
                x += tick
            case " ":
                x += space
            default:
                guard let segs = segments[ch] else { return nil }
                let left = x + t / 2, right = x + w - t / 2
                let bottom = y0 + t / 2, mid = y0 + h / 2, top = y0 + h - t / 2
                for sg in segs {
                    switch sg {
                    case "a": horizontal(left + gap, right - gap, top)
                    case "b": vertical(right, mid + gap, top - gap)
                    case "c": vertical(right, bottom + gap, mid - gap)
                    case "d": horizontal(left + gap, right - gap, bottom)
                    case "e": vertical(left, bottom + gap, mid - gap)
                    case "f": vertical(left, mid + gap, top - gap)
                    default: horizontal(left + gap, right - gap, mid)
                    }
                }
                x += advance
            }
        }
        ctx.fillPath()
        guard let img = ctx.makeImage() else { return nil }
        let m = Mark(image: img, textWidth: width, pad: pad)
        if cache.count > 16 { cache.removeAll() }
        cache[key] = m
        return m
    }
}
