# Sotto — 作業の決まり

シャッター音の鳴らない iPhone のカメラアプリ。名前は「しずかカメラ」から変えた（リポジトリ名と Bundle ID は前のまま）。

最初に読む順：`README.md` → `docs/STATUS.md`（今どこか、次にやること）→ `docs/01〜04` → `DESIGN.md` → `docs/03-technical-design.md` の 2.2（Phase 0 の結果）。

## 守ること（利用者の決まり）

- 承認前に実装・リリースしない。リポの作成は承認ではない。
- 「版」と書かない。「バージョン」と書く。
- 報告は分かりやすい日本語で短く。確認したこと／未確認のことを分ける。
- サンプルは架空の名前だけ。自宅や地元が分かる情報を入れない。
- コミットの作者メールは info@seventh-well.com。
- Mac は無い。ビルド・TestFlight は kajisho5/runway（`testflight-request.txt` に 1 行足して main に push するか、Actions の testflight を手動実行）。

## 実験アプリ（Spike/）

Phase 0 の検証用。本実装では使わない（参考のみ）。ログは端末に保存され、落ちても次の起動で読み戻せる。
