import CoreLocation
import SwiftUI

/// S-07 設定（カメラから開くシート。変えた設定はすぐに効く）。
/// 2026-12-14 に組み直した（docs/07 の B6・A18・A19）：最初の画面は入口だけにして、行は「ビデオ」「音」「画面の表示」
/// 「ボタンと操作」「保存先」「このアプリについて」の画面へ分けた。「くわしい設定」はやめた。上の検索で、どの画面の行も探せる。
/// いまの撮り方で効かない行と、おまかせのときのプロ専用の行は出さない（出す条件は SettingsContext）。
/// 行の名前と置き場所は SettingsRow（SettingsIndex.swift）。
struct SettingsScreen: View {
    @Bindable var settings: AppSettings
    /// 背面カメラで選べる写真の解像度（機種が対応するものだけ。F13）
    let photoOptions: [PhotoResolution]
    let location: LocationRecorder
    let openSystemSettings: @MainActor () -> Void
    /// LUT を消す（CameraModel.deleteLUT）
    let deleteLUT: @MainActor (String) throws -> Void
    /// プロの試験（docs/06 §13 の 1。確認用ビルドだけ。提出の前に消す）。ロック中の拡張では nil（行を出さない）
    var proTest: ProTestHooks?
    /// 撮り方（おまかせ／プロ。F21）を変える（CameraModel.setPro）。ロック中の拡張では nil（行を出さない）
    var setPro: (@MainActor (Bool) -> Void)?
    /// カメラコントロールに値を割り当てられる機種か（F30）
    var controlsSupported = false
    /// レンズの歪み補正に対応するカメラがあるか（F37。無ければ行を出さない）
    var distortionSupported = false
    /// 超広角の顔のゆがみ補正に対応するカメラを使った（F57。無ければ行を出さない）
    var contentAwareSupported = false
    /// 暗い所のビデオ（F59）：ノイズ低減・フレームレートの自動に対応する録画を使った（無ければ行を出さない）
    var lowLightNRSupported = false
    /// 内蔵マイクで選べる録り方（F62。モノラルだけなら行を出さない）と、音をズームに合わせるに対応するか
    var micChannelModes: [MicChannelMode] = [.mono]
    var audioZoomSupported = false
    var autoFrameRateSupported = false
    /// レンズの切り替え方（F64）を決められるカメラを使った（無ければ行を出さない）
    var lensSwitchSupported = false
    /// いまのカメラでレンズの汚れを検出できるか（F38。できなければ行を出さない）
    var smudgeSupported = false
    /// 録画中か（設定を最初に戻すボタンと、音の行を押せなくする）
    var recording = false
    /// 設定を最初に戻す（CameraModel.resetSettings。F37）。ロック中の拡張では nil（行を出さない）
    var resetSettings: (@MainActor () -> Void)?
    /// カメラ（マイクの選択と外部ストレージの保存先を設定の中でも選べるようにする。F17・F29）
    var model: CameraModel?
    @Environment(\.dismiss) private var dismiss

    /// 位置情報が許可されていないまま「撮影場所を記録」をオンにしようとした（design-spec §2）。「保存先」の画面で出す
    @State private var notes = SettingsNotes()
    /// 「設定を最初に戻す」の確かめ（F37）
    @State private var confirmReset = false
    /// 検索の言葉
    @State private var query = ""

    /// いまの撮り方・機種・状態（行を出すかどうかのもと）。ロック中の拡張はおまかせ扱い
    var context: SettingsContext {
        SettingsContext(pro: settings.pro, photoChoices: photoOptions.count > 1,
                        controlsSupported: controlsSupported, distortionSupported: distortionSupported,
                        contentAwareSupported: contentAwareSupported, lowLightNRSupported: lowLightNRSupported,
                        micChoices: micChannelModes.count > 1, micWide: settings.micChannels != .mono,
                        audioZoomSupported: audioZoomSupported, autoFrameRateSupported: autoFrameRateSupported,
                        lensSwitchSupported: lensSwitchSupported, smudgeSupported: smudgeSupported,
                        recording: recording, canSetPro: setPro != nil, canReset: resetSettings != nil,
                        hasProTest: proTest != nil, hasCamera: model != nil)
    }

    private var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    if searching {
                        SettingsSearchResults(entries: context.search(query), query: query, destination: { destination($0) }) { id in
                            // 最初の画面にある行：検索を閉じて、その行まで送る
                            query = ""
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(350))
                                withAnimation { proxy.scrollTo(id, anchor: .center) }
                            }
                        }
                    } else {
                        rootSections
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "設定を検索")
            .confirmationDialog("設定を最初に戻しますか？", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("最初に戻す", role: .destructive) { resetSettings?() }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text(Experimental.naming("読み込んだ LUT、プリセット、スレートと通しのタイムコード、ロック中に撮った写真とビデオは消えません。", "ロック中に撮った写真とビデオは消えません。"))
            }
            .onChange(of: settings.location, initial: true) { _, on in checkLocation(turnedOn: on) }
            .onChange(of: location.status) { _, _ in checkLocation(turnedOn: settings.location) }
            .navigationTitle(SettingsPage.root.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel("閉じる")
                }
            }
        }
    }
}

