import SwiftUI

// 設定のうち、プロのときだけ出す節（F25・F30・F34〜F36。design-spec §9 の S-07-pro、§10 の S-07-pro-x）。
// 2026-12-14 の組み直しで、それぞれ「ビデオ」「音」「画面の表示」「ボタンと操作」の画面の中へ移した。おまかせでは出さない（A19）。

/// ビデオ：ファイル名・プロキシ・タイムコード・スレート（F35）。保存先は「保存先」の画面
struct ProVideoRecordSection: View {
    @Bindable var settings: AppSettings
    let ctx: SettingsContext

    var body: some View {
        Section {
            SettingPicker(row: .fileNaming, ctx: ctx, selection: $settings.fileNaming) {
                ForEach(FileNaming.allCases) { Text($0.name).tag($0) }
            }
            SettingToggle(row: .proxy, ctx: ctx,
                          detail: "1080p の HEVC の軽いビデオ（プロキシ・メディア）を、ファイルアプリの「Sotto」の「Proxy」に作ります。",
                          isOn: $settings.proxy)
            SettingPicker(row: .timecode, ctx: ctx, detail: "ビデオのファイルの説明に入れます（タイムコードのトラックは作りません）。",
                          selection: $settings.timecode) {
                ForEach(TimecodeMode.allCases) { Text($0.name).tag($0) }
            }
            if settings.timecode == .run {
                Button("通しのタイムコードを 0 に戻す") { settings.timecodeRun = 0 }
                    .disabled(settings.timecodeRun == 0)
            }
            SettingToggle(row: .slateInFile, ctx: ctx, detail: "スレートの内容を、ビデオのファイルの説明に入れます。", isOn: $settings.slateInFile)
        } header: {
            Text("ファイルと記録の情報")
        } footer: {
            Text("プロのふつうのビデオで使います。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// 音：形式・チャンネル・サンプルレートとメーター（F35）。記録形式のシートの「音」（S-03-audio）と同じ値。
/// 無音を確かめるまで、確認用のビルドだけ（出す条件は SettingsContext）
struct ProAudioSettingsSections: View {
    @Bindable var settings: AppSettings
    let ctx: SettingsContext

    var body: some View {
        Section {
            SettingPicker(row: .audioFormat, ctx: ctx,
                          detail: "リニア PCM は圧縮しない音で、ファイルが少し大きくなります。LUT・写りを当てて録るときは AAC です。",
                          selection: $settings.audioFormat) {
                ForEach(AudioFormatChoice.allCases) { Text($0.name).tag($0) }
            }
            SettingPicker(row: .audioChannels, ctx: ctx, selection: $settings.audioChannels) {
                ForEach(AudioChannelsChoice.allCases) { Text($0.name).tag($0) }
            }
            SettingPicker(row: .audioRate, ctx: ctx, selection: $settings.audioRate) {
                ForEach(AudioRecordSettings.sampleRates, id: \.self) { Text(AudioRecordSettings.rateText($0)).tag($0) }
            }
        } header: {
            Text("記録する音")
        } footer: {
            Text(ctx.recording ? "録画中は切り替えられません。" : "記録形式やマイクによっては、ここの値を使わず、カメラの標準の音で記録します。")
                .foregroundStyle(Theme.secondaryText)
        }
        .disabled(ctx.recording)
        Section {
            SettingPicker(row: .audioMeter, ctx: ctx, detail: "VU は平均の大きさ、PPM は一瞬の山を細かく出し、山の印を少し残します。",
                          selection: $settings.audioMeter) {
                ForEach(AudioMeterKind.allCases) { Text($0.name).tag($0) }
            }
            SettingPicker(row: .audioReference, ctx: ctx, detail: "メーターの、基準の位置に目印を出します。", selection: $settings.audioReference) {
                Text("−18 dBFS").tag(-18)
                Text("−20 dBFS").tag(-20)
            }
        } header: {
            Text("メーター")
        }
    }
}

/// 画面の表示：フォーカスピーキングの色・ゼブラを出す明るさ（F25）・フォルスカラーの凡例（F34）
struct ProDisplaySection: View {
    @Bindable var settings: AppSettings
    let ctx: SettingsContext

    var body: some View {
        Section {
            SettingPicker(row: .peakingColor, ctx: ctx, selection: $settings.peakingColor) {
                ForEach(PeakingColor.allCases) { Text($0.name).tag($0) }
            }
            SettingPicker(row: .zebraLevel, ctx: ctx, selection: $settings.zebraLevel) {
                ForEach(ProStops.zebraLevels, id: \.self) { Text("\($0)%").tag($0) }
            }
            SettingToggle(row: .falseColorLegend, ctx: ctx, detail: "フォルスカラーは、明るさを段ごとの色で見せます。", isOn: $settings.falseColorLegend)
        } header: {
            Text("確認の表示")
        } footer: {
            Text("出すかどうかは、カメラ画面の表示の帯で切り替えます。プレビューに重ねるだけで、写真とビデオには写りません。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// ボタンと操作：ファンクションボタン 1〜3（F36。プロのとき、プレビューの右端）
struct AssignSection: View {
    @Bindable var settings: AppSettings
    let ctx: SettingsContext

    private static let rows: [SettingsRow] = [.assign1, .assign2, .assign3]

    var body: some View {
        Section {
            ForEach(0..<3, id: \.self) { i in
                SettingPicker(row: Self.rows[i], ctx: ctx,
                              selection: Binding(get: { settings.assignButtons[i] }, set: { settings.assignButtons[i] = $0 })) {
                    ForEach(AssignAction.allCases) { Text($0.name).tag($0) }
                }
            }
        } footer: {
            Text("プレビューの右端に出す近道です。「なし」にしたボタンは出しません。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}
