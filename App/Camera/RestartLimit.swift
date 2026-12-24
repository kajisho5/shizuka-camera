import Foundation

/// カメラがエラーで止まったときに、自分で動かし直す回数の上限（続けて 3 回まで）。
/// 動かし直しに失敗しても同じエラーの知らせが来る（Apple の説明）ので、数えないと「動かす → 失敗 → 動かす」を止めどなく繰り返す。
/// 前の動かし直しから 10 秒より長くたっていれば、数え直す。カメラのセッションと同じキューの上だけで使う
/// https://developer.apple.com/documentation/avfoundation/avcapturesession/startrunning()
struct RestartLimit {
    private static let limit = 3
    private static let window = 10.0
    private var count = 0
    private var last = -Double.infinity

    /// まだ動かし直してよいか。true なら 1 回と数える
    mutating func allow() -> Bool {
        if ProcessInfo.processInfo.systemUptime - last > Self.window { count = 0 }
        guard count < Self.limit else { return false }
        count += 1
        return true
    }

    /// 動かし直しが終わった（動いても、失敗しても）。失敗するまで長く待たされることがあるので、終わった時刻から数える
    mutating func done() {
        last = ProcessInfo.processInfo.systemUptime
    }
}
