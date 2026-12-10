import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Observation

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

    var name: String {
        switch self {
        case .shizuka: return "しずか"
        case .warm: return "あたたかい"
        case .cool: return "すずしい"
        case .film: return "フィルム"
        case .crisp: return "くっきり"
        case .mono: return "モノクロ"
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
}

/// LUT を当てる（写真・プレビュー・ビデオで共通）。strength は 0〜1
enum LUTApply {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func apply(_ cube: LUTCube, strength: Double, to image: CIImage) -> CIImage {
        guard let f = CIFilter(name: "CIColorCubeWithColorSpace") else { return image }
        f.setValue(image, forKey: kCIInputImageKey)
        f.setValue(cube.size, forKey: "inputCubeDimension")
        f.setValue(cube.data, forKey: "inputCubeData")
        f.setValue(colorSpace, forKey: "inputColorSpace")
        f.setValue(true, forKey: "inputExtrapolate")
        guard let full = f.outputImage?.cropped(to: image.extent) else { return image }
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
            return LUTInfo(id: "builtin:\(b.rawValue)", name: b.name, detail: b.detail, builtin: true, swatch: [s.0, s.1, s.2])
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
        LUTInfo(id: e.id, name: e.name, detail: "3D LUT・\(e.size)", builtin: false, swatch: e.swatch ?? [0.5, 0.5, 0.5])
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
        let e = Entry(id: id, name: url.deletingPathExtension().lastPathComponent, size: cube.size, swatch: cube.sample(0.55, 0.5, 0.45))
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

/// 撮った写真に LUT を当てて、同じ形式（HEIF など）で書き直す（F15）。撮影情報と向きの情報は引き継ぐ。
/// 当てた画素だけを保存するので、深度・HDR の補助データは引き継がない（色が合わなくなるため）
enum PhotoLUT {
    nonisolated(unsafe) private static let context = CIContext()

    static func apply(_ data: Data, cube: LUTCube, strength: Double) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(src),
              let input = CIImage(data: data, options: [.applyOrientationProperty: false]) else { return nil }
        var props = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
        let space = input.colorSpace ?? LUTApply.colorSpace
        let out = LUTApply.apply(cube, strength: strength, to: input)
        guard let cg = context.createCGImage(out, from: input.extent, format: .RGBA8, colorSpace: space) else { return nil }
        props[kCGImageDestinationLossyCompressionQuality] = 0.92
        let buf = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buf, type, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return buf as Data
    }
}
