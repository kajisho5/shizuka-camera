import Foundation

/// ピンチやなぞりのように続けて届く値を、最後の 1 つだけ当てるための入れ物。
/// 受け取る側（カメラのキュー）が組み直しなどで塞がっているあいだに届いた値を、あとで 1 つずつ順に当てると、
/// 指を止めたあとも古い動きを引きずる。当てる処理は 1 つだけ積み、その時点の最後の値を取り出す
final class LatestValues<Key: Hashable & Sendable, Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Key: Value] = [:]

    /// 新しい値に置き換える。当てる処理をまだ積んでいなければ true（呼んだ側が 1 回だけ積む）
    func put(_ key: Key, _ value: Value) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return values.updateValue(value, forKey: key) == nil
    }

    /// 最後の値を取り出す
    func take(_ key: Key) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        return values.removeValue(forKey: key)
    }
}
