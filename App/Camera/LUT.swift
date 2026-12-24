import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

/// LUT（F15）。3D LUT の中身（Core Image の CIColorCubeWithColorSpace にそのまま渡せる RGBA の Float の並び）
struct LUTCube: Sendable {
    /// 一辺の格子の数（33 なら 33×33×33）
    let size: Int
    /// R が最も速く変わる順の RGBA（Float32）。CIColorCube の cubeData と同じ並び
    let data: Data

    /// 読み込める一辺の上限。65（65³ ≒ 27 万点、約 4.4MB）を超えるものは断る。
    /// 実機での処理の重さは未確認（F15 の「実装の前に確かめること」）
    static let maxSize = 65

    /// 格子のいちばん近い点の色（色見本に使う）
    func sample(_ r: Double, _ g: Double, _ b: Double) -> [Double] {
        let n = size
        func idx(_ v: Double) -> Int { min(max(Int((v * Double(n - 1)).rounded()), 0), n - 1) }
        let i = (idx(r) + idx(g) * n + idx(b) * n * n) * 4
        return data.withUnsafeBytes { raw in
            let f = raw.bindMemory(to: Float.self)
            return [Double(f[i]), Double(f[i + 1]), Double(f[i + 2])]
        }
    }
}

enum LUTError: LocalizedError {
    case notCube
    case only1D
    case tooLarge(Int)
    case broken(String)

    var errorDescription: String? {
        switch self {
        case .notCube: return ".cube 形式ではありません。"
        case .only1D: return "1D の LUT には対応していません。3D の LUT を選んでください。"
        case .tooLarge(let n): return "大きすぎます（一辺 \(n)。上限は \(LUTCube.maxSize)）。"
        case .broken(let why): return "ファイルの中身が読めません（\(why)）。"
        }
    }

    /// 読み込めなかったときに画面に出す文。LUTError ならその文、ほかはシステムの文を記録に残して短い文にする
    static func message(for error: Error) -> String {
        if let e = error as? LUTError, let text = e.errorDescription { return text }
        // 選んだ画面で、選ぶのをやめた
        if (error as? CocoaError)?.code == .userCancelled { return "" }
        AppLog.error("LUT を読み込む", error)
        return "ファイルを読み込めませんでした。空き容量を確かめて、もう一度選んでください。"
    }
}

/// .cube（Adobe / Resolve の 3D LUT の文字の形式）を読む
enum CubeParser {
    static func parse(_ text: String) throws -> LUTCube {
        var size: Int?
        var minV: [Float] = [0, 0, 0]
        var maxV: [Float] = [1, 1, 1]
        var values: [Float] = []
        var sawAny = false
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard let head = parts.first else { continue }
            switch head.uppercased() {
            case "TITLE":
                sawAny = true
            case "LUT_1D_SIZE":
                throw LUTError.only1D
            case "LUT_3D_SIZE":
                guard parts.count >= 2, let n = Int(parts[1]), n >= 2 else { throw LUTError.broken("LUT_3D_SIZE") }
                guard n <= LUTCube.maxSize else { throw LUTError.tooLarge(n) }
                size = n
                values.reserveCapacity(n * n * n * 3)
                sawAny = true
            case "DOMAIN_MIN", "DOMAIN_MAX":
                guard parts.count >= 4 else { throw LUTError.broken(String(head)) }
                let v = parts[1...3].compactMap { Float($0) }
                guard v.count == 3 else { throw LUTError.broken(String(head)) }
                if head.uppercased() == "DOMAIN_MIN" { minV = v } else { maxV = v }
            case "LUT_1D_INPUT_RANGE", "LUT_3D_INPUT_RANGE":
                guard parts.count >= 3, let lo = Float(parts[1]), let hi = Float(parts[2]) else { throw LUTError.broken(String(head)) }
                minV = [lo, lo, lo]
                maxV = [hi, hi, hi]
            default:
                // 数字の行（R G B）。知らないキーワードは無視する
                guard parts.count >= 3, let r = Float(parts[0]), let g = Float(parts[1]), let b = Float(parts[2]) else {
                    if Float(head) != nil { throw LUTError.broken("数字の行") }
                    continue
                }
                values.append(r); values.append(g); values.append(b)
                sawAny = true
            }
        }
        guard sawAny, let n = size else { throw LUTError.notCube }
        guard values.count == n * n * n * 3 else { throw LUTError.broken("数字の数が \(n)³ と合いません") }
        // 入力の範囲が 0〜1 でない LUT は、CIColorCube（入力は 0〜1）に合わせられないので断る
        guard minV == [0, 0, 0], maxV == [1, 1, 1] else { throw LUTError.broken("入力の範囲が 0〜1 ではありません") }
        var rgba = [Float]()
        rgba.reserveCapacity(n * n * n * 4)
        for i in 0..<(n * n * n) {
            rgba.append(values[i * 3]); rgba.append(values[i * 3 + 1]); rgba.append(values[i * 3 + 2]); rgba.append(1)
        }
        return LUTCube(size: n, data: rgba.withUnsafeBufferPointer { Data(buffer: $0) })
    }
}

