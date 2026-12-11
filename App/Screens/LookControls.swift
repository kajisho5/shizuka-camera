import SwiftUI

/// プレビュー右下の「写り」のボタン（F19）。本体かレンズを選んでいるあいだは白地に黒（色だけで伝えない）。
/// 名前はボタンに出さない（幅が足りないため）。読み上げと、長押しの「大きな内容の表示」で確かめられる
struct LookButton: View {
    let look: LookSelection
    let open: Bool
    let toggle: () -> Void

    private var on: Bool { !look.isEmpty }

    private var summary: String {
        if look.isEmpty { return "なし" }
        return "本体 \(look.body?.name ?? "なし")、レンズ \(look.lens?.name ?? "なし")"
    }

    var body: some View {
        Button(action: toggle) {
            Text("写り")
                .font(.footnote.weight(.bold))
                .foregroundStyle(on ? Color.black : Theme.ink)
                .frame(width: 58, height: 34)
                .background(Capsule().fill(on ? Theme.ink : Theme.pill))
                .overlay(Capsule().strokeBorder(Theme.ink.opacity(open && !on ? 0.9 : 0), lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("写り")
        .accessibilityValue(summary + (open ? "、開いています" : ""))
        .accessibilityHint(open ? "もう一度ダブルタップで閉じます" : "写りを選ぶ帯を開きます")
        .accessibilityShowsLargeContentViewer {
            Text("写り　" + summary)
        }
    }
}

/// 「写り」を選ぶ帯（F19、S-01-look・-look-lens）。本体｜レンズの切り替え、なし＋5 つの見本、説明の 1 行、強さ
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
    let chooseBody: (BodyLook?) -> Void
    let chooseLens: (LensLook?) -> Void
    let setStrength: (Double) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var strength: Double? {
        lensSide ? (look.lens != nil ? look.lensStrength : nil) : (look.body != nil ? look.bodyStrength : nil)
    }

    private func detail(_ l: LensLook) -> String {
        if bokeh { return l.detail }
        return lensNote.map { l.detailWithoutDepth + "。" + $0 } ?? l.detailWithoutDepth
    }

    /// いま見ている側（本体／レンズ）を使えない理由
    private var sideBlocked: String? { blocked ?? (lensSide ? lensBlocked : nil) }

    private var line: String {
        if let sideBlocked { return sideBlocked }
        if lensSide {
            return look.lens.map(detail) ?? "レンズの写りを当てません"
        }
        return look.body?.detail ?? "本体の写りを当てません"
    }

    var body: some View {
        VStack(spacing: 10) {
            Picker("写りの種類", selection: $lensSide) {
                Text("本体").tag(false)
                Text("レンズ").tag(true)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if lensSide {
                        sample(name: "なし", detail: "レンズの写りを当てません", on: look.lens == nil, action: { chooseLens(nil) }) { NoneFigure() }
                        ForEach(LensLook.allCases) { l in
                            sample(name: l.name, detail: detail(l), on: look.lens == l, off: sideBlocked, action: { chooseLens(l) }) { LensFigure(lens: l) }
                        }
                    } else {
                        sample(name: "なし", detail: "本体の写りを当てません", on: look.body == nil, action: { chooseBody(nil) }) { NoneFigure() }
                        ForEach(BodyLook.allCases) { b in
                            sample(name: b.name, detail: b.detail, on: look.body == b, off: sideBlocked, action: { chooseBody(b) }) { BodyFigure(look: b) }
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            Text(line)
                .font(.footnote)
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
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
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.pill))
        .padding(.horizontal, 12)
        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
    }

    /// off は、この見本を使えない理由（薄くして、押せなくする）
    private func sample<Figure: View>(name: String, detail: String, on: Bool, off: String? = nil, action: @escaping () -> Void,
                                      @ViewBuilder figure: () -> Figure) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                figure()
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.ink, lineWidth: on ? 2 : 0))
                Text(name)
                    .font(.caption2.weight(on ? .bold : .regular))
                    .foregroundStyle(on ? Theme.ink : Theme.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
            }
            .frame(width: 76)
            .contentShape(Rectangle())
            .opacity(off == nil ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(off != nil)
        .accessibilityLabel(name + "。" + detail)
        .accessibilityValue(off.map { "使用できません。" + $0 } ?? "")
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

/// 本体の見本：色の四角。粒のあるものは点を重ねる（写真や製品の絵は使わない）
struct BodyFigure: View {
    let look: BodyLook

    var body: some View {
        let c = look.swatch
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: c[0], green: c[1], blue: c[2])))
            guard look.grain > 0 else { return }
            // 決まった並びの点（描くたびに変わらないよう、乱数は使わない）
            var seed: UInt32 = 12345
            for _ in 0..<70 {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let x = Double(seed >> 16 & 0xFF) / 255 * size.width
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let y = Double(seed >> 16 & 0xFF) / 255 * size.height
                seed = seed &* 1_664_525 &+ 1_013_904_223
                let light = seed >> 16 & 1 == 0
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.4, height: 1.4)),
                         with: .color((light ? Color.white : Color.black).opacity(0.35)))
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
                ForEach(BodyLook.allCases) { b in
                    row(name: b.name, detail: b.detail) { BodyFigure(look: b) }
                }
            }
            Section {
                ForEach(LensLook.allCases) { l in
                    row(name: l.name, detail: l.detail) { LensFigure(lens: l) }
                }
            } header: {
                Text("レンズ（ボケ・四隅の暗さ・ゆがみ・にじみ）")
            } footer: {
                Text("特徴をまねた疑似の効果です。実際のカメラやレンズと同じ写りにはなりません。選ぶのはカメラ画面の「写り」です。\nProRAW・スロー・空間ビデオ・ProRes Log・書類では使えません。ビデオは SDR で録り、4K は 30fps まで、1080p は 60fps までです。前後同時撮影では本体だけ使えます。背景のボケは「ポートレート」で撮った写真に付きます。")
                    .foregroundStyle(Theme.secondaryText)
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
