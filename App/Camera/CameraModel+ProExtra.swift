import Foundation

// プロの追加（F33〜F36。docs/06 §3.5・design-spec §10）の、カメラ画面の状態と操作
extension CameraModel {
    // MARK: - F33 撮影の基本

    /// タイムラプスの間隔と長さをカメラに渡す（次に撮り始めるときに使う）
    func pushTimelapse() {
        engine.setTimelapse(interval: settings.timelapseInterval, length: settings.timelapseLength)
    }

    /// タイムラプスを撮っている
    var timelapseOn: Bool { settings.mode == .video && settings.videoKind == .timelapse && !host.locked }

    /// タイムラプスのできあがりの長さ（秒）
    var timelapseVideoSeconds: Double { Double(timelapseFrames) / Double(VideoSpec.timelapseFps) }

    /// 撮る長さを決めているとき、終わるまでの残り（秒）
    var timelapseRemaining: Double? {
        guard settings.timelapseLength > 0, let start = recordStart else { return nil }
        return max(0, settings.timelapseLength - Date().timeIntervalSince(start))
    }

    /// 撮る向きを固定する・外す（F33。プロのあいだ）
    func setOrientationLock(_ on: Bool) {
        guard proActive else { return }
        engine.setOrientationLock(on)
        show(notice: on ? "撮る向きを固定しました" : "撮る向きの固定を外しました", seconds: 2)
    }

    /// 録画中に画面を暗くする（F33）
    func dimScreen() {
        guard cam.recording else { return }
        screenDimmed = true
    }

    // MARK: - F34 確認の道具

    /// ピント送り（F34）：覚えた位置へ、決めた時間で移す
    func rackFocus(slot: Int) {
        guard slot < settings.rackPositions.count, let p = settings.rackPositions[slot] else { return }
        engine.rackFocus(to: p, duration: settings.rackDuration)
    }

    /// ピント送りの位置に、今のピントを覚える
    func storeRack(slot: Int) {
        guard slot < settings.rackPositions.count else { return }
        guard let p = cam.pro.manual.lensPosition ?? exposure?.lensPosition else {
            show(notice: "ピントの位置を読めませんでした", seconds: 2)
            return
        }
        settings.rackPositions[slot] = p
        show(notice: "位置 \(slot + 1) に \(String(format: "%.2f", p)) を覚えました", seconds: 2)
    }
}
