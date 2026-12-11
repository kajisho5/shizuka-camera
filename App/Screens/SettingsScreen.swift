import CoreLocation
import SwiftUI

/// S-07 設定（カメラから開くシート。変えた設定はすぐに効く）。
/// 並びは design-spec の S-07（解像度、数値を表示、LUT、グリッド、水準器、合図、撮影場所、保存先、注意、バージョン）。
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
    @Environment(\.dismiss) private var dismiss
    /// 位置情報が許可されていないまま「撮影場所を記録」をオンにしようとした（design-spec §2）
    @State private var locationRefused = false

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
                    Toggle("数値を表示", isOn: $settings.numbers)
                    // LUT の一覧・読み込み・削除（F15、S-09）。選ぶのはカメラの LUT のボタン
                    NavigationLink {
                        LUTManageScreen(store: LUTStore.shared, deleteLUT: deleteLUT)
                    } label: {
                        LabeledContent("LUT", value: "\(LUTStore.shared.all.count) 個")
                    }
                    // 写りの一覧（F19、S-10）。見るだけ。選ぶのはカメラの「写り」のボタン
                    NavigationLink {
                        LookListScreen()
                    } label: {
                        LabeledContent("写り", value: "\(BodyLook.allCases.count + LensLook.allCases.count) 種類")
                    }
                    Toggle("グリッド", isOn: $settings.grid)
                    Toggle("水準器", isOn: $settings.level)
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
    static let support = URL(string: "https://shizuka-camera.seventh-well.com/")!
    static let privacy = URL(string: "https://shizuka-camera.seventh-well.com/privacy")!
}