/// 内蔵の LUT（自作。2026-12-10 決定の 6 つ）。式から 33³ の格子を作る。入力・出力とも sRGB の値（0〜1）
enum BuiltinLUT: String, CaseIterable {
    case shizuka, warm, cool, film, crisp, mono
    // 2026-12-12 追加（利用者の依頼「プリセットを増やしたい」）。色補正の一般的な手法（影と明るい所の色分け・黒の持ち上げ・
    // 彩度とコントラスト）から独自に組んだもの。ほかのアプリの LUT やコードは使っていない
    case tealOrange, bleach, cross, faded, golden, night, sepia, noir, pastel, vivid, matte, emerald, rose, tobacco

    var name: String {
        switch self {
        case .shizuka: return "Sotto"
        case .warm: return "Warm"
        case .cool: return "Cool"
        case .film: return "Film"
        case .crisp: return "Crisp"
        case .mono: return "Mono"
        case .tealOrange: return "Teal & Orange"
        case .bleach: return "Bleach"
        case .cross: return "Cross"
        case .faded: return "Faded"
        case .golden: return "Golden"
        case .night: return "Night"
        case .sepia: return "Sepia"
        case .noir: return "Noir"
        case .pastel: return "Pastel"
        case .vivid: return "Vivid"
        case .matte: return "Matte"
        case .emerald: return "Emerald"
        case .rose: return "Rose"
        case .tobacco: return "Tobacco"
        }
    }

    var detail: String {
        switch self {
        case .shizuka: return "コントラストと色を少し抑える"
        case .warm: return "赤・黄に寄せる"
        case .cool: return "青に寄せる"
        case .film: return "黒を浮かせて少し色あせ"
        case .crisp: return "コントラストと色を強める"
        case .mono: return "白黒"
        case .tealOrange: return "影を青緑、肌と明るい所を橙に"
        case .bleach: return "色を抜いてコントラストを強く"
        case .cross: return "緑と黄に寄せ、影を浅く"
        case .faded: return "黒を大きく浮かせて淡く"
        case .golden: return "夕方の金色"
        case .night: return "青く沈んだ夜の色"
        case .sepia: return "茶色の単色"
        case .noir: return "強いコントラストの白黒"
        case .pastel: return "明るく淡い色"
        case .vivid: return "色を強く鮮やかに"
        case .matte: return "白と黒を抑えた落ち着いた色"
        case .emerald: return "緑を深く、影を緑に"
        case .rose: return "赤紫に寄せたやわらかい色"
        case .tobacco: return "茶に寄せた渋い色"
        }
    }

    /// 帯での並び（B2。色／あせた色／白黒）
    var group: LUTGroup {
        switch self {
        case .mono, .sepia, .noir: return .mono
        case .film, .faded, .bleach, .pastel, .matte: return .faded
        default: return .color
        }
    }

    /// 帯の見本の階調（暗い所から明るい所までの 5 つの色に、この LUT を当てたもの）
    var ramp: [[Double]] {
        LUTInfo.rampInputs.map { v in
            let (r, g, b) = transform(Float(v[0]), Float(v[1]), Float(v[2]))
            return [Double(r), Double(g), Double(b)]
        }
    }

    /// 帯と S-09 の色見本（中間の灰色にこの LUT を当てた色に近いもの）
    var swatch: (Double, Double, Double) {
        let (r, g, b) = transform(0.55, 0.5, 0.45)
        return (Double(r), Double(g), Double(b))
    }

