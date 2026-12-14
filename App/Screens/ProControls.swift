import SwiftUI

/// プロの切り替え（F21。案 A：プレビューの左上）。オフはガラス、オンは白地に黒（design-spec §9）
struct ProToggle: View {
    let on: Bool
    /// 長押しのメニューの「全部を自動に」（プロのあいだ、手動の値が 1 つでもあるときだけ。B4）。nil なら出さない
    var autoAll: (() -> Void)? = nil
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
        .accessibilityShowsLargeContentViewer { Text(on ? "プロ オン" : "プロ オフ") }
        .contextMenu {
            if let autoAll {
                Button("全部を自動に", systemImage: "arrow.uturn.backward") { autoAll() }
            }
        }
        .accessibilityActions {
            if let autoAll {
                Button("全部を自動に") { autoAll() }
            }
        }
    }
}

/// プロの数値の帯の 1 つの値（1 行の等幅の文字。「ISO 400」「f/1.78」。Pro の LP のファインダーの上の行と同じ）
struct ProValueCell: View {
    /// 読み上げの名前（「シャッター速度」など）
    let title: String
    /// 画面の文字（見出しを含めた 1 行）
    let value: String
    /// 手動の値（白地に黒）
    let manual: Bool
    /// 操作の帯を開いている（外側に白い輪）
    let open: Bool
    /// 読み上げの値（「ISO 400、手動」の形にする）
    let spoken: String
    let action: (() -> Void)?
    /// 長押しのメニューで値を戻す（「自動に戻す」など）。nil なら出さない
    var reset: (title: String, run: () -> Void)?
    /// 読み上げに「手動・自動」を付けるか（変えられない値は付けない）
    var speaksMode = true
    /// いちばん桁の多い値の見本（「ISO 12800」）。この幅で固定して、値が変わっても並びが動かないようにする（B4）
    var template: String? = nil

    var body: some View {
        let label = Text(template ?? value)
            .font(ProTopBand.font)
            .lineLimit(1)
            .fixedSize()
            .hidden()
            .overlay {
                Text(value)
                    .font(ProTopBand.font)
                    .foregroundStyle(manual ? Color.black : Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 3)
            .frame(minHeight: 26)
            .background(RoundedRectangle(cornerRadius: 4).fill(manual ? Theme.ink : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.ink, lineWidth: open ? 1.5 : 0).padding(-2))
            // 短い値（「AF」など）でも押せる広さを 44pt 四方にする（U4）
            .frame(minWidth: 44, minHeight: 44)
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
        // 帯を開かずに 1 つの値だけ戻せるように、長押しで「自動に戻す」（片手で戻せる）
        .contextMenu {
            if let reset {
                Button(reset.title, systemImage: "arrow.uturn.backward") { reset.run() }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(spoken + (speaksMode ? (manual ? "、手動" : "、自動") : ""))
        .accessibilityAddTraits(open ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Text(value) }
        .accessibilityActions {
            if let reset {
                Button(reset.title) { reset.run() }
            }
        }
    }
}

/// プロの操作の帯・表示の帯（同時に 1 つ。LUT・写りの帯とも同時に開かない。design-spec §9）
enum ProPanel: String, Identifiable {
    case iso, shutter, aperture, wb, ev, focus, view
    var id: String { rawValue }
}

/// プロの数値の帯（F21。プレビューの上端に接する暗い帯）。1 行（B4）：左端に「プロ」、AF/MF・（絞り）・ISO・SS・WB・EV を決まった幅で並べ、右端に「表示」。
/// 「プロ」と「表示」は、値の並びを横に送る幅でも外に残す。無音の印・白とび・スレート・タイムコードは 2 行目（ProStatusRow）
struct ProTopBand: View {
    let reading: ExposureReading?
    let manual: ManualValues
    /// ビデオのときのフレームレート（SS の場所にシャッター角度を出す。F28。操作の帯も角度）。写真は nil
    let fps: Int?
    let showsToggle: Bool
    /// 「表示」（確認の表示と構図の線の帯）を出すか
    var showsView = true
    /// 幅 420pt 未満：「表示」を記号だけにする（design-spec §9）
    var compact = false
    /// 絞りを変えられる（F36）。変えられる機種だけ、SS と WB のあいだに「絞り」を出す（変えられない値は帯に出さない。B4）
    var apertureAvailable = false
    /// シャッター速度・ISO を変えられる（写真の手動の明るさは無音を確かめるまで出さない。A1）。false なら値を出すだけ
    var exposureEditable = true
    let open: ProPanel?
    let toggle: () -> Void
    /// 値を押したとき。nil なら押せない
    let select: ((ProPanel) -> Void)?
    /// 値を長押しして戻す（ISO・SS・絞り・WB・フォーカスは自動へ、EV は 0 へ。露出計のときは SS と ISO を自動へ）。nil なら出さない
    var reset: ((ProPanel) -> Void)?
    /// 「プロ」を長押しして、手動の値を全部自動に戻す（B4）
    var autoAll: (() -> Void)?

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// 帯の文字（等幅。LP の上の行と同じ）
    static let font = Font.system(.caption, design: .monospaced).weight(.semibold)

    /// 帯の地（明るい被写体の上でも灰色の文字が読めるよう、黒 85% 以上。U3）
    static func ground(contrast: ColorSchemeContrast, reduceTransparency: Bool) -> Color {
        Color.black.opacity(contrast == .increased || reduceTransparency ? 1 : 0.85)
    }

    var body: some View {
        HStack(spacing: 0) {
            if showsToggle {
                ProToggle(on: true, autoAll: anyManual ? autoAll : nil, toggle: toggle)
                    .padding(.trailing, 2)
            }
            // 入る幅ならそのまま、入らない幅（大きな文字・絞りのある機種の狭い画面）では値の並びだけ横に送る（U5）
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    controls
                    Spacer(minLength: 0)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) { controls }
                }
            }
            viewButton
        }
        .padding(.horizontal, 6)
        .background(Rectangle().fill(Self.ground(contrast: contrast, reduceTransparency: reduceTransparency)))
    }

