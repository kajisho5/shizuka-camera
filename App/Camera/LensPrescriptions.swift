import Foundation

// scripts/lens_check.py --swift-file で作った（手で直さない）。処方はその型に似せた自前の近似で、実在の製品の処方ではない。
// 有効半径は「開放の軸上の光と、画面の 0.6（広角は 0.75）の光が全部通る大きさ」、絞りの半径は開放の F 値から、最後の間隔は軸上の緑のスポットが最小になる所。
extension LensDesign {
    /// ダブルガウス型 50mm F2
    ///  焦点距離 49.95 mm（目標 50.0）  F 2.00（目標 2.0）  像面まで 29.10 mm  絞りの半径 7.93 mm
    ///  像の高さ 0.0（0.0°）: 緑の RMS 20.1 µm  通る光（開放の軸上を 100%）98%
    ///  像の高さ 0.7（16.4°）: 緑の RMS 22.6 µm  通る光（開放の軸上を 100%）93%
    ///  像の高さ 1.0（23.4°）: 緑の RMS 50.8 µm  通る光（開放の軸上を 100%）42%
    ///  四隅の歪曲 -2.07%
    ///  縁のいちばん薄い所 0.15 mm（負なら形が成り立たない）
    ///  色ごとの焦点のずれ（近軸、緑から）: 赤 +9 µm  青 -26 µm
    static let gauss50 = LensDesign(focal: 50.0, maxAperture: 2.0, stops: [2, 2.8, 4, 5.6, 8, 11, 16], blades: 8, halfField: 23.4, surfaces: [
        Surface(radius: 32.864, thickness: 4.176, nd: 1.6074, vd: 56.7, semiDiameter: 17.697),
        Surface(radius: 121.647, thickness: 0.565, nd: 1.0, vd: 0, semiDiameter: 17.547),
        Surface(radius: 20.422, thickness: 6.776, nd: 1.6229, vd: 60.3, semiDiameter: 14.595),
        Surface(radius: 0.000, thickness: 2.387, nd: 1.6034, vd: 38.0, semiDiameter: 14.000),
        Surface(radius: 13.415, thickness: 6.273, nd: 1.0, vd: 0, semiDiameter: 9.508),
        Surface(radius: 0, thickness: 6.904, nd: 1.0, vd: 0, semiDiameter: 7.930, isStop: true),
        Surface(radius: -15.087, thickness: 2.485, nd: 1.6034, vd: 38.0, semiDiameter: 8.910),
        Surface(radius: 0.000, thickness: 5.453, nd: 1.6229, vd: 60.3, semiDiameter: 11.225),
        Surface(radius: -19.944, thickness: 0.303, nd: 1.0, vd: 0, semiDiameter: 11.924),
        Surface(radius: 82.631, thickness: 3.108, nd: 1.6229, vd: 60.3, semiDiameter: 13.300),
        Surface(radius: -48.116, thickness: 29.102, nd: 1.0, vd: 0, semiDiameter: 13.322),
    ])

    /// 三枚玉 50mm F2.8
    ///  焦点距離 50.00 mm（目標 50.0）  F 2.80（目標 2.8）  像面まで 39.06 mm  絞りの半径 7.20 mm
    ///  像の高さ 0.0（0.0°）: 緑の RMS 36.8 µm  通る光（開放の軸上を 100%）98%
    ///  像の高さ 0.7（16.4°）: 緑の RMS 67.1 µm  通る光（開放の軸上を 100%）93%
    ///  像の高さ 1.0（23.4°）: 緑の RMS 110.5 µm  通る光（開放の軸上を 100%）73%
    ///  四隅の歪曲 -4.86%
    ///  縁のいちばん薄い所 0.45 mm（負なら形が成り立たない）
    ///  色ごとの焦点のずれ（近軸、緑から）: 赤 +9 µm  青 -24 µm
    static let triplet50 = LensDesign(focal: 50.0, maxAperture: 2.8, stops: [2.8, 4, 5.6, 8, 11, 16], blades: 6, halfField: 23.4, surfaces: [
        Surface(radius: 18.135, thickness: 5.123, nd: 1.6204, vd: 60.3, semiDiameter: 10.460),
        Surface(radius: 354.922, thickness: 1.272, nd: 1.0, vd: 0, semiDiameter: 9.631),
        Surface(radius: -78.541, thickness: 3.283, nd: 1.62, vd: 36.4, semiDiameter: 9.174),
        Surface(radius: 16.492, thickness: 2.195, nd: 1.0, vd: 0, semiDiameter: 7.385),
        Surface(radius: 0, thickness: 4.287, nd: 1.0, vd: 0, semiDiameter: 7.203, isStop: true),
        Surface(radius: 43.554, thickness: 7.351, nd: 1.6204, vd: 60.3, semiDiameter: 8.910),
        Surface(radius: -39.763, thickness: 39.060, nd: 1.0, vd: 0, semiDiameter: 9.627),
    ])

