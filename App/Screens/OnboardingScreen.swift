import SwiftUI

/// S-08 初回案内（1 画面、スキップなし。F12）。「続ける」でカメラの許可を尋ねる。
struct OnboardingScreen: View {
    let onContinue: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(spacing: 8) {
                        // Sotto のしるし：Blender で描いたレンズ（design/mark/render_lens.py。明るい画面は白い鏡筒、暗い画面は黒い鏡筒）
                        Image("SottoLens")
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 180, height: 180)
                            .accessibilityLabel("Sotto")
                            .accessibilityAddTraits(.isHeader)
                        Text("音を鳴らさずに撮るカメラです")
                            .font(.body)
                            .foregroundStyle(Theme.secondaryText)
                    }
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .padding(.top, 48)
                    NoticeItems()
                }
                .padding(.horizontal, 24)
            }
            VStack(spacing: 14) {
                Text("次にカメラの使用の許可を尋ねます。\nマイクと写真は、初めて使うときに尋ねます。")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)
                    .multilineTextAlignment(.center)
                Button(action: onContinue) {
                    Text("続ける")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .padding(.top, 8)
        }
    }
}

/// 初回案内と「使うときの注意」で共通の 3 項目
struct NoticeItems: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            item("speaker.slash", "シャッター音が鳴りません",
                 "写真もビデオも、撮れたことは振動と画面を一瞬暗くしてお知らせします。")
            item("iphone", "写真を外部に送信しません",
                 "アカウント登録は不要です。このアプリが写真を送ることはありません。写真アプリの「Sotto」に入ります。")
            item("hand.raised", "人の迷惑になる撮影はしない",
                 "人を無断で撮ること、撮影が禁止された場所で使うことはやめてください。")
        }
    }

    private func item(_ symbol: String, _ title: String, _ body: String) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol)
                .font(.title3)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(body)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
