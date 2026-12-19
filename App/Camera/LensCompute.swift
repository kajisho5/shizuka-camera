import CoreGraphics
import CoreImage
import Foundation

/// レンズ（計算）F71。古くからある（特許の切れた）レンズの「型」の処方（面の曲率・厚さ・ガラス・縁の大きさ・絞りの位置・羽根の枚数）を
/// 自前で近似して持ち、光線を順に追って（球面での屈折を 1 面ずつ、赤・緑・青の 3 つの波長で）点の広がり（PSF）の表を作る。
/// 表は像の高さ × ボケの量（奥行きの層）× 色。収差（球面・コマ・非点と像面の湾曲・色）、縁での光の欠け（口径食。レモン形のボケ）、
/// 絞った時の羽根の多角形、周辺の明るさ、ゆがみは、どれも光線を追った結果から出す。
/// 処方は scripts/lens_check.py と同じで、焦点距離・F 値・像を結ぶか・光が通るかをそこで確かめた。
/// 名前は型の一般名だけ（製品・メーカーの名前は使わない。docs/02 F71）。
struct LensDesign: Sendable {
    struct Surface: Sendable {
        /// 曲率半径（mm。0 は平面）
        var radius: Double
        /// 次の面までの厚さ・間隔（mm）。最後は像面まで（無限遠にピントを合わせたとき）
        var thickness: Double
        /// 面のうしろの媒質（空気は 1・0）
        var nd: Double
        var vd: Double
        /// 有効半径（mm。絞りは開放の半径）
        var semiDiameter: Double
        var isStop = false
    }

    var focal: Double
    /// 開放の F 値と、選べる F 値
    var maxAperture: Double
    var stops: [Double]
    /// 絞りの羽根の枚数（開放より絞ると多角形になる）
    var blades: Int
    /// 35mm 判の四隅までの画角の半分（度）
    var halfField: Double
    var surfaces: [Surface]

    static func of(_ l: LensLook) -> LensDesign? {
        switch l {
        case .calcGauss50: return gauss50
        case .calcTriplet50: return triplet50
        case .calcPetzval85: return petzval85
        case .calcTele85: return tele85
        case .calcRetro28: return retro28
        default: return nil
        }
    }
}

// MARK: - 光線を追う

/// 1 つの設計・1 つの F 値の光学系（近軸の値と、色ごとの屈折率）
struct LensSystem: Sendable {
    let design: LensDesign
    let aperture: Double
    /// 絞りの半径（mm）と、多角形にするか（開放より絞ったとき）
    let stopRadius: Double
    let polygon: Bool
    /// 焦点距離（緑、近軸）
    let focal: Double
    /// 入射瞳の位置（第 1 面の頂点から像の側が正、mm）と半径
    let pupilZ: Double
    let pupilRadius: Double
    /// 面ごとの、うしろの媒質の屈折率（赤・緑・青）
    let indices: [SIMD3<Double>]
    /// 面の頂点の位置（第 1 面が 0）と、最後の面の位置
    let vertex: [Double]
    let lastVertex: Double
    /// 無限遠のときの像面の位置（軸上の緑のスポットが最小になる所。第 1 面から）
    let infinityImage: Double

    /// 波長（µm）：赤 C 線・緑 d 線・青 F 線。scripts/lens_check.py と同じ近似
    static let waves = SIMD3<Double>(0.65627, 0.58756, 0.48613)

    static func index(nd: Double, vd: Double, wave: Double) -> Double {
        guard nd != 1 else { return 1 }
        let dn = (nd - 1) / vd
        let g = waves.y, r = waves.x, b = waves.z
        let k = (1 / (wave * wave) - 1 / (g * g)) / (1 / (b * b) - 1 / (r * r))
        return nd + dn * k
    }

    init(_ d: LensDesign, aperture: Double) {
        design = d
        let ap = max(aperture, d.maxAperture)
        self.aperture = ap
        polygon = ap > d.maxAperture * 1.05
        indices = d.surfaces.map { s in
            SIMD3(Self.index(nd: s.nd, vd: s.vd, wave: Self.waves.x), Self.index(nd: s.nd, vd: s.vd, wave: Self.waves.y),
                  Self.index(nd: s.nd, vd: s.vd, wave: Self.waves.z))
        }
        var z = 0.0
        var v: [Double] = []
        for s in d.surfaces { v.append(z); z += s.thickness }
        vertex = v
        let last = v.last ?? 0
        lastVertex = last
        // 近軸：焦点距離
        func paraxial(_ y0: Double, _ nu0: Double, upTo end: Int) -> (Double, Double) {
            var y = y0, nu = nu0, n = 1.0
            for i in 0..<end {
                let s = d.surfaces[i]
                let c = s.radius == 0 ? 0 : 1 / s.radius
                let n2 = d.surfaces[i].nd == 1 ? 1.0 : Self.index(nd: s.nd, vd: s.vd, wave: Self.waves.y)
                nu -= y * (n2 - n) * c
                n = n2
                y += s.thickness * nu / n
            }
            return (y, nu)
        }
        let all = d.surfaces.count
        let (_, nuF) = paraxial(1, 0, upTo: all)
        let efl = -1 / nuF
        focal = efl
        // 入射瞳：第 1 面の平面の (y, u) → 絞りでの高さ A·y + B·u
        let stopIndex = d.surfaces.firstIndex(where: \.isStop) ?? 0
        let A = stopIndex == 0 ? 1 : paraxial(1, 0, upTo: stopIndex).0
        let B = stopIndex == 0 ? 0 : paraxial(0, 1, upTo: stopIndex).0
        let stop = efl / (2 * ap) * A
        stopRadius = stop
        pupilZ = B / A
        pupilRadius = stop / A
        infinityImage = last
    }

