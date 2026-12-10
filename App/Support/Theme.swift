import SwiftUI
import UIKit

/// カメラ画面の色（DESIGN.md）。カメラ画面はシステムの外観にかかわらず暗い。
enum Theme {
    static let ground = Color.black
    static let surf = Color(red: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255)
    static let ink = Color.white
    static let dim = Color(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xA6 / 255)
    static let faint = Color(red: 0x5A / 255, green: 0x5A / 255, blue: 0x5E / 255)
    static let rec = Color(red: 0xFF / 255, green: 0x45 / 255, blue: 0x3A / 255)
    static let warn = Color(red: 0xFF / 255, green: 0xB3 / 255, blue: 0x40 / 255)
    /// プレビューの上に置くカプセルの地（不透明。透明度を下げる設定でも同じ見た目）
    static let pill = Color(red: 0x0E / 255, green: 0x0C / 255, blue: 0x0B / 255)

    /// S-05〜S-08 の補足の文字（secondaryLabel はライトで基準に届かないため独自。design-spec §3）
    static let secondaryText = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xA6 / 255, alpha: 1)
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
