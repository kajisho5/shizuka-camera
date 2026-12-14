import SwiftUI

/// プレビュー右下の「写り」のボタン（F19）。本体かレンズを選んでいるあいだは白地に黒（色だけで伝えない）。
/// 名前はボタンに出さない（幅が足りないため）。読み上げと、長押しの「大きな内容の表示」で確かめられる
struct LookButton: View {
    let look: LookSelection
    let open: Bool
    /// いまの撮り方では使えない理由（A2。薄くして残し、押すと理由を知らせる）。使えるときは nil
    var off: String? = nil
    let toggle: () -> Void

    private var on: Bool { !look.isEmpty && off == nil }

    private var summary: String {
        if look.isEmpty { return "なし" }
        var parts = ["本体 \(look.body?.name ?? "なし")", "レンズ \(look.lens?.name ?? "なし")"]
        // レンズ（計算）F71 の絞り
        if let f = look.aperture { parts.append("絞り " + LookStrip.fSpoken(f)) }
        // 日付は 80年代風・90年代風・平成デジカメ風のときだけ添える（F20）
        if look.body?.era?.allowsDate == true { parts.append("日付 \(look.date ? "オン" : "オフ")") }
        return parts.joined(separator: "、")
    }

    var body: some View {
        Button(action: toggle) {
            Text("写り")
                .font(.footnote.weight(.bold))
                .foregroundStyle(on ? Color.black : Theme.ink)
                // 文字だけを回す（2 文字なので、横向きにしてもカプセルの高さに収まる）
                .rotatesWithDevice()
                .frame(width: 58, height: 34)
                .camGlass(Capsule(), fill: on ? Theme.ink : nil, interactive: true)
                .overlay(Capsule().strokeBorder(Theme.ink.opacity(open && !on ? 0.9 : 0), lineWidth: 1))
                .opacity(off == nil ? 1 : 0.45)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("写り")
        .accessibilityValue(off.map { "使用できません。" + $0 } ?? summary + (open ? "、開いています" : ""))
        .accessibilityHint(off != nil ? "ダブルタップで理由を出します" : open ? "もう一度ダブルタップで閉じます" : "写りを選ぶ帯を開きます")
        .accessibilityShowsLargeContentViewer {
            Text("写り　" + summary)
        }
    }
}

/// 「写り」を選ぶ帯（F19、S-01-look・-look-lens）。3 行まで（B2）：
/// 1 行目＝本体｜レンズの切り替え（選んでいる側に点）と、その中の並び（本体は いま｜年代｜フィルム、レンズは ふつう｜計算）の切り替え、「すべて外す」。
/// 2 行目＝なし＋その並びの見本。3 行目＝説明と、選んでいるものの強さ（日付・絞りは、それを持つ写りを選んでいるときだけ同じ行に出す）
struct LookStrip: View {
    @Binding var lensSide: Bool
    let look: LookSelection
    /// レンズの説明の行に添える文（「背景のボケはポートレートで」など）。添えないときは nil
    let lensNote: String?
    /// 背景のボケが付く撮り方か（ポートレートで奥行きを取れる）。説明の文を選ぶのに使う
    let bokeh: Bool
    /// いまの撮り方では本体もレンズも使えない理由（ビデオの解像度・フレームレートが上限を超えている）。使えるときは nil
    var blocked: String?
    /// レンズだけ使えない理由（前後同時撮影）。使えるときは nil
    var lensBlocked: String?
    /// 年代の写りの 1 つを、いまの撮り方で使えない理由（ポートレート・シネマティックでの平成デジカメ風・ガラケー風。F20）
    let eraBlocked: (BodyLook) -> String?
    /// フィルム（F70）の並びを出すか（Experimental.enabled のときだけ）
    var showsFilms = false
    /// フィルムの 1 つを、いまの撮り方で使えない理由（ビデオ・ポートレート・ProRAW を撮れない機種など）
    var filmBlocked: (BodyLook) -> String? = { _ in nil }
    /// レンズ（計算）F71 の並びを出すか（Experimental.enabled のときだけ）と、1 つを使えない理由、F 値を選ぶ
    var showsComputed = false
    var computedBlocked: (LensLook) -> String? = { _ in nil }
    var setAperture: (Double) -> Void = { _ in }
    /// 日付を写し込むスイッチ（F20。80年代風・90年代風・平成デジカメ風で 1 つ）
    let dateOn: Bool
    let chooseBody: (BodyLook?) -> Void
    let chooseLens: (LensLook?) -> Void
    let setStrength: (Double) -> Void
    let setDate: (Bool) -> Void
    /// 選んであるが、いまの撮り方では当てていない本体・レンズと理由（A5。「なし」に枠を付けず、「休み」と出す）
    var restingBody: (look: BodyLook, why: String)? = nil
    var restingLens: (look: LensLook, why: String)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 使えない見本を押したときに、説明の行に出す理由
    @State private var note: String?
    /// 利用者が選んだ並び（選ぶまでは、選んでいる写りのある並びを出す）
    @State private var bodyGroupChoice: BodyGroup?
    @State private var lensGroupChoice: LensGroup?

    /// 本体の並び（1 つずつ出す）
    private enum BodyGroup: Hashable { case now, era, film }
    /// レンズの並び
    private enum LensGroup: Hashable { case effect, computed }

    // 見本の並びの寸法：列の左右の余白 12、見本の幅 76、間 10
    private static let inset: CGFloat = 12
    static let sampleWidth: CGFloat = 76
    private static let spacing: CGFloat = 10
    /// 1 行目と 3 行目の高さ（押せる範囲は上下に 4pt ずつ広げて 44pt にする）
    static let rowHeight: CGFloat = 36

    private static func group(of b: BodyLook?) -> BodyGroup {
        guard let b else { return .now }
        if b.film != nil { return .film }
        return b.era != nil ? .era : .now
    }

    private var chosenBody: BodyLook? { look.body ?? restingBody?.look }
    private var chosenLens: LensLook? { look.lens ?? restingLens?.look }

