import UIKit

extension HostActions {
    /// アプリ本体での動き
    static let app = HostActions(
        locked: false,
        openURL: { UIApplication.shared.open($0) },
        openSystemSettings: {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        },
        openApp: nil,
        keepAwake: { UIApplication.shared.isIdleTimerDisabled = $0 },
        beginBackgroundWork: { name in
            let work = BackgroundWork(name: name)
            return { work.end() }
        }
    )
}

/// 裏へ回っても終えたい仕事（録画を閉じて写真アプリに入れるまで）。時間切れのときは終えたことにする（そのままだとアプリが止められる）
/// https://developer.apple.com/documentation/uikit/uiapplication/beginbackgroundtask(withname:expirationhandler:)
@MainActor
private final class BackgroundWork {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            self?.end()
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
