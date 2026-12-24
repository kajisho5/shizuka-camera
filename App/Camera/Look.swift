import Foundation

/// 写り（F19）。カメラ本体の画づくりとレンズの描写に似せた、疑似の効果。
/// 名前は写りの特徴だけで付ける（実在の製品を思わせる名前・色・形は使わない。docs/02 F19）。
/// 数値はどれも強さ 100% のときの設計の目安で、実機の画像を見て決め直す。

/// 本体（色・明暗・粒・輪郭）。
/// 「いま」の 5 つ（F19）と「年代」の 6 つ（F20）。どれか 1 つだけ選ぶ
enum BodyLook: String, CaseIterable, Identifiable, Sendable {
    case skin, press, sky, deep, grain
    // 年代（F20）。年代の特徴をまねた疑似の効果（docs/02 F20）
    case era60, era70, era80, era90, heisei, keitai
    // フィルム（F70）。RAW を光としてフィルムに当て、ネガを作ってからスキャンする（写真だけ。App/Camera/Film.swift）
    case filmNatural, filmWarm, filmFast, filmCinema, slideVivid, slideNatural, monoClassic, monoHard

    var id: String { rawValue }

    /// 帯の「いま」の並び（F19）
    static let current: [BodyLook] = [.skin, .press, .sky, .deep, .grain]
    /// 帯の「年代」の並び（F20）
    static let eras: [BodyLook] = [.era60, .era70, .era80, .era90, .heisei, .keitai]
    /// 帯の「フィルム」の並び（F70）
    static let films: [BodyLook] = [.filmNatural, .filmWarm, .filmFast, .filmCinema, .slideVivid, .slideNatural, .monoClassic, .monoHard]

    /// フィルムの数値（F70）。フィルムでない本体では nil
    var film: FilmStock? { FilmStock.of(self) }

    /// 年代の写りの数値。「いま」の本体では nil
    var era: EraSpec? { EraSpec.of(self) }

    var name: String {
        switch self {
        case .skin: return "ふんわり肌色"
        case .press: return "硬めの報道"
        case .sky: return "澄んだ青空"
        case .deep: return "深みの色"
        case .grain: return "フィルムグレイン"
        case .era60: return "60年代風"
        case .era70: return "70年代風"
        case .era80: return "80年代風"
        case .era90: return "90年代風"
        case .heisei: return "平成デジカメ風"
        case .keitai: return "ガラケー風"
        case .filmNatural: return "自然ネガ"
        case .filmWarm: return "暖色ネガ"
        case .filmFast: return "高感度ネガ"
        case .filmCinema: return "映画ネガ"
        case .slideVivid: return "鮮やかポジ"
        case .slideNatural: return "自然ポジ"
        case .monoClassic: return "白黒"
        case .monoHard: return "硬調白黒"
        }
    }

    var detail: String {
        switch self {
        case .skin: return "肌を明るく、影をやわらかく"
        case .press: return "コントラストとシャープネスを強める"
        case .sky: return "青と緑をあざやかに、少し寒色寄り"
        case .deep: return "シャドウを締めて、色を濃く"
        case .grain: return "細かい粒子と、少しあせた色"
        case .era60: return "あせた暖色、粗い粒子、四隅を暗く"
        case .era70: return "黄から橙のかぶり、黒が浮く、中くらいの粒子"
        case .era80: return "こってりした色、強い赤"
        case .era90: return "使い捨てカメラ風。緑のかぶり、硬いコントラスト"
        case .heisei: return "約 3MP で保存。強いシャープネス、青寄り"
        case .keitai: return "0.3MP で保存。ノイズ、淡い色"
        case .filmNatural: return "カラーネガ。やわらかい階調、粘るハイライト"
        case .filmWarm: return "カラーネガ。暖かい色、少し濃い色"
        case .filmFast: return "カラーネガ。大きい粒子、浮いた黒、淡い色"
        case .filmCinema: return "映画用ネガ。強い光のまわりに赤いにじみ"
        case .slideVivid: return "リバーサル。鮮やかな色と深い影"
        case .slideNatural: return "リバーサル。見たままに近い色、硬めのコントラスト"
        case .monoClassic: return "白黒ネガ。なめらかな階調と、目立つ粒子"
        case .monoHard: return "白黒ネガ。強いコントラストと、粗い粒子"
        }
    }

