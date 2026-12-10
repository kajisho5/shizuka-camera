# しずかカメラ — Claude Code への引き継ぎ

最初に読む順：`README.md` → `docs/01〜04` → `DESIGN.md` → `docs/03-technical-design.md` の 2.2（Phase 0 の結果）。

## 今どこか（2026-12-10）

- Phase 0（無音化の検証）：完了。詳細は docs/03 §2.2、採否は docs/02 F13。
- Phase 0.5（デザイン）：完了・承認済み。設計書 design/design-spec.md、モック design/mocks/、一覧 design/overview/。
  追加の機能 F14（縦横比）・F15（LUT）・F16（前後同時）・F17（マイク）も設計済み。配信用（NDI など）は別アプリにすると決定（docs/02 末尾）。
- Phase 1（写真の MVP）：実装して TestFlight に送った（0.0.1 ビルド 13）。本体は App/。実機での確認待ち。
  - 写真は 12MP（4032×3024）。24MP／48MP の切り替えは Phase 2（F3）。
  - ビルドの確認は Actions「build」（push で動く、署名なし）。TestFlight は Actions「testflight」を手動実行（このブランチでも可）。
  - 注意：App Store Connect から「2027 年 4 月からは iOS 27 SDK が必要」と警告が出ている（今は Xcode 26 の iOS 26.5 SDK）。

## 次にやること

1. 利用者が TestFlight で Phase 1 を試す（音が鳴らないか、ピント・倍率・保存・ビューア）。結果を docs/03 に書く。
2. Phase 2（ビデオと 24MP／48MP）。docs/04 の Phase 2 のプロンプトどおり。

## 守ること（利用者の決まり）

- 承認前に実装・リリースしない。リポの作成は承認ではない。
- 「版」と書かない。「バージョン」と書く。
- 報告は分かりやすい日本語で短く。確認したこと／未確認のことを分ける。
- サンプルは架空の名前だけ。自宅や地元が分かる情報を入れない。
- コミットの作者メールは info@seventh-well.com。
- Mac は無い。ビルド・TestFlight は kajisho5/runway（`testflight-request.txt` に 1 行足して main に push するか、Actions の testflight を手動実行）。

## 実験アプリ（Spike/）

Phase 0 の検証用。本実装では使わない（参考のみ）。ログは端末に保存され、落ちても次の起動で読み戻せる。