    private init(copy s: LensSystem, infinityImage: Double) {
        design = s.design; aperture = s.aperture; stopRadius = s.stopRadius; polygon = s.polygon; focal = s.focal
        pupilZ = s.pupilZ; pupilRadius = s.pupilRadius; indices = s.indices; vertex = s.vertex; lastVertex = s.lastVertex
        self.infinityImage = infinityImage
    }

    /// 1 本の光線を像面（第 1 面から imageZ の平面）まで追う。けられたら nil。color は 0 赤・1 緑・2 青
    func trace(from p0: SIMD3<Double>, direction d0: SIMD3<Double>, color: Int, imageZ: Double) -> SIMD2<Double>? {
        var p = p0, d = d0
        var n = 1.0
        let surfaces = design.surfaces
        for i in 0..<surfaces.count {
            let s = surfaces[i]
            let z0 = vertex[i]
            let x: SIMD3<Double>
            if s.radius == 0 {
                guard abs(d.z) > 1e-12 else { return nil }
                let t = (z0 - p.z) / d.z
                x = p + d * t
            } else {
                let r = s.radius
                let c = SIMD3<Double>(0, 0, z0 + r)
                let l = p - c
                let b = (l * d).sum()
                let cc = (l * l).sum() - r * r
                let disc = b * b - cc
                guard disc >= 0 else { return nil }
                let sq = disc.squareRoot()
                let t = r > 0 ? -b - sq : -b + sq
                x = p + d * t
            }
            let h2 = x.x * x.x + x.y * x.y
            if s.isStop {
                let h = h2.squareRoot()
                if polygon {
                    let seg = 2 * Double.pi / Double(design.blades)
                    let ang = atan2(x.y, x.x)
                    var a = ang.truncatingRemainder(dividingBy: seg)
                    if a < 0 { a += seg }
                    a -= seg / 2
                    if h > stopRadius * cos(seg / 2) / cos(a) { return nil }
                } else if h > stopRadius {
                    return nil
                }
            } else if h2 > s.semiDiameter * s.semiDiameter {
                return nil
            }
            let n2 = indices[i][color]
            if n2 != n {
                var nn: SIMD3<Double>
                if s.radius == 0 {
                    nn = SIMD3(0, 0, 1)
                } else {
                    nn = (x - SIMD3(0, 0, z0 + s.radius)) / s.radius
                    if nn.z < 0 { nn = -nn }
                }
                let cosi = (d * nn).sum()
                let mu = n / n2
                let k = 1 - mu * mu * (1 - cosi * cosi)
                guard k >= 0 else { return nil }
                d = d * mu + nn * (k.squareRoot() - mu * cosi)
                d /= (d * d).sum().squareRoot()
            }
            n = n2
            p = x
        }
        guard abs(d.z) > 1e-12 else { return nil }
        let t = (imageZ - p.z) / d.z
        let q = p + d * t
        return SIMD2(q.x, q.y)
    }

    /// 物の点からの光線の束。distance は入射瞳からの距離（mm。nil は無限遠）、angle は画角（ラジアン、y の向き）。
    /// 入射瞳より 1.3 倍広い格子に向ける（瞳の収差の分。通らない光は trace で落ちる）
    func pupilRays(angle: Double, distance: Double?, grid: Int, body: (SIMD3<Double>, SIMD3<Double>) -> Void) {
        let r = pupilRadius * 1.3
        let obj: SIMD3<Double>? = distance.map { SIMD3(0, $0 * tan(angle), pupilZ - $0) }
        let dirInf = SIMD3<Double>(0, sin(angle), cos(angle))
        for j in 0..<grid {
            for i in 0..<grid {
                let u = (Double(i) + 0.5) / Double(grid) * 2 - 1
                let v = (Double(j) + 0.5) / Double(grid) * 2 - 1
                guard u * u + v * v <= 1 else { continue }
                let e = SIMD3<Double>(u * r, v * r, pupilZ)
                if let obj {
                    var d = e - obj
                    d /= (d * d).sum().squareRoot()
                    body(obj, d)
                } else {
                    body(e - dirInf * (pupilZ + 60), dirInf)
                }
            }
        }
    }