// MARK: - 最初の画面

extension SettingsScreen {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    /// 写りの数（フィルムとレンズ（計算）は確認用のビルドだけ）
    private var lookCount: Int {
        BodyLook.allCases.count - (Experimental.enabled ? 0 : BodyLook.films.count)
            + LensLook.allCases.count - (Experimental.enabled ? 0 : LensLook.computedLenses.count)
    }

    /// 「写真の解像度」の説明。ProRAW では、ここで選んだ大きさで撮らないことを書く（T8）。プロのあいだは行ごと出さない
    private var photoResolutionNote: String {
        var text = "後ろのカメラの写真の大きさです。記録形式のボタンからも変えられます。"
        if settings.raw {
            text += settings.photoResolution == .mp48
                ? "ProRAW は 48MP で撮ります（2 倍などに寄せると小さくなります）。"
                : "ProRAW は 12MP で撮ります（24MP の ProRAW はありません）。"
        }
        return text
    }

    @ViewBuilder private var rootSections: some View {
        let ctx = context
        if let setPro {
            Section {
                // 撮り方（F21）。カメラ画面の左上の「プロ」と同じ
                Picker(SettingsRow.proMode.title(pro: ctx.pro), selection: Binding(get: { settings.pro }, set: { setPro($0) })) {
                    Text("おまかせ").tag(false)
                    Text("プロ").tag(true)
                }
                .pickerStyle(.menu)
                .id(SettingsRow.proMode.rawValue)
            } footer: {
                Text("撮り方に合わせて、効く設定だけを並べます。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        photoSection(ctx)
        Section {
            pageLink(.video)
            pageLink(.sound)
            pageLink(.display)
            pageLink(.controls)
            pageLink(.storage)
        }
        Section {
            SettingToggle(row: .haptic, ctx: ctx, isOn: $settings.haptic)
                .id(SettingsRow.haptic.rawValue)
            SettingToggle(row: .dim, ctx: ctx, isOn: $settings.dim)
                .id(SettingsRow.dim.rawValue)
        } header: {
            Text("撮れたときの合図")
        } footer: {
            Text("音は鳴らしません。どちらも切ると、撮れたことはサムネイルが変わることだけで分かります。")
                .foregroundStyle(Theme.secondaryText)
        }
        looksSection(ctx)
        Section {
            NavigationLink {
                destination(.about)
            } label: {
                LabeledContent(SettingsPage.about.title, value: "バージョン \(version)")
            }
        }
        if ctx.shows(.reset) {
            Section {
                Button(SettingsRow.reset.title(pro: ctx.pro), role: .destructive) { confirmReset = true }
                    .disabled(recording)
                    .id(SettingsRow.reset.rawValue)
            } footer: {
                Text(recording ? "録画中は戻せません。" : Experimental.naming("撮り方はおまかせに戻り、撮影場所の記録はオフになります。記録形式・表示・マイクなども、入れたときの状態に戻ります。", "撮影場所の記録はオフになります。記録形式・表示・マイクなども、入れたときの状態に戻ります。"))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        if let proTest {
            // 確認用のビルドだけの項目は、いちばん下にまとめる
            Section {
                NavigationLink(SettingsRow.proTest.title(pro: ctx.pro)) {
                    ProTestScreen(hooks: proTest)
                }
                .id(SettingsRow.proTest.rawValue)
            } header: {
                Text("確認用（提出のときは消えます）")
            } footer: {
                Text("手動の露出などで撮って、音が鳴るかを記録します。")
                    .foregroundStyle(Theme.secondaryText)
            }
        }
    }

    /// 写真：解像度（おまかせだけ）・自撮りの左右・顔のゆがみ補正・レンズの歪み補正
    private func photoSection(_ ctx: SettingsContext) -> some View {
        Section {
            if ctx.shows(.photoResolution) {
                SettingPicker(row: .photoResolution, ctx: ctx, detail: photoResolutionNote, selection: $settings.photoResolution) {
                    ForEach(photoOptions) { Text("\($0.rawValue)MP").tag($0) }
                }
                .id(SettingsRow.photoResolution.rawValue)
            }
            SettingToggle(row: .mirrorFront, ctx: ctx,
                          detail: "オンは画面で見たまま（鏡の向き）、オフは実際の左右で、前のカメラの写真とビデオを保存します。",
                          isOn: $settings.mirrorFront)
                .id(SettingsRow.mirrorFront.rawValue)
            if ctx.shows(.contentAware) {
                SettingToggle(row: .contentAware, ctx: ctx, detail: "超広角の写真の端に写った顔を、自然な形に近づけます（RAW には効きません）。",
                              isOn: $settings.contentAwareDistortion)
                    .id(SettingsRow.contentAware.rawValue)
            }
            if ctx.shows(.distortion) {
                SettingToggle(row: .distortion, ctx: ctx, detail: "オフにすると、写る範囲が少し広がり、端がゆがみます。",
                              isOn: $settings.distortionCorrection)
                    .id(SettingsRow.distortion.rawValue)
            }
        } header: {
            Text("写真")
        }
    }

    /// LUT の管理（F15、S-09。プロだけ）と写りの一覧（F19、S-10。見るだけ）
    private func looksSection(_ ctx: SettingsContext) -> some View {
        Section {
            if ctx.shows(.lut) {
                NavigationLink {
                    destination(.lut)
                } label: {
                    LabeledContent("LUT の管理", value: "\(LUTStore.shared.all.count) 個")
                }
            }
            NavigationLink {
                destination(.looks)
            } label: {
                LabeledContent(SettingsPage.looks.title, value: "\(lookCount) 種類")
            }
        } footer: {
            Text(ctx.shows(.lut) ? "写りの一覧は見るだけです。写りと LUT は、カメラ画面のボタンで選びます。"
                                 : "写りの一覧は見るだけです。選ぶのは、カメラ画面の「写り」です。")
                .foregroundStyle(Theme.secondaryText)
        }
    }

    private func pageLink(_ page: SettingsPage) -> some View {
        NavigationLink(page.title) { destination(page) }
    }

    /// 設定の中の画面。最初の画面の行からも、検索の結果からも、ここを通って進む
    @ViewBuilder func destination(_ page: SettingsPage) -> some View {
        let ctx = context
        switch page {
        case .root: EmptyView()
        case .video: VideoSettingsScreen(settings: settings, ctx: ctx)
        case .sound: SoundSettingsScreen(settings: settings, ctx: ctx, micChannelModes: micChannelModes, model: model)
        case .display: DisplaySettingsScreen(settings: settings, ctx: ctx)
        case .controls: ControlsSettingsScreen(settings: settings, ctx: ctx)
        case .storage: StorageSettingsScreen(settings: settings, ctx: ctx, notes: notes, openSystemSettings: openSystemSettings, model: model)
        case .guide: GuideSettingsScreen(settings: settings)
        case .guideLines: GuideLineListScreen(settings: settings)
        case .guideFrames: GuideFrameListScreen(settings: settings)
        case .lut: LUTManageScreen(store: LUTStore.shared, deleteLUT: deleteLUT)
        case .looks: LookListScreen()
        case .about: AboutSettingsScreen(version: version)
        case .notice: NoticeScreen()
        }
    }
}

extension SettingsScreen {
    /// オンにしたときに許可を求める。断られている・断られたら、トグルをオフに戻して注記を出す（撮影は続けられる）
    private func checkLocation(turnedOn on: Bool) {
        guard on else { return }
        if location.denied {
            settings.location = false
            notes.locationRefused = true
        } else {
            notes.locationRefused = false
            location.requestIfNeeded()
        }
    }
}

/// 設定の画面のあいだで分け合う知らせ（撮影場所の許可が無い）
@Observable
final class SettingsNotes {
    var locationRefused = false
}

// MARK: - 検索

/// 検索の結果。行の名前と、置いてある画面を出す。押すと、その画面へ進む（最初の画面の行は、検索を閉じてその行まで送る）
private struct SettingsSearchResults<Destination: View>: View {
    let entries: [SettingsEntry]
    let query: String
    @ViewBuilder let destination: (SettingsPage) -> Destination
    /// 最初の画面にある行を見せる（行の id）
    let reveal: (String) -> Void
    @Environment(\.dismissSearch) private var dismissSearch

    var body: some View {
        if entries.isEmpty {
            Section {
                ContentUnavailableView.search(text: query)
                    .listRowBackground(Color.clear)
            }
        } else {
            Section {
                ForEach(entries) { entry in
                    if entry.page == .root {
                        Button {
                            dismissSearch()
                            reveal(entry.id)
                        } label: {
                            SettingLabel(title: entry.title, detail: entry.page.path)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("検索を閉じて、この行を出します")
                    } else {
                        NavigationLink {
                            destination(entry.page)
                        } label: {
                            SettingLabel(title: entry.title, detail: entry.page.path)
                        }
                    }
                }
            } header: {
                Text("\(entries.count) 件")
            }
        }
    }
}

/// 設定から見直す「使うときの注意」。中身は初回案内（S-08）と同じ 3 項目。
struct NoticeScreen: View {
    var body: some View {
        ScrollView {
            NoticeItems()
                .padding(24)
        }
        .navigationTitle(SettingsPage.notice.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// サポートとプライバシーポリシーのページ（site/。Cloudflare の Worker で公開）
enum SiteLinks {
    static let support = URL(string: "https://sotto.seventh-well.com/support")!
    static let privacy = URL(string: "https://sotto.seventh-well.com/privacy")!
}