    private static func luma(_ r: Float, _ g: Float, _ b: Float) -> Float { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    private static func saturate(_ r: Float, _ g: Float, _ b: Float, _ s: Float) -> (Float, Float, Float) {
        let y = luma(r, g, b)
        return (y + (r - y) * s, y + (g - y) * s, y + (b - y) * s)
    }

    /// なめらかな S 字（k が大きいほどコントラストが強い。0 で変えない）
    private static func curve(_ x: Float, _ k: Float) -> Float {
        let s = x * x * (3 - 2 * x)
        return x + (s - x) * k
    }

    /// 影と明るい所に別の色を足す（明るさで重みを分ける）
    private static func splitTone(_ r: Float, _ g: Float, _ b: Float,
                                  shadow: (Float, Float, Float), highlight: (Float, Float, Float)) -> (Float, Float, Float) {
        let y = min(max(luma(r, g, b), 0), 1)
        let ws = (1 - y) * (1 - y), wh = y * y
        return (r + shadow.0 * ws + highlight.0 * wh,
                g + shadow.1 * ws + highlight.1 * wh,
                b + shadow.2 * ws + highlight.2 * wh)
    }

    /// 黒を lift まで持ち上げ、白を top まで下げる
    private static func range(_ x: Float, _ lift: Float, _ top: Float) -> Float { lift + x * (top - lift) }

    func transform(_ r: Float, _ g: Float, _ b: Float) -> (Float, Float, Float) {
        var (r, g, b) = (r, g, b)
        switch self {
        case .shizuka:
            (r, g, b) = Self.saturate(r, g, b, 0.82)
            r = 0.035 + r * 0.93; g = 0.035 + g * 0.93; b = 0.04 + b * 0.93
        case .warm:
            r = r * 1.06 + 0.01; g = g * 1.01; b = b * 0.9
        case .cool:
            r = r * 0.92; g = g * 0.99; b = b * 1.06 + 0.01
        case .film:
            (r, g, b) = Self.saturate(r, g, b, 0.86)
            r = Self.curve(r, 0.35); g = Self.curve(g, 0.35); b = Self.curve(b, 0.3)
            r = 0.07 + r * 0.88; g = 0.075 + g * 0.87; b = 0.06 + b * 0.86
        case .crisp:
            r = Self.curve(r, 0.55); g = Self.curve(g, 0.55); b = Self.curve(b, 0.55)
            (r, g, b) = Self.saturate(r, g, b, 1.18)
        case .mono:
            let y = Self.curve(Self.luma(r, g, b), 0.3)
            (r, g, b) = (y, y, y)
        case .tealOrange:
            r = Self.curve(r, 0.3); g = Self.curve(g, 0.3); b = Self.curve(b, 0.3)
            (r, g, b) = Self.splitTone(r, g, b, shadow: (-0.05, 0.02, 0.06), highlight: (0.06, 0.015, -0.05))
            (r, g, b) = Self.saturate(r, g, b, 1.1)
        case .bleach:
            (r, g, b) = Self.saturate(r, g, b, 0.45)
            r = Self.curve(r, 0.7); g = Self.curve(g, 0.7); b = Self.curve(b, 0.7)
        case .cross:
            r = Self.curve(r, 0.5); g = Self.curve(g, 0.25) * 1.03 + 0.01; b = Self.range(b, 0.08, 0.86)
            (r, g, b) = Self.saturate(r, g, b, 1.1)
        case .faded:
            (r, g, b) = Self.saturate(r, g, b, 0.8)
            r = Self.range(r, 0.12, 0.95); g = Self.range(g, 0.12, 0.95); b = Self.range(b, 0.13, 0.95)
        case .golden:
            r = r * 1.06 + 0.02; g = g * 1.02 + 0.01; b = b * 0.86
            (r, g, b) = Self.splitTone(r, g, b, shadow: (0.01, 0, -0.02), highlight: (0.03, 0.015, -0.03))
            (r, g, b) = Self.saturate(r, g, b, 1.05)
        case .night:
            (r, g, b) = Self.saturate(r, g, b, 0.6)
            r = r * 0.78; g = g * 0.86; b = b * 0.98 + 0.03
            r = Self.curve(r, 0.2); g = Self.curve(g, 0.2); b = Self.curve(b, 0.2)
        case .sepia:
            let y = Self.curve(Self.luma(r, g, b), 0.2)
            r = y * 1.07 + 0.03; g = y * 0.95 + 0.02; b = y * 0.78 + 0.01
        case .noir:
            let y = Self.curve(Self.curve(Self.luma(r, g, b), 0.8), 0.5)
            let v = Self.range(y, 0.02, 1)
            (r, g, b) = (v, v, v)
        case .pastel:
            (r, g, b) = Self.saturate(r, g, b, 0.7)
            r = Self.range(r, 0.12, 1) + 0.01; g = Self.range(g, 0.12, 1); b = Self.range(b, 0.12, 1) + 0.015
        case .vivid:
            r = Self.curve(r, 0.25); g = Self.curve(g, 0.25); b = Self.curve(b, 0.25)
            (r, g, b) = Self.saturate(r, g, b, 1.35)
        case .matte:
            r = Self.curve(r, 0.2); g = Self.curve(g, 0.2); b = Self.curve(b, 0.2)
            r = Self.range(r, 0.06, 0.92); g = Self.range(g, 0.06, 0.92); b = Self.range(b, 0.065, 0.92)
            (r, g, b) = Self.saturate(r, g, b, 0.9)
        case .emerald:
            r = Self.curve(r, 0.3); g = Self.curve(g, 0.3) * 1.03; b = Self.curve(b, 0.3) * 0.97
            (r, g, b) = Self.splitTone(r, g, b, shadow: (-0.02, 0.035, 0.01), highlight: (0, 0.01, -0.01))
            (r, g, b) = Self.saturate(r, g, b, 0.95)
        case .rose:
            r = r * 1.04 + 0.02; g = g * 0.97; b = b + 0.02
            (r, g, b) = Self.splitTone(r, g, b, shadow: (0.01, -0.01, 0.02), highlight: (0.02, -0.01, 0.02))
            (r, g, b) = Self.saturate(r, g, b, 0.9)
        case .tobacco:
            (r, g, b) = Self.saturate(r, g, b, 0.75)
            r = r * 1.05 + 0.02; g = g * 0.98 + 0.01; b = b * 0.84
            r = Self.curve(r, 0.35); g = Self.curve(g, 0.35); b = Self.curve(b, 0.35)
        }
        return (min(max(r, 0), 1), min(max(g, 0), 1), min(max(b, 0), 1))
    }

    func cube(size n: Int = 33) -> LUTCube {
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
        return LUTCube(size: n, data: rgba.withUnsafeBufferPointer { Data(buffer: $0) })
    }
}

/// 一覧に出す LUT の情報
struct LUTInfo: Identifiable, Hashable {
    /// 内蔵は "builtin:<名前>"、読み込んだものは "file:<UUID>"
    let id: String
    let name: String
    let detail: String
    let builtin: Bool
    /// 色見本（0〜1）
    let swatch: [Double]
    /// 帯での並び（B2）
    let group: LUTGroup
    /// 帯の見本の階調（暗い所から明るい所まで。0〜1 の RGB）。前のバージョンで読み込んだ LUT は色見本の 1 色だけ
    let ramp: [[Double]]

