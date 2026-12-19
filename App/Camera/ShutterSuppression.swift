import AVFoundation

extension ShutterSound {
    /// 海外モデルの正式な消音（F54。iOS 18）。出力が「消してよい」と答えるときだけ、この 1 回の撮影の設定に消音の指定を付ける。
    /// 対応しない出力（日本のモデル。Phase 0 の T1b）で付けると capturePhoto が例外で止まる（Apple の説明）ので、必ず見てから付ける。
    /// いままでの方式（suppress：撮る直前にシステムの音を破棄する）はこれとは別に続ける。日本のモデルでは何も変わらない。
    /// https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isshuttersoundsuppressionsupported
    /// https://developer.apple.com/documentation/avfoundation/avcapturephotosettings/isshuttersoundsuppressionenabled
    static func requestOfficialSuppression(_ settings: AVCapturePhotoSettings, output: AVCapturePhotoOutput) {
        guard output.isShutterSoundSuppressionSupported else { return }
        settings.isShutterSoundSuppressionEnabled = true
    }
}