    /// 手動の値が 1 つでもあるか
    private var anyManual: Bool {
        manual.lensPosition != nil || manual.aperture != nil || manual.iso != nil || manual.duration != nil || manual.kelvin != nil
            || abs(reading?.bias ?? 0) >= 0.05
    }

    @ViewBuilder private var controls: some View {
        ProValueCell(title: "フォーカス", value: focusText, manual: manual.lensPosition != nil, open: open == .focus,
                     spoken: focusSpoken, action: select.map { s in { s(.focus) } },
                     reset: resetItem(.focus, manual.lensPosition != nil, title: "AF に戻す"), template: "AF")
        if apertureAvailable, let a = apertureText {
            // 絞り（F36）：iPhone の本当の値（lensAperture）
            ProValueCell(title: "絞り", value: a, manual: manual.aperture != nil, open: open == .aperture,
                         spoken: a.replacingOccurrences(of: "f/", with: "F "),
                         action: select.map { s in { s(.aperture) } },
                         reset: resetItem(.aperture, manual.aperture != nil), template: "f/1.78")
        }
        ProValueCell(title: "ISO", value: "ISO " + isoText, manual: manual.iso != nil, open: open == .iso,
                     spoken: isoText, action: exposureEditable ? select.map { s in { s(.iso) } } : nil,
                     reset: exposureEditable ? resetItem(.iso, manual.iso != nil) : nil, template: "ISO 12800")
        // ビデオではシャッター角度で出す（F28。操作の帯も角度）。秒は読み上げと操作の帯の注意の行で確かめられる
        ProValueCell(title: fps == nil ? "シャッター速度" : "シャッター角度", value: angleText ?? shutterText,
                     manual: manual.duration != nil, open: open == .shutter,
                     spoken: shutterSpoken, action: exposureEditable ? select.map { s in { s(.shutter) } } : nil,
                     reset: exposureEditable ? resetItem(.shutter, manual.duration != nil) : nil, template: "1/8000")
        ProValueCell(title: "ホワイトバランス", value: kelvinText, manual: manual.kelvin != nil, open: open == .wb,
                     spoken: kelvinText.replacingOccurrences(of: "K", with: " ケルビン"), action: select.map { s in { s(.wb) } },
                     reset: resetItem(.wb, manual.kelvin != nil), template: "10000K")
        // SS と ISO が両方手動のときだけ EV の場所が露出計（design-spec §9）
        ProValueCell(title: meter ? "露出計" : "露出補正", value: (meter ? "M " : "EV ") + evBandText, manual: false, open: open == .ev,
                     spoken: evText, action: select.map { s in { s(.ev) } },
                     reset: meter ? resetItem(.ev, true, title: "SS と ISO を自動に戻す")
                                  : resetItem(.ev, abs(reading?.bias ?? 0) >= 0.05, title: "0 に戻す"),
                     speaksMode: false, template: "EV +3.0")
    }

    @ViewBuilder private var viewButton: some View {
        if showsView, let select {
            Button {
                select(.view)
            } label: {
                Group {
                    if compact {
                        Image(systemName: "square.grid.3x3")
                    } else {
                        Text("表示")
                    }
                }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(open == .view ? Color.black : Theme.ink)
                    .padding(.horizontal, 9)
                    .frame(minHeight: 30)
                    .background(Capsule().fill(open == .view ? Theme.ink : Theme.surf))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("表示")
            .accessibilityHint("確認の表示と構図の線を選ぶ帯を開きます")
            .accessibilityAddTraits(open == .view ? .isSelected : [])
            .accessibilityShowsLargeContentViewer { Text("表示") }
        }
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

    /// ビデオのシャッター角度（「180°」）。写真は nil
    private var angleText: String? {
        guard let d = duration, let a = ProTopBand.shutterAngle(duration: d, fps: fps) else { return nil }
        return "\(a)°"
    }

    private var shutterSpoken: String {
        guard let d = duration else { return "不明" }
        if let a = ProTopBand.shutterAngle(duration: d, fps: fps) { return "\(a) 度、\(ProStops.shutterSpoken(d))" }
        return ProStops.shutterSpoken(d)
    }

    private var meter: Bool { manual.duration != nil && manual.iso != nil }

    /// シャッター角度（度）＝ 360 × フレームレート × 露出時間（F28）。ビデオのときだけ
    static func shutterAngle(duration: Double, fps: Int?) -> Int? {
        guard let fps, duration.isFinite, duration > 0 else { return nil }
        return Int((360 * Double(fps) * duration).rounded())
    }

    /// 「f/1.78」（iPhone の本当の値。小数 2 桁で、末尾の 0 は省く）。分からないときは nil（出さない）
    private var apertureText: String? {
        guard let a = manual.aperture ?? reading?.aperture, a.isFinite, a > 0 else { return nil }
        return "f/" + ProTopBand.apertureNumber(a)
    }

    /// 「1.78」「2.2」「2」
    static func apertureNumber(_ a: Float) -> String {
        var t = String(format: "%.2f", a)
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t
    }

    private var kelvinText: String {
        if let k = manual.kelvin { return "\(Int((k / 100).rounded()) * 100)K" }
        return reading?.kelvinText ?? "—"
    }

    /// 両方手動のあいだは測った明るさとのずれ（露出計。F22）。それ以外は明るさの補正
    private var evText: String {
        guard let r = reading else { return "—" }
        return ProStrip.evText(meter ? r.offset : r.bias)
    }


    /// フォーカス（AF・MF。docs/02「プロの用語」。帯を開いたときの見出しと同じ）。
    /// iPhone はレンズの位置（0〜1）しか教えないので、距離（m）は出さない
    private var focusText: String { manual.lensPosition == nil ? "AF" : "MF" }
    private var focusSpoken: String { manual.lensPosition == nil ? "オートフォーカス" : "マニュアルフォーカス" }

    /// 帯の EV（等幅で崩れないよう半角の符号。「0」「+0.3」「-1.0」）
    private var evBandText: String {
        guard let r = reading else { return "—" }
        let x = (Double(meter ? r.offset : r.bias) * 10).rounded() / 10
        if x == 0 { return "0" }
        return (x < 0 ? "-" : "+") + String(format: "%.1f", abs(x))
    }

    /// 長押しのメニューの項目。戻すものが無い（自動のまま）ときは出さない
    private func resetItem(_ panel: ProPanel, _ changed: Bool, title: String = "自動に戻す") -> (title: String, run: () -> Void)? {
        guard changed, let reset else { return nil }
        return (title, { reset(panel) })
    }
}

/// 数値の帯の 2 行目（B4）：左にスレート・タイムコード（ビデオ）と小さな状態の印（向きの固定・LUT の表示・デスクイーズ）、右に白とびと無音の印。
/// 中身は CameraScreen が渡す（スレートは押せる）。入りきらない幅では、白とびを先に省く
struct ProStatusRow<Leading: View>: View {
    /// 白とびの割合（%）。スコープを出していないときだけ渡す（スコープで読めるものを二重に出さない）。nil は出さない
    var clipPercent: Double?
    @ViewBuilder let leading: () -> Leading

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(clip: true)
            row(clip: false)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 30)
        .background(Rectangle().fill(ProTopBand.ground(contrast: contrast, reduceTransparency: reduceTransparency)))
    }