    private var bodyGroup: BodyGroup {
        let g = bodyGroupChoice ?? Self.group(of: chosenBody)
        return g == .film && !showsFilms ? .now : g
    }

    private var lensGroup: LensGroup {
        let g = lensGroupChoice ?? (chosenLens?.computed != nil ? .computed : .effect)
        return g == .computed && !showsComputed ? .effect : g
    }

    private var strength: Double? {
        lensSide ? (look.lens != nil ? look.lensStrength : nil) : (look.body != nil ? look.bodyStrength : nil)
    }

    private func detail(_ l: LensLook) -> String {
        // ポートレートでは、画面のボケの様子を添える（プレビューのチップは 4 秒で消えるので、理由はここで読める。A9）
        if bokeh { return lensNote.map { l.detail + "。" + $0 } ?? l.detail }
        return lensNote.map { l.detailWithoutDepth + "。" + $0 } ?? l.detailWithoutDepth
    }

    /// いま見ている側（本体／レンズ）を使えない理由
    private var sideBlocked: String? { blocked ?? (lensSide ? lensBlocked : nil) }

    private var line: String {
        if let note { return note }
        // 選んであるが休んでいる写り（A5）。あとで勝手に戻るように見えないよう、理由を出す
        if lensSide, let r = restingLens { return "「\(r.look.name)」は選んだままですが、いまは休みです。\(r.why)" }
        if !lensSide, let r = restingBody { return "「\(r.look.name)」は選んだままですが、いまは休みです。\(r.why)" }
        if let sideBlocked { return sideBlocked }
        if lensSide {
            // レンズ（計算）F71 のプレビューは近似（撮ったあとに光線を追った表で計算する）
            if let l = look.lens, l.computed != nil { return detail(l) + "。プレビューは目安です" }
            return look.lens.map(detail) ?? (bokeh ? lensNote.map { "レンズの写りを当てません。" + $0 } : nil) ?? "レンズの写りを当てません"
        }
        // フィルム（F70）のプレビューは、撮ったあとの現像の目安（画面のコマから計算するため）
        if let b = look.body, b.film != nil { return b.detail + "。プレビューは目安です" }
        return look.body?.detail ?? "本体の写りを当てません"
    }

    /// 日付の切り替えを出すか（本体の側で、80年代風・90年代風・平成デジカメ風を選んでいるとき）
    private var showsDate: Bool { !lensSide && sideBlocked == nil && look.body?.era?.allowsDate == true }

    /// 選んでいるもの（休みを含む）があるか。「すべて外す」を出すのに使う
    private var anyChosen: Bool { chosenBody != nil || chosenLens != nil }

    var body: some View {
        VStack(spacing: 8) {
            topRow
            if lensSide {
                lensRow
            } else {
                bodyRow
            }
            bottomRow
        }
        .padding(.vertical, 10)
        .camGlass(RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 12)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        // 本体／レンズや並びを切り替えるときは、動きを付けない（design-spec F20）
        .animation(nil, value: lensSide)
        .onChange(of: lensSide) { _, _ in note = nil }
    }

    /// 1 行目：本体｜レンズ、その中の並び、「すべて外す」
    private var topRow: some View {
        HStack(spacing: 8) {
            StripSwitch<Bool>(label: "写りの種類",
                        items: [.init(value: false, title: "本体", marked: chosenBody != nil),
                                .init(value: true, title: "レンズ", marked: chosenLens != nil)],
                        selection: $lensSide)
            if lensSide {
                if showsComputed {
                    StripSwitch<LensGroup>(label: "レンズの並び",
                                items: [.init(value: .effect, title: "ふつう", marked: chosenLens != nil && chosenLens?.computed == nil),
                                        .init(value: .computed, title: "計算", marked: chosenLens?.computed != nil)],
                                selection: Binding(get: { lensGroup }, set: { lensGroupChoice = $0; note = nil }))
                }
            } else {
                StripSwitch<BodyGroup>(label: "本体の並び", items: bodyGroupItems,
                            selection: Binding(get: { bodyGroup }, set: { bodyGroupChoice = $0; note = nil }))
            }
            Spacer(minLength: 0)
            if anyChosen {
                Button {
                    note = nil
                    chooseBody(nil)
                    chooseLens(nil)
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 36, height: Self.rowHeight)
                        .background(Color.clear.frame(width: 44, height: 44).contentShape(Rectangle()))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("すべて外す")
                .accessibilityHint("本体とレンズの写りを、どちらも「なし」にします")
                .accessibilityShowsLargeContentViewer { Text("すべて外す") }
            }
        }
        .frame(height: Self.rowHeight)
        .padding(.horizontal, 12)
    }

    private var bodyGroupItems: [StripSwitch<BodyGroup>.Item] {
        let g = chosenBody.map { Self.group(of: $0) }
        var items: [StripSwitch<BodyGroup>.Item] = [
            .init(value: .now, title: "いま", marked: g == .now),
            .init(value: .era, title: "年代", marked: g == .era)
        ]
        if showsFilms { items.append(.init(value: .film, title: "フィルム", marked: g == .film)) }
        return items
    }

