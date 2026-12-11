import SwiftUI

/// S-07 に足す行（F34〜F36。design-spec §10 の S-07-pro-x）。「プロの表示」の後ろに並べる。
/// 設定の画面の式が大きくならないよう、部品に分けた
struct ProExtraSettingsSections: View {
    @Bindable var settings: AppSettings

    var body: some View {
        GuideLookSection(settings: settings)
        AssistSettingsSection(settings: settings)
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
            Picker("明るさの分布", selection: $settings.meterRGB) {
                Text("明るさだけ").tag(false)
                Text("RGB").tag(true)
            }
            .pickerStyle(.menu)
            Toggle("偽色の凡例", isOn: $settings.falseColorLegend)
        } header: {
            Text("確認の表示")
        } footer: {
            Text("RGB は赤・緑・青ごとの山と、白くとんだ色の印を出します。ビデオで波形を選んでいるときは波形を出します。偽色は、明るさを段ごとの色で見せます（プロの表示の帯で切り替え）。")
                .foregroundStyle(Theme.secondaryText)
        }
    }
}
