import SwiftUI

/// プロの切り替え（F21。案 A：プレビューの左上）。オフはガラス、オンは白地に黒（design-spec §9）
struct ProToggle: View {
    let on: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Text("プロ")
                .font(.footnote.weight(.bold))
                .foregroundStyle(on ? Color.black : Theme.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .camGlass(Capsule(), fill: on ? Theme.ink : nil, interactive: true)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("プロ")
        .accessibilityValue(on ? "オン" : "オフ")
        .accessibilityHint(on ? "おまかせに戻します" : "明るさ・ピント・色を自分で決められるようにします")
    }
}

/// プロの数値の帯の 1 つの値（見出し Caption 2、値は桁のそろう数字。design-spec §9）
struct ProValueCell: View {
    let title: String
    let value: String
    /// 手動の値（白地に黒）
    let manual: Bool
    /// 操作の帯を開いている（外側に白い輪）
    let open: Bool
    /// 読み上げの値（「ISO 400、手動」の形にする）
    let spoken: String
    let action: (() -> Void)?

    var body: some View {
        let label = VStack(spacing: 0) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(manual ? Color.black.opacity(0.7) : Theme.dim)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(manual ? Color.black : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(RoundedRectangle(cornerRadius: 10).fill(manual ? Theme.ink : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink, lineWidth: open ? 2 : 0).padding(-2))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        Group {
            if let action {
                Button(action: action) { label }
                    .buttonStyle(.plain)
                    .accessibilityHint("操作の帯を開きます")
            } else {
                label
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(spoken + (manual ? "、手動" : "、自動"))
        .accessibilityAddTraits(open ? .isSelected : [])
    }
}

/// プロの操作の帯・表示の帯（同時に 1 つ。LUT・写りの帯とも同時に開かない。design-spec §9）
enum ProPanel: String, Identifiable {
    case iso, shutter, wb, ev, focus, view
    var id: String { rawValue }
}

/// プロの数値の帯（F21。プレビューの上端）。左端にプロの切り替え、ISO・SS・WB・EV・ピントの値、右端に「表示」
struct ProTopBand: View {
    let reading: ExposureReading?
    let manual: ManualValues
    /// ビデオのときのフレームレート（シャッター角度を出す。F28）。写真は nil
    let fps: Int?
    let showsToggle: Bool
    let open: ProPanel?
    let toggle: () -> Void
    /// 値を押したとき。nil なら押せない
    let select: ((ProPanel) -> Void)?

    var body: some View {
        HStack(spacing: 2) {
            if showsToggle {
                ProToggle(on: true, toggle: toggle)
                    .padding(.trailing, 2)
            }
            ProValueCell(title: "ISO", value: isoText, manual: manual.iso != nil, open: open == .iso,
                         spoken: isoText, action: select.map { s in { s(.iso) } })
            ProValueCell(title: "SS", value: shutterText, manual: manual.duration != nil, open: open == .shutter,
                         spoken: shutterSpoken, action: select.map { s in { s(.shutter) } })
            ProValueCell(title: "WB", value: kelvinText, manual: manual.kelvin != nil, open: open == .wb,
                         spoken: kelvinText.replacingOccurrences(of: "K", with: " ケルビン"), action: select.map { s in { s(.wb) } })
            ProValueCell(title: "EV", value: evText, manual: false, open: open == .ev,
                         spoken: evSpoken, action: select.map { s in { s(.ev) } })
            ProValueCell(title: "ピント", value: focusText, manual: manual.lensPosition != nil, open: open == .focus,
                         spoken: focusText, action: select.map { s in { s(.focus) } })
            if let select {
                Button {
                    select(.view)
                } label: {
                    Text("表示")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(open == .view ? Color.black : Theme.ink)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 30)
                        .background(Capsule().fill(open == .view ? Theme.ink : Theme.surf))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("表示")
                .accessibilityHint("確認の表示と構図の線を選ぶ帯を開きます")
                .accessibilityAddTraits(open == .view ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .camGlass(Capsule())
        .padding(.horizontal, 12)
    }

    private var isoText: String {
        if let v = manual.iso { return "\(Int(v.rounded()))" }
        return reading?.isoText ?? "—"
    }

    private var duration: Double? { manual.duration ?? reading?.duration }

    private var shutterText: String {
        guard let d = duration else { return "—" }
        return ProStops.shutterText(d)
    }

    private var shutterSpoken: String {
        guard let d = duration else { return "不明" }
        var s = ProStops.shutterSpoken(d)
        if let a = ProTopBand.shutterAngle(duration: d, fps: fps) { s += "、シャッター角度 \(a) 度" }
        return s
    }

    /// シャッター角度（度）＝ 360 × フレームレート × 露出時間（F28）。ビデオのときだけ
    static func shutterAngle(duration: Double, fps: Int?) -> Int? {
        guard let fps, duration.isFinite, duration > 0 else { return nil }
        return Int((360 * Double(fps) * duration).rounded())
    }

    private var kelvinText: String {
        if let k = manual.kelvin { return "\(Int((k / 100).rounded()) * 100)K" }
        return reading?.kelvinText ?? "—"
    }

    /// 手動の明るさのあいだは、測った明るさとのずれ（露出計。F22）。自動のあいだは露出補正
    private var evText: String {
        guard let r = reading else { return "—" }
        let v = manual.exposureManual ? r.offset : r.bias
        let x = (Double(v) * 10).rounded() / 10
        return x == 0 ? "±0.0" : String(format: "%+.1f", x)
    }

    private var evSpoken: String {
        (manual.exposureManual ? "測った明るさとのずれ " : "露出補正 ") + evText
    }

    private var focusText: String {
        guard let p = manual.lensPosition else { return "自動" }
        return "\(Int((p * 100).rounded()))"
    }
}