    /// 物が distance（入射瞳から mm。nil は無限遠）にあるときの像面の位置（第 1 面から）。
    /// 近軸の像の位置のずれ（無限遠からの差）を、無限遠で整えた像面に足す
    func imagePlane(distance: Double?) -> Double {
        guard let s = distance else { return infinityImage }
        // 近軸：軸上の物の点からの光（第 1 面の頂点から s − pupilZ の前）
        let d = design.surfaces
        var y = s - pupilZ, nu = 1.0, n = 1.0
        for i in 0..<d.count {
            let c = d[i].radius == 0 ? 0 : 1 / d[i].radius
            let n2 = indices[i].y
            nu -= y * (n2 - n) * c
            n = n2
            if i < d.count - 1 { y += d[i].thickness * nu / n }
        }
        guard nu < -1e-9 else { return infinityImage + 50 }
        let back = -y / nu
        // 無限遠の近軸のバックフォーカス
        var y2 = 1.0, nu2 = 0.0, n3 = 1.0
        for i in 0..<d.count {
            let c = d[i].radius == 0 ? 0 : 1 / d[i].radius
            let n2 = indices[i].y
            nu2 -= y2 * (n2 - n3) * c
            n3 = n2
            if i < d.count - 1 { y2 += d[i].thickness * nu2 / n3 }
        }
        let backInf = -y2 / nu2
        return infinityImage + (back - backInf)
    }

    /// 無限遠の軸上の緑のスポットが最小になるように像面を決め直した系（球面収差で近軸の像面からずれる。開放ほど大きい）
    func focused() -> LensSystem {
        var best = (Double.infinity, infinityImage)
        for k in -20...20 {
            let z = infinityImage + Double(k) * 0.02
            var sx = 0.0, sy = 0.0, s2 = 0.0, n = 0.0
            pupilRays(angle: 0, distance: nil, grid: 24) { p, d in
                guard let q = trace(from: p, direction: d, color: 1, imageZ: z) else { return }
                sx += q.x; sy += q.y; s2 += q.x * q.x + q.y * q.y; n += 1
            }
            guard n > 8 else { continue }
            let rms = s2 / n - (sx * sx + sy * sy) / (n * n)
            if rms < best.0 { best = (rms, z) }
        }
        return LensSystem(copy: self, infinityImage: best.1)
    }
}

// MARK: - 表

/// 1 枚の写真に使う、点の広がりの表と、ゆがみ・周辺の明るさの式
struct LensTables: @unchecked Sendable {
    /// 層ごとの表（G×G のます目を像の高さの段数だけ横に並べた画像。赤・緑・青の重み）と、ます目の端（H ます）の大きさ（mm）
    var atlases: [CIImage]
    var radii: [Double]
    /// ゆがみ：r_in = r_out × (k0 + a·r² + b·r⁴)
    var warp: SIMD3<Double>
    /// 周辺の明るさ：1 + c1·r² + c2·r⁴ + c3·r⁶
    var falloff: SIMD3<Double>
    /// 四隅の、開放で通る光の割合（プレビューのレモン形の目安）
    var cornerPass: Double

    /// ます目の数（2H+1）と、像の高さの段数
    static let half = 8
    static let grid = 2 * half + 1
    static let fields = 8
}

/// 層ごとに並べて追ったスポットを集める置き場
private final class SpotBox: @unchecked Sendable {
    struct Spot { var pts: [[SIMD2<Double>]] = [[], [], []] }
    private let lock = NSLock()
    private(set) var rows: [[Spot]]

    init(layers: Int, fields: Int) {
        rows = [[Spot]](repeating: [Spot](repeating: Spot(), count: fields), count: layers)
    }

    func set(_ i: Int, _ row: [Spot]) {
        lock.lock()
        rows[i] = row
        lock.unlock()
    }
}

