import CoreMotion
import Observation
import UIKit

/// 水準器（docs/03 §8）。重力の向きから左右の傾きを出す。±0.5 度以内に入ったら水平とし、1.0 度を超えるまで水平のままとする。
///
/// 水平の判定には「入るとき 0.5 度・出るとき 1.0 度」の幅を持たせ、値をならす。
/// ほかのアプリから戻った直後は、最初の値が落ち着くまで水平と判定しない。
/// 境目で水平と水平でないを行き来すると、そのたびに振動が鳴ってしまうため（ビルド 41 までの実機の報告）。
///
/// 端末が止まっているか（三脚・置いた状態）も同じモーションから見る（F43 長時間露光・F46 星空・F47 構図のアドバイス）。
/// CMMotionManager はアプリに 1 つだけ作るよう Apple が勧めているので、水準器とまとめて持つ
/// （https://developer.apple.com/documentation/coremotion/cmmotionmanager）。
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

    /// 止まっているとみなす回転の速さ（ラジアン毎秒）と動きの加速度（g）。三脚に載せた端末の揺れより大きく、手持ちの揺れより小さい値
    private static let stillRotation = 0.01
    private static let stillAcceleration = 0.02

    // 作るだけでは何もせず、setLevel・setMotion で初めて CMMotionManager と通知を用意する
    @ObservationIgnored private var manager: CMMotionManager?
    /// 水準器を出す（傾き・水平の判定を画面に出す）
    @ObservationIgnored private var levelWanted = false
    /// 止まっているかを知りたい（水準器を出していなくてもモーションを受ける）
    @ObservationIgnored private var motionWanted = false
    private var wanted: Bool { levelWanted || motionWanted }
    /// 止まり始めたときのモーションの時刻と、最後に受けた時刻（秒）。画面に出さないので観察しない（毎秒 30 回の書き換えで描き直さない）
    @ObservationIgnored private var stillStart: TimeInterval?
    @ObservationIgnored private var lastTime: TimeInterval = 0
    /// 動き始めたときのモーションの時刻（秒）。最初の値が来たときに入れる
    @ObservationIgnored private var startedAt: TimeInterval?
    @ObservationIgnored private var base: Double?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        manager?.stopDeviceMotionUpdates()
    }

    /// 止まり続けている秒数（動いている・モーションを受けていないときは 0）
    var stillSeconds: Double {
        guard let s = stillStart else { return 0 }
        return max(0, lastTime - s)
    }

    /// 水準器を出す・やめる
    func setLevel(_ on: Bool) {
        levelWanted = on
        if !on { set(\.isLevel, false) }
        sync()
    }

    /// 止まっているかを見る・やめる
    func setMotion(_ on: Bool) {
        motionWanted = on
        sync()
    }

    private func sync() {
        guard wanted else {
            pause()
            return
        }
        if observers.isEmpty {
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                                object: nil, queue: .main) { [weak self] _ in self?.pause() })
            observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                                object: nil, queue: .main) { [weak self] _ in self?.resume() })
        }
        resume()
    }

    private func pause() {
        manager?.stopDeviceMotionUpdates()
        base = nil
        stillStart = nil
        set(\.isLevel, false)
    }

    private func resume() {
        guard wanted else { return }
        let manager = self.manager ?? CMMotionManager()
        self.manager = manager
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        startedAt = nil
        base = nil
        stillStart = nil
        set(\.isLevel, false)
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            self.update(gravity: motion.gravity, at: motion.timestamp)
            self.updateStill(motion)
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
        set(\.isLevel, levelWanted && settled && !flat && abs(angle) <= limit)
    }

    /// 回転と動きの加速度がどちらも小さいあいだを「止まっている」とする（1 回でも超えたら数え直す）
    private func updateStill(_ m: CMDeviceMotion) {
        let r = m.rotationRate, a = m.userAcceleration
        let rotation = (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot()
        let accel = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
        lastTime = m.timestamp
        if rotation < Self.stillRotation && accel < Self.stillAcceleration {
            if stillStart == nil { stillStart = m.timestamp }
        } else {
            stillStart = nil
        }
    }
}
