import Foundation

// scripts/lens_check.py --swift-file で作った（手で直さない）。処方はその型に似せた自前の近似で、実在の製品の処方ではない。
// 有効半径は「開放の軸上の光と、画面の 0.6 の光が全部通る大きさ」、絞りの半径は開放の F 値から、最後の間隔は軸上の緑のスポットが最小になる所。
extension LensDesign {
    /// ダブルガウス型 50mm F1.4
    ///  焦点距離 49.41 mm（目標 50.0）  F 1.40（目標 1.4）  像面まで 25.54 mm  絞りの半径 10.77 mm
    ///  像の高さ 0.0（0.0°）: 緑の RMS 123.2 µm  通る光（開放の軸上を 100%）98%
    ///  像の高さ 0.7（16.4°）: 緑の RMS 136.9 µm  通る光（開放の軸上を 100%）90%
    ///  像の高さ 1.0（23.4°）: 緑の RMS 169.3 µm  通る光（開放の軸上を 100%）48%
    ///  四隅の歪曲 -2.09%
    ///  色ごとの焦点のずれ（近軸、緑から）: 赤 +17 µm  青 -43 µm
    static let gauss50 = LensDesign(focal: 50.0, maxAperture: 1.4, stops: [1.4, 2, 2.8, 4, 5.6, 8, 11, 16], blades: 8, halfField: 23.4, surfaces: [
        Surface(radius: 31.085, thickness: 4.440, nd: 1.6074, vd: 56.7, semiDiameter: 21.592),
        Surface(radius: 102.350, thickness: 0.569, nd: 1.0, vd: 0, semiDiameter: 22.371),
        Surface(radius: 19.229, thickness: 6.814, nd: 1.6229, vd: 60.3, semiDiameter: 16.995),
        Surface(radius: 0.000, thickness: 1.851, nd: 1.6034, vd: 38.0, semiDiameter: 19.988),
        Surface(radius: 13.199, thickness: 7.395, nd: 1.0, vd: 0, semiDiameter: 11.527),
        Surface(radius: 0, thickness: 7.906, nd: 1.0, vd: 0, semiDiameter: 10.767, isStop: true),
        Surface(radius: -14.715, thickness: 1.786, nd: 1.6034, vd: 38.0, semiDiameter: 10.900),
        Surface(radius: 0.000, thickness: 4.991, nd: 1.6229, vd: 60.3, semiDiameter: 14.131),
        Surface(radius: -19.921, thickness: 0.238, nd: 1.0, vd: 0, semiDiameter: 13.896),
        Surface(radius: 88.867, thickness: 3.026, nd: 1.6229, vd: 60.3, semiDiameter: 15.737),
        Surface(radius: -41.017, thickness: 25.540, nd: 1.0, vd: 0, semiDiameter: 15.624),
    ])

    /// 三枚玉 50mm F2.8
    ///  焦点距離 50.11 mm（目標 50.0）  F 2.80（目標 2.8）  像面まで 39.45 mm  絞りの半径 7.25 mm
    ///  像の高さ 0.0（0.0°）: 緑の RMS 27.3 µm  通る光（開放の軸上を 100%）98%
    ///  像の高さ 0.7（16.4°）: 緑の RMS 50.7 µm  通る光（開放の軸上を 100%）94%
    ///  像の高さ 1.0（23.4°）: 緑の RMS 95.8 µm  通る光（開放の軸上を 100%）75%
    ///  四隅の歪曲 -5.62%
    ///  色ごとの焦点のずれ（近軸、緑から）: 赤 -4 µm  青 +6 µm
    static let triplet50 = LensDesign(focal: 50.0, maxAperture: 2.8, stops: [2.8, 4, 5.6, 8, 11, 16], blades: 6, halfField: 23.4, surfaces: [
        Surface(radius: 16.805, thickness: 4.935, nd: 1.6204, vd: 60.3, semiDiameter: 9.944),
        Surface(radius: 174.877, thickness: 0.492, nd: 1.0, vd: 0, semiDiameter: 9.111),
        Surface(radius: -103.085, thickness: 3.735, nd: 1.62, vd: 36.4, semiDiameter: 9.210),
        Surface(radius: 15.270, thickness: 1.107, nd: 1.0, vd: 0, semiDiameter: 7.375),
        Surface(radius: 0, thickness: 5.549, nd: 1.0, vd: 0, semiDiameter: 7.246, isStop: true),
        Surface(radius: 40.173, thickness: 6.986, nd: 1.6204, vd: 60.3, semiDiameter: 9.407),
        Surface(radius: -43.836, thickness: 39.453, nd: 1.0, vd: 0, semiDiameter: 9.999),
    ])

    /// ペッツバール型 85mm F2
    ///  焦点距離 84.89 mm（目標 85.0）  F 2.00（目標 2.0）  像面まで 43.94 mm  絞りの半径 21.22 mm
    ///  像の高さ 0.0（0.0°）: 緑の RMS 139.9 µm  通る光（開放の軸上を 100%）98%
    ///  像の高さ 0.7（10.0°）: 緑の RMS 230.7 µm  通る光（開放の軸上を 100%）93%
    ///  像の高さ 1.0（14.3°）: 緑の RMS 317.4 µm  通る光（開放の軸上を 100%）58%
    ///  四隅の歪曲 -4.23%
    ///  色ごとの焦点のずれ（近軸、緑から）: 赤 +18 µm  青 -43 µm
    static let petzval85 = LensDesign(focal: 85.0, maxAperture: 2.0, stops: [2, 2.8, 4, 5.6, 8, 11], blades: 10, halfField: 14.3, surfaces: [
        Surface(radius: 0, thickness: 16.377, nd: 1.0, vd: 0, semiDiameter: 21.222, isStop: true),
        Surface(radius: 89.267, thickness: 11.056, nd: 1.6204, vd: 60.3, semiDiameter: 24.372),
        Surface(radius: -59.507, thickness: 6.255, nd: 1.62, vd: 36.4, semiDiameter: 24.323),
        Surface(radius: 345.825, thickness: 38.856, nd: 1.0, vd: 0, semiDiameter: 24.097),
        Surface(radius: 59.170, thickness: 7.077, nd: 1.62, vd: 36.4, semiDiameter: 24.698),
        Surface(radius: 40.590, thickness: 10.427, nd: 1.0, vd: 0, semiDiameter: 23.247),
        Surface(radius: 52.731, thickness: 18.032, nd: 1.6204, vd: 60.3, semiDiameter: 24.816),
        Surface(radius: -202.439, thickness: 43.944, nd: 1.0, vd: 0, semiDiameter: 23.720),
    ])

