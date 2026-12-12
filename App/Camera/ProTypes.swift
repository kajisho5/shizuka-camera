import AVFoundation

// プロ（F21〜F30。docs/06・design-spec §9）で使う型。

/// プロのあいだ使う背面のレンズ（F21）。レンズ 1 本ずつのカメラで撮る（まとめたカメラは手動の操作に対応しない。docs/06 §4.1）
enum CameraLens: String, CaseIterable, Identifiable {
    case ultra
    case wide
    case tele

    var id: String { rawValue }

    var name: String {
        switch self {
        case .ultra: return "超広角"
        case .wide: return "広角"
        case .tele: return "望遠"
        }
    }

    var deviceType: AVCaptureDevice.DeviceType {
        switch self {
        case .ultra: return .builtInUltraWideCamera
        case .wide: return .builtInWideAngleCamera
        case .tele: return .builtInTelephotoCamera
        }
    }

    init?(deviceType: AVCaptureDevice.DeviceType) {
        switch deviceType {
        case .builtInUltraWideCamera: self = .ultra
        case .builtInWideAngleCamera: self = .wide
        case .builtInTelephotoCamera: self = .tele
        default: return nil
        }
    }

    func device() -> AVCaptureDevice? {
        AVCaptureDevice.default(deviceType, for: .video, position: .back)
    }
}

/// レンズと、そのレンズの画面の倍率（まとめたカメラの切り替え点から求めた値。0.5・1・4 など）
struct LensStop: Equatable, Identifiable {
    var lens: CameraLens
    var zoom: Double
    var id: String { lens.rawValue }
}

/// 手動の値（F22〜F24）。nil は自動。アプリを閉じると覚えない（毎回自動から。docs/06 §8.1）
struct ManualValues: Equatable {
    /// シャッター速度（秒）
    var duration: Double?
    var iso: Float?
    /// ピントの位置（0＝近い〜1＝遠い）
    var lensPosition: Float?
    /// 色温度（K）と色かぶり
    var kelvin: Float?
    var tint: Float = 0
    /// 絞り（F 値。F36。絞りを変えられる機種だけ）
    var aperture: Float?

    /// 明るさのどれかを手動にしている（写真の優先度を「速度」にする。docs/06 §4.2）
    var exposureManual: Bool { duration != nil || iso != nil || aperture != nil }
}

/// 手動のときに選べる範囲（いまのレンズとフォーマットの値）
struct ManualRanges: Equatable {
    var minISO: Float = 0
    var maxISO: Float = 0
    /// シャッター速度の範囲（秒）。ビデオでは 1 コマの長さまで
    var minDuration: Double = 0
    var maxDuration: Double = 0
    var minKelvin: Float = 0
    var maxKelvin: Float = 0
    /// 手動の露出（custom）に対応する
    var exposure = false
    /// 位置を決めたピントの固定に対応する
    var focus = false
    /// 値を決めた WB の固定に対応する（色温度の範囲を求められたときだけ true）
    var whiteBalance = false
    /// 選べる絞り（F 値。F36）。絞りを変えられないレンズ・フォーマットでは空
    var apertureStops: [Float] = []
    var minAperture: Float = 0
    var maxAperture: Float = 0
}