    /// 階調の見本に使う入力（色見本と同じ少し暖かい灰色を、暗い所から明るい所まで）
    static let rampInputs: [[Double]] = [0.12, 0.3, 0.5, 0.7, 0.9].map { k in [min(k * 1.1, 1), k, k * 0.9] }
}

/// LUT の帯での並び（B2）。なし → 読み込んだもの → 内蔵（色／あせた色／白黒）
enum LUTGroup: Int, CaseIterable, Identifiable {
    case imported, color, faded, mono

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .imported: return "読み込み"
        case .color: return "色"
        case .faded: return "あせた色"
        case .mono: return "白黒"
        }
    }
}

/// LUT を当てる（写真・プレビュー・ビデオで共通）。strength は 0〜1
enum LUTApply {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    /// 直近に使った LUT のフィルター（毎コマ作り直して格子のデータを渡し直さない。C8）。プレビュー・録画・写真の別々のキューから呼ばれるので lock で守る。
    /// 写りと LUT を同時に使うと、写りの中の LUT（年代の写りなど）と選んだ LUT が交互に使われるので、いくつか持つ（1 つだと毎コマ作り直しになる。A5）。
    /// 格子のデータも持っておき、同じデータかを保存場所で見分ける（持っているあいだは場所が別のデータに使われない）。新しく使ったものを先頭に置く
    private static let lock = NSLock()
    private struct Cached {
        let size: Int
        let data: Data
        let filter: CIFilter
    }
    nonisolated(unsafe) private static var cached: [Cached] = []
    private static let cacheLimit = 4

    private static func baseAddress(_ d: Data) -> UnsafeRawPointer? { d.withUnsafeBytes { $0.baseAddress } }