    private func row(clip: Bool) -> some View {
        HStack(spacing: 8) {
            leading()
            Spacer(minLength: 4)
            if clip { clipItem }
            // 無音で撮っている印（LP と同じアクセントの色。プロはこの表記のまま：利用者の決定）
            Text("● SILENT")
                .font(ProTopBand.font)
                .foregroundStyle(Theme.proAccent)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel("シャッター音なし")
        }
    }

    /// 白とびの割合（0 より大きいときは黄。LP の「白とび 2.6%」と同じ）
    @ViewBuilder private var clipItem: some View {
        if let c = clipPercent {
            let text = String(format: "%.1f", c)
            let hit = text != "0.0"
            Text("白とび \(text)%")
                .font(ProTopBand.font)
                .foregroundStyle(hit ? Color(red: 1, green: 0xD6 / 255, blue: 0x0A / 255) : Theme.dim)
                .lineLimit(1)
                .fixedSize()
                .accessibilityLabel("白とび")
                .accessibilityValue("\(text) パーセント")
        }
    }
}

/// 2 行目の小さな状態の印（記号と短い文字。押せない）。意味は読み上げと長押しの「大きな内容の表示」で確かめられる
struct ProStateMark: View {
    let symbol: String
    var text: String? = nil
    /// 読み上げ（「向きを横で固定」など）
    let spoken: String

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
            if let text {
                Text(text)
                    .font(ProTopBand.font)
            }
        }
        .foregroundStyle(Theme.ink)
        .lineLimit(1)
        .fixedSize()
        .frame(minHeight: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityShowsLargeContentViewer { Label(spoken, systemImage: symbol) }
    }
}

// MARK: - 操作の帯（F22〜F24・F28。design-spec §9「操作の帯の中身」）

/// 目盛り（1 目盛りずつ。左右になぞると動き、「−」「＋」でも 1 目盛りずつ。VoiceOver では上下スワイプで 1 目盛り）
struct ProRuler: View {
    /// 読み上げの名前（「シャッター速度」など）
    let name: String
    let count: Int
    /// いまの位置（目盛りの番号）
    let index: Int
    /// 数字を出す目盛りの文字（出さない目盛りは nil）
    let label: (Int) -> String?
    let major: (Int) -> Bool
    /// 読み上げの値
    let spoken: String
    var minusCaption: String?
    var plusCaption: String?
    let change: (Int) -> Void
    /// 目盛りに触れているあいだ true（ピントの拡大に使う）
    var editing: (Bool) -> Void = { _ in }

    @State private var dragStart: Int?
    /// 指・ボタンで動かした回数（振動の合図。自動のあいだ値が揺れて針が動いても震えないように、手で動かしたときだけ数える）
    @State private var moves = 0
    /// 録画中は震わせない（S3）
    @Environment(\.hapticsMuted) private var hapticsMuted
    private let spacing: CGFloat = 14

