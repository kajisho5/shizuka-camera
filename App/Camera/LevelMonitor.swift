import CoreMotion
import Observation
import UIKit

/// 水準器（docs/03 §8）。重力の向きから左右の傾きを出す。±0.5 度以内に入ったら水平とし、1.0 度を超えるまで水平のままとする。
///
/// 水平の判定には「入るとき 0.5 度・出るとき 1.0 度」の幅を持たせ、値をならす。
/// ほかのアプリから戻った直後は、最初の値が落ち着くまで水平と判定しない。
/// 境目で水平と水平でないを行き来すると、そのたびに振動が鳴ってしまうため（ビルド 41 までの実機の報告）。
@Observable
final class LevelMonitor {
    /// 傾き（度）。画面を水平に保つには、この角度だけ逆に回す
    private(set) var angle: Double = 0
    /// 画面がほぼ上か下を向いていて、左右の傾きが意味を持たないとき
    private(set) var flat = true
    private(set) var isLevel = false

    private static let enterLevel = 0.5
    private static let leaveLevel = 1.0
    private static let enterFlat = 0.9
    private static let leaveFlat = 0.85
    /// 動き始め（戻った直後を含む）から、水平と判定しない時間
    private static let settle: TimeInterval = 0.6
    /// ならし具合（新しい値をどれだけ混ぜるか）
    private static let smoothing = 0.25

    // 画面（@State の初期値）が描き直しのたびにこの型を作って捨てることがあるので、
    // 作るだけでは何もせず、start() で初めて CMMotionManager と通知を用意する
    @ObservationIgnored private var manager: CMMotionManager?
    @ObservationIgnored private var wanted = false
    /// 動き始めたときのモーションの時刻（秒）。最初の値が来たときに入れる
    @ObservationIgnored private var startedAt: TimeInterval?
    @ObservationIgnored private var base: Double?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        manager?.stopDeviceMotionUpdates()
    }

    func start() {
        wanted = true
        if observers.isEmpty {
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                                object: nil, queue: .main) { [weak self] _ in self?.pause() })
            observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                                object: nil, queue: .main) { [weak self] _ in self?.resume() })
        }
        resume()
    }

    func stop() {
        wanted = false
        pause()
    }

    private func pause() {
        manager?.stopDeviceMotionUpdates()
        base = nil
        set(\.isLevel, false)
    }

    private func resume() {
        guard wanted else { return }
        let manager = self.manager ?? CMMotionManager()
        self.manager = manager
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        startedAt = nil
        base = nil
        set(\.isLevel, false)
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.update(gravity: motion.gravity, at: motion.timestamp)
        }
    }

    /// 値が変わったときだけ書く（変わらないのに画面へ知らせないため）
    private func set<T: Equatable>(_ key: ReferenceWritableKeyPath<LevelMonitor, T>, _ value: T) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }

    private func update(gravity g: CMAcceleration, at time: TimeInterval) {
        set(\.flat, flat ? abs(g.z) > Self.leaveFlat : abs(g.z) > Self.enterFlat)
        // 縦持ちのとき 0 度。横持ちでも一番近い 90 度の向きを基準にする
        let raw = atan2(g.x, -g.y) * 180 / .pi
        var nearest = (raw / 90).rounded() * 90
        // 逆さの縦持ちでは -180 と 180 が行き来するので、180 にそろえる
        if nearest == -180 { nearest = 180 }
        var offset = raw - nearest
        if offset < -180 { offset += 360 }
        if base != nearest {
            // 向きが変わった直後（と動き始め）は、ならさずにそのまま使う
            base = nearest
            angle = offset
        } else {
            angle += (offset - angle) * Self.smoothing
        }
        let start = startedAt ?? time
        startedAt = start
        let settled = time - start >= Self.settle
        let limit = isLevel ? Self.leaveLevel : Self.enterLevel
        set(\.isLevel, settled && !flat && abs(angle) <= limit)
    }
}