    /// 2 行目（レンズ）：なし＋選んでいる並びの見本
    private var lensRow: some View {
        let group = lensGroup
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: Self.spacing) {
                    sample(name: "なし", detail: "レンズの写りを当てません", on: look.lens == nil && restingLens == nil, action: { note = nil; chooseLens(nil) }) { NoneFigure() }
                        .id(Self.noneID)
                    switch group {
                    case .effect:
                        ForEach(LensLook.effects) { l in
                            sample(name: l.name, detail: detail(l), on: look.lens == l, off: sideBlocked, resting: restingLens?.look == l,
                                   action: { note = nil; chooseLens(l) }) { LensFigure(lens: l) }
                                .id(l.rawValue)
                        }
                    case .computed:
                        // レンズ（計算）F71：型の処方から光線を追って計算する。写真だけ
                        ForEach(LensLook.computedLenses) { l in
                            let off = sideBlocked ?? computedBlocked(l)
                            sample(name: l.name, detail: detail(l), on: look.lens == l, off: off,
                                   explain: off != nil, resting: restingLens?.look == l,
                                   action: { note = nil; chooseLens(l) }) { LensFigure(lens: l) }
                                .id(l.rawValue)
                        }
                    }
                }
                .padding(.horizontal, Self.inset)
            }
            .onAppear {
                // 開いたとき・並びを替えたとき：選んでいる見本が見える位置まで送っておく（A6）
                proxy.scrollTo(chosenLens?.rawValue ?? Self.noneID, anchor: .center)
            }
        }
        .id(group)
    }

    /// 2 行目（本体）：なし＋選んでいる並び（いま／年代／フィルム）の見本
    private var bodyRow: some View {
        let group = bodyGroup
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: Self.spacing) {
                    sample(name: "なし", detail: "本体の写りを当てません", on: look.body == nil && restingBody == nil, action: { pick(nil) }) { NoneFigure() }
                        .id(Self.noneID)
                    switch group {
                    case .now:
                        ForEach(BodyLook.current) { b in
                            sample(name: b.name, detail: b.detail, on: look.body == b, off: sideBlocked, resting: restingBody?.look == b, action: { pick(b) }) { BodyFigure(look: b) }
                                .id(b.rawValue)
                        }
                    case .era:
                        ForEach(BodyLook.eras) { b in
                            // 平成デジカメ風・ガラケー風は 1080p の 24／30fps で録るので、解像度・フレームレートの上限（blocked）では止めない。
                            // 4K 60 などを選んでいても選べて、選ぶと 1080p になる（docs/02 F20）
                            let small = b.era?.isSmall == true
                            let off = small ? eraBlocked(b) : sideBlocked
                            sample(name: b.name, detail: b.detail, on: look.body == b, off: off,
                                   explain: small && off != nil, resting: restingBody?.look == b, action: { pick(b) }) { BodyFigure(look: b) }
                                .id(b.rawValue)
                        }
                    case .film:
                        // フィルム（F70）：写真だけ。使えない撮り方では薄くし、押すと説明の行に理由を出す
                        ForEach(BodyLook.films) { b in
                            let off = sideBlocked ?? filmBlocked(b)
                            sample(name: b.name, detail: b.detail, on: look.body == b, off: off,
                                   explain: off != nil, resting: restingBody?.look == b, action: { pick(b) }) { BodyFigure(look: b) }
                                .id(b.rawValue)
                        }
                    }
                }
                .padding(.horizontal, Self.inset)
            }
            .onAppear {
                // 開いたとき・並びを替えたとき：選んでいる見本が見える位置まで送っておく（列の送りは保存しない）
                proxy.scrollTo(chosenBody?.rawValue ?? Self.noneID, anchor: .center)
            }
        }
        .id(group)
    }

    private static let noneID = "look:none"

    private func pick(_ b: BodyLook?) {
        note = nil
        chooseBody(b)
    }

    /// 3 行目：説明と、選んでいるものの強さ。日付・絞りは、それを持つ写りを選んでいるときだけ。
    /// 理由（使えない見本を押したとき）を出しているあいだは、文が読めるように右の部品を出さない
    private var bottomRow: some View {
        HStack(spacing: 8) {
            Text(line)
                .font(.footnote)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityShowsLargeContentViewer { Text(line) }
            if note == nil {
                if showsDate {
                    dateChip
                }
                if lensSide, sideBlocked == nil, let l = look.lens, let design = l.computed {
                    apertureMenu(design)
                }
                if let strength {
                    Slider(value: Binding(get: { strength }, set: { setStrength(($0 * 20).rounded() / 20) }), in: 0...1)
                        .tint(Theme.ink)
                        .frame(width: 104)
                        .accessibilityLabel(lensSide ? "レンズの強さ" : "本体の強さ")
                        .accessibilityValue("\(Int((strength * 100).rounded()))%")
                    Text("\(Int((strength * 100).rounded()))%")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.ink)
                        .frame(width: 40, alignment: .trailing)
                        .accessibilityHidden(true)
                }
            }
        }
        .frame(height: Self.rowHeight)
        .padding(.horizontal, 16)
    }

    /// レンズ（計算）F71 の絞り。押すと、選べる F 値の一覧を出す
    private func apertureMenu(_ design: LensDesign) -> some View {
        let current = look.aperture ?? design.maxAperture
        return Menu {
            ForEach(design.stops, id: \.self) { f in
                Button {
                    setAperture(f)
                } label: {
                    if abs(f - current) < 0.01 {
                        Label(Self.fText(f), systemImage: "checkmark")
                    } else {
                        Text(Self.fText(f))
                    }
                }
                .accessibilityLabel(Self.fSpoken(f))
            }
        } label: {
            Text(Self.fText(current))
                .font(.footnote.monospacedDigit().weight(.semibold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 10)
                .frame(minWidth: 44, minHeight: 30)
                .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.4), lineWidth: 1))
                .background(Color.clear.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()))
                .contentShape(Capsule())
        }
        .accessibilityLabel("絞り")
        .accessibilityValue(Self.fSpoken(current))
        .accessibilityShowsLargeContentViewer { Text("絞り " + Self.fText(current)) }
    }

    /// F 値の表示（F1.4・F2・F11）
    static func fText(_ f: Double) -> String {
        f == f.rounded() ? "F\(Int(f))" : "F" + String(format: "%.1f", f)
    }

    /// F 値の読み上げ（エフ 1.4）
    static func fSpoken(_ f: Double) -> String {
        f == f.rounded() ? "エフ \(Int(f))" : "エフ " + String(format: "%.1f", f)
    }

    /// 日付を写し込む（F20）の切り替え。オンは白地に黒とチェックの印（色だけで伝えない）
    private var dateChip: some View {
        Button {
            setDate(!dateOn)
        } label: {
            HStack(spacing: 3) {
                if dateOn {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                }
                Text("日付")
                    .font(.footnote.weight(.semibold))
            }
            .foregroundStyle(dateOn ? Color.black : Theme.ink)
            .padding(.horizontal, 10)
            .frame(minWidth: 44, minHeight: 30)
            .background(Capsule().fill(dateOn ? Theme.ink : Color.clear))
            .overlay(Capsule().strokeBorder(Theme.ink.opacity(dateOn ? 0 : 0.4), lineWidth: 1))
            .background(Color.clear.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("日付を写し込む")
        .accessibilityValue(dateOn ? "オン" : "オフ")
        .accessibilityAddTraits(.isToggle)
        .accessibilityHint("撮った日付を右下に入れます。例：\(EraDate.spoken(for: Date()))")
        .accessibilityShowsLargeContentViewer {
            Text("日付を写し込む \(dateOn ? "オン" : "オフ")")
        }
    }

    /// off は、この見本を使えない理由（薄くする）。explain が true なら押せるままにして、押すと説明の行に理由を出す（選ばない）。
    /// explain が false なら押せなくする
    /// resting は、選んであるが今は当てていない見本（点線の枠と「休み」。A5）
    private func sample<Figure: View>(name: String, detail: String, on: Bool, off: String? = nil, explain: Bool = false,
                                      resting: Bool = false,
                                      action: @escaping () -> Void, @ViewBuilder figure: () -> Figure) -> some View {
        Button {
            if let off, explain {
                note = off
            } else {
                action()
            }
        } label: {
            VStack(spacing: 4) {
                figure()
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink, lineWidth: on ? 2 : 0))
                    .overlay {
                        if resting {
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(Theme.ink, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                        }
                    }
                Text(resting ? "休み・" + name : name)
                    .font(.caption2.weight(on || resting ? .bold : .regular))
                    .foregroundStyle(on || resting ? Theme.ink : Theme.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
            }
            .frame(width: Self.sampleWidth)
            .contentShape(Rectangle())
            // 休みの見本は、選んであることが読めるように薄くしすぎない
            .opacity(off == nil ? 1 : resting ? 0.6 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(off != nil && !explain)
        .accessibilityLabel(name + "。" + detail)
        .accessibilityValue((resting ? "選んでありますが、いまは休みです。" : "") + (off.map { "使用できません。" + $0 } ?? ""))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Text(name + "\n" + detail)
        }
    }
}

/// 帯の中の切り替え（本体｜レンズ、いま｜年代｜フィルムなど）。選んでいる所は白地に黒、選んでいるもののある所には点を付ける（色だけで伝えない）。
/// 見た目の高さは 30pt で、押せる範囲は 44pt
struct StripSwitch<Value: Hashable>: View {
    struct Item {
        let value: Value
        let title: String
        /// その中に、選んでいるものがあるか
        var marked = false
    }

    let label: String
    let items: [Item]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.value) { item in
                let on = item.value == selection
                Button {
                    selection = item.value
                } label: {
                    HStack(spacing: 3) {
                        Text(item.title)
                            .font(.footnote.weight(on ? .bold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        if item.marked {
                            Circle()
                                .frame(width: 5, height: 5)
                        }
                    }
                    .foregroundStyle(on ? Color.black : Theme.ink)
                    .padding(.horizontal, 9)
                    .frame(minWidth: 40, minHeight: 30)
                    .background(Capsule().fill(on ? Theme.ink : Color.clear))
                    .background(Color.clear.frame(minHeight: 44).contentShape(Rectangle()))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityValue(item.marked ? "選んでいるものがあります" : "")
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityShowsLargeContentViewer { Text(item.title) }
            }
        }
        .background(Capsule().fill(Theme.ink.opacity(0.12)))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// 「なし」の見本
private struct NoneFigure: View {
    var body: some View {
        Theme.surf.overlay(Image(systemName: "circle.slash").font(.system(size: 18)).foregroundStyle(Theme.dim))
    }
}

/// 本体の見本：色の四角。粒のあるものは点を重ねる（写真や製品の絵は使わない）。
/// 年代の写り（F20）は、特徴を図で重ねる（粒＝点、四隅の暗さ＝周りを暗く、フラッシュ＝中央の明るい丸、
/// 平成デジカメ風・ガラケー風＝画素のます目）。80年代風は赤と濃い青緑の 2 色の斜め分け
struct BodyFigure: View {
    let look: BodyLook

    var body: some View {
        let c = look.swatch
        let era = look.era
        Canvas { ctx, size in
            let w = size.width, h = size.height
            if let film = look.film {
                // フィルム（F70）：パトローネ（フィルムの缶）の図
                Self.drawCanister(look, film: film, in: &ctx, size: size)
                return
            }
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: c[0], green: c[1], blue: c[2])))
            if look == .era80 {
                var tri = Path()
                tri.move(to: CGPoint(x: w, y: 0))
                tri.addLine(to: CGPoint(x: w, y: h))
                tri.addLine(to: CGPoint(x: 0, y: h))
                tri.closeSubpath()
                ctx.fill(tri, with: .color(Color(red: 0.05, green: 0.33, blue: 0.36)))
            }
            if let era, era.flashStops > 0 {
                ctx.fill(Path(ellipseIn: CGRect(x: w * 0.2, y: h * 0.2, width: w * 0.6, height: h * 0.6)), with: .radialGradient(
                    Gradient(colors: [.white.opacity(0.55), .white.opacity(0)]),
                    center: CGPoint(x: w / 2, y: h / 2), startRadius: 0, endRadius: w * 0.3))
            }
            let grain = era?.grain ?? look.film.map { $0.grain } ?? look.grain
            if grain > 0 {
                // 決まった並びの点（描くたびに変わらないよう、乱数は使わない）。粒が強いほど多く
                var seed: UInt32 = 12345
                let count = era == nil ? 70 : Int(40 + grain * 1000)
                for _ in 0..<count {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    let x = Double(seed >> 16 & 0xFF) / 255 * w
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    let y = Double(seed >> 16 & 0xFF) / 255 * h
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    let light = seed >> 16 & 1 == 0
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.4, height: 1.4)),
                             with: .color((light ? Color.white : Color.black).opacity(0.35)))
                }
            }
            if let era, era.isSmall {
                // 画素のます目（ガラケー風は粗く）
                let cell = look == .keitai ? w / 6 : w / 10
                var grid = Path()
                var x = cell
                while x < w { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: h)); x += cell }
                var y = cell
                while y < h { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: w, y: y)); y += cell }
                ctx.stroke(grid, with: .color(.black.opacity(0.22)), lineWidth: 1)
            }
            if let era, era.vignetteStops > 0 {
                let dark = min(era.vignetteStops / 1.5, 1) * 0.75
                let start = era.vignetteStart.map { w * (0.2 + 0.2 * $0) } ?? w * 0.3
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                    Gradient(colors: [.black.opacity(0), .black.opacity(dark)]),
                    center: CGPoint(x: w / 2, y: h / 2), startRadius: start, endRadius: w * 0.75))
            }
        }
        .accessibilityHidden(true)
    }

    /// パトローネの図：フィルムごとにラベルの柄を変える（自然ネガ＝丘と日、暖色ネガ＝夕焼け、高感度ネガ＝夜の粒、
    /// 映画ネガ＝赤くにじむ光、鮮やかポジ＝濃い 3 色、自然ポジ＝細い 3 本線、白黒＝灰色の段、硬調白黒＝白と黒の斜め割り）。
    /// 引き出したフィルムは種類の色（ネガは地の濃度から出したオレンジ、ポジは黒、白黒は灰色）。実在の製品の柄は使わない
    private static func drawCanister(_ look: BodyLook, film: FilmStock, in ctx: inout GraphicsContext, size: CGSize) {
        let u = Double(min(size.width, size.height)) / 112
        let dx = (Double(size.width) - 112 * u) / 2, dy = (Double(size.height) - 112 * u) / 2
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
            CGRect(x: dx + x * u, y: dy + y * u, width: w * u, height: h * u)
        }
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: dx + x * u, y: dy + y * u) }
        func rgb(_ hex: UInt32, _ opacity: Double = 1) -> Color {
            Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255).opacity(opacity)
        }
        let ground = rgb(0x1C1C1F)
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(ground))

        // 引き出したフィルムと送り穴
        let base: Color
        switch film.kind {
        case .negative:
            // 地の濃度を透過の色に直す（見やすいよう少し明るく）
            let t = [film.dMin.x, film.dMin.y, film.dMin.z].map { min(1, pow(10, -$0 * 0.75) * 1.15) }
            base = Color(red: t[0], green: t[1], blue: t[2])
        case .reversal: base = rgb(0x121214)
        case .mono: base = rgb(0x4D4D4F)
        }
        ctx.fill(Path(box(62, 40, 40, 46)), with: .color(base))
        let hole = film.kind == .reversal ? rgb(0x77777A) : ground
        for y in [44.0, 77.0] {
            for x in [70.0, 82.0, 94.0] {
                ctx.fill(Path(roundedRect: box(x, y, 7, 5), cornerRadius: u), with: .color(hole))
            }
        }

        // 缶の胴（ラベル）。左上が (24, 26)、幅 46、高さ 68
        let body = box(24, 26, 46, 68)
        func band(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ c: Color) {
            ctx.fill(Path(box(24 + x, 26 + y, w, h)), with: .color(c))
        }
        func dot(_ x: Double, _ y: Double, _ r: Double, _ c: Color) {
            ctx.fill(Path(ellipseIn: box(24 + x - r, 26 + y - r, r * 2, r * 2)), with: .color(c))
        }
        switch look {
        case .filmWarm:
            ctx.fill(Path(body), with: .linearGradient(Gradient(colors: [rgb(0xF7B54A), rgb(0xD9523A)]),
                                                       startPoint: CGPoint(x: body.midX, y: body.minY), endPoint: CGPoint(x: body.midX, y: body.maxY)))
            dot(23, 42, 15, rgb(0xFFE6A8))
            band(0, 42, 46, 26, rgb(0x9C2F2A))
            band(6, 48, 34, 2.5, rgb(0xFFE6A8, 0.7))
            band(12, 55, 22, 2.5, rgb(0xFFE6A8, 0.45))
        case .filmFast:
            band(0, 0, 46, 68, rgb(0x1C2148))
            let grains: [(Double, Double, Double)] = [(6, 8, 1.6), (18, 5, 1.1), (33, 9, 1.8), (41, 18, 1.2), (10, 22, 1.3), (25, 19, 2.0),
                                                      (37, 30, 1.4), (7, 36, 1.9), (20, 34, 1.1), (30, 42, 1.6), (41, 46, 1.2), (13, 48, 1.5),
                                                      (24, 54, 1.2), (36, 58, 1.8), (8, 60, 1.2)]
            for (x, y, r) in grains { dot(x, y, r, .white.opacity(0.9)) }
            band(0, 28, 46, 6, rgb(0xF2B23A))
        case .filmCinema:
            band(0, 0, 46, 68, rgb(0x0E3A40))
            band(0, 8, 46, 2, rgb(0xE9E2D0))
            band(0, 58, 46, 2, rgb(0xE9E2D0))
            let glow = box(24 + 23 - 17, 26 + 33 - 17, 34, 34)
            ctx.fill(Path(ellipseIn: glow), with: .radialGradient(
                Gradient(colors: [rgb(0xFF3B2F, 0.95), rgb(0xFF3B2F, 0)]),
                center: CGPoint(x: glow.midX, y: glow.midY), startRadius: 0, endRadius: glow.width / 2))
            dot(23, 33, 3.2, .white)
        case .slideVivid:
            band(0, 0, 46, 23, rgb(0x1848D8))
            band(0, 23, 46, 22, rgb(0xE0218A))
            band(0, 45, 46, 23, rgb(0xFF7A1A))
            band(0, 22, 46, 1.5, .white)
            band(0, 44.5, 46, 1.5, .white)
        case .slideNatural:
            band(0, 0, 46, 68, rgb(0xDFEAF2))
            band(8, 25, 30, 3.5, rgb(0x5AA0D8))
            band(8, 32, 30, 3.5, rgb(0x6FAE7A))
            band(8, 39, 30, 3.5, rgb(0xD9A56A))
        case .monoClassic:
            let steps: [UInt32] = [0xECECEC, 0xBDBDBD, 0x8C8C8C, 0x5C5C5C, 0x303030]
            for (j, c) in steps.enumerated() { band(0, Double(j) * 13.6, 46, 13.7, rgb(c)) }
        case .monoHard:
            band(0, 0, 46, 68, rgb(0xF4F4F4))
            var half = Path()
            half.move(to: at(70, 26))
            half.addLine(to: at(70, 94))
            half.addLine(to: at(24, 94))
            half.closeSubpath()
            ctx.fill(half, with: .color(rgb(0x0B0B0C)))
        default:
            // 自然ネガ（ほかの本体がここへ来ることはない）
            band(0, 0, 46, 68, rgb(0xECDFC8))
            dot(30, 24, 7, rgb(0xE58A4A))
            var hill = Path()
            hill.move(to: at(24, 76))
            hill.addQuadCurve(to: at(54, 72), control: at(40, 60))
            hill.addQuadCurve(to: at(70, 66), control: at(68, 84))
            hill.addLine(to: at(70, 94))
            hill.addLine(to: at(24, 94))
            hill.closeSubpath()
            ctx.fill(hill, with: .color(rgb(0x7FA07A)))
        }
        // 円筒の丸みの陰
        ctx.fill(Path(body), with: .linearGradient(
            Gradient(stops: [.init(color: .black.opacity(0.35), location: 0),
                             .init(color: .white.opacity(0.18), location: 0.35),
                             .init(color: .black.opacity(0.4), location: 1)]),
            startPoint: CGPoint(x: body.minX, y: body.midY), endPoint: CGPoint(x: body.maxX, y: body.midY)))
        // 金属のふたと底（映画ネガは黒い缶）
        let dark = look == .filmCinema
        func metal(_ r: CGRect) -> GraphicsContext.Shading {
            .linearGradient(Gradient(stops: [.init(color: Color(white: dark ? 0.23 : 0.55), location: 0),
                                             .init(color: Color(white: dark ? 0.47 : 0.95), location: 0.35),
                                             .init(color: Color(white: dark ? 0.14 : 0.43), location: 1)]),
                            startPoint: CGPoint(x: r.minX, y: r.midY), endPoint: CGPoint(x: r.maxX, y: r.midY))
        }
        let nub = box(40, 10, 14, 10), top = box(22, 18, 50, 8), bottom = box(22, 92, 50, 8)
        ctx.fill(Path(roundedRect: nub, cornerRadius: 2 * u), with: metal(nub))
        ctx.fill(Path(roundedRect: top, cornerRadius: 3 * u), with: metal(top))
        ctx.fill(Path(roundedRect: bottom, cornerRadius: 3 * u), with: metal(bottom))
    }
}