    var body: some View {
        HStack(spacing: 6) {
            stepButton(symbol: "minus", caption: minusCaption, delta: -1)
            GeometryReader { geo in
                let mid = geo.size.width / 2
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, size in
                        for i in 0..<count {
                            let x = mid + CGFloat(i - index) * spacing
                            guard x >= -20, x <= size.width + 20 else { continue }
                            let big = major(i)
                            var p = Path()
                            p.move(to: CGPoint(x: x, y: 4))
                            p.addLine(to: CGPoint(x: x, y: big ? 20 : 13))
                            ctx.stroke(p, with: .color(Theme.ink.opacity(big ? 0.9 : 0.45)), lineWidth: 1)
                            if let t = label(i) {
                                ctx.draw(Text(t).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.dim),
                                         at: CGPoint(x: x, y: 32))
                            }
                        }
                        // いまの位置の針
                        var needle = Path()
                        needle.move(to: CGPoint(x: mid, y: 0))
                        needle.addLine(to: CGPoint(x: mid, y: 24))
                        ctx.stroke(needle, with: .color(Theme.ink), lineWidth: 2)
                    }
                    // 両端を薄くする
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.15),
                                                 .init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { g in
                            if dragStart == nil {
                                dragStart = index
                                editing(true)
                            }
                            let next = min(max((dragStart ?? index) - Int((g.translation.width / spacing).rounded()), 0), count - 1)
                            if next != index {
                                change(next)
                                moves += 1
                            }
                        }
                        .onEnded { _ in
                            dragStart = nil
                            editing(false)
                        }
                )
            }
            .frame(height: 40)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(spoken)
            .accessibilityAdjustableAction { dir in
                switch dir {
                case .increment: step(1)
                case .decrement: step(-1)
                @unknown default: break
                }
            }
            stepButton(symbol: "plus", caption: plusCaption, delta: 1)
        }
        // 1 目盛り動くごとに軽く震える（被写体を見たまま段数を数えられる）。録画中は震わせない（振動の音がマイクに入るため。S3）
        .sensoryFeedback(trigger: moves) { _, _ in hapticsMuted ? nil : .selection }
    }

    private func step(_ delta: Int) {
        let next = min(max(index + delta, 0), count - 1)
        if next != index {
            change(next)
            moves += 1
        }
    }

    private func stepButton(symbol: String, caption: String?, delta: Int) -> some View {
        Button {
            step(delta)
        } label: {
            VStack(spacing: 1) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                if let caption {
                    Text(caption).font(.system(size: 11))
                }
            }
            .foregroundStyle(Theme.ink)
            .frame(width: 44, height: 44)
            .background(Circle().fill(Theme.surf).frame(width: 34, height: 34).offset(y: caption == nil ? 0 : -6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(delta < 0 ? index <= 0 : index >= count - 1)
        .accessibilityLabel(name + (delta < 0 ? "を 1 目盛り下げる" : "を 1 目盛り上げる") + (caption.map { "（\($0)）" } ?? ""))
    }

    /// いまの値にいちばん近い目盛り
    static func nearest<T: BinaryFloatingPoint>(_ v: T, in values: [T]) -> Int {
        guard !values.isEmpty else { return 0 }
        var best = 0
        for (i, x) in values.enumerated() where abs(x - v) < abs(values[best] - v) { best = i }
        return best
    }

    /// 比で近い目盛り（シャッター速度・ISO のように段が倍で進む値）
    static func nearestRatio<T: BinaryFloatingPoint>(_ v: T, in values: [T]) -> Int {
        guard v > 0 else { return 0 }
        return nearest(T(log(Double(v))), in: values.map { T(log(Double(max($0, T.leastNormalMagnitude)))) })
    }
}

/// 露出計（SS と ISO が両方手動のとき。−3〜＋3 に三角の針と 0 からの棒。動かせない）
struct ProMeter: View {
    let offset: Float

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let x0 = w / 2
            let unit = w / 6.4
            for s in -9...9 {
                let x = x0 + CGFloat(s) / 3 * unit
                let big = s % 3 == 0
                var p = Path()
                p.move(to: CGPoint(x: x, y: 10))
                p.addLine(to: CGPoint(x: x, y: big ? 24 : 18))
                ctx.stroke(p, with: .color(Theme.ink.opacity(big ? 0.9 : 0.45)), lineWidth: 1)
                if big {
                    let t = s == 0 ? "0" : String(format: "%+d", s / 3)
                    ctx.draw(Text(t).font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.dim), at: CGPoint(x: x, y: 34))
                }
            }
            let v = CGFloat(min(max(offset, -3.2), 3.2))
            let xv = x0 + v * unit
            ctx.fill(Path(CGRect(x: min(x0, xv), y: 12, width: abs(xv - x0), height: 4)), with: .color(Theme.ink.opacity(0.8)))
            var tri = Path()
            tri.move(to: CGPoint(x: xv, y: 9))
            tri.addLine(to: CGPoint(x: xv - 5, y: 1))
            tri.addLine(to: CGPoint(x: xv + 5, y: 1))
            tri.closeSubpath()
            ctx.fill(tri, with: .color(Theme.ink))
        }
        .frame(height: 40)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("露出計")
        .accessibilityValue(ProStrip.evText(offset) + " 段")
    }
}

/// 操作の帯のカード（LUT・写りの帯と同じ形：幅 416 まで、角丸 24、ガラス）
struct ProStripCard<Content: View, Buttons: View>: View {
    let title: String
    let value: String?
    let note: String?
    /// 帯を閉じる（右上の ×。B4）。nil なら出さない
    var close: (() -> Void)? = nil
    @ViewBuilder let buttons: () -> Buttons
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.dim)
                if let value {
                    Text(value)
                        .font(.system(size: 22, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.ink)
                }
                Spacer(minLength: 4)
                buttons()
                if let close {
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Theme.ink)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Theme.surf))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("閉じる")
                }
            }
            .accessibilityElement(children: .contain)
            content()
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 416)
        .camGlass(RoundedRectangle(cornerRadius: 24))
        .padding(.horizontal, 12)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }
}

/// 帯の右上の文字のボタン（「自動」「0 に戻す」「いまの色で固定」）
struct ProStripButton: View {
    let title: String
    /// いまその状態（「自動」なら自動のあいだ白地に黒）
    var on = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(on ? Color.black : Theme.ink)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(Capsule().fill(on ? Theme.ink : Theme.surf))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Text(title) }
    }
}

