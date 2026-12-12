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
        keepAwake: { UIApplication.shared.isIdleTimerDisabled = $0 }
    )
}