    /// 帯と S-10 の見本の色（0〜1）
    var swatch: [Double] {
        switch self {
        case .skin: return [0.79, 0.63, 0.54]
        case .press: return [0.35, 0.37, 0.40]
        case .sky: return [0.31, 0.53, 0.72]
        case .deep: return [0.42, 0.25, 0.22]
        case .grain: return [0.55, 0.51, 0.44]
        case .era60: return [0.66, 0.56, 0.40]
        case .era70: return [0.80, 0.58, 0.30]
        case .era80: return [0.80, 0.18, 0.22]
        case .era90: return [0.45, 0.56, 0.42]
        case .heisei: return [0.55, 0.66, 0.80]
        case .keitai: return [0.55, 0.57, 0.52]
        case .filmNatural: return [0.78, 0.66, 0.58]
        case .filmWarm: return [0.85, 0.62, 0.35]
        case .filmFast: return [0.55, 0.50, 0.45]
        case .filmCinema: return [0.55, 0.38, 0.34]
        case .slideVivid: return [0.20, 0.45, 0.75]
        case .slideNatural: return [0.45, 0.55, 0.60]
        case .monoClassic: return [0.55, 0.55, 0.55]
        case .monoHard: return [0.22, 0.22, 0.22]
        }
    }

    /// 輪郭（正は強める、負は弱める。1 で 100%）。年代の輪郭は EraSpec で持つ（当てる位置と半径が違うため）
    var sharpen: Double {
        switch self {
        case .skin: return -0.3
        case .press: return 0.4
        case .grain: return -0.2
        case .sky, .deep: return 0
        case .era60, .era70, .era80, .era90, .heisei, .keitai: return 0
        case .filmNatural, .filmWarm, .filmFast, .filmCinema, .slideVivid, .slideNatural, .monoClassic, .monoHard: return 0
        }
    }

    /// 粒（明るさのむらの大きさ。0.03 で約 3%。中くらいの明るさで最大）。年代の粒は EraSpec で持つ
    var grain: Double { self == .grain ? 0.03 : 0 }

    // MARK: 色と明暗（sRGB の値 0〜1 で計算し、33³ の格子にする。LUT と同じ当て方）