/// プロの操作の帯の中身（F22〜F24、ビデオのシャッター角度 F28）
struct ProStrip: View {
    let panel: ProPanel
    let pro: ProState
    let reading: ExposureReading?
    /// ビデオのフレームレート（写真は nil）
    let fps: Int?
    let bias: Float
    let minBias: Float
    let maxBias: Float
    let setShutter: (Double?) -> Void
    let setISO: (Float?) -> Void
    let autoExposure: () -> Void
    let setBias: (Float) -> Void
    let setFocus: (Float?) -> Void
    /// 絞り（F36）
    var setAperture: (Float?) -> Void = { _ in }
    let setWB: (Float?, Float) -> Void
    let lockWB: () -> Void
    /// ピントの目盛りに触れているあいだ（プレビューを拡大する）
    let focusEditing: (Bool) -> Void
    /// ピント送り（F34。ピントの帯の下の段）
    var rackRow: RackFocusRow? = nil
    /// 被写体の追従（F40）。nil はこのカメラ・フォーマットで使えない（ボタンを出さない）
    var tracking: Bool? = nil
    /// いまのカメラ・フォーマットで追従が働くか
    var trackingUsable = true
    /// 録画中など、追従を切り替えられないとき
    var trackingLocked = false
    var setTracking: (Bool) -> Void = { _ in }
    /// 帯を閉じる（右上の ×。B4）
    var close: (() -> Void)? = nil

    private var manual: ManualValues { pro.manual }

    /// 自動｜手動の切り替え（B4。いまどちらかが分かり、どちらへも 1 回で替えられる）。手動にすると、いまの値で止める
    private func autoSwitch(_ name: String, auto: Bool, usable: Bool, autoTitle: String = "自動", manualTitle: String = "手動",
                            toAuto: @escaping () -> Void, toManual: @escaping () -> Void) -> some View {
        StripSwitch<Bool>(label: name,
                          items: [.init(value: true, title: autoTitle), .init(value: false, title: manualTitle)],
                          selection: Binding(get: { auto }, set: { if $0 { toAuto() } else { toManual() } }))
            .disabled(!usable)
            .opacity(usable ? 1 : 0.4)
    }
    private var ranges: ManualRanges { pro.ranges }

    var body: some View {
        switch panel {
        case .shutter: if fps != nil { angleStrip } else { shutterStrip }
        case .iso: isoStrip
        case .wb: wbStrip
        case .ev: evStrip
        case .focus: focusStrip
        case .aperture: apertureStrip
        case .view: EmptyView()
        }
    }

    // シャッター速度（写真）
    private var shutterStrip: some View {
        let stops = ProStops.within(ProStops.shutter, min: ranges.minDuration, max: ranges.maxDuration)
        let current = manual.duration ?? reading?.duration ?? stops.first ?? 0
        let i = ProRuler.nearestRatio(current, in: stops)
        return ProStripCard(title: "シャッター速度", value: ProStops.shutterText(current),
                            note: ranges.exposure ? "手動のあいだは複数枚の合成が効きません" : "このカメラでは露出を手動にできません",
                            close: close) {
            autoSwitch("シャッター速度", auto: manual.duration == nil, usable: ranges.exposure && !stops.isEmpty,
                       toAuto: { setShutter(nil) }, toManual: { if !stops.isEmpty { setShutter(stops[i]) } })
        } content: {
            if ranges.exposure && !stops.isEmpty {
                ProRuler(name: "シャッター速度", count: stops.count, index: i,
                         label: { ProStops.shutterMajor.contains(stops[$0]) ? ProStops.shutterText(stops[$0]) : nil },
                         major: { ProStops.shutterMajor.contains(stops[$0]) },
                         spoken: ProStops.shutterSpoken(stops[i]),
                         change: { setShutter(stops[$0]) })
            }
        }
    }

    // シャッター角度（ビデオ。F28）。45°〜360°。秒に直した値を注意の行に出す
    private var angleStrip: some View {
        let rate = Double(fps ?? 30)
        let all = stride(from: 45.0, through: 360, by: 22.5).map { $0 }
        let angles = all.filter { a in
            let d = a / (360 * rate)
            return d >= ranges.minDuration * 0.999 && d <= ranges.maxDuration * 1.001
        }
        let current = (manual.duration ?? reading?.duration).map { $0 * 360 * rate } ?? 180
        let i = ProRuler.nearest(current, in: angles)
        // 読めていない値（NaN・無限）を Int にすると落ちるので、そのときは 0 にする
        let shown = current.isFinite ? Int(current.rounded()) : 0
        let note: String
        if !ranges.exposure || angles.isEmpty {
            note = "このカメラでは露出を手動にできません"
        } else {
            let a = angles[i]
            let per = Int((360 * rate / a).rounded())
            note = "\(Self.angleText(a))° は 1/\(per) 秒（\(Int(rate))fps）" + (abs(a - 180) < 0.1 ? "。動きが自然に流れる目安" : "")
        }
        return ProStripCard(title: "シャッター角度", value: "\(shown)°", note: note, close: close) {
            autoSwitch("シャッター角度", auto: manual.duration == nil, usable: ranges.exposure && !angles.isEmpty,
                       toAuto: { setShutter(nil) }, toManual: { if !angles.isEmpty { setShutter(angles[i] / (360 * rate)) } })
        } content: {
            if ranges.exposure && !angles.isEmpty {
                ProRuler(name: "シャッター角度", count: angles.count, index: i,
                         label: { angles[$0].truncatingRemainder(dividingBy: 90) == 0 ? "\(Int(angles[$0]))°" : nil },
                         major: { angles[$0].truncatingRemainder(dividingBy: 45) == 0 },
                         spoken: "\(Self.angleText(angles[i])) 度",
                         change: { setShutter(angles[$0] / (360 * rate)) })
            }
        }
    }