/// レンズの見本：暗い面に、ボケの形（小さい丸・大きい丸・やわらかい丸・輪・縦長の楕円）と四隅の暗さを描いた図。
/// 計算するレンズ（F71）は、処方から描いた断面の線
struct LensFigure: View {
    let lens: LensLook

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            if let design = lens.computed {
                // 計算するレンズ（F71）：処方から描いた断面の線
                Self.drawSection(design, lens: lens, in: &ctx, size: size)
                return
            }
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.16, green: 0.17, blue: 0.19)))
            let ink = Color.white
            func rect(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> CGRect {
                CGRect(x: cx * w - rx * w, y: cy * h - ry * h, width: rx * w * 2, height: ry * h * 2)
            }
            let spots: [(Double, Double, Double)] = [(0.36, 0.42, 1), (0.68, 0.60, 0.8), (0.60, 0.26, 0.6)]
            for (x, y, k) in spots {
                switch lens.sample {
                case .small:
                    ctx.fill(Path(ellipseIn: rect(x, y, 0.09 * k, 0.09 * k)), with: .color(ink.opacity(0.55)))
                case .large:
                    ctx.fill(Path(ellipseIn: rect(x, y, 0.2 * k, 0.2 * k)), with: .color(ink.opacity(0.4)))
                case .soft:
                    let r = rect(x, y, 0.22 * k, 0.22 * k)
                    ctx.fill(Path(ellipseIn: r), with: .radialGradient(
                        Gradient(colors: [ink.opacity(0.55), ink.opacity(0)]),
                        center: CGPoint(x: r.midX, y: r.midY), startRadius: 0, endRadius: r.width / 2))
                case .ring:
                    let r = rect(x, y, 0.17 * k, 0.17 * k)
                    ctx.fill(Path(ellipseIn: r), with: .color(ink.opacity(0.2)))
                    ctx.stroke(Path(ellipseIn: r.insetBy(dx: 1, dy: 1)), with: .color(ink.opacity(0.75)), lineWidth: 1.5)
                case .oval:
                    ctx.fill(Path(ellipseIn: rect(x, y, 0.12 * k, 0.18 * k)), with: .color(ink.opacity(0.4)))
                case .polygon:
                    // 計算するレンズ（F71）：絞りの羽根の多角形のボケ
                    let r = rect(x, y, 0.16 * k, 0.16 * k)
                    let n = lens.computed?.blades ?? 7
                    var poly = Path()
                    for i in 0..<n {
                        let a = Double(i) / Double(n) * 2 * Double.pi - Double.pi / 2
                        let pt = CGPoint(x: r.midX + cos(a) * r.width / 2, y: r.midY + sin(a) * r.height / 2)
                        if i == 0 { poly.move(to: pt) } else { poly.addLine(to: pt) }
                    }
                    poly.closeSubpath()
                    ctx.fill(poly, with: .color(ink.opacity(0.45)))
                }
            }
            if lens.sample == .oval {
                // 横に伸びる光の筋
                ctx.fill(Path(CGRect(x: 0, y: 0.42 * h - 0.5, width: w, height: 1)),
                         with: .color(Color(red: 0.55, green: 0.75, blue: 1).opacity(0.8)))
            }
            // 四隅の暗さ（数値の段に合わせて濃くする）
            let dark = min(lens.spec.vignetteStops / 1.5, 1) * 0.75
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                Gradient(colors: [.black.opacity(0), .black.opacity(dark)]),
                center: CGPoint(x: w / 2, y: h / 2), startRadius: w * 0.3, endRadius: w * 0.75))
        }
        .accessibilityHidden(true)
    }

    /// 断面の図：処方の面（曲がり・間隔・有効半径）をそのまま縮めて、ガラスの輪郭を白い線で描く。
    /// レンズごとに色を変え、うしろにそのレンズらしいボケを薄く置く（ガウス＝角のある多角形、三枚玉＝縁の明るい輪、
    /// ペッツバール＝まん中を囲んで回る楕円、中望遠＝大きくやわらかい丸、レトロフォーカス＝光の筋）
    private static func drawSection(_ design: LensDesign, lens: LensLook, in ctx: inout GraphicsContext, size: CGSize) {
        let w = Double(size.width), h = Double(size.height)
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.11, green: 0.11, blue: 0.12)))
        let tint: Color
        switch lens {
        case .calcTriplet50: tint = Color(red: 1.0, green: 0.77, blue: 0.42)
        case .calcPetzval85: tint = Color(red: 1.0, green: 0.56, blue: 0.72)
        case .calcTele85: tint = Color(red: 0.62, green: 0.89, blue: 0.54)
        case .calcRetro28: tint = Color(red: 0.72, green: 0.61, blue: 1.0)
        default: tint = Color(red: 0.44, green: 0.85, blue: 1.0)
        }
        // うしろのボケ（112 のます目で位置を決めて縮める）
        let u = min(w, h) / 112
        let bx = (w - 112 * u) / 2, by = (h - 112 * u) / 2
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: bx + x * u, y: by + y * u) }
        func disc(_ x: Double, _ y: Double, _ r: Double) -> CGRect {
            CGRect(x: bx + (x - r) * u, y: by + (y - r) * u, width: r * 2 * u, height: r * 2 * u)
        }
        func polygon(_ x: Double, _ y: Double, _ r: Double, sides: Int) -> Path {
            var path = Path()
            for i in 0..<max(3, sides) {
                let a = Double(i) / Double(max(3, sides)) * 2 * Double.pi + 0.3
                let p = at(x + r * cos(a), y + r * sin(a))
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.closeSubpath()
            return path
        }
        switch lens {
        case .calcTriplet50:
            for (x, y, r) in [(32.0, 34.0, 20.0), (78.0, 44.0, 15.0), (62.0, 82.0, 22.0)] {
                ctx.fill(Path(ellipseIn: disc(x, y, r)), with: .color(tint.opacity(0.06)))
                ctx.stroke(Path(ellipseIn: disc(x, y, r)), with: .color(tint.opacity(0.6)), lineWidth: max(1, 2.4 * u))
            }
        case .calcPetzval85:
            for i in 0..<8 {
                let a = Double(i) / 8 * 2 * Double.pi
                let c = at(56 + 38 * cos(a), 56 + 38 * sin(a))
                let oval = Path(ellipseIn: CGRect(x: -7 * u, y: -15 * u, width: 14 * u, height: 30 * u))
                    .applying(CGAffineTransform(translationX: c.x, y: c.y).rotated(by: a))
                ctx.fill(oval, with: .color(tint.opacity(0.36)))
            }
        case .calcTele85:
            let r = disc(56, 56, 46)
            ctx.fill(Path(ellipseIn: r), with: .radialGradient(
                Gradient(colors: [tint.opacity(0.55), tint.opacity(0)]),
                center: CGPoint(x: r.midX, y: r.midY), startRadius: 0, endRadius: r.width / 2))
        case .calcRetro28:
            var beams = Path()
            let count = max(3, design.blades) * 2
            for i in 0..<count {
                let a = Double(i) / Double(count) * 2 * Double.pi + 0.2
                beams.move(to: at(84, 30))
                beams.addLine(to: at(84 + 60 * cos(a), 30 + 60 * sin(a)))
            }
            ctx.stroke(beams, with: .color(tint.opacity(0.45)), lineWidth: max(0.75, 1.6 * u))
            ctx.fill(Path(ellipseIn: disc(84, 30, 5)), with: .color(tint.opacity(0.9)))
        default:
            ctx.fill(polygon(34, 36, 24, sides: design.blades), with: .color(tint.opacity(0.30)))
            ctx.fill(polygon(76, 74, 30, sides: design.blades), with: .color(tint.opacity(0.22)))
        }
        let surfaces = design.surfaces
        var zs: [Double] = []
        var z = 0.0
        for f in surfaces { zs.append(z); z += f.thickness }
        guard let lastZ = zs.last, let tallest = surfaces.map(\.semiDiameter).max(), tallest > 0 else { return }
        let pad = min(w, h) * 0.09
        let x0 = -1.0, x1 = lastZ + 1
        let k = min((w - 2 * pad) / (x1 - x0), (h - 2 * pad) / (2 * tallest))
        let ox = pad + ((w - 2 * pad) - (x1 - x0) * k) / 2 - x0 * k
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: ox + x * k, y: h / 2 - y * k) }
        // 球面の、高さ y でのへこみ（平面は 0）
        func sag(_ r: Double, _ y: Double) -> Double {
            guard r != 0 else { return 0 }
            let yy = min(abs(y), abs(r) * 0.999)
            let root = (r * r - yy * yy).squareRoot()
            return r > 0 ? r - root : r + root
        }
        func reach(_ f: LensDesign.Surface) -> Double {
            f.radius == 0 ? f.semiDiameter : min(f.semiDiameter, abs(f.radius) * 0.98)
        }
        let line = max(1, min(w, h) / 52 * 1.1)
        let ink = Color.white.opacity(0.92)
        let steps = 12
        for i in 0..<max(0, surfaces.count - 1) where surfaces[i].nd > 1 {
            let a = surfaces[i], b = surfaces[i + 1]
            let h1 = reach(a), h2 = reach(b), edge = max(h1, h2)
            var glass = Path()
            for j in 0...steps {
                let y = h1 * (2 * Double(j) / Double(steps) - 1)
                let p = pt(zs[i] + sag(a.radius, y), y)
                if j == 0 { glass.move(to: p) } else { glass.addLine(to: p) }
            }
            glass.addLine(to: pt(zs[i] + sag(a.radius, h1), edge))
            glass.addLine(to: pt(zs[i + 1] + sag(b.radius, h2), edge))
            for j in 0...steps {
                let y = h2 * (1 - 2 * Double(j) / Double(steps))
                glass.addLine(to: pt(zs[i + 1] + sag(b.radius, y), y))
            }
            glass.addLine(to: pt(zs[i + 1] + sag(b.radius, h2), -edge))
            glass.addLine(to: pt(zs[i] + sag(a.radius, h1), -edge))
            glass.closeSubpath()
            ctx.fill(glass, with: .color(tint.opacity(0.42)))
            ctx.stroke(glass, with: .color(ink), style: StrokeStyle(lineWidth: line, lineJoin: .round))
        }
        for (f, zv) in zip(surfaces, zs) where f.isStop {
            var stop = Path()
            for side in [1.0, -1.0] {
                stop.move(to: pt(zv, side * f.semiDiameter))
                stop.addLine(to: pt(zv, side * (tallest + 1.5)))
            }
            ctx.stroke(stop, with: .color(tint), style: StrokeStyle(lineWidth: line * 1.4, lineCap: .round))
        }
    }
}

