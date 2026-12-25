import AVFoundation
import SwiftUI

// 設定の中の画面（docs/07 の B6）：ビデオ・音・画面の表示・ボタンと操作・保存先・このアプリについて。
// 行の説明は行の下に 1 つずつ書き、節の注記は 1〜2 文にする（A18）。出す行は SettingsContext が決める（A19）。
// プロだけの節は SettingsScreen+ProExtra.swift。

// MARK: - 行の部品

/// 行の名前と、その下の短い説明。読み上げは「名前、説明」を 1 つで読む（S-12 の行と同じ）。文字を大きくしても折り返して省かない
struct SettingLabel: View {
    let title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .foregroundStyle(.primary)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// オン・オフの行
struct SettingToggle: View {
    let row: SettingsRow
    let ctx: SettingsContext
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            SettingLabel(title: row.title(pro: ctx.pro), detail: detail)
        }
    }
}

/// 選ぶ行（プルダウン）
struct SettingPicker<Value: Hashable, Options: View>: View {
    let row: SettingsRow
    let ctx: SettingsContext
    let detail: String?
    @Binding var selection: Value
    let options: Options

    init(row: SettingsRow, ctx: SettingsContext, detail: String? = nil, selection: Binding<Value>, @ViewBuilder options: () -> Options) {
        self.row = row
        self.ctx = ctx
        self.detail = detail
        _selection = selection
        self.options = options()
    }

    var body: some View {
        Picker(selection: $selection) {
            options
        } label: {
            SettingLabel(title: row.title(pro: ctx.pro), detail: detail)
        }
        .pickerStyle(.menu)
    }
}

// MARK: - ビデオ

/// ビデオ：録画の決まり（F37・F42・F59）。プロのときは、ファイル名・プロキシ・タイムコード・スレート（F35）も
struct VideoSettingsScreen: View {
    @Bindable var settings: AppSettings
    let ctx: SettingsContext