/// プロの状態（CaptureEngine から画面へ）
struct ProState: Equatable {
    /// いまのカメラが、プロの構成（レンズ 1 本）で動いている
    var on = false
    /// いま使っているレンズ（前面では nil）
    var lens: CameraLens?
    /// いまのモードで選べるレンズ
    var lenses: [LensStop] = []
    /// いまのレンズで 48MP の写真を撮れる
    var photo48Available = false
    /// カメラが実際に使っている手動の値（範囲に収めたもの）
    var manual = ManualValues()
    var ranges = ManualRanges()
    /// 手動の値を範囲に収められず自動に戻したときの知らせ（画面が 1 回出す）。出すたびに数を増やす
    var note: String?
    var noteCount = 0
    /// RAW（合成なし）を撮れる（F26。いまのレンズで、Bayer の RAW の形式がある）
    var bayerAvailable = false
    /// RAW（合成なし）で撮っている
    var bayer = false
    /// ブラケットで 1 回に撮れる枚数（F27。0 は撮れない）
    var bracketMax = 0
    /// 確認の表示（F25）のコマを受け取れている。つなげない構成では false
    var assistAttached = false
    /// 確認の表示を出したいのに、この構成ではコマを受け取る出力をつなげなかった
    var assistFailed = false
    /// カメラコントロールに値を割り当てられる機種・構成か（F30）
    var controlsSupported = false
    /// カメラコントロールのつまみが全画面で出ている
    var controlsFullscreen = false
    // F33（プロのビデオ）
    /// いまのフォーマットで記録できる形式と ProRes の種類（機種と記録形式で変わる）
    var codecs: [VideoCodecChoice] = []
    var proResKinds: [ProResKind] = []
    /// いま記録に使う形式（ビデオでないときは nil）
    var codec: VideoCodecChoice?
    var proResKind: ProResKind?
    /// ビットレートを変えられる（HEVC・H.264 で、記録の設定が受け付ける）
    var bitrateSettable = false
    /// いま使っているビットレート（nil はカメラの標準）
    var bitrate: BitrateLevel?
    /// いまのフォーマットで選べる手ぶれ補正の強さと、いま使っているもの
    var stabilizations: [StabilizationChoice] = []
    var stabilization: StabilizationChoice?
    /// ちらつき防止で合わせているシャッター速度（秒）。合わせていなければ nil
    var flickerDuration: Double?
    /// 撮る向きを固定している（F33）
    var orientationLocked = false
    /// 音の形式・チャンネル・サンプルレートを変えられる（F35。MovieFileOutput の音の設定が受け付ける）
    var audioSettable = false
}

/// カメラコントロール（側面のボタン）をなぞって変える値（F30）
enum ControlAssignment: String, CaseIterable, Identifiable {
    case none
    case bias
    case iso
    case shutter
    case focus
    case kelvin

    var id: String { rawValue }

    var name: String {
        switch self {
        case .none: return "割り当てない"
        case .bias: return "露出補正"
        case .iso: return "ISO"
        case .shutter: return "シャッター速度"
        case .focus: return "フォーカス"
        case .kelvin: return "WB（色温度）"
        }
    }
}

/// ピントの縁取りの色（F25。設定で選ぶ。白・黄・赤・青、既定は黄。design-spec §9）
enum PeakingColor: String, CaseIterable, Identifiable {
    case white, yellow, red, blue

    var id: String { rawValue }

    var name: String {
        switch self {
        case .white: return "白"
        case .yellow: return "黄"
        case .red: return "赤"
        case .blue: return "青"
        }
    }

    /// 見本の黄は #FFD60A
    var rgb: (Double, Double, Double) {
        switch self {
        case .white: return (1, 1, 1)
        case .yellow: return (1, 0xD6 / 255.0, 0x0A / 255.0)
        case .red: return (1, 0x45 / 255.0, 0x3A / 255.0)
        case .blue: return (0x0A / 255.0, 0x84 / 255.0, 1)
        }
    }
}

/// 音声のレベル（F28。1 チャンネル分、dB）
struct AudioLevel: Equatable {
    var average: Float
    var peak: Float
}

/// Log で録るときの LUT の当て方（F28。design-spec §9。既定は表示だけ）
enum LUTLogMode: String, CaseIterable, Identifiable {
    /// 表示だけ：記録は Log のまま、プレビューだけ LUT の色
    case monitor
    /// 記録にも当てる：SDR（HEVC）で録る（いままでの決まり）
    case record

    var id: String { rawValue }

    var name: String {
        switch self {
        case .monitor: return "表示だけ"
        case .record: return "記録にも当てる"
        }
    }
}

/// ビデオの明るさの表示（F25。設定で選ぶ。既定は波形）
enum VideoMeter: String, CaseIterable, Identifiable {
    case waveform, histogram

    var id: String { rawValue }

    var name: String {
        switch self {
        case .waveform: return "ウェーブフォーム"
        case .histogram: return "ヒストグラム"
        }
    }
}

