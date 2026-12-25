import Foundation

/// アプリ本体とロック中の拡張（F10）で振る舞いが変わる操作。
/// 拡張では UIApplication が使えず、URL や設定アプリはロックを外してアプリを開いてからでないと開けない。
struct HostActions {
    /// ロック中の拡張の中で動いているか
    var locked: Bool
    /// QR の URL を開く
    var openURL: @MainActor (URL) -> Void
    /// 設定アプリ（このアプリの許可の画面）を開く
    var openSystemSettings: @MainActor () -> Void
    /// ロック中の拡張から、ロックを外してアプリを開く（アプリ本体では nil）。
    /// 引数はアプリで続けてする事（LockedRequest）
    var openApp: (@MainActor (LockedRequest) -> Void)?
    /// 録画・タイムラプス・タイマーのあいだ、画面が自動で消えないようにする（消えると録画が止まるため）。
    /// 拡張では UIApplication が使えないので何もしない
    var keepAwake: @MainActor (Bool) -> Void = { _ in }
    /// 録画の保存が終わるまで、アプリが裏へ回っても少しのあいだ動き続けられるようにする（UIApplication の beginBackgroundTask）。
    /// 返したものを呼ぶと終える。拡張では UIApplication が使えないので、別の仕組みで同じことをする（Capture の ExpiringWork）
    var beginBackgroundWork: @MainActor (String) -> @MainActor () -> Void = { _ in {} }
}

/// ロック中の拡張からアプリを開くときに、アプリで続けてする事（NSUserActivity の userInfo で渡す）
enum LockedRequest: String {
    /// 設定画面（S-07）を出す
    case settings
    /// ビューア（S-06）を出す
    case viewer
    /// 設定アプリ（このアプリの許可）を開く
    case systemSettings

    static let key = "request"
    static let urlKey = "url"
}