    var body: some View {
        Form {
            Section {
                SettingToggle(row: .lockWB, ctx: ctx,
                              detail: ctx.pro ? "ホワイトバランスが自動のときに効き、録画を止めると自動に戻ります。"
                                              : "録画のあいだ、色合いが変わらないようにします。止めると自動に戻ります。",
                              isOn: $settings.lockWBOnRecord)
                SettingPicker(row: .dropAction, ctx: ctx,
                              detail: ctx.pro ? "LUT・写り・シネマティック・同時撮影の録画で、コマ落ちが起きたときの動作です。"
                                              : "写り・シネマティック・同時撮影の録画で、コマ落ちが起きたときの動作です。",
                              selection: $settings.dropAction) {
                    ForEach(DropAction.allCases) { Text($0.name).tag($0) }
                }
                if ctx.shows(.lowLightNR) {
                    SettingToggle(row: .lowLightNR, ctx: ctx,
                                  detail: "暗い場所で自動的に働きます。\(ctx.pro ? "LUT・" : "")写り・シネマティック・同時撮影の録画では働きません。バッテリーの消費が少し増えます。",
                                  isOn: $settings.lowLightVideoNR)
                }
                if ctx.shows(.autoFrameRate) {
                    SettingToggle(row: .autoFrameRate, ctx: ctx,
                                  detail: "30・60fps のビデオで、暗いときに 24fps まで下げて明るく録ります（動きは少しなめらかでなくなります）。",
                                  isOn: $settings.autoVideoFrameRate)
                }
                SettingPicker(row: .autoStill, ctx: ctx,
                              detail: "録画中の白い丸のボタンと同じ写真を、決まった間隔で撮ります" + (Experimental.enabled ? "（タイムラプスでは撮りません）。" : "。"),
                              selection: $settings.autoStill) {
                    ForEach(AppSettings.autoStillChoices, id: \.self) { s in
                        Text(s == 0 ? "オフ" : s < 60 ? "\(Int(s)) 秒ごと" : "\(Int(s / 60)) 分ごと").tag(s)
                    }
                }
            }
            if ctx.pro {
                ProVideoRecordSection(settings: settings, ctx: ctx)
            }
        }
        .navigationTitle(SettingsPage.video.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 音

/// 音：音楽を止めずに録画・風の音（F50・F52）、内蔵マイクの録り方（F62。おまかせ）、音の形式とメーター（F35。プロ）
struct SoundSettingsScreen: View {
    @Bindable var settings: AppSettings
    let ctx: SettingsContext
    let micChannelModes: [MicChannelMode]
    /// カメラ（マイクを選ぶ行に使う。F17）
    var model: CameraModel?

    var body: some View {
        Form {
            if let model, ctx.shows(.mic) {
                Section {
                    NavigationLink {
                        MicList(model: model)
                    } label: {
                        LabeledContent(SettingsRow.mic.title(pro: ctx.pro), value: model.currentMic.name)
                    }
                    if model.micDenied {
                        Button("設定アプリを開く") { model.openSystemSettings() }
                            .accessibilityHint("マイクの使用を許可します")
                    }
                } footer: {
                    Text(model.micDenied ? "マイクの使用が許可されていないので、音なしで録ります。設定アプリで許可できます。"
                                         : "ビデオのときの記録形式のボタンからも選べます。")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            Section {
                if ctx.shows(.micChannels) {
                    SettingPicker(row: .micChannels, ctx: ctx,
                                  detail: "通常のビデオに使います。写りを使った録画と同時撮影はモノラルです。空間オーディオでは、ステレオの音も一緒に保存します。",
                                  selection: $settings.micChannels) {
                        ForEach(micChannelModes) { Text($0.name).tag($0) }
                    }
                    .disabled(ctx.recording)
                }
                if ctx.shows(.audioZoom) {
                    SettingToggle(row: .audioZoom, ctx: ctx, detail: "ズームした方向の音を大きくします。", isOn: $settings.audioZoom)
                        .disabled(ctx.recording)
                }
                SettingToggle(row: .windNoise, ctx: ctx, detail: "内蔵マイクで録るときに効きます（対応する機種だけ）。", isOn: $settings.windNoise)
                    .disabled(ctx.recording)
                SettingToggle(row: .mixAudio, ctx: ctx, detail: "ほかのアプリの音楽などを止めずに録画します。その音もマイクに入ります。",
                              isOn: $settings.mixAudio)
                    .disabled(ctx.recording)
            } footer: {
                if ctx.recording {
                    Text("録画中は切り替えられません。")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            if ctx.shows(.audioFormat) {
                ProAudioSettingsSections(settings: settings, ctx: ctx)
            }
        }
        .navigationTitle(SettingsPage.sound.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 画面の表示

/// 画面の表示：数値（おまかせ）・水準器・構図の線と枠（S-12）・顔と体の枠（F63）・構図のアドバイス（F47）・レンズの汚れ（F38）。
/// プロのときは、フォーカスピーキングの色・ゼブラ・フォルスカラーの凡例（F25・F34）も
struct DisplaySettingsScreen: View {
    @Bindable var settings: AppSettings
    let ctx: SettingsContext

    var body: some View {
        Form {
            Section {
                if ctx.shows(.numbers) {
                    SettingToggle(row: .numbers, ctx: ctx, detail: "ISO・シャッター速度などを、画面の上に出します。", isOn: $settings.numbers)
                }
                SettingToggle(row: .level, ctx: ctx, isOn: $settings.level)
                // 構図の線と枠（F32、S-12）。右に選んでいる線の名前
                NavigationLink {
                    GuideSettingsScreen(settings: settings)
                } label: {
                    LabeledContent(SettingsPage.guide.title, value: settings.grid ? settings.guideLine.name : "オフ")
                }
                SettingPicker(row: .subjectBoxes, ctx: ctx,
                              detail: "写真・ビデオ・シネマティックで、見つけた物に薄い枠を出します。枠をタップすると、そこにピントと露出を合わせます。",
                              selection: Binding(get: { SubjectBoxesMode.offered.contains(settings.subjectBoxes) ? settings.subjectBoxes : .off },
                                                 set: { settings.subjectBoxes = $0 })) {
                    ForEach(SubjectBoxesMode.offered) { Text($0.name).tag($0) }
                }
                SettingToggle(row: .compositionCoach, ctx: ctx,
                              detail: "写真のとき、傾き・余白・被写体の位置を見て、短いアドバイスを 1 つ出します。計算は iPhone の中だけで行います。",
                              isOn: $settings.compositionCoach)
                if ctx.shows(.smudge) {
                    SettingToggle(row: .smudge, ctx: ctx, detail: "1 分ごとに調べ、汚れていそうなときに 1 回知らせます。", isOn: $settings.smudgeNotice)
                }
            } footer: {
                Text("ここの表示は、写真とビデオには写りません。")
                    .foregroundStyle(Theme.secondaryText)
            }
            if ctx.pro {
                ProDisplaySection(settings: settings, ctx: ctx)
            }
        }
        .navigationTitle(SettingsPage.display.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - ボタンと操作

/// ボタンと操作：音量を上げるボタン・手のひらでタイマー（F65）・レンズの自動切替（F64）。
/// プロのときは、カメラコントロール（F30）とファンクションボタン（F36）も
struct ControlsSettingsScreen: View {
    @Bindable var settings: AppSettings
    let ctx: SettingsContext

    /// 「レンズを自動で切り替える」。保存している値（倍率を変えたときだけ切り替える＝true）の意味は変えず、ここで裏返す
    private var lensAuto: Binding<Bool> {
        Binding(get: { !settings.lensSwitchOnlyOnZoom }, set: { settings.lensSwitchOnlyOnZoom = !$0 })
    }

    var body: some View {
        Form {
            Section {
                SettingPicker(row: .volumeUp, ctx: ctx,
                              detail: "音量を下げるボタンは、いつもシャッターです。録画中とタイマー中は、上げるボタンもシャッターになります。",
                              selection: $settings.volumeUp) {
                    ForEach(VolumeUpAction.allCases) { Text($0.name).tag($0) }
                }
                SettingToggle(row: .handTimer, ctx: ctx,
                              detail: "写真のとき、開いた手のひらを 0.5 秒見せると、タイマーが始まります（タイマーがオフなら 3 秒）。",
                              isOn: $settings.handTimer)
                if ctx.shows(.lensAuto) {
                    SettingToggle(row: .lensAuto, ctx: ctx,
                                  detail: "オフにすると、暗い場所や近くの物でもレンズが自動で切り替わりません。暗い場所では、望遠の画質が下がることがあります。",
                                  isOn: lensAuto)
                }
                if ctx.shows(.controlAssignment) {
                    // 写真の手動の明るさは無音を確かめるまで出さないので、ISO・シャッター速度の割り当ては写真では効かない（T9）
                    SettingPicker(row: .controlAssignment, ctx: ctx,
                                  detail: "なぞって、割り当てた値を変えます。" + (Experimental.enabled ? "" : "ISO とシャッター速度は、ビデオのときだけ変えられます。"),
                                  selection: $settings.controlAssignment) {
                        ForEach(ControlAssignment.allCases) { Text($0.name).tag($0) }
                    }
                }
            }
            if ctx.pro {
                AssignSection(settings: settings, ctx: ctx)
            }
        }
        .navigationTitle(SettingsPage.controls.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 保存先

/// 保存先：撮影場所の記録・写真アプリのアルバム・ビデオの保存先（F35。プロ）
struct StorageSettingsScreen: View {
    @Bindable var settings: AppSettings
    let ctx: SettingsContext
    let notes: SettingsNotes
    let openSystemSettings: @MainActor () -> Void
    /// カメラ（外部ストレージの保存先に使う。F29）
    var model: CameraModel?

    var body: some View {
        Form {
            Section {
                SettingToggle(row: .location, ctx: ctx, detail: "撮った写真とビデオに、撮影場所を記録します。", isOn: $settings.location)
            } footer: {
                if notes.locationRefused {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("位置情報の使用が許可されていません")
                            .foregroundStyle(Theme.secondaryText)
                        Button("設定アプリを開く") { openSystemSettings() }
                            .font(.footnote.weight(.semibold))
                    }
                } else {
                    Text("場所は写真に付くだけで、このアプリから外へは送りません。")
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            Section {
                LabeledContent(SettingsRow.album.title(pro: ctx.pro), value: "写真アプリの「\(PhotoLibrary.albumTitle)」")
                if ctx.shows(.videoDestination) {
                    SettingPicker(row: .videoDestination, ctx: ctx,
                                  detail: "プロのふつうのビデオで使います。ファイルアプリにすると、写真アプリには入らず、ファイルアプリの「このiPhone内」の「Sotto」に入ります。",
                                  selection: $settings.videoDestination) {
                        ForEach(VideoDestination.allCases) { Text($0.name).tag($0) }
                    }
                }
            }
            if let model, ctx.shows(.externalStorage) {
                externalSection(model)
                // ProRes 用の領域（F60）。ロック中の拡張では出さない
                if !model.host.locked && AVProVideoStorage.isSupported {
                    ProVideoStorageSection()
                }
            }
        }
        .navigationTitle(SettingsPage.storage.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 外部ストレージ（F29）：つないでいるときはビデオをどちらに録るかを選ぶ。つないでいないときは、その旨を出す
    @ViewBuilder
    private func externalSection(_ model: CameraModel) -> some View {
        Section {
            if model.external.device == nil {
                LabeledContent(SettingsRow.externalStorage.title(pro: ctx.pro), value: "つないでいません")
            } else {
                destinationRow("この iPhone", selected: !model.recordsExternal) { settings.recordExternal = false }
                if model.externalRecordable {
                    destinationRow(model.external.name, selected: model.recordsExternal) { settings.recordExternal = true }
                }
            }
        } header: {
            Text(SettingsRow.externalStorage.title(pro: ctx.pro))
        } footer: {
            Text(externalNote(model))
                .foregroundStyle(Theme.secondaryText)
        }
        .disabled(ctx.recording)
    }

    private func destinationRow(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func externalNote(_ model: CameraModel) -> String {
        if model.external.device == nil {
            return "USB-C の外部ストレージをつなぐと、プロのビデオをそこへ直接録れます。"
        }
        if !model.externalRecordable {
            return "LUT・写りを当てて録るあいだは、この iPhone に保存します。"
        }
        var lines = ["外部ストレージに録ったビデオは、写真アプリには入りません。ファイルアプリなどで開けます。"]
        if !model.external.notRecommended.isEmpty {
            lines.append("この機器は録画に向かないとシステムが知らせています（\(model.external.notRecommended.joined(separator: "・"))）。途中で止まることがあります。")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - このアプリについて

/// このアプリについて：使うときの注意・サポート・プライバシーポリシー・バージョン
struct AboutSettingsScreen: View {
    let version: String

    var body: some View {
        Form {
            Section {
                NavigationLink(SettingsPage.notice.title) {
                    NoticeScreen()
                }
                // 審査ガイドライン 5.1.1：プライバシーポリシーはアプリの中からも開けるようにする
                Link(SettingsRow.support.title(pro: false), destination: SiteLinks.support)
                Link(SettingsRow.privacy.title(pro: false), destination: SiteLinks.privacy)
                LabeledContent(SettingsRow.version.title(pro: false), value: version)
            }
        }
        .navigationTitle(SettingsPage.about.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