/// S-10 写りの一覧（設定の中）。見るだけ（選ぶのはカメラ画面の「写り」）
struct LookListScreen: View {
    var body: some View {
        List {
            Section("本体（色・明暗・粒・輪郭）") {
                ForEach(BodyLook.current) { b in
                    row(name: b.name, detail: b.detail) { BodyFigure(look: b) }
                }
            }
            Section {
                ForEach(LensLook.effects) { l in
                    row(name: l.name, detail: l.detail) { LensFigure(lens: l) }
                }
            } header: {
                Text("レンズ（ボケ・四隅の暗さ・ゆがみ・にじみ）")
            } footer: {
                Text("特徴をまねた疑似の効果です。実際のカメラやレンズと同じ写りにはなりません。選ぶのはカメラ画面の「写り」です。\nProRAW・スロー・空間ビデオ・ProRes Log・書類では使えません。ビデオは SDR で録り、4K は 30fps まで、1080p は 60fps までです。前後同時撮影では本体だけ使えます。背景のボケは「ポートレート」で撮った写真に付きます。")
                    .foregroundStyle(Theme.secondaryText)
            }
            // 年代（F20）。見るだけ
            Section {
                ForEach(BodyLook.eras) { b in
                    row(name: b.name, detail: b.detail) { BodyFigure(look: b) }
                }
            } header: {
                Text("年代（色・粒・画質・日付）")
            } footer: {
                Text("年代の写りは「本体」の 1 つです。いまの本体とは同時に選べません。レンズと LUT とは重ねられます。\n平成デジカメ風は約 3MP、ガラケー風は 0.3MP の写真で保存します。ビデオは 1080p で記録し、見た目だけを当時の画質にします。\n80年代風・90年代風・平成デジカメ風では、撮った日付を右下に写し込めます（カメラ画面の「写り」で選びます）。\n平成デジカメ風とガラケー風は、ポートレートとシネマティックでは使えません。")
                    .foregroundStyle(Theme.secondaryText)
            }
            // レンズ（計算）F71。見るだけ。実機で確かめるまで Experimental.enabled のときだけ出す
            if Experimental.enabled {
                Section {
                    ForEach(LensLook.computedLenses) { l in
                        row(name: l.name, detail: l.detail) { LensFigure(lens: l) }
                    }
                } header: {
                    Text("レンズ（計算）")
                } footer: {
                    Text("昔からあるレンズの型を、自前で近似した設計（面の形・ガラス・絞り）から光線を追って計算します。実在の製品の写りではありません。\n写真だけで使えます。背景のボケは「ポートレート」で撮った写真に付き、ふつうの写真とフィルムでは、ゆがみ・収差・周辺の落ちだけです。絞りは「写り」で選びます。プレビューは目安です。")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            // フィルム（F70）。見るだけ。実機で確かめるまで Experimental.enabled のときだけ出す
            if Experimental.enabled {
                Section {
                    ForEach(BodyLook.films) { b in
                        row(name: b.name, detail: b.detail) { BodyFigure(look: b) }
                    }
                } header: {
                    Text("フィルム（ProRAW から現像）")
                } footer: {
                    Text("撮った ProRAW の光をフィルムに当てたとして、ネガ（またはリバーサル）を計算で作り、スキャナーのように読んで HEIF で保存します。数値はフィルムの種類の性質に似せた近似で、実在のフィルムと同じ写りにはなりません。\n写真だけで使えます。ProRAW を撮れる機種の後ろのカメラだけです。ポートレート・同時撮影・LUT・連写とは組めません。レンズの写り（ボケ以外）は重ねられます。プレビューは目安です。")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .navigationTitle("写り")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row<Figure: View>(name: String, detail: String, @ViewBuilder figure: () -> Figure) -> some View {
        HStack(alignment: .top, spacing: 12) {
            figure()
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