    /// 中望遠型 85mm F1.8
    ///  焦点距離 84.73 mm（目標 85.0）  F 1.80（目標 1.8）  像面まで 46.67 mm  絞りの半径 13.89 mm
    ///  像の高さ 0.0（0.0°）: 緑の RMS 20.3 µm  通る光（開放の軸上を 100%）103%
    ///  像の高さ 0.7（10.0°）: 緑の RMS 54.8 µm  通る光（開放の軸上を 100%）97%
    ///  像の高さ 1.0（14.3°）: 緑の RMS 79.6 µm  通る光（開放の軸上を 100%）76%
    ///  四隅の歪曲 -0.85%
    ///  色ごとの焦点のずれ（近軸、緑から）: 赤 +18 µm  青 -51 µm
    static let tele85 = LensDesign(focal: 85.0, maxAperture: 1.8, stops: [1.8, 2.8, 4, 5.6, 8, 11, 16], blades: 9, halfField: 14.3, surfaces: [
        Surface(radius: 47.026, thickness: 7.586, nd: 1.6074, vd: 56.7, semiDiameter: 29.253),
        Surface(radius: 146.274, thickness: 0.679, nd: 1.0, vd: 0, semiDiameter: 29.069),
        Surface(radius: 31.199, thickness: 11.939, nd: 1.6229, vd: 60.3, semiDiameter: 24.540),
        Surface(radius: 0.000, thickness: 3.364, nd: 1.6034, vd: 38.0, semiDiameter: 24.271),
        Surface(radius: 19.279, thickness: 12.314, nd: 1.0, vd: 0, semiDiameter: 15.868),
        Surface(radius: 0, thickness: 10.826, nd: 1.0, vd: 0, semiDiameter: 13.886, isStop: true),
        Surface(radius: -22.240, thickness: 3.375, nd: 1.6034, vd: 38.0, semiDiameter: 14.179),
        Surface(radius: 0.000, thickness: 9.317, nd: 1.6229, vd: 60.3, semiDiameter: 17.180),
        Surface(radius: -32.162, thickness: 0.457, nd: 1.0, vd: 0, semiDiameter: 18.475),
        Surface(radius: 166.107, thickness: 5.802, nd: 1.6229, vd: 60.3, semiDiameter: 19.700),
        Surface(radius: -58.319, thickness: 46.670, nd: 1.0, vd: 0, semiDiameter: 19.772),
    ])

    /// レトロフォーカス型 28mm F2.8
    ///  焦点距離 27.82 mm（目標 28.0）  F 2.80（目標 2.8）  像面まで 34.57 mm  絞りの半径 5.76 mm
    ///  像の高さ 0.0（0.0°）: 緑の RMS 14.6 µm  通る光（開放の軸上を 100%）96%
    ///  像の高さ 0.7（26.4°）: 緑の RMS 98.5 µm  通る光（開放の軸上を 100%）90%
    ///  像の高さ 1.0（37.7°）: 緑の RMS 91.0 µm  通る光（開放の軸上を 100%）10%
    ///  四隅の歪曲 -12.16%
    ///  色ごとの焦点のずれ（近軸、緑から）: 赤 +61 µm  青 -147 µm
    static let retro28 = LensDesign(focal: 28.0, maxAperture: 2.8, stops: [2.8, 4, 5.6, 8, 11, 16], blades: 7, halfField: 37.7, surfaces: [
        Surface(radius: 73.611, thickness: 2.000, nd: 1.6204, vd: 60.3, semiDiameter: 12.322),
        Surface(radius: 16.549, thickness: 12.010, nd: 1.0, vd: 0, semiDiameter: 10.777),
        Surface(radius: 27.904, thickness: 6.498, nd: 1.755, vd: 52.3, semiDiameter: 10.472),
        Surface(radius: -110.690, thickness: 8.997, nd: 1.0, vd: 0, semiDiameter: 9.708),
        Surface(radius: 0, thickness: 1.999, nd: 1.0, vd: 0, semiDiameter: 5.761, isStop: true),
        Surface(radius: -28.633, thickness: 1.200, nd: 1.728, vd: 28.5, semiDiameter: 5.822),
        Surface(radius: 23.795, thickness: 1.500, nd: 1.0, vd: 0, semiDiameter: 6.395),
        Surface(radius: 46.233, thickness: 4.812, nd: 1.788, vd: 47.4, semiDiameter: 7.443),
        Surface(radius: -25.116, thickness: 0.200, nd: 1.0, vd: 0, semiDiameter: 8.269),
        Surface(radius: 223.335, thickness: 3.799, nd: 1.755, vd: 52.3, semiDiameter: 8.686),
        Surface(radius: -51.674, thickness: 34.567, nd: 1.0, vd: 0, semiDiameter: 9.024),
    ])
}