    /// 当てた画像（強さは掛けない）。フィルターは lock の中だけで触り、出てきた画像（処理の手順）は外で使う
    private static func filtered(_ cube: LUTCube, _ image: CIImage) -> CIImage? {
        lock.lock()
        defer { lock.unlock() }
        let f: CIFilter
        if let i = cached.firstIndex(where: { c in
            c.size == cube.size && c.data.count == cube.data.count
                && (baseAddress(c.data) == baseAddress(cube.data) || c.data == cube.data)
        }) {
            let hit = cached.remove(at: i)
            cached.insert(hit, at: 0)
            f = hit.filter
        } else {
            guard let made = CIFilter(name: "CIColorCubeWithColorSpace") else { return nil }
            made.setValue(cube.size, forKey: "inputCubeDimension")
            made.setValue(cube.data, forKey: "inputCubeData")
            made.setValue(colorSpace, forKey: "inputColorSpace")
            made.setValue(true, forKey: "inputExtrapolate")
            cached.insert(Cached(size: cube.size, data: cube.data, filter: made), at: 0)
            if cached.count > cacheLimit { cached.removeLast() }
            f = made
        }
        f.setValue(image, forKey: kCIInputImageKey)
        let out = f.outputImage
        // 画像を持ち続けない（コマのバッファを返せるように）
        f.setValue(nil, forKey: kCIInputImageKey)
        return out
    }

    static func apply(_ cube: LUTCube, strength: Double, to image: CIImage) -> CIImage {
        guard let full = filtered(cube, image)?.cropped(to: image.extent) else { return image }
        let s = min(max(strength, 0), 1)
        if s >= 0.999 { return full }
        // 強さ：元の画像と当てた画像を混ぜる
        guard let mix = CIFilter(name: "CIDissolveTransition") else { return full }
        mix.setValue(image, forKey: kCIInputImageKey)
        mix.setValue(full, forKey: kCIInputTargetImageKey)
        mix.setValue(s, forKey: kCIInputTimeKey)
        return mix.outputImage?.cropped(to: image.extent) ?? full
    }
}

/// 内蔵と読み込んだ LUT の置き場（F15。端末の中だけ。通信しない）
@MainActor
@Observable
final class LUTStore {
    static let shared = LUTStore()

    private struct Entry: Codable {
        let id: String
        let name: String
        let size: Int
        /// 色見本（読み込んだときに LUT を当てて作る）
        var swatch: [Double]?
        /// 階調の見本（読み込んだときに作る。前のバージョンで読み込んだものには無い）
        var ramp: [[Double]]?
    }

    private(set) var imported: [LUTInfo] = []
    private var entries: [Entry] = []
    @ObservationIgnored private var cache: [String: LUTCube] = [:]

