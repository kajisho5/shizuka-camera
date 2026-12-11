# しずかカメラ — Claude Code への引き継ぎ

最初に読む順：`README.md` → `docs/01〜04` → `DESIGN.md` → `docs/03-technical-design.md` の 2.2（Phase 0 の結果）。

## 今どこか（2026-12-10）

- Phase 0（無音化の検証）：完了。詳細は docs/03 §2.2、採否は docs/02 F13。
- Phase 0.5（デザイン）：完了・承認済み。設計書 design/design-spec.md、モック design/mocks/、一覧 design/overview/。
  追加の機能 F14（縦横比）・F15（LUT）・F16（前後同時）・F17（マイク）も設計済み。配信用（NDI など）は別アプリにすると決定（docs/02 末尾）。
- Phase 1（写真の MVP）：TestFlight の 0.0.1 ビルド 14。利用者が iPhone で「問題なし」と報告（項目ごとの結果は未受領）。
- Phase 2（ビデオと 24MP／48MP）：実装して TestFlight に送った（0.0.1 ビルド 15、F18 を足して 16）。実機での確認待ち。
  - F18（設定の「ビデオ」→「SNS の目安を表示」）：ビデオのプレビューに TikTok・YouTube ショート・Instagram リールの隠れやすい場所を重ねる。値と出典は docs/02 F18。
- Phase 3（書類モード）：実装して TestFlight に送った（ビルド 17）。実機での確認待ち。
  - 四隅の検出は Vision（プレビューのフレームを 0.12 秒ごとに間引く）。自動撮影の閾値・時間は DocumentSession の定数。
  - 撮った写真で四隅を探し直して Core Image で透視補正。補正したページは写真アプリにも保存。PDF は幅 A4。
  - 利用者の方針（2026-12-10）：「どんどん進めてよい」。止まらずに実装・TestFlight まで進める。
  - モードは写真・ビデオ。記録形式のボタンからシート（S-03）。設定に「写真の解像度」。
  - 48MP はメイン／超広角の単体カメラ（倍率 0.5・1・2）。24MP は仮想カメラで「後から仕上げる方式」（仮の画像を写真アプリに渡す）。
  - ビデオは 4K／1080p、24／30／60fps、SDR／HDR（HLG、HEVC）。機種が録れない形式は出さない。
  - ビルドの確認は Actions「build」（push で動く、署名なし）。TestFlight は Actions「testflight」を手動実行（このブランチでも可）。
  - iOS 27 SDK（Xcode 27.2、Actions のランナー xcode-27）でビルドし、対応 OS は iOS 27 以降。

- Phase 4（QR・文字・起動導線・音量ボタン）：実装して TestFlight に送った（ビルド 18、起動導線はビルド 19）。実機での確認待ち。
  - ロック中のカメラは Capture/（拡張）、コントロールは Widgets/、共有の CameraCaptureIntent は Shared/。
  - 拡張の Bundle ID は testflight の pre_build（scripts/preload-profiles.py）で登録する。登録しないと archive が止まる。
  - ロック画面から開くと何も映らない不具合（ビルド 19）を直した（ビルド 20）。

- 追加の機能（利用者の依頼「他実装してないやつ入れといて」）：実装して TestFlight に送った。実機での確認待ち。詳細は docs/03 の「追加の機能」。
  - ビルド 21：ProRAW・縦横比（F14）・連写。ビルド 22：4K 120・スロー・ProRes Log・空間ビデオ・マイクの選択（F17）。
  - ビルド 23：LUT（F15。App/Camera/LUT.swift・LUTPipeline.swift）と前後同時撮影（F16。App/Camera/DualCamera.swift）。
  - LUT のプレビューと同時撮影のプレビューは FramePresenter（Metal）、記録は LUTMovieWriter（AVAssetWriter、iOS 27 の受け口）。
- F19 写り（カメラ本体とレンズの写り・疑似）：写真の部分（段階 1・2）を実装して TestFlight に送った（ビルド 27）。実機での確認待ち。
  プレビュー右下の「写り」、モードの列の「ポートレート」（奥行きから背景のボケを計算）。作りと確かめることは docs/03「F19 写り（写真）」。ビデオ（段階 3・4）はまだ。
- アプリのアイコン：利用者が 3 案から B（白い鏡筒のレンズ）を選んだ。App/AppIcon.icon（Blender で描いた層を fresnel でまとめた）。描き方は design/icon/。

## 次にやること

1. 利用者が TestFlight の最新ビルドで Phase 2 を試す。確かめること：
   - 録画の開始・終了、録画中の静止画、24MP・48MP の写真で音が鳴らないか（24MP の「後から仕上げる方式」での無音は未確認）
   - 写真アプリで 4K 60 HDR のビデオが再生でき、HDR になっているか
   - 48MP で 0.5 倍（超広角）に切り替えたときの寸法、24MP で保存される寸法
   - マイクの許可を断ったとき「マイクなし」が出て、音なしで録れるか
   結果は docs/03 に書く。
2. Phase 3 の確認：紙の四隅に枠が追従するか、止めると自動で撮れるか、補正でまっすぐになるか、PDF を共有できるか。
3. Phase 4 の確認（ビルド 18・19。詳細は docs/03 の「Phase 4」）：QR、写真の文字、音量ボタン、
   ロック画面・コントロールセンター・カメラコントロールから開いて撮れるか、ロック中に撮った分がアプリを開くと写真アプリに入るか。
4. 追加の機能の確認（ビルド 21〜23。docs/03 の「追加の機能」の 1〜6）。
5. Phase 5（仕上げと提出の準備）：実装した（撮影場所・数値の帯・設定の残り・起動画面・アイコン）。ビルド 24 で TestFlight へ。
   実機の確認は docs/03 の「Phase 5」の 7〜9。提出の文面案と、決めることは docs/05。
   サポートとプライバシーポリシーのページは https://shizuka-camera.seventh-well.com/ に公開した（site/、tower 経由の Cloudflare）。
   アプリの設定にもリンクを置いた（ビルド 25）。残る決めごとは価格と出す国・地域（docs/05 §7）。

## 守ること（利用者の決まり）

- 承認前に実装・リリースしない。リポの作成は承認ではない。
- 「版」と書かない。「バージョン」と書く。
- 報告は分かりやすい日本語で短く。確認したこと／未確認のことを分ける。
- サンプルは架空の名前だけ。自宅や地元が分かる情報を入れない。
- コミットの作者メールは info@seventh-well.com。
- Mac は無い。ビルド・TestFlight は kajisho5/runway（`testflight-request.txt` に 1 行足して main に push するか、Actions の testflight を手動実行）。

## 実験アプリ（Spike/）

Phase 0 の検証用。本実装では使わない（参考のみ）。ログは端末に保存され、落ちても次の起動で読み戻せる。
