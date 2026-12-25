import Foundation

/// 画面が初めて読むときに時間のかかるもの（写りと夜の計算のもと）を、起動と同時に別のスレッドで読み始める。
/// 画面を描くところで初めて読むと、その分だけ最初の画面が出るのが遅れる。
/// どちらも static let なので、読み終わる前に画面が読みに来ても、同じものを 1 回だけ作る
enum Warmup {
    /// locked：ロック中の拡張。夜は使わないので読まない（使えるメモリが少ないため）
    static func start(locked: Bool) {
        // 最初の画面は両方を見る（写りのボタンと、撮影方法の一覧）ので、順番にせず並べて読む
        Task.detached(priority: .userInitiated) { _ = LookKernels.shared }
        if !locked { Task.detached(priority: .userInitiated) { _ = NightKernels.shared } }
    }
}
