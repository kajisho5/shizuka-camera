import SwiftUI

/// S-12 構図の線と枠（F32。design-spec §9）。設定の「画面の表示」から開く。変えた設定はすぐに効く。
/// 2026-12-14 に分けた（docs/07 の B6）：この画面は「グリッドを表示」（いままでの「グリッド」の値）・線の色・線の濃さと、
/// 「線」（13 種類）・「枠と SNS の目安」（なし＋枠 8 種類＋SNS の目安 3 種類）への入口。SNS の目安が長い一覧の底に埋もれないようにした。
/// 枠と SNS の目安は合わせて 1 つだけ選ぶ。構図のアドバイスは「画面の表示」へ移した。
struct GuideSettingsScreen: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle(SettingsRow.guideShow.title(pro: settings.pro), isOn: $settings.grid)
                Picker(selection: $settings.guideColor) {
                    ForEach(GuideColor.allCases) { Text($0.name).tag($0) }
                } label: {
                    SettingLabel(title: SettingsRow.guideColor.title(pro: settings.pro), detail: "線と枠の色です。明るい空では黒、暗い所では白が見やすくなります。")
                }
                .pickerStyle(.menu)
                Picker(SettingsRow.guideOpacity.title(pro: settings.pro), selection: $settings.guideOpacity) {
                    ForEach(GuideColor.opacities, id: \.self) { Text("\($0)%").tag($0) }
                }
                .pickerStyle(.menu)
            } footer: {
                Text("画面に重ねるだけで、写真とビデオには写りません。書類のモードでは出しません。")
                    .foregroundStyle(Theme.secondaryText)
            }
            Section {
                NavigationLink {
                    GuideLineListScreen(settings: settings)
                } label: {
                    LabeledContent(SettingsPage.guideLines.title, value: settings.guideLine.name)
                }
                NavigationLink {
                    GuideFrameListScreen(settings: settings)
                } label: {
                    LabeledContent(SettingsPage.guideFrames.title, value: settings.guideFrame.name)
                }
            }
        }
        .navigationTitle(SettingsPage.guide.title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(GuideChangeSync(settings: settings))
    }
}

