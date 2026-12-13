import CoreLocation
import SwiftUI

/// S-07 設定（カメラから開くシート。変えた設定はすぐに効く）。
/// 並びは design-spec の S-07（解像度、数値を表示、LUT、構図の線、水準器、合図、撮影場所、保存先、注意、バージョン）。
/// おまかせのときは、LUT とプロ向けの行を「くわしい設定」の 1 行にまとめる（2026-12-12）。
/// SNS の目安（F18）は F32 で「構図の線」の画面（S-12）の枠の並びへ移した。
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
    /// 録画中か（設定を最初に戻すボタンを押せなくする）
    var recording = false
    /// 設定を最初に戻す（CameraModel.resetSettings。F37）。ロック中の拡張では nil（行を出さない）
    var resetSettings: (@MainActor () -> Void)?
    @Environment(\.dismiss) private var dismiss

    /// 「写真の解像度」の説明。プロのあいだと ProRAW では、ここで選んだ大きさで撮らないことを書く（T8）
    private var photoResolutionNote: String {
        var text = "おまかせの背面カメラの写真の解像度です。撮影中はカメラ画面の記録形式のボタンからも変えられます。"
        if settings.pro {
            text += "プロのあいだは使いません（記録形式のボタンで 48MP か標準の大きさを選びます）。"
        }
        if settings.raw {
            text += settings.photoResolution == .mp48
                ? "ProRAW は 48MP で撮ります（2 倍などに寄せると、真ん中を切り出すので小さくなります）。"
                : "ProRAW は 12MP で撮ります（24MP の ProRAW はありません）。"
        }
        return text
    }
    /// 位置情報が許可されていないまま「撮影場所を記録」をオンにしようとした（design-spec §2）
    @State private var locationRefused = false
    /// 「設定を最初に戻す」の確かめ（F37）
    @State private var confirmReset = false

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        NavigationStack {
            Form {
                if photoOptions.count > 1 {
                    Section {
                        Picker("写真の解像度", selection: $settings.photoResolution) {
                            ForEach(photoOptions) { Text("\($0.rawValue)MP").tag($0) }
                        }
                        .pickerStyle(.menu)
                    } footer: {
                        Text(photoResolutionNote)
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Section {
                    if let setPro {
                        // 撮り方（F21）。カメラ画面の左上の「プロ」と同じ
                        Picker("撮り方", selection: Binding(get: { settings.pro }, set: { setPro($0) })) {
                            Text("おまかせ").tag(false)
                            Text("プロ").tag(true)
                        }
                        .pickerStyle(.menu)
                    }
                    Toggle("数値を表示", isOn: $settings.numbers)
                    // LUT の一覧・読み込み・削除（F15、S-09）。LUT はプロのときだけ使うので、おまかせでは「くわしい設定」の中
                    if !simple { lutRow }
                    // 写りの一覧（F19、S-10）。見るだけ。選ぶのはカメラの「写り」のボタン
                    NavigationLink {
                        LookListScreen()
                    } label: {
                        LabeledContent("写り", value: "\(BodyLook.allCases.count - (Experimental.enabled ? 0 : BodyLook.films.count) + LensLook.allCases.count - (Experimental.enabled ? 0 : LensLook.computedLenses.count)) 種類")
                    }
                    // 構図の線と枠（F32、S-12）。いままでの「グリッド」の行と入れ替え。右に選んでいる線の名前
                    NavigationLink {
                        GuideSettingsScreen(settings: settings)
                    } label: {
                        LabeledContent("構図の線", value: settings.grid ? settings.guideLine.name : "オフ")
                    }
                    Toggle("水準器", isOn: $settings.level)
                } header: {
                    Text("撮影")
                } footer: {
                    Text(simple ? "「数値を表示」をオンにすると、明るさなどの数値を画面の上に出します。"
                                : "LUT はプロのときだけ使えます。「数値を表示」は、おまかせのときだけ効きます（プロでは常に出ます）。")
                        .foregroundStyle(Theme.secondaryText)
                }
                ShootingRulesSection(settings: settings, distortionSupported: distortionSupported, contentAwareSupported: contentAwareSupported,
                                     lowLightNRSupported: lowLightNRSupported, autoFrameRateSupported: autoFrameRateSupported,
                                     lensSwitchSupported: lensSwitchSupported,
                                     smudgeSupported: smudgeSupported, part: simple ? .basic : .all)
                SoundSection(settings: settings, recording: recording, micChannelModes: micChannelModes, audioZoomSupported: audioZoomSupported)
                if simple {
                    // おまかせのときは、プロ向けの設定を 1 行にまとめて画面をすっきりさせる（2026-12-12、利用者の依頼）
                    Section {
                        NavigationLink("くわしい設定") { advancedScreen }
                    } footer: {
                        Text("LUT、録画の細かい決まり、プロの表示と記録の設定です。プロにすると、ここにも並びます。")
                            .foregroundStyle(Theme.secondaryText)
                    }
                } else {
                    proSections
                }
                Section {
                    Toggle("振動", isOn: $settings.haptic)
                    Toggle("画面を一瞬暗くする", isOn: $settings.dim)
                } header: {
                    Text("撮れたときの合図")
                } footer: {
                    Text("音は鳴らしません。どちらも切ると、撮れたことはサムネイルが変わることだけで分かります。")
                        .foregroundStyle(Theme.secondaryText)
                }
                Section {
                    Toggle("撮影場所を記録", isOn: $settings.location)
                    LabeledContent("保存先", value: "写真アプリの「\(PhotoLibrary.albumTitle)」")
                } header: {
                    Text("保存")
                } footer: {
                    if locationRefused {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("位置情報の使用が許可されていません")
                                .foregroundStyle(Theme.secondaryText)
                            Button("設定アプリを開く") { openSystemSettings() }
                                .font(.footnote.weight(.semibold))
                        }
                    } else {
                        Text("オンにすると、撮った写真とビデオに撮影場所を記録します。場所は写真に付くだけで、このアプリから外へは送りません。")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Section("このアプリについて") {
                    NavigationLink("使うときの注意") {
                        NoticeScreen()
                    }
                    // 審査ガイドライン 5.1.1：プライバシーポリシーはアプリの中からも開けるようにする
                    Link("サポート・お問い合わせ", destination: SiteLinks.support)
                    Link("プライバシーポリシー", destination: SiteLinks.privacy)
                    LabeledContent("バージョン", value: version)
                }
                if let proTest {
                    Section {
                        NavigationLink("プロの試験（P1〜P5）") {
                            ProTestScreen(hooks: proTest)
                        }
                    } footer: {
                        Text("確認用のビルドだけの項目です。手動の露出などで撮って、音が鳴るかを記録します。")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                if resetSettings != nil {
                    Section {
                        Button("設定を最初に戻す", role: .destructive) { confirmReset = true }
                            .disabled(recording)
                    } footer: {
                        Text(recording ? "録画中は戻せません。" : "撮り方・記録形式・表示などの設定を、入れたときの状態に戻します。")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
            }
            .confirmationDialog("設定を最初に戻しますか？", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("最初に戻す", role: .destructive) { resetSettings?() }
                Button("やめる", role: .cancel) {}
            } message: {
                Text("読み込んだ LUT、プリセット、スレートと通しのタイムコード、ロック中に撮った写真とビデオは消えません。")
            }
            .onChange(of: settings.location, initial: true) { _, on in checkLocation(turnedOn: on) }
            .onChange(of: location.status) { _, _ in checkLocation(turnedOn: settings.location) }
            .navigationTitle("設定")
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

extension SettingsScreen {
    /// おまかせのときは、プロ向けの行を「くわしい設定」にまとめる（2026-12-12）。ロック中の拡張もおまかせ扱い
    var simple: Bool { !settings.pro }

    /// LUT の一覧・読み込み・削除（F15、S-09）。選ぶのはカメラの LUT のボタン
    var lutRow: some View {
        NavigationLink {
            LUTManageScreen(store: LUTStore.shared, deleteLUT: deleteLUT)
        } label: {
            LabeledContent("LUT", value: "\(LUTStore.shared.all.count) 個")
        }
    }

    /// プロの表示（F25・F30）とプロの追加（F34〜F36）の行
    @ViewBuilder var proSections: some View {
        Section {
            Picker("フォーカスピーキングの色", selection: $settings.peakingColor) {
                ForEach(PeakingColor.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.menu)
            Picker("ゼブラを出す明るさ", selection: $settings.zebraLevel) {
                ForEach(ProStops.zebraLevels, id: \.self) { Text("\($0)%").tag($0) }
            }
            .pickerStyle(.menu)
            if controlsSupported {
                Picker("カメラコントロール", selection: $settings.controlAssignment) {
                    ForEach(ControlAssignment.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
            }
        } header: {
            Text("プロの表示")
        } footer: {
            // 写真の手動の明るさは無音を確かめるまで出さないので、ISO・シャッター速度の割り当ては写真では効かない（T9）
            Text(controlsSupported
                 ? "どれもプレビューに重ねるだけで、写真とビデオには写りません。カメラコントロールは、なぞって値を変えます（プロのとき）。"
                    + (Experimental.enabled ? "" : "ISO とシャッター速度は、ビデオのときだけ変えられます。")
                 : "どれもプレビューに重ねるだけで、写真とビデオには写りません。")
                .foregroundStyle(Theme.secondaryText)
        }
        ProExtraSettingsSections(settings: settings)
    }

    /// おまかせのときの「くわしい設定」
    var advancedScreen: some View {
        Form {
            Section {
                lutRow
            } footer: {
                Text("LUT はプロのときだけ使えます。")
                    .foregroundStyle(Theme.secondaryText)
            }
            ShootingRulesSection(settings: settings, distortionSupported: distortionSupported, contentAwareSupported: contentAwareSupported,
                                 lowLightNRSupported: lowLightNRSupported, autoFrameRateSupported: autoFrameRateSupported,
                                 lensSwitchSupported: lensSwitchSupported,
                                 smudgeSupported: smudgeSupported, part: .advanced)
            proSections
        }
        .navigationTitle("くわしい設定")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension SettingsScreen {
    /// オンにしたときに許可を求める。断られている・断られたら、トグルをオフに戻して注記を出す（撮影は続けられる）
    private func checkLocation(turnedOn on: Bool) {
        guard on else { return }
        if location.denied {
            settings.location = false
            locationRefused = true
        } else {
            locationRefused = false
            location.requestIfNeeded()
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
        .navigationTitle("使うときの注意")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// サポートとプライバシーポリシーのページ（site/。Cloudflare の Worker で公開）
enum SiteLinks {
    static let support = URL(string: "https://sotto.seventh-well.com/support")!
    static let privacy = URL(string: "https://sotto.seventh-well.com/privacy")!
}

/// 録音（F50・F52）：音楽を止めずに録画・風の音を減らす
private struct SoundSection: View {
    @Bindable var settings: AppSettings
    let recording: Bool
    let micChannelModes: [MicChannelMode]
    let audioZoomSupported: Bool

    private var footer: String {
        var t = "「音楽を止めずに録画」をオンにすると、ほかのアプリの音楽などを止めずに録画します。その音もマイクに入ります。「風の音を減らす」は内蔵マイクで録るときに効きます（対応する機種だけ）。"
        if micChannelModes.count > 1 {
            t += "内蔵マイクの録り方は、おまかせのふつうのビデオで効きます（写り・前後同時の録画とプロでは標準のモノラル）。空間オーディオでは、ふつうのステレオの音も一緒に入ります。"
            if audioZoomSupported { t += "「音をズームに合わせる」は、ステレオ・空間オーディオのとき、ズームした方向の音を大きくします。" }
        }
        return t + "録画中は切り替えられません。"
    }

    var body: some View {
        Section {
            Toggle("音楽を止めずに録画", isOn: $settings.mixAudio)
                .disabled(recording)
            Toggle("風の音を減らす", isOn: $settings.windNoise)
                .disabled(recording)
            if micChannelModes.count > 1 {
                Picker("内蔵マイクの録り方", selection: $settings.micChannels) {
                    ForEach(micChannelModes) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
                .disabled(recording)
                if audioZoomSupported && settings.micChannels != .mono {
                    Toggle("音をズームに合わせる", isOn: $settings.audioZoom)
                        .disabled(recording)
                }
            }
        } header: {
            Text("録音")
        } footer: {
            Text(footer)
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// 撮影の決まり（F37）：録画の色の固定・コマ落ちの動き・前のカメラの左右・レンズの歪み補正
private struct ShootingRulesSection: View {
    /// どの行を出すか。おまかせは basic を設定の一覧に、advanced を「くわしい設定」に出す。プロは all
    enum Part { case basic, advanced, all }

    @Bindable var settings: AppSettings
    let distortionSupported: Bool
    let contentAwareSupported: Bool
    let lowLightNRSupported: Bool
    let autoFrameRateSupported: Bool
    let lensSwitchSupported: Bool
    let smudgeSupported: Bool
    var part: Part = .all

    private var showsBasic: Bool { part != .advanced }
    private var showsAdvanced: Bool { part != .basic }

    private var footer: String {
        var t = ""
        if showsBasic {
            t += "録画中の自動の写真は、録画中の白い丸のボタンと同じ写真を決まった間隔で撮ります（タイムラプスでは撮りません）。鏡のまま保存をオフにすると、前のカメラの写真とビデオを実際の左右で保存します（画面は鏡のまま。前後同時は画面も保存と同じ左右）。"
            if smudgeSupported { t += "レンズの汚れは 1 分ごとに調べ、汚れていそうなときに 1 回知らせます。" }
            t += "音量を上げるボタンの役は、録画中・タイマー中はシャッター（止める・やめる）と同じです。音量を下げるボタンはいつもシャッターです。"
            t += "手のひらでタイマーをオンにすると、写真のとき、カメラに開いた手のひらを 0.5 秒見せるとタイマー（設定の秒数。オフなら 3 秒）が始まります。"
            t += "顔・体・犬猫の枠は、写真（ポートレート以外）・ビデオ・シネマティックで、見つけた物に薄い枠を出します。枠をタップすると、その物にピントと明るさを合わせます。"
        }
        if showsAdvanced {
            t += "色の固定は、色が自動のときに効き、録画を止めると自動に戻ります。コマが落ちたときの動きは、LUT・写り・シネマティック・前後同時の録画で効きます。"
            if distortionSupported { t += "歪み補正をオフにすると、写る範囲は少し広がり、端がゆがみます。" }
            if lensSwitchSupported { t += "レンズを自動で切り替えないをオンにすると、暗い所や近い物を写すときにカメラがほかのレンズへ移らず、倍率を変えたときだけレンズを替えます（暗い所の望遠は粗くなることがあります）。" }
            if lowLightNRSupported { t += "暗い所のノイズ低減は、対応する形式のビデオ（LUT・写り・シネマティック・前後同時の録画以外）で、暗いときにカメラが自動で使います。電池を少し多く使います。" }
            if autoFrameRateSupported { t += "フレームレートを下げるをオンにすると、おまかせの 30・60fps のビデオで、暗いときに 24fps まで下げて明るく録ります（動きは少しなめらかでなくなります）。" }
            if contentAwareSupported { t += "顔のゆがみ補正は、超広角の写真の端に写った顔を自然な形に近づけます。写る範囲が少し変わることがあります（RAW には効きません）。" }
        }
        return t
    }

    var body: some View {
        Section {
            if showsBasic {
                Picker("録画中に写真を自動で撮る", selection: $settings.autoStill) {
                    ForEach(AppSettings.autoStillChoices, id: \.self) { s in
                        Text(s == 0 ? "オフ" : s < 60 ? "\(Int(s)) 秒ごと" : "\(Int(s / 60)) 分ごと").tag(s)
                    }
                }
                .pickerStyle(.menu)
                Toggle("前のカメラを鏡のまま保存", isOn: $settings.mirrorFront)
                Picker("音量を上げるボタン", selection: $settings.volumeUp) {
                    ForEach(VolumeUpAction.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
                Toggle("手のひらでタイマー", isOn: $settings.handTimer)
                Picker("顔・体・犬猫の枠", selection: $settings.subjectBoxes) {
                    ForEach(SubjectBoxesMode.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
                if smudgeSupported {
                    Toggle("レンズの汚れを知らせる", isOn: $settings.smudgeNotice)
                }
            }
            if showsAdvanced {
                Toggle("録画を始めたら色を固定", isOn: $settings.lockWBOnRecord)
                Picker("コマが落ちたとき", selection: $settings.dropAction) {
                    ForEach(DropAction.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
                if distortionSupported {
                    Toggle("レンズの歪み補正", isOn: $settings.distortionCorrection)
                }
                if contentAwareSupported {
                    Toggle("顔のゆがみ補正", isOn: $settings.contentAwareDistortion)
                }
                if lensSwitchSupported {
                    Toggle("レンズを自動で切り替えない", isOn: $settings.lensSwitchOnlyOnZoom)
                }
                if lowLightNRSupported {
                    Toggle("暗い所のノイズを減らす（ビデオ）", isOn: $settings.lowLightVideoNR)
                }
                if autoFrameRateSupported {
                    Toggle("暗い所でフレームレートを下げる", isOn: $settings.autoVideoFrameRate)
                }
            }
        } header: {
            Text("撮影の決まり")
        } footer: {
            Text(footer)
                .foregroundStyle(Theme.secondaryText)
        }
    }
}