enum LensTableMaker {
    /// 層の物の距離（入射瞳から mm。nil は無限遠）を受け取って、表を作る。cornerAngle は写真の四隅の画角（ラジアン）。
    /// 0 番目の層はピントの合った所。光線は層ごとに並べて追う
    static func make(_ sys: LensSystem, layers: [Double?], focus: Double?, cornerAngle: Double) -> LensTables? {
        let fields = LensTables.fields
        let G = LensTables.grid, H = Double(LensTables.half)
        let imageZ = sys.imagePlane(distance: focus)
        let grid = 40

        // 層ごと・像の高さごと・色ごとのスポット（緑の重心から、接線・外向きの座標）
        let box = SpotBox(layers: layers.count, fields: fields)
        DispatchQueue.concurrentPerform(iterations: layers.count) { li in
            var row = [SpotBox.Spot](repeating: SpotBox.Spot(), count: fields)
            for fi in 0..<fields {
                let angle = cornerAngle * Double(fi) / Double(fields - 1)
                var raw: [[SIMD2<Double>]] = [[], [], []]
                for c in 0..<3 {
                    sys.pupilRays(angle: angle, distance: layers[li], grid: grid) { p, d in
                        if let q = sys.trace(from: p, direction: d, color: c, imageZ: imageZ) { raw[c].append(q) }
                    }
                }
                guard raw[1].count >= 4 else { continue }
                var cx = 0.0, cy = 0.0
                for q in raw[1] { cx += q.x; cy += q.y }
                cx /= Double(raw[1].count); cy /= Double(raw[1].count)
                for c in 0..<3 {
                    // 物が +y にあると像は −y に結ぶので、外向きは −y
                    row[fi].pts[c] = raw[c].map { SIMD2($0.x - cx, -($0.y - cy)) }
                }
            }
            box.set(li, row)
        }
        let spots = box.rows

        // 層ごとのます目の大きさ：広がりの 98% が入る半径（全部の像の高さと色で）
        var atlases: [CIImage] = []
        var radii: [Double] = []
        for li in 0..<layers.count {
            var rs: [Double] = []
            for fi in 0..<fields { for c in 0..<3 { for q in spots[li][fi].pts[c] { rs.append((q * q).sum().squareRoot()) } } }
            guard !rs.isEmpty else { return nil }
            rs.sort()
            let R = max(rs[min(rs.count - 1, Int(Double(rs.count) * 0.98))], 1e-4)
            radii.append(R)
            // 表：横 G×fields、縦 G。データの行 0 が画像の上（y = G−1）
            let width = G * fields
            var data = [Float](repeating: 0, count: width * G * 4)
            for fi in 0..<fields {
                for c in 0..<3 {
                    let pts = spots[li][fi].pts[c]
                    guard !pts.isEmpty else { continue }
                    var cell = [Double](repeating: 0, count: G * G)
                    for q in pts {
                        // ます目の座標（双線形で配る）
                        let gx = q.x / R * H + H, gy = q.y / R * H + H
                        let x0 = Int(gx.rounded(.down)), y0 = Int(gy.rounded(.down))
                        let tx = gx - Double(x0), ty = gy - Double(y0)
                        for (dx, dy, w) in [(0, 0, (1 - tx) * (1 - ty)), (1, 0, tx * (1 - ty)), (0, 1, (1 - tx) * ty), (1, 1, tx * ty)] {
                            let x = x0 + dx, y = y0 + dy
                            guard x >= 0, y >= 0, x < G, y < G else { continue }
                            cell[y * G + x] += w
                        }
                    }
                    let sum = cell.reduce(0, +)
                    guard sum > 0 else { continue }
                    for gy in 0..<G {
                        for gx in 0..<G {
                            let row = G - 1 - gy
                            data[(row * width + fi * G + gx) * 4 + c] = Float(cell[gy * G + gx] / sum)
                        }
                    }
                }
                for gy in 0..<G { for gx in 0..<G { data[((G - 1 - gy) * width + fi * G + gx) * 4 + 3] = 1 } }
            }
            let bytes = data.withUnsafeBufferPointer { Data(buffer: $0) }
            atlases.append(CIImage(bitmapData: bytes, bytesPerRow: width * 16, size: CGSize(width: width, height: G),
                                   format: .RGBAf, colorSpace: nil))
        }

        // 主光線（入射瞳の中心を通る光）の像の高さ → ゆがみ。像の側の傾き → 周辺の明るさ。通る光の割合 → 口径食
        let steps = 12
        var rOut: [Double] = [], rIn: [Double] = [], light: [Double] = []
        var axisCount = 0.0
        var cornerPass = 1.0
        var heights: [Double] = []
        for k in 0...steps {
            let angle = cornerAngle * Double(k) / Double(steps)
            let dir = SIMD3<Double>(0, sin(angle), cos(angle))
            let p = SIMD3<Double>(0, 0, sys.pupilZ) - dir * (sys.pupilZ + 60)
            guard let q = sys.trace(from: p, direction: dir, color: 1, imageZ: sys.infinityImage),
                  let q2 = sys.trace(from: p, direction: dir, color: 1, imageZ: sys.infinityImage + 1) else { return nil }
            heights.append(abs(q.y))
            // 像の側の主光線の傾き（像面の 1mm 先との差）
            let slope = abs(q2.y - q.y)
            let cosImage = 1 / (1 + slope * slope).squareRoot()
            var count = 0.0
            sys.pupilRays(angle: angle, distance: nil, grid: 32) { p, d in
                if sys.trace(from: p, direction: d, color: 1, imageZ: sys.infinityImage) != nil { count += 1 }
            }
            if k == 0 { axisCount = max(count, 1) }
            let pass = count / axisCount
            if k == steps { cornerPass = pass }
            light.append(pass * pow(cosImage, 4))
        }
        guard let hc = heights.last, hc > 0 else { return nil }
        for k in 0...steps {
            let angle = cornerAngle * Double(k) / Double(steps)
            rOut.append(heights[k] / hc)
            rIn.append(tan(angle) / tan(cornerAngle))
        }
        // r_in / r_out = k0 + a·r² + b·r⁴ を最小二乗で（中心を除く）
        var rows: [[Double]] = [], ys: [Double] = []
        for k in 1...steps where rOut[k] > 1e-6 {
            let r2 = rOut[k] * rOut[k]
            rows.append([1, r2, r2 * r2]); ys.append(rIn[k] / rOut[k])
        }
        let warp = solve3(rows, ys) ?? SIMD3(1, 0, 0)
        // 周辺の明るさ：I − 1 = c1·r² + c2·r⁴ + c3·r⁶（r は出力の位置）
        var rows2: [[Double]] = [], ys2: [Double] = []
        for k in 1...steps {
            let r2 = rOut[k] * rOut[k]
            rows2.append([r2, r2 * r2, r2 * r2 * r2]); ys2.append(light[k] / max(light[0], 1e-6) - 1)
        }
        let fall = solve3(rows2, ys2) ?? SIMD3(0, 0, 0)
        return LensTables(atlases: atlases, radii: radii, warp: warp, falloff: fall, cornerPass: cornerPass)
    }