/// 構図の線（13 種類から 1 つ選ぶ）
struct GuideLineListScreen: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                ForEach(GuideLine.allCases) { line in
                    let selected = settings.guideLine == line
                    // 向きは選んでいる行の中に出す（行を分けない）
                    VStack(alignment: .leading, spacing: 10) {
                        GuideRow(icon: .line(line, turn: selected ? settings.guideTurn : 0), name: line.name, detail: line.detail,
                                 selected: selected) {
                            settings.guideLine = line
                        }
                        if selected && line.turnCount > 1 {
                            TurnPicker(line: line, turn: $settings.guideTurn)
                        }
                    }
                }
            } header: {
                Text("1 つ選ぶ")
            } footer: {
                if !settings.grid {
                    Text("「グリッドを表示」がオフなので、選んだグリッドは出ません。")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .navigationTitle(SettingsPage.guideLines.title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(GuideChangeSync(settings: settings))
    }
}

/// 枠と SNS の目安（合わせて 1 つ選ぶ）
struct GuideFrameListScreen: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section {
                ForEach(GuideFrame.shapes) { frame in
                    GuideRow(icon: .frame(frame), name: frame.name, detail: frame.detail, selected: settings.guideFrame == frame) {
                        settings.guideFrame = frame
                    }
                }
            } header: {
                Text("枠（SNS の目安と合わせて 1 つ選ぶ）")
            } footer: {
                Text("枠は目安で、切り抜きません（切り抜くのは縦横比）。縦横比が 4:3 以外のときは出しません。")
                    .foregroundStyle(Theme.secondaryText)
            }
            Section {
                ForEach(GuideFrame.social) { frame in
                    GuideRow(icon: .frame(frame), name: frame.name, detail: frame.detail, selected: settings.guideFrame == frame) {
                        settings.guideFrame = frame
                    }
                }
            } header: {
                Text("SNS の目安（ビデオ）")
            } footer: {
                Text("縦持ちのビデオで、その SNS の文字やボタンに隠れやすい場所を薄く重ねます。録画には入りません。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .navigationTitle(SettingsPage.guideFrames.title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(GuideChangeSync(settings: settings))
    }
}

/// プロのあいだに変えたら、プロを出たときに戻す控えも同じにする（T5）。線と枠の 3 つの画面のどれで変えても効くように付ける
private struct GuideChangeSync: ViewModifier {
    let settings: AppSettings

    func body(content: Content) -> some View {
        content
            .onChange(of: settings.grid) { _, _ in settings.guideSettingsChanged() }
            .onChange(of: settings.guideLine) { _, _ in settings.guideSettingsChanged() }
            .onChange(of: settings.guideFrame) { _, _ in settings.guideSettingsChanged() }
            .onChange(of: settings.triangleTurn) { _, _ in settings.guideSettingsChanged() }
            .onChange(of: settings.spiralTurn) { _, _ in settings.guideSettingsChanged() }
    }
}

/// S-12 の 1 行：小さな図・名前・1 行の説明・チェックの印。
/// 読み上げは「名前、説明」を 1 つで読み、選んでいる行は「選択中」と伝える（チェックの印と太字でも見分ける。色だけで伝えない）
private struct GuideRow: View {
    let icon: GuideIcon.Kind
    let name: String
    let detail: String
    let selected: Bool
    let select: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: select) {
            Group {
                if typeSize.isAccessibilitySize {
                    // 最大の文字（S-12-ax5）：図は名前の左上、チェックは右上に置き、名前と説明は折り返して省かない
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top) {
                            GuideIcon(kind: icon)
                            Spacer(minLength: 8)
                            check
                        }
                        texts
                    }
                } else {
                    HStack(alignment: .center, spacing: 12) {
                        GuideIcon(kind: icon)
                        texts
                        Spacer(minLength: 8)
                        check
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name)、\(detail)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
                .font(.body.weight(selected ? .bold : .regular))
                .foregroundStyle(.primary)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(Theme.secondaryText)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var check: some View {
        if selected {
            Image(systemName: "checkmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
        }
    }
}

/// 三角（2 つ）・らせん（4 つ）の向き。選んでいる行の中にだけ出す。
/// 読み上げは調整可能な部品（上下のスワイプで替える）で、いまの向きを言葉で伝える
private struct TurnPicker: View {
    let line: GuideLine
    @Binding var turn: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            Text("向き")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondaryText)
            HStack(spacing: 0) {
                ForEach(0..<line.turnCount, id: \.self) { t in
                    Button {
                        turn = t
                    } label: {
                        Canvas { ctx, size in
                            let r = CGRect(x: (size.width - 22) / 2, y: (size.height - 26) / 2, width: 22, height: 26)
                            ctx.stroke(line.path(in: r, turn: t), with: .color(.primary),
                                       style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                        }
                        // 押せる範囲を 44pt に（D4）
                        .frame(width: 52, height: 44)
                        .background {
                            if t == turn {
                                Capsule()
                                    .fill(Color(uiColor: .secondarySystemGroupedBackground))
                                    .overlay(Capsule().strokeBorder(Color(uiColor: .separator)))
                                    .padding(2)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(Capsule().fill(Color(uiColor: .tertiarySystemFill)))
        }
        .padding(.leading, typeSize.isAccessibilitySize ? 0 : 48)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(line.name)の向き")
        .accessibilityValue(line.turnName(turn))
        .accessibilityAdjustableAction { dir in
            let n = line.turnCount
            switch dir {
            case .increment: turn = (turn + 1) % n
            case .decrement: turn = (turn + n - 1) % n
            @unknown default: break
            }
        }
    }
}
