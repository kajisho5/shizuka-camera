import Foundation

/// ロック中のカメラで、画面を閉じられても終えたい仕事（撮った写真・録画を保存し終えるまで）。
/// 拡張では UIApplication の beginBackgroundTask が使えないので、ProcessInfo の performExpiringActivity を使う。
/// 渡したブロックが動いているあいだ、システムはすぐには止めない。時間切れのときは、待っているブロックとは別にもう一度 true で呼ばれる
/// https://developer.apple.com/documentation/foundation/processinfo/performexpiringactivity(withreason:using:)
final class ExpiringWork: Sendable {
    private let finished = DispatchSemaphore(value: 0)

    init(name: String) {
        let finished = finished
        ProcessInfo.processInfo.performExpiringActivity(withReason: name) { expired in
            if expired {
                // 時間切れ：待っているブロックを終わらせる
                finished.signal()
            } else {
                finished.wait()
            }
        }
    }

    /// 仕事を終えた
    func end() {
        finished.signal()
    }
}
