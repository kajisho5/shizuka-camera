import SwiftUI

/// S-07 設定（カメラから開くシート。変えた設定はすぐに効く）。
/// Phase 1 にある項目だけを出す（解像度・数値・撮影場所・LUT などは後のフェーズで足す）。
struct SettingsScreen: View {
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("撮影") {
                    Toggle("グリッド", isOn: $settings.grid)
                    Toggle("水準器", isOn: $settings.level)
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
