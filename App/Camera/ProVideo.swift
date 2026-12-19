import AVFoundation

// プロの追加 F33「撮影の基本」（docs/06 §3.5・design-spec §10）で使う型。

/// ビデオの形式（F33。プロだけ。おまかせは HEVC、Log は ProRes）
enum VideoCodecChoice: String, CaseIterable, Identifiable {
    case hevc
    case h264
    case prores

    var id: String { rawValue }

    var name: String {
        switch self {
        case .hevc: return "HEVC"
        case .h264: return "H.264"
        case .prores: return "ProRes"
        }
    }
}

/// ProRes の種類（F33）。機種と記録形式が記録できるものだけ出す（MovieFileOutput の availableVideoCodecTypes）
enum ProResKind: String, CaseIterable, Identifiable {
    case hq
    case standard
    case lt
    case proxy

    var id: String { rawValue }

    var name: String {
        switch self {
        case .hq: return "422 HQ"
        case .standard: return "422"
        case .lt: return "422 LT"
        case .proxy: return "Proxy"
        }
    }

    var codec: AVVideoCodecType {
        switch self {
        case .hq: return .proRes422HQ
        case .standard: return .proRes422
        case .lt: return .proRes422LT
        case .proxy: return .proRes422Proxy
        }
    }

    /// 見積もりに使う 1 画素 1 コマあたりのビット数（422 HQ を 3.2 とした目安。Apple の公表値の比から）【推測】
    var bitsPerPixel: Double {
        switch self {
        case .hq: return 3.2
        case .standard: return 2.1
        case .lt: return 1.5
        case .proxy: return 0.66
        }
    }
}

/// HEVC・H.264 のビットレート（F33）。1 画素 1 コマあたりのビット数で決める（解像度とフレームレートで変わる）。
/// 値は見本の目安（高：4K 24 で 1 分 約 0.6 GB）。実機で決め直す（design-spec §10 の 8）【推測】
enum BitrateLevel: String, CaseIterable, Identifiable {
    case max
    case high
    case medium
    case low

    var id: String { rawValue }

    var name: String {
        switch self {
        case .max: return "最大"
        case .high: return "高"
        case .medium: return "中"
        case .low: return "低"
        }
    }

    var bitsPerPixel: Double {
        switch self {
        case .max: return 0.8
        case .high: return 0.4
        case .medium: return 0.2
        case .low: return 0.1
        }
    }

    /// 1 秒あたりのビット数
    func bitsPerSecond(width: Int32, height: Int32, rate: Double) -> Int {
        Int(Double(width) * Double(height) * rate * bitsPerPixel)
    }
}

/// 手ぶれ補正の強さ（F33。プロのビデオ）。フォーマットが対応する方式だけ出す
enum StabilizationChoice: String, CaseIterable, Identifiable {
    case off
    case standard
    case cinematic
    case strongest

    var id: String { rawValue }

    var name: String {
        switch self {
        case .off: return "オフ"
        case .standard: return "標準"
        case .cinematic: return "シネマティック"
        case .strongest: return "最強"
        }
    }

    /// 使う方式（前から順に、フォーマットが対応する最初のもの）
    var modes: [AVCaptureVideoStabilizationMode] {
        switch self {
        case .off: return [.off]
        case .standard: return [.standard]
        case .cinematic: return [.cinematic]
        case .strongest: return [.cinematicExtendedEnhanced, .cinematicExtended]
        }
    }

    /// このフォーマットで使える方式（無ければ nil）
    func mode(in format: AVCaptureDevice.Format) -> AVCaptureVideoStabilizationMode? {
        modes.first { format.isVideoStabilizationModeSupported($0) }
    }
}

/// ちらつき防止（F33）。蛍光灯・LED の明滅（電源の周波数の 2 倍）の周期の倍数にシャッター速度を合わせる
enum FlickerChoice: String, CaseIterable, Identifiable {
    case off
    case hz50
    case hz60

    var id: String { rawValue }

    var name: String {
        switch self {
        case .off: return "オフ"
        case .hz50: return "50Hz"
        case .hz60: return "60Hz"
        }
    }

    /// 1 コマの長さ（秒）に収まる、明滅の周期のいちばん長い倍数（秒）。1 周期も収まらなければ nil
    func duration(frame: Double) -> Double? {
        let hz: Double
        switch self {
        case .off: return nil
        case .hz50: hz = 50
        case .hz60: hz = 60
        }
        let unit = 1 / (2 * hz)
        let k = (frame / unit + 1e-6).rounded(.down)
        return k >= 1 ? k * unit : nil
    }
}

/// タイムラプス（F33）の間隔と長さ
enum Timelapse {
    /// 1 コマの間隔（秒）。2 秒〜10 分
    static let intervals: [Double] = [2, 3, 5, 10, 15, 30, 60, 120, 300, 600]
    /// 撮る長さ（秒）。0 は止めるまで
    static let lengths: [Double] = [0, 600, 1800, 3600, 7200]

    /// 「2 秒ごと」「5 分ごと」
    static func intervalText(_ s: Double) -> String {
        s >= 60 ? "\(Int(s / 60)) 分ごと" : "\(Int(s)) 秒ごと"
    }

    /// 「止めるまで」「10 分」「1 時間」
    static func lengthText(_ s: Double) -> String {
        if s <= 0 { return "止めるまで" }
        return s >= 3600 ? "\(Int(s / 3600)) 時間" : "\(Int(s / 60)) 分"
    }

    /// 「0:12」の形（分:秒）
    static func clock(_ seconds: Double) -> String {
        let t = max(0, Int(seconds.rounded(.down)))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// ピント送り（F34）の移す時間
enum RackFocus {
    static let durations: [Double] = [0.5, 1, 2, 4]

    static func durationText(_ d: Double) -> String {
        d < 1 ? "0.5 秒" : "\(Int(d)) 秒"
    }
}