    /// 3 つの未知数の最小二乗（正規方程式）。解けなければ nil
    static func solve3(_ rows: [[Double]], _ ys: [Double]) -> SIMD3<Double>? {
        var m = [[Double]](repeating: [0, 0, 0, 0], count: 3)
        for (r, y) in zip(rows, ys) {
            for i in 0..<3 {
                for j in 0..<3 { m[i][j] += r[i] * r[j] }
                m[i][3] += r[i] * y
            }
        }
        for i in 0..<3 {
            var piv = i
            for k in i..<3 where abs(m[k][i]) > abs(m[piv][i]) { piv = k }
            guard abs(m[piv][i]) > 1e-12 else { return nil }
            m.swapAt(i, piv)
            for k in 0..<3 where k != i {
                let f = m[k][i] / m[i][i]
                for j in i..<4 { m[k][j] -= f * m[i][j] }
            }
        }
        return SIMD3(m[0][3] / m[0][0], m[1][3] / m[1][1], m[2][3] / m[2][2])
    }
}

/// 表の置き場（同じレンズ・F 値・ピント・層の組み合わせでは作り直さない。新しいものを先頭に 4 つまで）
final class LensTableCache: @unchecked Sendable {
    static let shared = LensTableCache()
    private let lock = NSLock()
    private var items: [(key: String, tables: LensTables)] = []
    private var systems: [String: LensSystem] = [:]

    func tables(key: String, make: () -> LensTables?) -> LensTables? {
        lock.lock()
        if let i = items.firstIndex(where: { $0.key == key }) {
            let hit = items.remove(at: i)
            items.insert(hit, at: 0)
            lock.unlock()
            return hit.tables
        }
        lock.unlock()
        guard let made = make() else { return nil }
        lock.lock()
        items.insert((key, made), at: 0)
        if items.count > 4 { items.removeLast() }
        lock.unlock()
        return made
    }

    /// 像面を整えた光学系（レンズと F 値ごとに 1 回だけ作る）
    func system(_ lens: LensLook, design: LensDesign, aperture: Double) -> LensSystem {
        let key = "\(lens.rawValue)|\(aperture)"
        lock.lock()
        if let s = systems[key] { lock.unlock(); return s }
        lock.unlock()
        let s = LensSystem(design, aperture: aperture).focused()
        lock.lock()
        systems[key] = s
        lock.unlock()
        return s
    }
}

// MARK: - 当てる

/// レンズ（計算）のカーネル（App/Camera/LensKernels.metal）。読めなければ nil
final class LensKernels: @unchecked Sendable {
    static let shared: LensKernels? = try? LensKernels()

    let warp: CIWarpKernel
    let psf: CIKernel
    let falloff, mix: CIColorKernel

    private struct Missing: Error {}

