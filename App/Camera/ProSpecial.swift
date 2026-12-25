import Foundation

// プロの追加 F36「特殊なもの」（docs/06 §3.5・design-spec §10）で使う型

/// レンズの伸ばし（アナモルフィック。F36）。プレビューだけを横に伸ばして見せる（記録は伸ばさない）
enum Desqueeze {
    /// 0 はなし
    static let factors: [Double] = [0, 1.33, 1.55, 2.0]

    static func name(_ f: Double) -> String { f <= 0 ? "なし" : String(format: "%.2f×", f) }
}

/// 割り当てるボタン（F36）でできること。どれも記録の経路を変えない（録画中も押せる）
enum AssignAction: String, CaseIterable, Identifiable {
    case none
    case falseColor
    case zebra
    case peaking
    /// ヒストグラム（以前の「明るさの分布」。保存した名前は meter のまま）
    case meter
    case waveform
    case orientationLock
    case grid

    var id: String { rawValue }

    var name: String {
        switch self {
        case .none: return "なし"
        case .falseColor: return "フォルスカラー"
        case .zebra: return "ゼブラ"
        case .peaking: return "フォーカスピーキング"
        case .meter: return "ヒストグラム"
        case .waveform: return "ウェーブフォーム"
        case .orientationLock: return "向きを固定"
        case .grid: return "構図の線"
        }
    }

    /// プレビューの右端のボタンに出す記号（B4。名前は読み上げと長押しの「大きな内容の表示」で確かめられる）
    var symbol: String {
        switch self {
        case .none: return "circle.slash"
        case .falseColor: return "paintpalette"
        case .zebra: return "line.diagonal"
        case .peaking: return "scope"
        case .meter: return "chart.bar.fill"
        case .waveform: return "waveform"
        case .orientationLock: return "lock.rotation"
        case .grid: return "grid"
        }
    }

    /// 記号の下に添える短い名前
    var short: String {
        switch self {
        case .none: return "なし"
        case .falseColor: return "フォルス"
        case .zebra: return "ゼブラ"
        case .peaking: return "ピーキング"
        case .meter: return "ヒスト"
        case .waveform: return "波形"
        case .orientationLock: return "向き"
        case .grid: return "線"
        }
    }
}

/// プリセット（F36）。記録形式と音、手動の値を 1 つの名前で覚える。
/// プリセットから選んだときだけ手動の値も戻す（docs/06 §8.1 の例外。design-spec §10 の 7）
struct ProPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var resolution: String
    var fps: Int
    var ntsc: Bool
    var hdr: Bool
    var log: Bool
    var codec: String
    var proRes: String
    var bitrate: String
    var stabilization: String
    var flicker: String
    var audioFormat: String
    var audioChannels: Int
    var audioRate: Double
    var desqueeze: Double
    var duration: Double?
    var iso: Float?
    var kelvin: Float?
    var tint: Float
    var aperture: Float?

    /// 1 行の中身（「4K 23.98・ProRes 422 HQ・1/48・ISO 400」）
    var summary: String {
        var parts = ["\(resolution) \(VideoSpec.rateText(fps: fps, ntsc: ntsc))"]
        if log {
            parts.append("Log")
        } else if hdr {
            parts.append("HDR")
        }
        let c = VideoCodecChoice(rawValue: codec)
        if c == .prores || log, let k = ProResKind(rawValue: proRes) {
            parts.append("ProRes \(k.name)")
        } else if let c {
            parts.append(c.name)
        }
        if let duration { parts.append(ProStops.shutterText(duration)) }
        if let iso { parts.append("ISO \(Int(iso.rounded()))") }
        if let kelvin { parts.append("\(Int(kelvin.rounded()))K") }
        if let aperture { parts.append(String(format: "F%.1f", aperture)) }
        if desqueeze > 0 { parts.append("デスクイーズ \(Desqueeze.name(desqueeze))") }
        return parts.joined(separator: "・")
    }
}
