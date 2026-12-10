import AVFoundation

/// 撮影のモード（Phase 2 は写真とビデオ。書類などは後のフェーズで足す）
enum CaptureMode: String {
    case photo
    case video
}

/// 写真の解像度（F3）。背面カメラで、機種が対応するときだけ選べる。
enum PhotoResolution: Int, CaseIterable, Identifiable {
    case mp24 = 24
    case mp48 = 48

    var id: Int { rawValue }

    /// 機種の実フォーマットから探す寸法（docs/03 §3）
    var dimensions: CMVideoDimensions {
        switch self {
        case .mp24: return CMVideoDimensions(width: 5712, height: 4284)
        case .mp48: return CMVideoDimensions(width: 8064, height: 6048)
        }
    }

    var label: String { "HEIF \(rawValue)MP" }
}

/// ビデオの解像度（F2）
enum VideoResolution: String, CaseIterable, Identifiable {
    case uhd = "4K"
    case hd = "1080p"

    var id: String { rawValue }

    var width: Int32 { self == .uhd ? 3840 : 1920 }
    var height: Int32 { self == .uhd ? 2160 : 1080 }
}

/// ビデオの記録形式：解像度・フレームレート・色（SDR／HDR）
struct VideoSpec: Hashable {
    var resolution: VideoResolution
    var fps: Int
    var hdr: Bool

    /// 記録形式のボタンの文字（例「4K 60 HDR」「1080p 30」）
    var label: String { "\(resolution.rawValue) \(fps)" + (hdr ? " HDR" : "") }

    /// 選べるフレームレート（F2 は 60fps まで。120fps 以上はスロー（後のフェーズ））
    static let frameRates = [24, 30, 60]
}

/// カメラに頼む構成。画面の設定から作り、CaptureEngine がこれに合わせてセッションを組む。
struct CaptureConfig: Equatable {
    var mode: CaptureMode
    var front: Bool
    var photoResolution: PhotoResolution
    var video: VideoSpec
}