    private static func luma(_ r: Float, _ g: Float, _ b: Float) -> Float { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    private static func saturate(_ r: Float, _ g: Float, _ b: Float, _ s: Float) -> (Float, Float, Float) {
        let y = luma(r, g, b)
        return (y + (r - y) * s, y + (g - y) * s, y + (b - y) * s)
    }

    /// 明暗の差（なめらかな S 字）。percent は中間の傾きの増減（0.12 で +12%）
    private static func contrast(_ x: Float, _ percent: Float) -> Float {
        let s = x * x * (3 - 2 * x)
        return x + (s - x) * percent * 2
    }

    /// 影を持ち上げる（正）・下げる（負）。黒と白は動かさない。amount 0.15 で、暗めの所が約 0.06 上がる
    private static func shadow(_ x: Float, _ amount: Float) -> Float {
        x + amount * 2.7 * x * (1 - x) * (1 - x)
    }

    /// 明るい所の上のほう（start より上）をなだらかに丸める。power が大きいほど強い
    private static func shoulder(_ x: Float, from start: Float, power: Float) -> Float {
        guard x > start else { return x }
        let t = (x - start) / (1 - start)
        return start + (1 - start) * (1 - pow(1 - t, power))
    }

    func transform(_ r: Float, _ g: Float, _ b: Float) -> (Float, Float, Float) {
        var (r, g, b) = (r, g, b)
        func each(_ f: (Float) -> Float) { r = f(r); g = f(g); b = f(b) }
        switch self {
        case .skin:
            // 暖かい側へ約 150K、彩度 −5%、肌色（赤 > 緑 > 青）をわずかに赤寄りへ
            r *= 1.02; b *= 0.975
            (r, g, b) = Self.saturate(r, g, b, 0.95)
            if r > g, g > b { g -= 0.02 * min((r - b) * 2, 1) * (r - b) }
            each { Self.shoulder(Self.shadow($0, 0.15), from: 0.8, power: 1.3) }
        case .press:
            (r, g, b) = Self.saturate(r, g, b, 0.92)
            each { Self.contrast($0, 0.12) }
        case .sky:
            // 涼しい側へ約 200K、青〜緑だけ彩度 +15%
            r *= 0.975; b *= 1.03
            let cool = min(max((max(g, b) - r) * 3, 0), 1)
            (r, g, b) = Self.saturate(r, g, b, 1 + 0.15 * cool)
            each { Self.contrast($0, 0.05) }
        case .deep:
            (r, g, b) = Self.saturate(r, g, b, 1.10)
            each { Self.shoulder(Self.contrast(Self.shadow($0, -0.10), 0.08), from: 0.75, power: 1.6) }
        case .grain:
            (r, g, b) = Self.saturate(r, g, b, 0.90)
            // 影をわずかに緑寄り、明るい所を暖かく、黒を少し浮かせる
            let y = min(max(Self.luma(r, g, b), 0), 1)
            g += 0.012 * (1 - y) * (1 - y)
            r += 0.015 * y * y
            b -= 0.015 * y * y
            each { 0.03 + $0 * 0.97 }

        // MARK: 年代（F20）。数値は docs/02 F20 の一覧の目安。色温度は 100K あたり赤 +1.33%・青 −1.67% で近似する（F19 と同じ）
        case .era60:
            // 暖かい側へ約 600K、彩度 −25%、青を弱めて黄土色へ寄せる（あせ）
            r *= 1.08; b *= 0.90
            (r, g, b) = Self.saturate(r, g, b, 0.75)
            let y = Self.luma(r, g, b)
            r = r * 0.94 + 0.06 * y * 1.15
            g = g * 0.94 + 0.06 * y * 1.0
            b = b * 0.94 + 0.06 * y * 0.65
            // 黒を浮かせる（+6%）、白を抑える（−5%）、明暗の差 −10%
            each { 0.06 + Self.contrast($0, -0.10) * 0.89 }
        case .era70:
            // 色温度 +400K、緑と青の彩度 −15%、全体の彩度 −10%
            r *= 1.053; b *= 0.933
            let cool = min(max((max(g, b) - r) * 3, 0), 1)
            (r, g, b) = Self.saturate(r, g, b, 1 - 0.15 * cool)
            (r, g, b) = Self.saturate(r, g, b, 0.90)
            // 影を黄、明るい所を橙へ
            let y = min(max(Self.luma(r, g, b), 0), 1)
            let lo = (1 - y) * (1 - y), hi = y * y
            r += 0.03 * lo + 0.035 * hi
            g += 0.025 * lo + 0.008 * hi
            b -= 0.03 * lo + 0.035 * hi
            // 黒を浮かせる（+10%）、明暗の差 −8%
            each { 0.10 + Self.contrast($0, -0.08) * 0.90 }
        case .era80:
            // 彩度 +25%、赤の彩度 +15%、赤の色相を少しマゼンタ寄り（約 −3°）
            (r, g, b) = Self.saturate(r, g, b, 1.25)
            let red = min(max((r - max(g, b)) * 3, 0), 1)
            (r, g, b) = Self.saturate(r, g, b, 1 + 0.15 * red)
            b += 0.05 * red * max(r - b, 0)
            // 明暗の差 +10%、影を下げる（暗めの所が約 0.05 下がる）
            each { Self.contrast(Self.shadow($0, -0.12), 0.10) }
        case .era90:
            // 影〜中間を緑寄り（色かぶり 約 −8）、彩度 +5%
            let y = min(max(Self.luma(r, g, b), 0), 1)
            g += 0.03 * (1 - y)
            r -= 0.01 * (1 - y)
            b -= 0.005 * (1 - y)
            (r, g, b) = Self.saturate(r, g, b, 1.05)
            // 明暗の差 +15%、影の階調を詰める（フラッシュの硬さの中央の明るさは EraRender で当てる）
            each { Self.contrast(Self.shadow($0, -0.10), 0.15) }
        case .heisei:
            // 涼しい側へ約 300K、彩度 +10%
            r *= 0.96; b *= 1.05
            (r, g, b) = Self.saturate(r, g, b, 1.10)
            // 明暗の差 +10%、明るい所の上 15% を丸めずに白へ飛ばす（0.7 から傾きを 2 倍にして 0.85 で白）
            each {
                let c = Self.contrast($0, 0.10)
                return c > 0.7 ? 0.7 + (c - 0.7) * 2 : c
            }
        case .keitai:
            // 彩度 −45%（白の色の揺れは 1 枚ごとに変わるので EraRender で当てる）
            (r, g, b) = Self.saturate(r, g, b, 0.55)
            // 黒を浮かせる（+8%）、明暗の差 −15%
            each { 0.08 + Self.contrast($0, -0.15) * 0.92 }
        case .filmNatural, .filmWarm, .filmFast, .filmCinema, .slideVivid, .slideNatural, .monoClassic, .monoHard:
            // フィルム（F70）は格子を使わない（FilmRender が光の量から計算する）
            break
        }
        return (min(max(r, 0), 1), min(max(g, 0), 1), min(max(b, 0), 1))
    }

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cache: [BodyLook: LUTCube] = [:]

    /// 色と明暗の格子（一度作ったら使い回す）
    var cube: LUTCube {
        Self.cacheLock.lock()
        defer { Self.cacheLock.unlock() }
        if let c = Self.cache[self] { return c }
        let n = 33
        var rgba = [Float]()
        rgba.reserveCapacity(n * n * n * 4)
        let d = Float(n - 1)
        for bi in 0..<n {
            for gi in 0..<n {
                for ri in 0..<n {
                    let (r, g, b) = transform(Float(ri) / d, Float(gi) / d, Float(bi) / d)
                    rgba.append(r); rgba.append(g); rgba.append(b); rgba.append(1)
                }
            }
        }
        let c = LUTCube(size: n, data: rgba.withUnsafeBufferPointer { Data(buffer: $0) })
        Self.cache[self] = c
        return c
    }
}

/// レンズ（ボケ・四隅の暗さ・ゆがみ・にじみ・色のずれ・光の筋）
enum LensLook: String, CaseIterable, Identifiable, Sendable {
    case street35, fast50, softPortrait, vintage, cinema
    // レンズ（計算）F71。型の処方から光線を追って計算する（写真だけ。App/Camera/LensCompute.swift）
    case calcGauss50, calcTriplet50, calcPetzval85, calcTele85, calcRetro28