    static func angleText(_ a: Double) -> String {
        a == a.rounded() ? "\(Int(a))" : String(format: "%.1f", a)
    }

    // ISO
    private var isoStrip: some View {
        let stops = ProStops.within(ProStops.iso, min: ranges.minISO, max: ranges.maxISO)
        let current = manual.iso ?? reading?.iso ?? stops.first ?? 0
        let i = ProRuler.nearestRatio(current, in: stops)
        let note: String
        if !ranges.exposure {
            note = "このカメラでは露出を手動にできません"
        } else if manual.duration == nil {
            note = fps == nil ? "シャッター速度は自動で合わせます（片方だけ手動）" : "シャッター角度は自動で合わせます（片方だけ手動）"
        } else {
            note = "両方手動のあいだは、EV の場所が露出計になります"
        }
        return ProStripCard(title: "ISO", value: current.isFinite ? "\(Int(current.rounded()))" : "—", note: note, close: close) {
            autoSwitch("ISO", auto: manual.iso == nil, usable: ranges.exposure && !stops.isEmpty,
                       toAuto: { setISO(nil) }, toManual: { if !stops.isEmpty { setISO(stops[i]) } })
        } content: {
            if ranges.exposure && !stops.isEmpty {
                ProRuler(name: "ISO", count: stops.count, index: i,
                         label: { ProStops.isoMajor.contains(stops[$0]) && stops[$0] >= 50 && stops[$0] <= 3200 ? "\(Int(stops[$0]))" : nil },
                         major: { ProStops.isoMajor.contains(stops[$0]) },
                         spoken: "\(Int(stops[i].rounded()))",
                         change: { setISO(stops[$0]) })
            }
        }
    }

