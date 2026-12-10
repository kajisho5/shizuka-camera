import CoreMotion
import Observation

/// 水準器（docs/03 §8）。重力の向きから左右の傾きを出す。±0.5 度以内を水平とする。
@Observable
final class LevelMonitor {
    /// 傾き（度）。画面を水平に保つには、この角度だけ逆に回す
    private(set) var angle: Double = 0
    /// 画面がほぼ上か下を向いていて、左右の傾きが意味を持たないとき
    private(set) var flat = true
    var isLevel: Bool { !flat && abs(angle) <= 0.5 }

    private let manager = CMMotionManager()

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            self.flat = abs(g.z) > 0.9
            // 縦持ちのとき 0 度。横持ちでも一番近い 90 度の向きを基準にする
            var deg = atan2(g.x, -g.y) * 180 / .pi
            let base = (deg / 90).rounded() * 90
            deg -= base
            self.angle = deg
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }
}
