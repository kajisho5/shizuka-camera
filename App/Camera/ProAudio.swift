import AVFoundation

// プロの追加 F35「音と記録の情報」（docs/06 §3.5・design-spec §10）で使う型

/// 音の形式（F35）。MovieFileOutput の音の設定で使う
enum AudioFormatChoice: String, CaseIterable, Identifiable {
    case aac
    case pcm

    var id: String { rawValue }

    var name: String {
        switch self {
        case .aac: return "AAC"
        case .pcm: return "リニア PCM"
        }
    }
}

/// 音のチャンネル（F35）。デュアルモノと 4ch は作っていない（docs/03 の F35）
enum AudioChannelsChoice: Int, CaseIterable, Identifiable {
    case mono = 1
    case stereo = 2

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .mono: return "モノ"
        case .stereo: return "ステレオ"
        }
    }
}

/// 音の記録の設定（F35。プロのふつうのビデオで MovieFileOutput に渡す）
struct AudioRecordSettings: Equatable, Sendable {
    var format: AudioFormatChoice = .aac
    var channels = 2
    var sampleRate: Double = 48000

    static let sampleRates: [Double] = [44100, 48000]

    static func rateText(_ r: Double) -> String { r == 44100 ? "44.1kHz" : "48kHz" }
}

/// 音のメーター（F35）
enum AudioMeterKind: String, CaseIterable, Identifiable {
    case vu
    case ppm

    var id: String { rawValue }
    var name: String { self == .vu ? "VU" : "PPM" }
}

/// タイムコード（F35）：通し（録っているあいだだけ進む）か時刻
enum TimecodeMode: String, CaseIterable, Identifiable {
    case run
    case timeOfDay

    var id: String { rawValue }
    var name: String { self == .run ? "通し" : "時刻" }

    /// 「01:02:10:00」。seconds は通しの秒・時刻（0 時からの秒）、fps はコマの数え方（23.98 は 24 で数える）
    static func text(seconds: Double, fps: Int) -> String {
        let f = max(1, fps)
        let total = max(0, Int((seconds * Double(f)).rounded(.down)))
        let fr = total % f
        let s = total / f
        return String(format: "%02d:%02d:%02d:%02d", s / 3600 % 24, s / 60 % 60, s % 60, fr)
    }

    /// 0 時からの秒（時刻の TC）
    static func secondsOfDay(_ date: Date) -> Double {
        let c = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        return Double((c.hour ?? 0) * 3600 + (c.minute ?? 0) * 60 + (c.second ?? 0)) + Double(c.nanosecond ?? 0) / 1e9
    }
}

/// ビデオのファイル名の付け方（F35）
enum FileNaming: String, CaseIterable, Identifiable {
    case date
    case slate

    var id: String { rawValue }

    var name: String {
        switch self {
        case .date: return "日付と時刻"
        case .slate: return "リール・シーン・テイク"
        }
    }
}

/// ビデオの保存先（F35。外部ストレージは F29 の記録先で選ぶ）
enum VideoDestination: String, CaseIterable, Identifiable {
    case photos
    case files

    var id: String { rawValue }

    var name: String {
        switch self {
        case .photos: return "写真アプリ"
        case .files: return "ファイルアプリ"
        }
    }
}

/// スレート（F35）。次に録るテイクの情報
struct Slate: Codable, Equatable {
    var title = ""
    var camera = "A"
    var reel = "001"
    var scene = "1"
    var take = 1
    var note = ""

    /// 「A001_S1_T01」（ファイル名に使える文字だけ）
    var fileStem: String {
        func clean(_ s: String) -> String {
            let t = s.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
            return t.isEmpty ? "X" : t
        }
        return "\(clean(camera))\(clean(reel))_S\(clean(scene))_T" + String(format: "%02d", take)
    }

    /// 記録に入れる説明の文
    var summary: String {
        var parts: [String] = []
        if !title.isEmpty { parts.append("作品 \(title)") }
        parts.append("カメラ \(camera)・リール \(reel)・シーン \(scene)・テイク \(take)")
        if !note.isEmpty { parts.append(note) }
        return parts.joined(separator: "\n")
    }
}

/// 直前に録ったテイク（S-03-slate の上）
struct TakeRecord: Equatable {
    var name: String
    var seconds: Double
    var fileName: String
    /// 写真アプリに入れたときの識別子（良いテイクの印に使う）。ファイルアプリ・外部に保存したときは nil
    var assetID: String?
    var good = false
}
