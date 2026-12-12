import SwiftUI

/// S-07 に足す行（F34〜F36。design-spec §10 の S-07-pro-x）。「プロの表示」の後ろに並べる。
/// 設定の画面の式が大きくならないよう、部品に分けた
struct ProExtraSettingsSections: View {
    @Bindable var settings: AppSettings

    var body: some View {
        VideoRecordSection(settings: settings)
        GuideLookSection(settings: settings)
        AssistSettingsSection(settings: settings)
        AssignSection(settings: settings)
    }
}

/// 割り当てるボタン（F36。プロのとき、プレビューの右端）
private struct AssignSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section {
            ForEach(0..<3, id: \.self) { i in
                Picker("ボタン \(i + 1)", selection: Binding(get: { settings.assignButtons[i] }, set: { settings.assignButtons[i] = $0 })) {
                    ForEach(AssignAction.allCases) { Text($0.name).tag($0) }
                }
                .pickerStyle(.menu)
            }
        } header: {
            Text("ファンクションボタン（プロ）")
        } footer: {
            Text("プロのとき、プレビューの右端に出す近道です。「なし」にしたボタンは出しません。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// ビデオの記録（F35）：ファイル名・保存先・プロキシ・タイムコード・スレート
private struct VideoRecordSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section {
            Picker("ファイル名の付け方", selection: $settings.fileNaming) {
                ForEach(FileNaming.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.menu)
            Picker("保存先", selection: $settings.videoDestination) {
                ForEach(VideoDestination.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.menu)
            Toggle("プロキシを作る", isOn: $settings.proxy)
            Picker("タイムコード", selection: $settings.timecode) {
                ForEach(TimecodeMode.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.menu)
            if settings.timecode == .run {
                Button("通しのタイムコードを 0 に戻す") { settings.timecodeRun = 0 }
                    .disabled(settings.timecodeRun == 0)
            }
            Toggle("スレートを記録に入れる", isOn: $settings.slateInFile)
        } header: {
            Text("ビデオの記録（プロ）")
        } footer: {
            Text("プロのふつうのビデオで使います。ファイルアプリに保存したビデオは写真アプリには入らず、ファイルアプリの「このiPhone内」の「しずかカメラ」に入ります。プロキシ（プロキシ・メディア）は 1080p の HEVC の軽いビデオで、同じ場所の「Proxy」に作ります。タイムコードとスレートは、ビデオのファイルの説明に入れます（タイムコードのトラックは作りません）。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// 構図の線の色と濃さ（F34）
private struct GuideLookSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section {
            Picker("線の色", selection: $settings.guideColor) {
                ForEach(GuideColor.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.menu)
            Picker("線の濃さ", selection: $settings.guideOpacity) {
                ForEach(GuideColor.opacities, id: \.self) { Text("\($0)%").tag($0) }
            }
            .pickerStyle(.menu)
        } header: {
            Text("構図の線")
        } footer: {
            Text("構図の線と枠、セーフエリアの色です。明るい空では黒、暗い所では白が見やすくなります。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}

/// 確認の表示（F34）：明るさの分布の出し方と、偽色の凡例
private struct AssistSettingsSection: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Section {
            Picker("ヒストグラム", selection: $settings.meterRGB) {
                Text("明るさだけ").tag(false)
                Text("RGB").tag(true)
            }
            .pickerStyle(.menu)
            Toggle("フォルスカラーの凡例", isOn: $settings.falseColorLegend)
        } header: {
            Text("確認の表示")
        } footer: {
            Text("RGB は赤・緑・青ごとの山と、白くとんだ色の印を出します。ビデオでウェーブフォームを選んでいるときはウェーブフォームを出します。フォルスカラーは、明るさを段ごとの色で見せます（プロの表示の帯で切り替え）。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}
