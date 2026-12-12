import SwiftUI
import UIKit

/// カメラ画面の色（DESIGN.md）。カメラ画面はシステムの外観にかかわらず暗い。
enum Theme {
    static let ground = Color.black
    static let surf = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    static let ink = Color.white
    /// コントラストを上げる設定では #C7C7CC（design-spec §3）
    static let dim = Color(UIColor { trait in
        trait.accessibilityContrast == .high
            ? UIColor(red: 0xC7 / 255, green: 0xC7 / 255, blue: 0xCC / 255, alpha: 1)
            : UIColor(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xA6 / 255, alpha: 1)
    })
    static let faint = Color(red: 0x5A / 255, green: 0x5A / 255, blue: 0x5E / 255)
    static let rec = Color(red: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255)
    static let warn = Color(red: 0xFF / 255, green: 0xB3 / 255, blue: 0x40 / 255)
    /// プロのアクセント（Pro の LP の --accent #FFB340。数値の帯の「● SILENT」）
    static let proAccent = Color(red: 0xFF / 255, green: 0xB3 / 255, blue: 0x40 / 255)
    /// プレビューの上に置くカプセルの地（不透明。透明度を下げる設定でも同じ見た目）
    static let pill = Color(red: 0x0E / 255, green: 0x0C / 255, blue: 0x0B / 255)

    /// S-05〜S-08 の補足の文字（secondaryLabel はライトで基準に届かないため独自。design-spec §3）
    /// コントラストを上げる設定ではライト #3C3C43・ダーク #C7C7CC（design-spec §3）
    static let secondaryText = Color(UIColor { trait in
        let high = trait.accessibilityContrast == .high
        if trait.userInterfaceStyle == .dark {
            return high ? UIColor(red: 0xC7 / 255, green: 0xC7 / 255, blue: 0xCC / 255, alpha: 1)
                        : UIColor(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xA6 / 255, alpha: 1)
        }
        return high ? UIColor(red: 0x3C / 255, green: 0x3C / 255, blue: 0x43 / 255, alpha: 1)
                    : UIColor(red: 0x6C / 255, green: 0x6C / 255, blue: 0x70 / 255, alpha: 1)
    })
}

extension Double {
    /// 倍率の表示（0.5、1、2）。整数なら小数点を付けない
    var zoomLabel: String {
        let r = (self * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
    }
}

/// カメラ画面のボタン・カプセル・帯の地（Liquid Glass。design-spec §3 の CamPill）。
/// 白く塗る選択中の状態は fill に色を渡す（ガラスにしない。黒い文字の読みやすさを保つ）。
/// 透明度を下げる設定では不透明の地、コントラストを上げる設定では不透明の黒にする（design-spec §3）。
private struct CamGlass<S: Shape>: ViewModifier {
    let shape: S
    let fill: Color?
    let fallback: Color
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if let fill {
            content.background(shape.fill(fill))
        } else if contrast == .increased {
            content.background(shape.fill(Color.black))
        } else if reduceTransparency {
            content.background(shape.fill(fallback))
        } else {
            // 明るい被写体の上でも白い文字が読めるように、暗い色を少し差す
            content.glassEffect(.regular.tint(Color.black.opacity(0.3)).interactive(interactive), in: shape)
        }
    }
}

/// 数値の帯の地。ふだんは黒 85%（Theme.dim の文字が 4.5:1 を保てる濃さ。U3）、透明度を下げる・コントラストを上げる設定では不透明の黒（D3）
private struct NumbersBandBackground: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let opaque = reduceTransparency || contrast == .increased
        content.background(Capsule().fill(Color.black.opacity(opaque ? 1 : 0.85)))
    }
}

extension View {
    /// 数値の帯の地（D3）
    func numbersBandBackground() -> some View {
        modifier(NumbersBandBackground())
    }

    /// カメラ画面の Liquid Glass の地。fill を渡すとその色で塗る（選択中の白など）
    func camGlass<S: Shape>(_ shape: S, fill: Color? = nil, fallback: Color = Theme.pill, interactive: Bool = false) -> some View {
        modifier(CamGlass(shape: shape, fill: fill, fallback: fallback, interactive: interactive))
    }
}
