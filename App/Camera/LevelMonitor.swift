import CoreMotion
import Observation
import UIKit

/// 水準器（docs/03 §8）。重力の向きから左右の傾きを出す。±0.5 度以内を水平とする。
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

    private let manager = CMMotionManager()
    private var wanted = false
    private var startedAt = Date.distantPast
    private var base: Double?
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                            object: nil, queue: .main) { [weak self] _ in self?.pause() })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                            object: nil, queue: .main) { [weak self] _ in self?.resume() })
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        manager.stopDeviceMotionUpdates()
    }

    func start() {
        wanted = true
        resume()
    }

    func stop() {
        wanted = false
        pause()
    }

    private func pause() {
        manager.stopDeviceMotionUpdates()
        base = nil
        isLevel = false
    }

    private func resume() {
        guard wanted, manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        startedAt = Date()
        base = nil
        isLevel = false
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            self.update(gravity: g)
        }
    }

    private func update(gravity g: CMAcceleration) {
        flat = flat ? abs(g.z) > Self.leaveFlat : abs(g.z) > Self.enterFlat
        // 縦持ちのとき 0 度。横持ちでも一番近い 90 度の向きを基準にする
        let raw = atan2(g.x, -g.y) * 180 / .pi
        let nearest = (raw / 90).rounded() * 90
        if base != nearest {
            // 向きが変わった直後（と動き始め）は、ならさずにそのまま使う
            base = nearest
            angle = raw - nearest
        } else {
            angle += ((raw - nearest) - angle) * Self.smoothing
        }
        let settled = Date().timeIntervalSince(startedAt) >= Self.settle
        let limit = isLevel ? Self.leaveLevel : Self.enterLevel
        isLevel = settled && !flat && abs(angle) <= limit
    }
}