    /// ペッツバール型 85mm F2
    ///  焦点距離 85.00 mm（目標 85.0）  F 2.00（目標 2.0）  像面まで 39.77 mm  絞りの半径 21.25 mm
    ///  像の高さ 0.0（0.0°）: 緑の RMS 99.8 µm  通る光（開放の軸上を 100%）98%
    ///  像の高さ 0.7（10.0°）: 緑の RMS 167.5 µm  通る光（開放の軸上を 100%）91%
    ///  像の高さ 1.0（14.3°）: 緑の RMS 264.2 µm  通る光（開放の軸上を 100%）49%
    ///  四隅の歪曲 -4.40%
    ///  縁のいちばん薄い所 2.15 mm（負なら形が成り立たない）
    ///  色ごとの焦点のずれ（近軸、緑から）: 赤 +11 µm  青 -28 µm
    static let petzval85 = LensDesign(focal: 85.0, maxAperture: 2.0, stops: [2, 2.8, 4, 5.6, 8, 11], blades: 10, halfField: 14.3, surfaces: [
        Surface(radius: 0, thickness: 28.051, nd: 1.0, vd: 0, semiDiameter: 21.250, isStop: true),
        Surface(radius: 115.535, thickness: 12.210, nd: 1.6204, vd: 60.3, semiDiameter: 26.097),
        Surface(radius: -51.676, thickness: 7.779, nd: 1.62, vd: 36.4, semiDiameter: 26.101),
        Surface(radius: 0.000, thickness: 37.922, nd: 1.0, vd: 0, semiDiameter: 26.126),
        Surface(radius: 58.122, thickness: 8.965, nd: 1.62, vd: 36.4, semiDiameter: 26.270),
        Surface(radius: 40.053, thickness: 12.535, nd: 1.0, vd: 0, semiDiameter: 24.265),
        Surface(radius: 53.106, thickness: 23.257, nd: 1.6204, vd: 60.3, semiDiameter: 26.120),
        Surface(radius: -190.966, thickness: 39.773, nd: 1.0, vd: 0, semiDiameter: 24.372),
    ])

