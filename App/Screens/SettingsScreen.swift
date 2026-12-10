import SwiftUI

/// S-07 設定（カメラから開くシート。変えた設定はすぐに効く）。
/// いまあるフェーズの項目だけを出す（数値・撮影場所などは後のフェーズで足す）。
struct SettingsScreen: View {
    @Bindable var settings: AppSettings
    /// 背面カメラで選べる写真の解像度（機種が対応するものだけ。F13）
    let photoOptions: [PhotoResolution]
    @Environment(\.dismiss) private var dismiss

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
                        Text("背面カメラの写真の解像度です。撮影中はカメラ画面の記録形式のボタンからも変えられます。")
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                Section("撮影") {
                    Toggle("グリッド", isOn: $settings.grid)
                    Toggle("水準器", isOn: $settings.level)
                    // LUT の一覧・読み込み・削除（F15、S-09）。選ぶのはカメラの LUT のボタン
                    NavigationLink {
                        LUTManageScreen(settings: settings, store: LUTStore.shared)
                    } label: {
                        LabeledContent("LUT", value: "\(LUTStore.shared.all.count) 個")
                    }
                }
                Section {
                    Picker("SNS の目安を表示", selection: $settings.safeZone) {
                        ForEach(SafeZone.allCases) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.menu)
                } header: {
                    Text("ビデオ")
                } footer: {
                    Text("縦持ちで録るとき、その SNS の文字やボタンに隠れやすい場所をプレビューに薄く重ねます。録画には入りません。TikTok と YouTube ショートは各社の公式の型紙の値、Instagram リールは広く使われている目安です。")
                        .foregroundStyle(Theme.secondaryText)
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
                Section("このアプリについて") {
                    NavigationLink("使うときの注意") {
                        NoticeScreen()
                    }
                    LabeledContent("バージョン", value: version)
                }
            }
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