    var id: String { rawValue }

    /// 帯の「効果」の並び（F19）
    static let effects: [LensLook] = [.street35, .fast50, .softPortrait, .vintage, .cinema]
    /// 帯の「計算」の並び（F71）
    static let computedLenses: [LensLook] = [.calcGauss50, .calcTriplet50, .calcPetzval85, .calcTele85, .calcRetro28]

    /// 計算するレンズの処方（F71）。効果のレンズでは nil
    var computed: LensDesign? { LensDesign.of(self) }

    var name: String {
        switch self {
        case .street35: return "35mm 街角風"
        case .fast50: return "50mm F1.4 風"
        case .softPortrait: return "やわらか人物風"
        case .vintage: return "昔のレンズ風"
        case .cinema: return "映画風ボケ"
        case .calcGauss50: return "ガウス 50mm"
        case .calcTriplet50: return "三枚玉 50mm"
        case .calcPetzval85: return "ペッツバール"
        case .calcTele85: return "中望遠 85mm"
        case .calcRetro28: return "広角 28mm"
        }
    }

    /// S-10 と、奥行きを使えるとき（ポートレート）の説明
    var detail: String {
        switch self {
        case .street35: return "少し広め。四隅をわずかに暗く"
        case .fast50: return "背景を大きくぼかす。四隅を少し暗く"
        case .softPortrait: return "光をふわっとにじませ、背景をぼかす"
        case .vintage: return "四隅を暗く、光のにじみと色のずれ"
        case .cinema: return "縦長の楕円のボケと、横に伸びる光"
        case .calcGauss50: return "ダブルガウス型 50mm F2。素直な写りと、四隅のレモン形のボケ"
        case .calcTriplet50: return "三枚玉 50mm F2.8。中央は硬く、四隅が流れる"
        case .calcPetzval85: return "ペッツバール型 85mm F2。開放はやわらかく、まわりのボケが回る"
        case .calcTele85: return "中望遠型 85mm F1.8。大きく素直なボケ"
        case .calcRetro28: return "レトロフォーカス型 28mm F2.8。たる形のゆがみと周辺減光"
        }
    }

    /// 奥行きを使えない撮り方（ふつうの写真）で効くもの
    var detailWithoutDepth: String {
        switch self {
        case .street35: return "四隅をわずかに暗く"
        case .fast50: return "四隅を少し暗く"
        case .softPortrait: return "光をふわっとにじませる"
        case .vintage: return "四隅を暗く、光のにじみと色のずれ"
        case .cinema: return "強い光が横に伸びる"
        case .calcGauss50: return "ガウス型 50mm。収差・ゆがみ・周辺減光"
        case .calcTriplet50: return "三枚玉 50mm。四隅の流れ・ゆがみ・周辺減光"
        case .calcPetzval85: return "ペッツバール型 85mm。周辺の流れ・周辺減光"
        case .calcTele85: return "中望遠型 85mm。収差・周辺減光"
        case .calcRetro28: return "広角 28mm。たる形のゆがみ・周辺減光"
        }
    }

    /// 見本の図の種類（帯と S-10）
    enum Sample { case small, large, soft, ring, oval, polygon }

    var sample: Sample {
        switch self {
        case .street35: return .small
        case .fast50: return .large
        case .softPortrait: return .soft
        case .vintage: return .ring
        case .cinema: return .oval
        case .calcGauss50, .calcTriplet50, .calcPetzval85, .calcTele85, .calcRetro28: return .polygon
        }
    }

