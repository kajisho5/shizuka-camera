import Foundation

/// 重ね撮りの仕上げを CPU で行う（計算は NightKernels.metal の nightTone と同じ）。
/// アプリを離れたあとは GPU の仕事が断られ、GPU で描いた仕上げの画が空になる（Apple の説明）。そのとき、集めた分を失わないように使う
/// https://developer.apple.com/documentation/metal/preparing-your-metal-app-to-run-in-the-background
enum StackTone {
    /// 重ねた値（色×重み、重み。線形の光の sRGB）を、画面の階調の Display P3（1 画素 4 バイト、4 つ目は使わない）にする。
    /// Component は 1 つの値の型（Float16 か Float）。重ねた値が空（重みが無い）なら nil
    static func displayP3<Component: BinaryFloatingPoint & SIMDScalar>(
        _ base: UnsafeRawPointer, _: Component.Type, rowBytes: Int, width: Int, height: Int, gain: Float
    ) -> Data? {
        guard width > 0, height > 0 else { return nil }
        // 最初のコマは全部の画素に重みを置くので、重みの無い所があれば、重ねた値そのものが壊れている
        let marks = [1, 3, 5, 7]
        let whole = marks.allSatisfy { j in
            let row = (base + height * j / 8 * rowBytes).assumingMemoryBound(to: SIMD4<Component>.self)
            return marks.allSatisfy { i in Float(row[width * i / 8].w) > 1e-4 }
        }
        guard whole else { return nil }
        var out = Data(count: width * height * 4)
        out.withUnsafeMutableBytes { (dst: UnsafeMutableRawBufferPointer) in
            guard let to = dst.bindMemory(to: UInt8.self).baseAddress else { return }
            curve.withUnsafeBufferPointer { curve in
                DispatchQueue.concurrentPerform(iterations: height) { y in
                    let row = (base + y * rowBytes).assumingMemoryBound(to: SIMD4<Component>.self)
                    var d = to + y * width * 4
                    for x in 0..<width {
                        let p = row[x]
                        let weight = Float(p.w)
                        let per = weight > 1e-4 ? 1 / weight : 0
                        let r = light(Float(p.x) * per), g = light(Float(p.y) * per), b = light(Float(p.z) * per)
                        // y = g·x ÷ (1 + (g − 1)·x) を、いちばん明るい色の成分で決めて、色合いを変えずに掛ける
                        let k = gain / (1 + (gain - 1) * max(r, max(g, b)))
                        // 線形の sRGB → 線形の Display P3（白はどちらも D65）
                        d[0] = curve[step((0.8224621 * r + 0.1775380 * g) * k)]
                        d[1] = curve[step((0.0331941 * r + 0.9668058 * g) * k)]
                        d[2] = curve[step((0.0170827 * r + 0.0723974 * g + 0.9105199 * b) * k)]
                        d[3] = 255
                        d += 4
                    }
                }
            }
        }
        return out
    }

    /// 使える光の値か（負・計算できない値は 0 にする）
    @inline(__always)
    private static func light(_ v: Float) -> Float { v > 0 && v.isFinite ? v : 0 }

    private static let steps = 16384

    /// 階調の表の番号（0〜1 の外は端にする）
    @inline(__always)
    private static func step(_ v: Float) -> Int { v > 0 ? (v < 1 ? Int(v * Float(steps) + 0.5) : steps) : 0 }

    /// 線形の光 → 画面の階調（sRGB の曲線。Display P3 も同じ）の 8 ビットの値
    private static let curve: [UInt8] = (0...steps).map { i in
        let x = Double(i) / Double(steps)
        let y = x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055
        return UInt8((min(max(y, 0), 1) * 255).rounded())
    }
}