    private init() throws {
        guard let url = Bundle.main.url(forResource: "default", withExtension: "metallib") else { throw Missing() }
        let lib = try Data(contentsOf: url)
        warp = try CIWarpKernel(functionName: "lensWarp", fromMetalLibraryData: lib)
        psf = try CIKernel(functionName: "lensPSF", fromMetalLibraryData: lib)
        falloff = try CIColorKernel(functionName: "lensFalloff", fromMetalLibraryData: lib)
        mix = try CIColorKernel(functionName: "lensMix", fromMetalLibraryData: lib)
    }
}

enum ComputedLensRender {
    /// 35mm 判の対角の半分（mm）
    static let halfDiagonal35 = 43.27 / 2

    enum Outcome {
        case image(CIImage)
        /// 奥行きが無い・読めなかった（ボケは付けず、奥行きの要らない部分だけ当てた画）
        case noDepth(CIImage)
        case failed
    }

    /// 写真の四隅の画角（ラジアン）。focal35 は写真の 35mm 判に換算した焦点距離
    static func cornerAngle(focal35: Double) -> Double { atan(halfDiagonal35 / max(focal35, 1)) }

    /// 像面の mm → 画素（frame の対角の半分が、レンズの像面での四隅の高さ f·tanθ に当たる）
    static func pixelsPerMM(_ sys: LensSystem, frame: LookRender.Frame, cornerAngle: Double) -> Double {
        frame.halfDiagonal / (sys.focal * tan(cornerAngle))
    }

    /// 点の広がりで集める（大きいときは縮めてから集めて戻す）
    static func gather(_ input: CIImage, atlas: CIImage, radiusPx: Double, frame: LookRender.Frame, k: LensKernels) -> CIImage? {
        let extent = input.extent
        let H = Double(LensTables.half)
        let s = max(1, radiusPx / H)
        var src = input.clampedToExtent()
        var work = extent
        if s > 1.01 {
            src = src.applyingGaussianBlur(sigma: 0.45 * s).transformed(by: CGAffineTransform(scaleX: 1 / s, y: 1 / s))
            work = CGRect(x: extent.minX / s, y: extent.minY / s, width: (extent.width / s).rounded(.up), height: (extent.height / s).rounded(.up))
        }
        let r = radiusPx / s
        let pad = CGFloat(r.rounded(.up) + 2)
        let center = CIVector(x: frame.rect.midX / s, y: frame.rect.midY / s)
        guard var out = k.psf.apply(extent: work, roiCallback: { i, rect in i == 0 ? rect.insetBy(dx: -pad, dy: -pad) : atlas.extent },
                                    arguments: [src, atlas, r, H, Double(LensTables.fields), center, frame.halfDiagonal / s]) else { return nil }
        if s > 1.01 {
            out = out.clampedToExtent().transformed(by: CGAffineTransform(scaleX: s, y: s)).cropped(to: extent)
        }
        return out
    }

    /// ゆがみ
    static func warp(_ input: CIImage, tables: LensTables, frame: LookRender.Frame, k: LensKernels) -> CIImage? {
        let w = tables.warp
        guard abs(w.x - 1) + abs(w.y) + abs(w.z) > 0.0005 else { return input }
        let maxS = max(abs(w.x) + abs(w.y) + abs(w.z), 1)
        let reach = CGFloat(maxS * frame.halfDiagonal * 0.2 + 2)
        return k.warp.apply(extent: input.extent, roiCallback: { _, r in r.insetBy(dx: -reach, dy: -reach) },
                            image: input.clampedToExtent(), arguments: [frame.center, frame.halfDiagonal, w.x, w.y, w.z])
    }

