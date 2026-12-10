import Foundation
import Observation

/// 保持する設定と前回の状態（docs/01 §7、F6）。UserDefaults に保存し、次回起動で戻す。
@Observable
final class AppSettings {
    private enum Key {
        static let onboarded = "settings.onboarded"
        static let grid = "settings.grid"
        static let level = "settings.level"
        static let haptic = "settings.haptic"
        static let dim = "settings.dim"
        static let timer = "camera.timer"
        static let torch = "camera.torch"
        static let front = "camera.front"
        static let zoom = "camera.zoom"
    }

    private let defaults: UserDefaults

    /// 初回案内（S-08）を見て「続ける」を押したか
    var onboarded: Bool { didSet { defaults.set(onboarded, forKey: Key.onboarded) } }
    var grid: Bool { didSet { defaults.set(grid, forKey: Key.grid) } }
    var level: Bool { didSet { defaults.set(level, forKey: Key.level) } }
    /// 撮れたときの合図：振動
    var haptic: Bool { didSet { defaults.set(haptic, forKey: Key.haptic) } }
    /// 撮れたときの合図：画面を一瞬暗くする
    var dim: Bool { didSet { defaults.set(dim, forKey: Key.dim) } }
    /// セルフタイマーの秒数（0＝オフ、3、10）
    var timer: Int { didSet { defaults.set(timer, forKey: Key.timer) } }
    var torch: Bool { didSet { defaults.set(torch, forKey: Key.torch) } }
    var front: Bool { didSet { defaults.set(front, forKey: Key.front) } }
    /// 画面に出す倍率（0.5、1、2 など）
    var zoom: Double { didSet { defaults.set(zoom, forKey: Key.zoom) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.onboarded: false, Key.grid: true, Key.level: true, Key.haptic: true, Key.dim: true,
            Key.timer: 0, Key.torch: false, Key.front: false, Key.zoom: 1.0,
        ])
        onboarded = defaults.bool(forKey: Key.onboarded)
        grid = defaults.bool(forKey: Key.grid)
        level = defaults.bool(forKey: Key.level)
        haptic = defaults.bool(forKey: Key.haptic)
        dim = defaults.bool(forKey: Key.dim)
        let t = defaults.integer(forKey: Key.timer)
        timer = [0, 3, 10].contains(t) ? t : 0
        torch = defaults.bool(forKey: Key.torch)
        front = defaults.bool(forKey: Key.front)
        zoom = defaults.double(forKey: Key.zoom)
    }

    /// タイマーを オフ → 3 秒 → 10 秒 → オフ の順に進める
    func nextTimer() {
        switch timer {
        case 0: timer = 3
        case 3: timer = 10
        default: timer = 0
        }
    }
}
