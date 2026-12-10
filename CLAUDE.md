# しずかカメラ — Claude Code への引き継ぎ

最初に読む順：`README.md` → `docs/01〜04` → `DESIGN.md` → `docs/03-technical-design.md` の 2.2（Phase 0 の結果）。

## 今どこか（2026-12-10）

- Phase 0（無音化の検証）：**完了**。写真は「写真出力＋撮影直前に AudioServicesDisposeSystemSoundID(1108)」で無音（12MP／48MP／ProRAW／連写）。録画はもともと無音。Live Photos は無音にできず不採用。ProRes 4K60 は本体記録で落ちる（4K30 まで）。詳細は docs/03 §2.2、採否は docs/02 F13。
- Phase 0.5（デザイン）：**カメラ画面の方向を決定**（DESIGN.md）。残りの作業は下の「次にやること」。
- Phase 1 以降（実装）：**未着手。承認前に実装しない。**

## 次にやること（Phase 0.5 の続き）

1. hig-design-skill で案 A を仕上げる（数値の帯オン・オフの両方、録画中、注意）。生成スクリプトは `design/options/build.py` を土台にする。
2. ビューア・設定・初回案内・書類モード・各モード切り替えの画面を描く。
3. iPhone Duo（外側・内側の横向き、半分折り）、iPad、文字の最大サイズ（AX5）、空状態、権限なし。
4. export_png.py → check_mocks.py → 目視 → design-check-skill で監査（新規の抜けゼロが 3 回連続）。
5. 設計書とPNGを利用者に見せて **止まる**（承認待ち）。承認（「GO」）が出たら Phase 1。

## 守ること（利用者の決まり）

- 承認前に実装・リリースしない。リポの作成は承認ではない。
- 「版」と書かない。「バージョン」と書く。
- 報告は分かりやすい日本語で短く。確認したこと／未確認のことを分ける。
- サンプルは架空の名前だけ。自宅や地元が分かる情報を入れない。
- コミットの作者メールは info@seventh-well.com。
- Mac は無い。ビルド・TestFlight は kajisho5/runway（`testflight-request.txt` に 1 行足して main に push するか、Actions の testflight を手動実行）。

## 実験アプリ（Spike/）

Phase 0 の検証用。本実装では使わない（参考のみ）。ログは端末に保存され、落ちても次の起動で読み戻せる。