    /// 写真に当てる。image は向きを直して縦横比で切り抜いた写真（左下が原点、線形の光）。
    /// depth が無ければ（ProRAW・ふつうの写真）奥行きの要らない部分だけ：ゆがみ → ピント面の収差（色のにじみ・周辺の流れ）→ 周辺の明るさ
    static func apply(_ image: CIImage, lens: LensLook, aperture: Double, strength: Double, focal35: Double,
                      frame: LookRender.Frame, depth: LookBokeh.Request?, context: CIContext) -> Outcome {
        guard let design = lens.computed, let k = LensKernels.shared, let lk = LookKernels.shared else { return .failed }
        let sys = LensTableCache.shared.system(lens, design: design, aperture: aperture)
        let corner = cornerAngle(focal35: focal35)
        let ppm = pixelsPerMM(sys, frame: frame, cornerAngle: corner)

        // 奥行き：ピントの位置と、写真の中の遠い側・近い側
        var analysis: LookBokeh.Analysis?
        if let depth { analysis = LookBokeh.analyze(depth) }
        let focusDisparity = analysis?.focus

        // ボケの層：薄いレンズの式でボケの半径（作業用の画素）を視差に直し、その視差の物の距離で光線を追う
        let fullLong = Double(max(image.extent.width, image.extent.height))
        let f = min(1, LookBokeh.Quality.photo.workLong / fullLong)
        let workPPM = ppm * f
        // 視差 1（1/m）あたりのボケの半径（作業用の画素）：直径 f²/N × Δ（1/mm）
        let magnification = 1 / (1 - min(sys.focal / 1000 * (focusDisparity ?? 0), 0.5))
        let scale = 0.5 * sys.focal * sys.focal / sys.aperture / 1000 * magnification * workPPM
        var back: [Double] = [], front: [Double] = []
        if let a = analysis {
            let cap = LookBokeh.maxRadius * frame.halfDiagonal * 2 * f
            back = LookBokeh.radii(upTo: min(cap, scale * max(a.focus - a.far, 0)))
            front = LookBokeh.radii(upTo: min(cap, scale * max(a.near - a.focus, 0)))
        }
        func distance(_ disparity: Double?) -> Double? {
            guard let d = disparity, d > 1e-4 else { return nil }
            return 1000 / d
        }
        var layers: [Double?] = [distance(focusDisparity)]
        if let fd = focusDisparity {
            layers += back.map { distance(fd - $0 / scale) }
            layers += front.map { distance(fd + $0 / scale) }
        }
        let key = "\(lens.rawValue)|\(aperture)|\(focusDisparity.map { String(format: "%.3f", $0) } ?? "inf")|"
            + String(format: "%.1f|%.2f|", focal35, scale) + back.map { String(format: "%.2f", $0) }.joined(separator: ",") + "|"
            + front.map { String(format: "%.2f", $0) }.joined(separator: ",")
        guard let tables = LensTableCache.shared.tables(key: key, make: {
            LensTableMaker.make(sys, layers: layers, focus: layers[0], cornerAngle: corner)
        }) else { return .failed }

        // 1. ゆがみ
        guard let warped = warp(image, tables: tables, frame: frame, k: k) else { return .failed }
        // 2. ピント面の収差（元の大きさ）
        var sharp = warped
        let r0 = tables.radii[0] * ppm
        if r0 >= 0.6 {
            guard let g = gather(warped, atlas: tables.atlases[0], radiusPx: r0, frame: frame, k: k) else { return .failed }
            sharp = g
        }
        // 3. ボケ（奥行きがあるとき）
        var result = sharp
        var hadDepth = false
        if let a = analysis, let depth, !(back.isEmpty && front.isEmpty) {
            guard let out = bokeh(sharp, request: depth, analysis: a, tables: tables, back: back, front: front, scale: scale,
                                  workScale: f, ppmWork: workPPM, frame: frame, context: context, k: k, lk: lk) else { return .failed }
            result = out
            hadDepth = true
        } else if analysis != nil {
            hadDepth = true
        }
        // 4. 周辺の明るさ
        let c = tables.falloff
        guard let lit = k.falloff.apply(extent: result.extent, arguments: [result, frame.center, frame.halfDiagonal, c.x, c.y, c.z]) else { return .failed }
        var out = lit
        if strength < 0.999 {
            guard let m = k.mix.apply(extent: out.extent, arguments: [out, image, min(max(strength, 0), 1)]) else { return .failed }
            out = m
        }
        return hadDepth ? .image(out) : .noDepth(out)
    }

