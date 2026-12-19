import Foundation
import os

/// 利用者には見せない、システムのエラーの記録（Console.app・sysdiagnose で読む）。
/// 画面の知らせには短い日本語だけを出し、システムが返した文（英語のことがある）はここに残す
enum AppLog {
    private static let logger = Logger(subsystem: "com.seventhwell.ShizukaCamera", category: "app")

    /// what は何をしようとしたか（例「録画を閉じる」）
    static func error(_ what: String, _ error: Error?) {
        let text = error.map { "\($0.localizedDescription) [\(String(describing: $0))]" } ?? "(エラーなし)"
        logger.error("\(what, privacy: .public): \(text, privacy: .public)")
    }

    static func note(_ text: String) {
        logger.notice("\(text, privacy: .public)")
    }
}