    // ホワイトバランス
    private var wbStrip: some View {
        let kelvins = ranges.whiteBalance ? Array(stride(from: ranges.minKelvin, through: ranges.maxKelvin, by: 200)) : []
        let tints = Array(stride(from: Float(-50), through: 50, by: 5))
        let k = manual.kelvin ?? reading?.kelvin ?? 5000
        let ki = ProRuler.nearest(k, in: kelvins)
        let tint = manual.kelvin != nil ? manual.tint : 0
        let ti = ProRuler.nearest(tint, in: tints)
        return ProStripCard(title: "ホワイトバランス", value: nil,
                            note: ranges.whiteBalance ? nil : "このカメラではホワイトバランスを手動にできません", close: close) {
            // 手動にすると、いまの色で固定する（以前の「いまの色で固定」と同じ）
            autoSwitch("ホワイトバランス", auto: manual.kelvin == nil, usable: ranges.whiteBalance,
                       toAuto: { setWB(nil, 0) }, toManual: { lockWB() })
        } content: {
            if ranges.whiteBalance && !kelvins.isEmpty {
                HStack(spacing: 8) {
                    ForEach(ProStops.wbPresets.indices, id: \.self) { n in
                        let p = ProStops.wbPresets[n]
                        let usable = p.kelvin >= ranges.minKelvin && p.kelvin <= ranges.maxKelvin
                        let on = manual.kelvin == p.kelvin && manual.tint == 0
                        Button {
                            setWB(p.kelvin, 0)
                        } label: {
                            Text(p.name)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(on ? Color.black : Theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: 30)
                                .background(Capsule().fill(on ? Theme.ink : Theme.surf))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!usable)
                        .opacity(usable ? 1 : 0.4)
                        .accessibilityLabel("\(p.name)、\(Int(p.kelvin)) ケルビン")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                rulerRow(title: "色温度", value: "\(Int(kelvins[ki]))K") {
                    ProRuler(name: "色温度", count: kelvins.count, index: ki,
                             label: { Int(kelvins[$0]) % 1000 == 0 ? "\(Int(kelvins[$0]) / 1000)K" : nil },
                             major: { Int(kelvins[$0]) % 1000 == 0 },
                             spoken: "\(Int(kelvins[ki])) ケルビン",
                             change: { setWB(kelvins[$0], tint) })
                }
                rulerRow(title: "ティント（緑−＋赤紫）", value: tints[ti] == 0 ? "0" : String(format: "%+.0f", tints[ti])) {
                    ProRuler(name: "ティント", count: tints.count, index: ti,
                             label: { [-50, 0, 50].contains(tints[$0]) ? String(format: "%.0f", tints[$0]) : nil },
                             major: { Int(tints[$0]) % 25 == 0 },
                             spoken: tints[ti] == 0 ? "0" : (tints[ti] < 0 ? "緑 \(Int(-tints[ti]))" : "赤紫 \(Int(tints[ti]))"),
                             minusCaption: "緑", plusCaption: "赤紫",
                             change: { setWB(kelvins[ki], tints[$0]) })
                }
            }
        }
    }

    private func rulerRow<R: View>(title: String, value: String, @ViewBuilder ruler: () -> R) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption).foregroundStyle(Theme.dim)
                Spacer()
                Text(value).font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
            }
            .accessibilityHidden(true)
            ruler()
        }
    }

    // 絞り（F36）
    private var apertureStrip: some View {
        let stops = ranges.apertureStops
        let current = manual.aperture ?? reading?.aperture ?? stops.first ?? 0
        let i = ProRuler.nearest(current, in: stops)
        return ProStripCard(title: "絞り", value: current > 0 && current.isFinite ? String(format: "F%.1f", current) : "—",
                            note: "絞ると背景のぼけが減り、暗くなります", close: close) {
            autoSwitch("絞り", auto: manual.aperture == nil, usable: !stops.isEmpty,
                       toAuto: { setAperture(nil) }, toManual: { if !stops.isEmpty { setAperture(stops[i]) } })
        } content: {
            if !stops.isEmpty {
                ProRuler(name: "絞り", count: stops.count, index: i,
                         label: { abs(stops[$0] - stops[$0].rounded()) < 0.05 || $0 == 0 ? String(format: "%.1f", stops[$0]) : nil },
                         major: { abs(stops[$0] - stops[$0].rounded()) < 0.05 || $0 == 0 },
                         spoken: String(format: "F %.1f", stops[i]),
                         change: { setAperture(stops[$0]) })
            }
        }
    }

    private var focusNote: String {
        var t = ranges.focus ? "目盛りを動かすあいだ、プレビューを拡大します" : "このカメラではフォーカスを手動にできません"
        if let tracking {
            if manual.lensPosition != nil {
                t += "。追従は、AF のときだけ使えます"
            } else if tracking && !trackingUsable {
                t += "。いまのカメラと形式では追従が働きません"
            } else if tracking {
                t += "。追従：タップした物をフォーカスで追います。もう一度タップか長押しでやめます"
            }
        }
        return t
    }

    // ピント
    private var focusStrip: some View {
        let positions = Array(stride(from: Float(0), through: 1, by: 0.02))
        let current = manual.lensPosition ?? reading?.lensPosition ?? 1
        let i = ProRuler.nearest(current, in: positions)
        return ProStripCard(title: "フォーカス", value: manual.lensPosition == nil ? "AF" : "MF",
                            note: focusNote, close: close) {
            if let tracking {
                ProStripButton(title: "追従", on: tracking && manual.lensPosition == nil) { setTracking(!tracking) }
                    .disabled(trackingLocked || manual.lensPosition != nil)
                    .accessibilityLabel("被写体の追従")
                    .accessibilityValue(tracking ? "オン" : "オフ")
            }
            autoSwitch("フォーカス", auto: manual.lensPosition == nil, usable: ranges.focus, autoTitle: "AF", manualTitle: "MF",
                       toAuto: { setFocus(nil) }, toManual: { setFocus(positions[i]) })
        } content: {
            if ranges.focus {
                ProRuler(name: "フォーカス", count: positions.count, index: i,
                         label: { _ in nil },
                         major: { $0 % 10 == 0 },
                         spoken: "\(Int((positions[i] * 100).rounded()))、0 が近く、100 が遠く",
                         minusCaption: "近く", plusCaption: "遠く",
                         change: { setFocus(positions[$0]) },
                         editing: focusEditing)
                if let rackRow { rackRow }
            }
        }
    }

    // EV（自動のときは明るさの補正、SS と ISO が両方手動のときは露出計）
    @ViewBuilder
    private var evStrip: some View {
        if manual.duration != nil && manual.iso != nil {
            let off = reading?.offset ?? 0
            ProStripCard(title: "露出計", value: Self.evText(off),
                         note: "両方手動のあいだは、露出計の値を出します", close: close) {
                ProStripButton(title: "自動に戻す") { autoExposure() }
                    .accessibilityLabel("シャッター速度と ISO を自動に戻す")
            } content: {
                ProMeter(offset: off)
            }
        } else {
            // プロは ±3（F33）。機種とモードの範囲（minBias〜maxBias）で絞る
            let all = stride(from: -9, through: 9, by: 1).map { Float($0) / 3 }
            let steps = all.filter { $0 >= minBias - 0.01 && $0 <= maxBias + 0.01 }
            let i = ProRuler.nearest(bias, in: steps)
            ProStripCard(title: "露出補正", value: Self.evText(bias),
                         note: "シャッター速度と ISO を両方手動にすると露出計になります", close: close) {
                ProStripButton(title: "0 に戻す", on: abs(bias) < 0.01) { setBias(0) }
                    .accessibilityLabel("露出補正を 0 に戻す")
            } content: {
                if !steps.isEmpty {
                    ProRuler(name: "露出補正", count: steps.count, index: i,
                             label: { abs(steps[$0] - steps[$0].rounded()) < 0.01 ? Self.evText(steps[$0].rounded()) : nil },
                             major: { abs(steps[$0] - steps[$0].rounded()) < 0.01 },
                             spoken: Self.evText(steps[i]),
                             change: { setBias(steps[$0]) })
                }
            }
        }
    }

    /// 「−0.3」「＋1.0」「0」
    static func evText(_ v: Float) -> String {
        let x = (Double(v) * 10).rounded() / 10
        if x == 0 { return "0" }
        return (x < 0 ? "−" : "＋") + String(format: "%.1f", abs(x))
    }
}

// MARK: - 表示の帯（F25 の確認の表示と、F32 の構図の線と枠。見本 iphone-large-S-01-pro-a-view）

struct ProViewStrip: View {
    @Bindable var settings: AppSettings
    let video: Bool
    /// 確認の表示をこの構成でつなげなかったときの理由
    let assistNote: String?
    /// 撮る向きを固定しているか（F33。nil は出さない）
    var orientationLocked: Bool? = nil
    var setOrientationLock: (Bool) -> Void = { _ in }
    /// いま出せない確認の表示があるときの注意（「録画を止めると出ます」など）。切り替えのすぐ下に琥珀で出す（B4）
    var assistWarning: String? = nil
    /// 帯を閉じる（右上の ×。B4）
    var close: (() -> Void)? = nil
    let changed: () -> Void