    /// 奥行きの層ごとに、その層の点の広がりで集めて奥から重ねる（考え方は LookBokeh と同じ。集め方だけ表を使う）
    private static func bokeh(_ image: CIImage, request: LookBokeh.Request, analysis a: LookBokeh.Analysis, tables: LensTables,
                              back: [Double], front: [Double], scale: Double, workScale f: Double, ppmWork: Double,
                              frame: LookRender.Frame, context: CIContext, k: LensKernels, lk: LookKernels) -> CIImage? {
        let full = image.extent
        let work = CGRect(x: 0, y: 0, width: (Double(full.width) * f).rounded(.down), height: (Double(full.height) * f).rounded(.down))
        guard work.width >= 16, work.height >= 16, let stage = LookBokeh.Stage(size: work.size, context: context) else { return nil }
        let down = CGAffineTransform(scaleX: work.width / full.width, y: work.height / full.height)
        let up = down.inverted()
        let workFrame = LookRender.Frame(rect: frame.rect.applying(down))
        guard let small = LookRender.scaled(image, by: f), let sharp = stage.render(small.cropped(to: work)) else { return nil }

        // 奥行きを写真と同じ向き・切り抜き・ゆがみにする
        var disp = LookPhoto.atOrigin(a.disparity.oriented(request.orientation))
        disp = disp.clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: request.fullSize.width / disp.extent.width, y: request.fullSize.height / disp.extent.height))
            .cropped(to: request.crop)
        disp = LookPhoto.atOrigin(disp)
        guard let warpedDisp = warp(disp, tables: tables, frame: frame, k: k) else { return nil }
        let dispWork = warpedDisp.clampedToExtent().transformed(by: down).cropped(to: work)
        let step = max(Double(max(work.width, work.height)) / 800, 1)
        let reach = CGFloat((step * 4).rounded(.up) + 1)
        guard let refined = lk.refine.apply(extent: work, roiCallback: { _, r in r.insetBy(dx: -reach, dy: -reach) },
                                            arguments: [dispWork.clampedToExtent(), sharp.clampedToExtent(), step, 0.1]) else { return nil }
        let maxBack = back.last ?? 0, maxFront = front.last ?? 0
        guard let cocImage = lk.coc.apply(extent: work, arguments: [refined, a.focus, scale, maxBack, maxFront]),
              let coc = stage.render(cocImage) else { return nil }
        let boostA = LookBokeh.boostGain / ((1 - LookBokeh.boostStart) * (1 - LookBokeh.boostStart))
        guard let boosted = lk.boost.apply(extent: work, arguments: [sharp, LookBokeh.boostStart, boostA]) else { return nil }

        /// 片側の層を遠い順に重ねる。offset は表の層の番号の始まり
        func side(_ sign: Double, _ rs: [Double], offset: Int) -> CIImage? {
            var acc = CIImage(color: .clear).cropped(to: work)
            let order = sign > 0 ? Array(rs.indices.reversed()) : Array(rs.indices)
            for i in order {
                let prev = i > 0 ? rs[i - 1] : 0
                let next = i + 1 < rs.count ? rs[i + 1] : rs[i] + 1e6
                let li = offset + i
                let ok: Bool = autoreleasepool {
                    guard let layer = lk.layer.apply(extent: work, arguments: [boosted, coc, sign, prev, rs[i], next]),
                          let b = gather(layer, atlas: tables.atlases[li], radiusPx: tables.radii[li] * ppmWork, frame: workFrame, k: k),
                          let over = lk.over.apply(extent: work, arguments: [acc, b.cropped(to: work)]),
                          let done = stage.render(over) else { return false }
                    acc = done
                    return true
                }
                guard ok else { return nil }
            }
            return acc
        }
        guard let backAcc = side(1, back, offset: 1), let frontAcc = side(-1, front, offset: 1 + back.count) else { return nil }
        let r1 = LookBokeh.firstRadius
        guard let backU = lk.unboost.apply(extent: work, arguments: [backAcc, LookBokeh.boostStart, boostA]),
              let backN = lk.normalize.apply(extent: work, arguments: [backU, sharp]),
              let backImg = stage.render(backN),
              let frontU = lk.unboost.apply(extent: work, arguments: [frontAcc, LookBokeh.boostStart, boostA]),
              let frontImg = stage.render(frontU),
              let baseWork = lk.base.apply(extent: work, arguments: [sharp, backImg, coc, r1, r1]),
              let fill = stage.render(baseWork.clampedToExtent().applyingGaussianBlur(sigma: maxFront * 0.9 + 2).cropped(to: work)) else { return nil }
        func enlarge(_ img: CIImage) -> CIImage { img.clampedToExtent().transformed(by: up).cropped(to: full) }
        guard let base = lk.base.apply(extent: full, arguments: [image, enlarge(backImg), enlarge(coc), r1, r1]) else { return nil }
        return lk.compose.apply(extent: full, arguments: [base, enlarge(fill), enlarge(frontImg), image])
    }

    /// プレビュー用の近似（LensSpec の形にして、いまのレンズの写りの計算を通す）。F 値と、光線を追って求めた口径食・周辺の明るさ・ゆがみを使う
    static func previewSpec(_ lens: LensLook, aperture: Double) -> LensSpec {
        guard let design = lens.computed else { return LensSpec(fNumber: aperture) }
        let sys = LensTableCache.shared.system(lens, design: design, aperture: aperture)
        let corner = cornerAngle(focal35: design.focal)
        let key = "preview|\(lens.rawValue)|\(aperture)"
        let t = LensTableCache.shared.tables(key: key) {
            LensTableMaker.make(sys, layers: [nil], focus: nil, cornerAngle: corner)
        }
        var spec = LensSpec(fNumber: sys.aperture, zoom: design.focal / 24)
        guard let t else { return spec }
        spec.catEye = min(max(1 - t.cornerPass, 0), 0.9)
        let corner1 = max(1 + t.falloff.x + t.falloff.y + t.falloff.z, 0.05)
        spec.vignetteStops = max(-log2(corner1), 0)
        // いまのゆがみの式は (1 + a·r²)/(1 + a)。中心での比 k0 から a を決める（たる形だけ）
        spec.distortion = max(1 / max(t.warp.x, 0.5) - 1, 0)
        return spec
    }
}