/// 確認の表示の選び方（F25。CaptureEngine の解析に渡す）
struct AssistOptions: Equatable, Sendable {
    var peaking = false
    var zebra = false
    /// 明るさの分布か波形（どちらか）
    var meter = false
    var waveform = false
    var color: PeakingColor = .yellow
    /// 白とびの縞を出す明るさ（0〜1）
    var zebraLevel: Double = 0.95
    /// 偽色（F34）と、明るさの分布を RGB で出す（F34）
    var falseColor = false
    var rgb = false

    var any: Bool { peaking || zebra || meter || falseColor }
}

/// 手動の値の目盛り（1/3 段ずつ。数字は 1 段ごと。design-spec §9）
enum ProStops {
    /// シャッター速度（秒）。1/3 段ずつ
    static let shutter: [Double] = [
        1.0 / 16000, 1.0 / 12800, 1.0 / 10000, 1.0 / 8000, 1.0 / 6400, 1.0 / 5000, 1.0 / 4000, 1.0 / 3200, 1.0 / 2500,
        1.0 / 2000, 1.0 / 1600, 1.0 / 1250, 1.0 / 1000, 1.0 / 800, 1.0 / 640, 1.0 / 500, 1.0 / 400, 1.0 / 320,
        1.0 / 250, 1.0 / 200, 1.0 / 160, 1.0 / 125, 1.0 / 100, 1.0 / 80, 1.0 / 60, 1.0 / 50, 1.0 / 40,
        1.0 / 30, 1.0 / 25, 1.0 / 20, 1.0 / 15, 1.0 / 13, 1.0 / 10, 1.0 / 8, 1.0 / 6, 1.0 / 5,
        1.0 / 4, 0.3, 0.4, 0.5, 0.6, 0.8, 1, 1.3, 1.6, 2, 2.5, 3.2, 4, 5, 6, 8,
    ]
    /// 数字を出す段（1 段ごと）
    static let shutterMajor: Set<Double> = [
        1.0 / 16000, 1.0 / 8000, 1.0 / 4000, 1.0 / 2000, 1.0 / 1000, 1.0 / 500, 1.0 / 250, 1.0 / 125, 1.0 / 60,
        1.0 / 30, 1.0 / 15, 1.0 / 8, 1.0 / 4, 0.5, 1, 2, 4, 8,
    ]
    static let iso: [Float] = [
        20, 25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, 1000, 1250, 1600,
        2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, 16000, 20000, 25600,
    ]
    static let isoMajor: Set<Float> = [25, 50, 100, 200, 400, 800, 1600, 3200, 6400, 12800, 25600]

    /// 範囲の中の段。端はフォーマットの値そのもの（範囲の外を渡すと例外になるため）
    static func within<T: BinaryFloatingPoint>(_ table: [T], min lo: T, max hi: T, extra: [T] = []) -> [T] {
        guard lo > 0, hi >= lo else { return [] }
        let inside = (table + extra).filter { $0 > lo * 1.02 && $0 < hi / 1.02 }
        let all = Set(inside).sorted()
        return hi > lo ? [lo] + all + [hi] : [lo]
    }

    /// シャッター速度の文字（「1/60」「0.5"」）
    static func shutterText(_ s: Double) -> String {
        guard s.isFinite, s > 0 else { return "—" }
        if s >= 0.3 { return String(format: s == s.rounded() ? "%.0f\"" : "%.1f\"", s) }
        return "1/\(Int((1 / s).rounded()))"
    }

    /// 読み上げ（「60 分の 1 秒」「0.5 秒」）
    static func shutterSpoken(_ s: Double) -> String {
        guard s.isFinite, s > 0 else { return "不明" }
        if s >= 0.3 { return String(format: s == s.rounded() ? "%.0f 秒" : "%.1f 秒", s) }
        return "\(Int((1 / s).rounded())) 分の 1 秒"
    }

    /// 白とびの縞の明るさ（%）。設定で選ぶ
    static let zebraLevels = [90, 95, 100]

    /// WB のプリセット（太陽光・くもり・電球・蛍光灯）。値は一般の目安で、実機で決め直す（docs/06 §3.3【推測】）
    static let wbPresets: [(name: String, kelvin: Float)] = [("太陽光", 5500), ("くもり", 6500), ("電球", 3200), ("蛍光灯", 4000)]
}