    var body: some View {
        ProStripCard(title: "確認の表示", value: nil, note: assistWarning == nil ? assistNote : nil, close: close) {
            EmptyView()
        } content: {
            HStack(spacing: 8) {
                toggleChip("フォーカスピーキング", on: settings.peaking) { settings.peaking.toggle() }
                toggleChip("ゼブラ", on: settings.zebra) { settings.zebra.toggle() }
                // 偽色（F34）
                toggleChip("フォルスカラー", on: settings.falseColor) { settings.falseColor.toggle() }
            }
            HStack(spacing: 8) {
                // ヒストグラム（左下）とウェーブフォーム（右下）は別々に。両方出せる（写真・ビデオとも）
                toggleChip("ヒストグラム", on: settings.histogram) { settings.histogram.toggle() }
                toggleChip("ウェーブフォーム", on: settings.waveform) { settings.waveform.toggle() }
                if let locked = orientationLocked {
                    // 撮る向きの固定（F33）。iPhone を傾けても、いまの向きのまま記録する
                    toggleChip("向きを固定", on: locked) { setOrientationLock(!locked) }
                }
                Spacer(minLength: 0)
            }
            if let assistWarning {
                Label(assistWarning, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("構図の線")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.dim)
                .padding(.top, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    iconChip(GuideIcon(kind: .frame(.off)), name: "なし", on: !settings.grid) { settings.grid = false }
                    ForEach(GuideLine.allCases) { line in
                        let on = settings.grid && settings.guideLine == line
                        iconChip(GuideIcon(kind: .line(line, turn: on ? settings.guideTurn : 0)), name: line.name, on: on,
                                 spoken: line.turnCount > 1 && on ? line.turnName(settings.guideTurn) : nil) {
                            if on && line.turnCount > 1 {
                                // 向きのある線は、もう一度押すと向きが替わる
                                settings.guideTurn = (settings.guideTurn + 1) % line.turnCount
                            } else {
                                settings.guideLine = line
                                settings.grid = true
                            }
                        }
                    }
                }
            }
            Text("枠")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.dim)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(GuideFrame.shapes + GuideFrame.social) { frame in
                        iconChip(GuideIcon(kind: .frame(frame)), name: frame == .off ? "なし" : frame.name,
                                 on: settings.guideFrame == frame) { settings.guideFrame = frame }
                    }
                }
            }
            if settings.guideFrame == .safe {
                // セーフエリアの大きさ（F34）。5〜100%、5 ずつ
                SafeAreaStepper(percent: $settings.safeArea)
            }
        }
        .onChange(of: settings.peaking) { _, _ in changed() }
        .onChange(of: settings.zebra) { _, _ in changed() }
        .onChange(of: settings.histogram) { _, _ in changed() }
        .onChange(of: settings.waveform) { _, _ in changed() }
        .onChange(of: settings.falseColor) { _, _ in changed() }
    }

    private func toggleChip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(on ? Color.black : Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 12)
                .frame(minHeight: 34)
                .background(Capsule().fill(on ? Theme.ink : Theme.surf))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "オン" : "オフ")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func iconChip(_ icon: GuideIcon, name: String, on: Bool, spoken: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                icon
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.ink, lineWidth: on ? 2 : 0))
                Text(name)
                    .font(.caption2.weight(on ? .bold : .regular))
                    .foregroundStyle(on ? Theme.ink : Theme.dim)
                    .lineLimit(1)
            }
            .frame(minWidth: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(spoken ?? "")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - 確認の表示を描く（F25）

/// ピントの縁取りと白とびの縞（解析の画を、プレビューと同じ切り取りで重ねる）
struct AssistOverlay: View {
    let image: CGImage

    var body: some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.none)
            .aspectRatio(contentMode: .fill)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - 音声のレベル（F28。プレビューの下の情報の行、残りと水平のあいだ）

/// 左右 2 本の棒（−60〜0 dB）。−12 dB と −6 dB に目印。0 dB に届いたら棒の右端を黄にする。読み上げはしない（design-spec §9）
/// F35：PPM は一瞬の山（peakHoldLevel）を細かい区切りの棒で出し、基準（−18・−20 dBFS）に白い目印を足す
struct AudioMeter: View {
    let levels: [AudioLevel]
    var ppm = false
    var reference: Float?

    var body: some View {
        // モノラルは同じ値を 2 本に出す
        let pair = levels.count >= 2 ? Array(levels.prefix(2)) : [levels[0], levels[0]]
        Canvas { ctx, size in
            let barH: CGFloat = 3
            for (i, l) in pair.enumerated() {
                let y = CGFloat(i) * (barH + 3) + 2
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: barH)), with: .color(Theme.faint))
                let w = size.width * Self.fraction(ppm ? l.peak : l.average)
                if ppm {
                    // 細かい区切りの棒（3pt ごとに 1pt あける）
                    var x: CGFloat = 0
                    while x < w {
                        ctx.fill(Path(CGRect(x: x, y: y, width: min(2, w - x), height: barH)), with: .color(Theme.ink))
                        x += 3
                    }
                } else {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: w, height: barH)), with: .color(Theme.ink))
                }
                if l.peak >= -0.1 {
                    ctx.fill(Path(CGRect(x: size.width - 4, y: y, width: 4, height: barH)), with: .color(Color(red: 1, green: 0xD6 / 255, blue: 0x0A / 255)))
                }
            }
            for db: Float in [-12, -6] {
                let x = size.width * Self.fraction(db)
                ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: 13)), with: .color(Theme.dim))
            }
            if let reference {
                let x = size.width * Self.fraction(reference)
                ctx.fill(Path(CGRect(x: x - 0.5, y: 0, width: 2, height: 13)), with: .color(Theme.ink))
            }
        }
        .frame(width: 72, height: 13)
        .accessibilityHidden(true)
    }

    static func fraction(_ db: Float) -> CGFloat {
        guard db.isFinite else { return 0 }
        return CGFloat(min(max((db + 60) / 60, 0), 1))
    }
}

extension EnvironmentValues {
    /// 録画中（振動と読み上げを出さない。マイクに入るため。S3・U9）
    @Entry var hapticsMuted = false
}
