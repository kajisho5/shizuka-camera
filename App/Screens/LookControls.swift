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

/// 「写り」を選ぶ帯（F19、S-01-look・-look-lens）。本体｜レンズの切り替え、なし＋見本、説明の 1 行、強さ。
/// 本体の側は「いま」の 5 つと「年代」の 6 つ（F20、S-01-era）を 1 本の列に見出しを付けて並べ、年代の 3 つでは日付の行を出す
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
    /// 本体の列をどこまで送ったか（見出しを帯の左端に残すのに使う）
    @State private var scrolled: CGFloat = 0

    // 見本の並びの寸法（見出しの位置の計算に使う）：列の左右の余白 12、見本の幅 76、間 10、並びの間の線 1
    private static let inset: CGFloat = 12
    private static let sampleWidth: CGFloat = 76
    private static let spacing: CGFloat = 10
    /// 見出しを残す帯の左端（帯の内側の x。モックの x 32）と、見出しの幅の目安（押し出すのに使う）
    private static let stickyX: CGFloat = 20
    private static let headerWidth: CGFloat = 30
    /// 見出しの列の中の位置（見本の図の左端）
    private static let nowHeaderX = inset + (sampleWidth - 52) / 2
    private static let eraHeaderX = inset + CGFloat(BodyLook.current.count + 1) * (sampleWidth + spacing) + 1 + spacing + (sampleWidth - 52) / 2
    private static let filmHeaderX = eraHeaderX + CGFloat(BodyLook.eras.count) * (sampleWidth + spacing) + 1 + spacing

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

    /// 日付の行を出すか（本体の側で、80年代風・90年代風・平成デジカメ風を選んでいるとき）
    private var showsDate: Bool { !lensSide && sideBlocked == nil && look.body?.era?.allowsDate == true }

    var body: some View {
        VStack(spacing: 10) {
            Picker("写りの種類", selection: $lensSide) {
                Text("本体").tag(false)
                Text("レンズ").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            if lensSide {
              ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .bottom, spacing: Self.spacing) {
                        sample(name: "なし", detail: "レンズの写りを当てません", on: look.lens == nil && restingLens == nil, action: { note = nil; chooseLens(nil) }) { NoneFigure() }
                            .id(Self.noneID)
                        ForEach(LensLook.effects) { l in
                            sample(name: l.name, detail: detail(l), on: look.lens == l, off: sideBlocked, resting: restingLens?.look == l,
                                   action: { note = nil; chooseLens(l) }) { LensFigure(lens: l) }
                                .id(l.rawValue)
                        }
                        if showsComputed {
                            Rectangle().fill(Theme.faint)
                                .frame(width: 1, height: 64)
                                .padding(.bottom, 6)
                                .accessibilityHidden(true)
                            // レンズ（計算）F71：型の処方から光線を追って計算する。写真だけ
                            ForEach(LensLook.computedLenses) { l in
                                let off = sideBlocked ?? computedBlocked(l)
                                let figure = sample(name: l.name, detail: detail(l), on: look.lens == l, off: off,
                                                    explain: off != nil, resting: restingLens?.look == l,
                                                    action: { note = nil; chooseLens(l) }) { LensFigure(lens: l) }
                                if l == LensLook.computedLenses.first {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("計算")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(Theme.dim)
                                            .fixedSize()
                                            .frame(minHeight: 14)
                                            .padding(.leading, (Self.sampleWidth - 52) / 2)
                                            .accessibilityAddTraits(.isHeader)
                                        figure
                                    }
                                    .id(l.rawValue)
                                } else {
                                    figure.id(l.rawValue)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Self.inset)
                }
                .onAppear {
                    // 開いたとき：選んでいる見本が見える位置まで送っておく（本体の列と同じ。A6）
                    proxy.scrollTo((look.lens ?? restingLens?.look)?.rawValue ?? Self.noneID, anchor: .center)
                }
              }
            } else {
                bodyRow
            }
            Text(line)
                .font(.footnote)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
            if showsDate {
                dateRow
            }
            if lensSide, sideBlocked == nil, let l = look.lens, let design = l.computed {
                apertureRow(design)
            }
            HStack(spacing: 10) {
                Text("強さ")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(strength == nil ? Theme.dim : Theme.ink)
                    .accessibilityHidden(true)
                if let strength {
                    Slider(value: Binding(get: { strength }, set: { setStrength(($0 * 20).rounded() / 20) }), in: 0...1)
                        .tint(Theme.ink)
                        .accessibilityLabel(lensSide ? "レンズの強さ" : "本体の強さ")
                        .accessibilityValue("\(Int((strength * 100).rounded()))%")
                } else {
                    // 「なし」のあいだは動かせない見た目（線だけ、値は「―」）
                    Capsule().fill(Theme.dim.opacity(0.5))
                        .frame(height: 2)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .accessibilityElement()
                        .accessibilityLabel(lensSide ? "レンズの強さ" : "本体の強さ")
                        .accessibilityValue(sideBlocked.map { "使用できません。" + $0 } ?? "なしを選んでいるので、使用できません")
                }
                Text(strength.map { "\(Int(($0 * 100).rounded()))%" } ?? "―")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(strength == nil ? Theme.dim : Theme.ink)
                    .frame(width: 44, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
        }
        .padding(.vertical, 10)
        .camGlass(RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal, 12)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        // 本体／レンズの切り替えや日付の行で高さが変わるときは、伸び縮みの動きを付けない（design-spec F20）
        .animation(nil, value: lensSide)
        .onChange(of: lensSide) { _, _ in note = nil }
        .animation(nil, value: showsDate)
    }

    /// 本体の列：「いま」（なし＋5 つ）と「年代」（6 つ）。見出しは並びの頭の見本の上に付いて列といっしょに動き、
    /// 見えている並びの見出しは帯の左端に残る（次の見出しが来ると押し出される）
    private var bodyRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: Self.spacing) {
                    VStack(alignment: .leading, spacing: 4) {
                        header("いま", shift: nowShift) { scroll(proxy, to: Self.noneID) }
                        sample(name: "なし", detail: "本体の写りを当てません", on: look.body == nil && restingBody == nil, action: { pick(nil) }) { NoneFigure() }
                            .id(Self.noneID)
                    }
                    ForEach(BodyLook.current) { b in
                        sample(name: b.name, detail: b.detail, on: look.body == b, off: sideBlocked, resting: restingBody?.look == b, action: { pick(b) }) { BodyFigure(look: b) }
                            .id(b.rawValue)
                    }
                    // 並びの間の細い線（色だけでなく見出しの文字でも分ける）
                    Rectangle().fill(Theme.faint)
                        .frame(width: 1, height: 64)
                        .padding(.bottom, 6)
                        .accessibilityHidden(true)
                    ForEach(BodyLook.eras) { b in
                        // 平成デジカメ風・ガラケー風は 1080p の 24／30fps で録るので、解像度・フレームレートの上限（blocked）では止めない。
                        // 4K 60 などを選んでいても選べて、選ぶと 1080p になる（docs/02 F20）
                        let small = b.era?.isSmall == true
                        let off = small ? eraBlocked(b) : sideBlocked
                        let figure = sample(name: b.name, detail: b.detail, on: look.body == b, off: off,
                                            explain: small && off != nil, resting: restingBody?.look == b, action: { pick(b) }) { BodyFigure(look: b) }
                        if b == BodyLook.eras.first {
                            VStack(alignment: .leading, spacing: 4) {
                                header("年代", shift: eraShift) { scroll(proxy, to: b.rawValue) }
                                figure
                            }
                            .id(b.rawValue)
                        } else {
                            figure.id(b.rawValue)
                        }
                    }
                    if showsFilms {
                        Rectangle().fill(Theme.faint)
                            .frame(width: 1, height: 64)
                            .padding(.bottom, 6)
                            .accessibilityHidden(true)
                        // フィルム（F70）：写真だけ。使えない撮り方では薄くし、押すと説明の行に理由を出す
                        ForEach(BodyLook.films) { b in
                            let off = sideBlocked ?? filmBlocked(b)
                            let figure = sample(name: b.name, detail: b.detail, on: look.body == b, off: off,
                                                explain: off != nil, resting: restingBody?.look == b, action: { pick(b) }) { BodyFigure(look: b) }
                            if b == BodyLook.films.first {
                                VStack(alignment: .leading, spacing: 4) {
                                    header("フィルム", shift: filmShift) { scroll(proxy, to: b.rawValue) }
                                    figure
                                }
                                .id(b.rawValue)
                            } else {
                                figure.id(b.rawValue)
                            }
                        }
                    }
                }
                .padding(.horizontal, Self.inset)
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x + $0.contentInsets.leading } action: { _, x in
                scrolled = x
            }
            .onAppear {
                // 開いたとき：選んでいる見本が見える位置まで送っておく（列の送りは保存しない）
                proxy.scrollTo((look.body ?? restingBody?.look)?.rawValue ?? Self.noneID, anchor: .center)
            }
        }
    }

    private static let noneID = "body:none"

    private func pick(_ b: BodyLook?) {
        note = nil
        chooseBody(b)
    }

    private func scroll(_ proxy: ScrollViewProxy, to id: String) {
        if reduceMotion {
            proxy.scrollTo(id, anchor: .leading)
        } else {
            withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(id, anchor: .leading) }
        }
    }

    /// 「年代」の見出しをずらす量（帯の左端より左へ送られたら、左端に残す。「フィルム」の見出しが来たら押し出される）
    private var eraShift: CGFloat {
        let era = Self.eraHeaderX - scrolled
        let stay = max(0, Self.stickyX - era)
        guard showsFilms else { return stay }
        let film = Self.filmHeaderX - scrolled + filmShift
        return max(0, min(Self.stickyX - era, film - Self.headerWidth - 4 - era))
    }

    /// 「フィルム」の見出しをずらす量（左端に残す）
    private var filmShift: CGFloat { max(0, Self.stickyX - (Self.filmHeaderX - scrolled)) }

    /// 「いま」の見出しをずらす量（左端に残す。「年代」の見出しが来たら押し出される）
    private var nowShift: CGFloat {
        let now = Self.nowHeaderX - scrolled
        let era = Self.eraHeaderX - scrolled + eraShift
        return max(0, min(Self.stickyX - now, era - Self.headerWidth - 4 - now))
    }

    /// 並びの見出し。押すとその並びの頭まで送る。VoiceOver では見出し（ローターの見出しで並びの間を飛べる）
    private func header(_ title: String, shift: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Theme.dim)
                .fixedSize()
                .frame(minHeight: 14)
                .contentShape(Rectangle())
                // 見た目と並びは変えずに、押せる範囲だけ 44pt 四方に広げる（D4）
                .background(Color.clear.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()))
        }
        .buttonStyle(.plain)
        .padding(.leading, (Self.sampleWidth - 52) / 2)
        .offset(x: shift)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint("その並びの頭へ送ります")
        .accessibilityShowsLargeContentViewer { Text(title) }
    }

    /// レンズ（計算）F71 の絞り。選べる F 値を横に並べる（選んでいるものは白地に黒）
    private func apertureRow(_ design: LensDesign) -> some View {
        let current = look.aperture ?? design.maxAperture
        return HStack(spacing: 10) {
            Text("絞り")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityHidden(true)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(design.stops, id: \.self) { f in
                        let on = abs(f - current) < 0.01
                        Button {
                            setAperture(f)
                        } label: {
                            Text(Self.fText(f))
                                .font(.footnote.monospacedDigit().weight(on ? .bold : .regular))
                                .foregroundStyle(on ? Color.black : Theme.ink)
                                .padding(.horizontal, 10)
                                .frame(minWidth: 44, minHeight: 32)
                                .background(Capsule().fill(on ? Theme.ink : Color.clear))
                                .overlay(Capsule().strokeBorder(Theme.ink.opacity(on ? 0 : 0.4), lineWidth: 1))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("絞り " + Self.fSpoken(f))
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    /// F 値の表示（F1.4・F2・F11）
    static func fText(_ f: Double) -> String {
        f == f.rounded() ? "F\(Int(f))" : "F" + String(format: "%.1f", f)
    }

    /// F 値の読み上げ（エフ 1.4）
    static func fSpoken(_ f: Double) -> String {
        f == f.rounded() ? "エフ \(Int(f))" : "エフ " + String(format: "%.1f", f)
    }

    /// 日付を写し込む（F20）。1 行で、入らないときは見本の書式を先に省き、それでも入らなければ末尾を省く。スイッチは省かない
    private var dateRow: some View {
        let today = Date()
        return HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text("日付を写し込む")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.ink)
                    Text(EraDate.text(for: today))
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.dim)
                }
                .lineLimit(1)
                .fixedSize()
                Text("日付を写し込む")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .accessibilityHidden(true)
            Spacer(minLength: 8)
            Toggle("日付を写し込む", isOn: Binding(get: { dateOn }, set: { setDate($0) }))
                .labelsHidden()
                .accessibilityLabel("日付を写し込む")
                .accessibilityHint("撮った日付を右下に入れます。例：\(EraDate.spoken(for: today))")
        }
        .padding(.horizontal, 16)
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
            if look.film != nil {
                // フィルム（F70）：上下にフィルムの送り穴の列
                for top in [true, false] {
                    let y = top ? 0 : h - h * 0.16
                    ctx.fill(Path(CGRect(x: 0, y: y, width: w, height: h * 0.16)), with: .color(.black.opacity(0.75)))
                    var x = w * 0.06
                    while x < w {
                        ctx.fill(Path(roundedRect: CGRect(x: x, y: y + h * 0.04, width: w * 0.08, height: h * 0.08), cornerRadius: 1),
                                 with: .color(.white.opacity(0.7)))
                        x += w * 0.17
                    }
                }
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
}

/// レンズの見本：暗い面に、ボケの形（小さい丸・大きい丸・やわらかい丸・輪・縦長の楕円）と四隅の暗さを描いた図
struct LensFigure: View {
    let lens: LensLook

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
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
                    Text("撮った ProRAW の光をフィルムに当てたとして、ネガ（またはリバーサル）を計算で作り、スキャナーのように読んで HEIF で保存します。数値はフィルムの種類の性質に似せた近似で、実在のフィルムと同じ写りにはなりません。\n写真だけで使えます。ProRAW を撮れる機種の背面のカメラだけです。ポートレート・同時撮影・LUT・連写とは組めません。レンズの写り（ボケ以外）は重ねられます。プレビューは目安です。")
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
