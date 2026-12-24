import Foundation

extension CameraModel {
    /// 「音楽を止めずに録画」（F50）を切り替えたとき。
    /// マイクを選んでいる（アプリが音声の設定を受け持つ）ビデオでは、音声の設定をし直してからカメラを組み直す
    /// （内蔵（自動）・音声なしはカメラのセッションの configuresApplicationAudioSessionToMixWithOthers で効く）
    func mixAudioChanged() {
        let mic = currentMic
        if settings.mode == .video, MicRouter.needsManualSession(mic), let msg = MicRouter.apply(mic, mix: settings.mixAudio) {
            show(notice: msg)
        }
        applyConfig()
    }

    /// 「風の音を減らす」（F52）を切り替えたとき。前後同時撮影は動いたまま入力に当て、ふつうのカメラは組み直す
    func windNoiseChanged() {
        madeDual?.setWindNoise(settings.windNoise && MicRouter.isBuiltIn(currentMic))
        applyConfig()
    }
}