    private var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("LUTs", isDirectory: true)
    }
    private var indexURL: URL { folder.appendingPathComponent("index.json") }

    init() {
        load()
    }

    var builtins: [LUTInfo] {
        BuiltinLUT.allCases.map { b in
            let s = b.swatch
            return LUTInfo(id: "builtin:\(b.rawValue)", name: b.name, detail: b.detail, builtin: true, swatch: [s.0, s.1, s.2],
                           group: b.group, ramp: b.ramp)
        }
    }

    var all: [LUTInfo] { builtins + imported }

    func info(_ id: String) -> LUTInfo? { all.first { $0.id == id } }

    private func load() {
        guard let d = try? Data(contentsOf: indexURL), let e = try? JSONDecoder().decode([Entry].self, from: d) else {
            entries = []
            imported = []
            return
        }
        // ファイルが消えたものは一覧から外す
        entries = e.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent(fileName($0.id)).path) }
        imported = entries.map(info(of:))
    }

    private func info(of e: Entry) -> LUTInfo {
        let swatch = e.swatch ?? [0.5, 0.5, 0.5]
        return LUTInfo(id: e.id, name: e.name, detail: "3D LUT・\(e.size)", builtin: false, swatch: swatch,
                       group: .imported, ramp: e.ramp ?? [swatch])
    }

    private func fileName(_ id: String) -> String {
        id.replacingOccurrences(of: "file:", with: "") + ".cube"
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: indexURL, options: .atomic)
    }

    /// 中身（当てるときに使う）。読めなければ nil
    func cube(_ id: String) -> LUTCube? {
        if let c = cache[id] { return c }
        var c: LUTCube?
        if id.hasPrefix("builtin:"), let b = BuiltinLUT(rawValue: String(id.dropFirst("builtin:".count))) {
            c = b.cube()
        } else if id.hasPrefix("file:"),
                  let text = try? String(contentsOf: folder.appendingPathComponent(fileName(id)), encoding: .utf8) {
            c = try? CubeParser.parse(text)
        }
        if let c { cache[id] = c }
        return c
    }

    /// ファイルアプリで選んだ .cube を読み込む。読めたら一覧に足して、その情報を返す
    func importCube(from url: URL) throws -> LUTInfo {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let text: String
        do {
            text = try String(contentsOf: url, encoding: .utf8)
        } catch {
            throw LUTError.notCube
        }
        let cube = try CubeParser.parse(text)
        let id = "file:\(UUID().uuidString)"
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try text.write(to: folder.appendingPathComponent(fileName(id)), atomically: true, encoding: .utf8)
        let e = Entry(id: id, name: url.deletingPathExtension().lastPathComponent, size: cube.size, swatch: cube.sample(0.55, 0.5, 0.45),
                      ramp: LUTInfo.rampInputs.map { cube.sample($0[0], $0[1], $0[2]) })
        entries.append(e)
        do {
            try save()
        } catch {
            entries.removeLast()
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(fileName(id)))
            throw error
        }
        cache[id] = cube
        imported = entries.map(info(of:))
        return info(of: e)
    }

    /// 読み込んだ LUT を消す（内蔵は消せない）
    func delete(_ id: String) throws {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        let removed = entries.remove(at: i)
        do {
            try save()
        } catch {
            entries.insert(removed, at: i)
            throw error
        }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(fileName(id)))
        cache[id] = nil
        imported = entries.map(info(of:))
    }
}

/// アルファ（透明度）を持たない画像を作る（A10）。
/// CIContext.createCGImage（RGBA8）の画像はアルファを持つ形（premultipliedLast）になり、そのまま HEIF に書くと透明度の面まで入ることがある。
/// 写真は不透明なので、同じ画素のまま「アルファなし」（noneSkipLast）として作り直す（画素は写さない）
enum OpaqueImage {
    /// orOnCPU が true なら、GPU で描けなかったとき（アプリを離れたあと）に CPU で描き直す。
    /// Core Image に初めからあるフィルタだけで作った画に使う（自作の Metal のカーネルが CPU で動くかは、Apple の説明に無い）
    static func cgImage(_ image: CIImage, from rect: CGRect, context: CIContext, colorSpace: CGColorSpace, orOnCPU: Bool = false) -> CGImage? {
        if let cg = context.createCGImage(image, from: rect, format: .RGBA8, colorSpace: colorSpace), !isBlank(cg) { return opaque(cg) }
        guard orOnCPU else { return nil }
        let cpu = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
        guard let cg = cpu.createCGImage(image, from: rect, format: .RGBA8, colorSpace: colorSpace), !isBlank(cg) else { return nil }
        AppLog.note("GPU で描けなかった画を CPU で描き直した")
        return opaque(cg)
    }