    /// 中望遠型 85mm F1.8
    ///  焦点距離 84.88 mm（目標 85.0）  F 1.80（目標 1.8）  像面まで 47.89 mm  絞りの半径 14.08 mm
    ///  像の高さ 0.0（0.0°）: 緑の RMS 15.8 µm  通る光（開放の軸上を 100%）103%
    ///  像の高さ 0.7（10.0°）: 緑の RMS 45.9 µm  通る光（開放の軸上を 100%）97%
    ///  像の高さ 1.0（14.3°）: 緑の RMS 74.5 µm  通る光（開放の軸上を 100%）76%
    ///  四隅の歪曲 -0.99%
    ///  縁のいちばん薄い所 0.34 mm（負なら形が成り立たない）
    ///  色ごとの焦点のずれ（近軸、緑から）: 赤 +16 µm  青 -46 µm
    static let tele85 = LensDesign(focal: 85.0, maxAperture: 1.8, stops: [1.8, 2.8, 4, 5.6, 8, 11, 16], blades: 9, halfField: 14.3, surfaces: [
        Surface(radius: 49.615, thickness: 7.758, nd: 1.6074, vd: 56.7, semiDiameter: 29.602),
        Surface(radius: 158.696, thickness: 0.929, nd: 1.0, vd: 0, semiDiameter: 29.292),
        Surface(radius: 32.080, thickness: 12.080, nd: 1.6229, vd: 60.3, semiDiameter: 24.806),
        Surface(radius: 0.000, thickness: 3.583, nd: 1.6034, vd: 38.0, semiDiameter: 24.320),
        Surface(radius: 19.778, thickness: 12.366, nd: 1.0, vd: 0, semiDiameter: 16.092),
        Surface(radius: 0, thickness: 11.127, nd: 1.0, vd: 0, semiDiameter: 14.084, isStop: true),
        Surface(radius: -22.900, thickness: 3.568, nd: 1.6034, vd: 38.0, semiDiameter: 14.489),
        Surface(radius: 0.000, thickness: 9.467, nd: 1.6229, vd: 60.3, semiDiameter: 17.608),
        Surface(radius: -32.673, thickness: 0.650, nd: 1.0, vd: 0, semiDiameter: 18.903),
        Surface(radius: 155.974, thickness: 5.848, nd: 1.6229, vd: 60.3, semiDiameter: 20.225),
        Surface(radius: -59.891, thickness: 47.888, nd: 1.0, vd: 0, semiDiameter: 20.283),
    ])

    /// レトロフォーカス型 28mm F2.8
    ///  焦点距離 27.54 mm（目標 28.0）  F 2.80（目標 2.8）  像面まで 34.21 mm  絞りの半径 5.71 mm
    ///  像の高さ 0.0（0.0°）: 緑の RMS 11.7 µm  通る光（開放の軸上を 100%）96%
    ///  像の高さ 0.7（26.4°）: 緑の RMS 94.8 µm  通る光（開放の軸上を 100%）103%
    ///  像の高さ 1.0（37.7°）: 緑の RMS 196.8 µm  通る光（開放の軸上を 100%）46%
    ///  四隅の歪曲 -12.31%
    ///  縁のいちばん薄い所 0.86 mm（負なら形が成り立たない）
    ///  色ごとの焦点のずれ（近軸、緑から）: 赤 +62 µm  青 -150 µm
    static let retro28 = LensDesign(focal: 28.0, maxAperture: 2.8, stops: [2.8, 4, 5.6, 8, 11, 16], blades: 7, halfField: 37.7, surfaces: [
        Surface(radius: 74.073, thickness: 2.000, nd: 1.6204, vd: 60.3, semiDiameter: 14.206),
        Surface(radius: 16.546, thickness: 12.015, nd: 1.0, vd: 0, semiDiameter: 11.974),
        Surface(radius: 27.944, thickness: 6.496, nd: 1.755, vd: 52.3, semiDiameter: 11.288),
        Surface(radius: -109.713, thickness: 8.994, nd: 1.0, vd: 0, semiDiameter: 10.453),
        Surface(radius: 0, thickness: 1.998, nd: 1.0, vd: 0, semiDiameter: 5.709, isStop: true),
        Surface(radius: -28.699, thickness: 1.200, nd: 1.728, vd: 28.5, semiDiameter: 5.700),
        Surface(radius: 23.816, thickness: 1.512, nd: 1.0, vd: 0, semiDiameter: 6.332),
        Surface(radius: 46.077, thickness: 4.827, nd: 1.788, vd: 47.4, semiDiameter: 7.844),
        Surface(radius: -25.107, thickness: 0.200, nd: 1.0, vd: 0, semiDiameter: 8.747),
        Surface(radius: 219.213, thickness: 3.798, nd: 1.755, vd: 52.3, semiDiameter: 9.358),
        Surface(radius: -51.468, thickness: 34.208, nd: 1.0, vd: 0, semiDiameter: 9.779),
    ])
}