    var spec: LensSpec {
        switch self {
        case .street35:
            return LensSpec(fNumber: 2.0, zoom: 1.5, catEye: 0.2, vignetteStops: 0.5, distortion: 0.01)
        case .fast50:
            return LensSpec(fNumber: 1.4, zoom: 2, catEye: 0.6, ring: 0.15, vignetteStops: 1.0, scatter: 0.06, scatterRadius: 0.006)
        case .softPortrait:
            return LensSpec(fNumber: 1.2, catEye: 0.3, soft: 0.5, vignetteStops: 0.7, scatter: 0.30, scatterRadius: 0.01)
        case .vintage:
            return LensSpec(fNumber: 2.0, catEye: 0.45, ring: 1.5, vignetteStops: 1.5, distortion: 0.015,
                            scatter: 0.18, scatterRadius: 0.012, veil: 0.08, chroma: 0.0015, halo: 0.5)
        case .cinema:
            return LensSpec(fNumber: 1.4, squeeze: 1.5, vignetteStops: 0.7, distortion: 0.02, streak: 1)
        case .calcGauss50, .calcTriplet50, .calcPetzval85, .calcTele85, .calcRetro28:
            // プレビューと「mm」の倍率用の近似（開放。光線を追って求めた口径食・周辺の落ち・ゆがみ）
            return ComputedLensRender.previewSpec(self, aperture: computed?.maxAperture ?? 2)
        }
    }
}

/// レンズの数値。ボケは「35mm 判のカメラに、いまの画角と同じ焦点距離・この絞り値のレンズを付けた」として計算する（LookBokeh）
struct LensSpec: Sendable, Equatable {
    /// 絞り値（F）。小さいほどボケが大きい
    var fNumber: Double
    /// 選んだときに 1 回だけ動かす倍率（「mm」の付くレンズ。倍率 1 を 24mm 相当として 35mm→1.5、50mm→2）
    var zoom: Double?
    /// 口径食：四隅でボケがレモン形に欠ける量（絞りの円を欠く、もう 1 つの円のずれ ÷ 半径。0 で欠けない）
    var catEye = 0.0
    /// ボケの横の縮み（1.5 で縦横 1.5:1 の縦長の楕円）
    var squeeze = 1.0
    /// ボケのふちの輪の強さ
    var ring = 0.0
    /// ボケをふちへ向かって弱める量（やわらかいボケ）
    var soft = 0.0
    /// 四隅の暗さ（段。1 で半分の明るさ）
    var vignetteStops = 0.0
    /// たる形のゆがみ（四隅でのずれの割合。0.01 で 1%）
    var distortion = 0.0
    /// にじみ：光のうち広がる割合と、広がる半径（短い辺に対する割合）
    var scatter = 0.0
    var scatterRadius = 0.0
    /// 画面全体にうすくかぶる光（明暗の差が下がる）
    var veil = 0.0
    /// 色のずれ（四隅で赤と青がずれる量。中心からの距離に対する割合）
    var chroma = 0.0
    /// 強い光のまわりのうすい輪
    var halo = 0.0
    /// 強い光から横に伸びる青い筋
    var streak = 0.0
}

/// いま当てる写り（本体・レンズと、それぞれの強さ 0〜1）
struct LookSelection: Sendable, Equatable {
    var body: BodyLook?
    var bodyStrength = 1.0
    var lens: LensLook?
    var lensStrength = 1.0
    /// 日付を写し込む（F20。80年代風・90年代風・平成デジカメ風を当てていて、スイッチがオンのときだけ true）
    var date = false
    /// レンズ（計算）F71 の F 値。計算するレンズでないときは nil
    var aperture: Double?

    /// プレビューで使うレンズの数値（計算するレンズは選んだ F 値の近似）
    var lensSpec: LensSpec? {
        guard let lens else { return nil }
        if lens.computed != nil, let aperture { return ComputedLensRender.previewSpec(lens, aperture: aperture) }
        return lens.spec
    }

    var isEmpty: Bool { body == nil && lens == nil }

    /// 強さの保存に使う名前（本体・レンズの 1 つずつに覚える）
    static func key(_ b: BodyLook) -> String { "body:\(b.rawValue)" }
    static func key(_ l: LensLook) -> String { "lens:\(l.rawValue)" }
    /// レンズ（計算）の F 値の保存に使う名前（強さと同じ置き場に覚える）
    static func apertureKey(_ l: LensLook) -> String { "aperture:\(l.rawValue)" }
}