    /// 描かれていない所がある画か（縦横 4 つずつの 16 か所のどこかで、アルファが 0）。写真は不透明なので、そうなるのは GPU の仕事が断られたとき。
    /// 撮ってすぐにアプリを離れると、裏では GPU を使えない（Apple の説明）。真っ黒な写真を保存して、撮った写真を失わないように確かめる。
    /// 大きな画は分けて描かれるので、一部だけ描けた画も見つけられるように、全体に散らした所を見る
    /// https://developer.apple.com/documentation/metal/preparing-your-metal-app-to-run-in-the-background
    static func isBlank(_ cg: CGImage) -> Bool {
        let n = 4
        var pixels = [UInt8](repeating: 0, count: n * n * 4)
        return pixels.withUnsafeMutableBytes { buf -> Bool in
            // 読めなかったときは、描けたものとして扱う（正しい写真を捨てない）
            guard let ctx = CGContext(data: buf.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            for j in 0..<n {
                for i in 0..<n {
                    let spot = CGRect(x: cg.width * (2 * i + 1) / (2 * n), y: cg.height * (2 * j + 1) / (2 * n), width: 1, height: 1)
                    guard let one = cg.cropping(to: spot) else { return false }
                    ctx.draw(one, in: CGRect(x: i, y: j, width: 1, height: 1))
                }
            }
            ctx.flush()
            return stride(from: 3, to: buf.count, by: 4).contains { buf[$0] == 0 }
        }
    }

    /// 同じ画素で、アルファなしとして読む CGImage。作れなければ nil
    static func opaque(_ cg: CGImage) -> CGImage? {
        switch cg.alphaInfo {
        case .none, .noneSkipLast, .noneSkipFirst:
            return cg
        case .premultipliedLast, .last:
            break
        default:
            // RGBA8 で作った画像はアルファが最後に来る。そうでない形は作り直し方が違うので扱わない
            return nil
        }
        guard let provider = cg.dataProvider, let space = cg.colorSpace else { return nil }
        let order = cg.bitmapInfo.rawValue & CGBitmapInfo.byteOrderMask.rawValue
        return CGImage(width: cg.width, height: cg.height, bitsPerComponent: cg.bitsPerComponent, bitsPerPixel: cg.bitsPerPixel,
                       bytesPerRow: cg.bytesPerRow, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | order),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// 不透明の HEIF のデータ。thumbnail が true なら縮小画像も入れる（写真アプリやサムネイルが全体を展開しなくてよい）。
    /// orOnCPU は cgImage と同じ（GPU で描けなかったときに CPU で描き直す）
    static func heif(_ image: CIImage, context: CIContext, colorSpace: CGColorSpace, quality: Double = 0.92,
                     thumbnail: Bool = false, orOnCPU: Bool = false) -> Data? {
        guard let cg = cgImage(image, from: image.extent.integral, context: context, colorSpace: colorSpace, orOnCPU: orOnCPU) else { return nil }
        let buf = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buf, UTType.heic.identifier as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        if thumbnail { props[kCGImageDestinationEmbedThumbnail] = true }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return buf as Data
    }
}

/// 撮った写真に LUT を当てて、同じ形式（HEIF など）で書き直す（F15）。撮影情報と向きの情報は引き継ぐ。
/// 補助データ（HDR のゲインマップ・奥行き・マット）はそのまま引き継ぐ（F49。PhotoAux）。形は変わらないので位置は合う。
/// ゲインマップは「明るい所をどれだけ明るく見せるか」の比なので、色を変えた画にもそのまま使える。
/// 縦横比（F14）の切り抜きも同じ 1 回で行う（展開と書き直しを 2 回しない。A9）。切り抜くときの補助データは PhotoCrop と同じ扱い
/// （ゲインマップ・マットは同じ範囲を切り抜き、奥行きは引き継がない）
enum PhotoLUT {
    private static let context = CIContext()

    static func apply(_ data: Data, cube: LUTCube, strength: Double, aspect: AspectRatio = .r4x3) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(src),
              let input = CIImage(data: data, options: [.applyOrientationProperty: false]) else { return nil }
        var props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
        let space = input.colorSpace ?? LUTApply.colorSpace
        let out = LUTApply.apply(cube, strength: strength, to: input)
        let w = Int(input.extent.width), h = Int(input.extent.height)
        // 切り抜く範囲（画素の座標、左上が原点）。Core Image は左下が原点なので上下を読み替える
        let crop = PhotoCrop.cropRect(width: w, height: h, aspect: aspect)
        let rect = crop.map { CGRect(x: input.extent.minX + $0.minX, y: input.extent.minY + CGFloat(h) - $0.maxY,
                                     width: $0.width, height: $0.height) } ?? input.extent
        guard let cg = OpaqueImage.cgImage(out, from: rect, context: context, colorSpace: space) else { return nil }
        if crop != nil {
            props[kCGImagePropertyPixelWidth] = cg.width
            props[kCGImagePropertyPixelHeight] = cg.height
            if var exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                exif[kCGImagePropertyExifPixelXDimension] = cg.width
                exif[kCGImagePropertyExifPixelYDimension] = cg.height
                props[kCGImagePropertyExifDictionary] = exif
            }
        }
        props[kCGImageDestinationLossyCompressionQuality] = 0.92
        let buf = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buf, type, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        if let crop {
            PhotoAux.add(PhotoAux.cropped(PhotoAux.read(src, keep: [.gainMap, .matte]), mainWidth: w, mainHeight: h, rect: crop), to: dest)
        } else {
            PhotoAux.add(PhotoAux.read(src, keep: [.gainMap, .depth, .matte]), to: dest)
        }
        guard CGImageDestinationFinalize(dest) else { return nil }
        return buf as Data
    }
}
