import SwiftUI

/// 横に持ったとき、カメラ画面の小さな部品（記号・数字・短い文字）だけを持ち方に合わせて回す（純正のカメラと同じ）。
/// 画面の並びは縦のまま変えない。回す角度は記録の向き（CameraModel.captureAngle）から決める。
extension EnvironmentValues {
    /// 部品を回す角度（度。時計回りが正）。0 は縦持ち
    @Entry var deviceTurn: Double = 0
}

enum DeviceTurn {
    /// 記録の向き（RotationCoordinator の videoRotationAngleForHorizonLevelCapture、または固定した角度）から、部品を回す角度を出す。
    /// 90（縦持ち）→ 0、0 → +90、180 → −90、270（上下逆さ）→ 180。
    /// 0 は端末の上端を左に倒した持ち方（センサーの向きのまま、ホームボタン側が右）。画面の中身は反時計回りに 90 度傾いて見えるので、
    /// 時計回りに 90 度戻す。LUTPipeline.orientation(rotation: captureAngle − 90) で 0 が .left（反時計回りに 90 度回すと正立）になるのと同じ向き。
    /// 前後同時撮影（F16）はいつも縦で録るので回さない
    static func degrees(captureAngle: Double, dual: Bool) -> Double {
        guard !dual, captureAngle.isFinite else { return 0 }
        var d = (90 - captureAngle).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d <= -180 { d += 360 }
        return (d / 90).rounded() * 90
    }
}

/// 部品を deviceTurn だけ回す。当たり判定と大きさは変えない（回すのは見た目だけ）。読み上げも変えない。
/// 視差効果を減らす設定のときはアニメーションなしで切り替える
struct RotatesWithDevice: ViewModifier {
    /// false のときは回さない（横向きにすると枠からはみ出す長い文字のとき）
    var enabled = true
    @Environment(\.deviceTurn) private var turn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let angle = enabled ? turn : 0
        content
            .rotationEffect(.degrees(angle))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: angle)
    }
}

extension View {
    func rotatesWithDevice(_ enabled: Bool = true) -> some View {
        modifier(RotatesWithDevice(enabled: enabled))
    }
}
