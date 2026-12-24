# 今の状態と次にやること

2026-12-22 に CLAUDE.md から分けた（main の #2）。作業の決まりは `AGENTS.md`。ここには「今どこか」と「次にやること」だけを書く。

## いま（2026-12-24）

- App Store で公開中：1.0.1（ビルド 90）。¥1,000・日本だけ。
- **実装はブランチ `kajisho5/inspiring-heisenberg-ysw8ch`（PR #1）にある。** `main` にあるのは README・決まり・検証用の `Spike/` だけ。ブランチを丸ごと `main` に入れると、`*-request.txt` で動くワークフロー（審査への提出など）が一度に動くので、そのまま入れない。

- **1.0.2 を審査に出す前にやること**（利用者が TestFlight で試し、出してよいと言ってから。順番どおりに）：
  1. ストアのスクリーンショットを撮り直す（倍率の左に撮影方法のボタンが増え、いまの画像と画面が違う）：store-shots-request.txt → design/store/compose.js → screenshots-request.txt
  2. サイトのヘルプ「撮る」（site/src/build.py。日本語・英語）の、パノラマ・スローなどの選び方を「倍率の左のボタン」に直す（1.0.1 までの場所も添える）
  3. 出す用のビルド（`for_store=true`）を作り、metadata-request.txt（更新の説明。store/metadata.json に書いてある）→ build-request.txt → submit-request.txt

## 記録（新しい決定と変更）

- F67 書類を撮ったあとに直す（四隅・回転・仕上げ・撮り直し・文字を検索できる PDF。App/Camera/DocumentEdit.swift・App/Screens/DocumentEditScreen.swift）：実装した。実機では何も確かめていない。docs/03 の P133〜P139。
- サイト：おまかせと Pro の LP・ヘルプ・英語版（site/src/build.py で site/public を作る）。
- 2026-12-12：アプリ名を「Sotto」に変えた（利用者の決定）。画面・ホーム画面・サイトの表示を直した。リポジトリ名と Bundle ID は shizuka-camera のまま。サイトの住所は 2026-12-12 に sotto.seventh-well.com へ移した（旧 shizuka-camera.seventh-well.com は 301 で転送）。詳細は docs/05 §2。
- 2026-12-14 画面の監査の直し（docs/07 の A1〜A17・A20〜A22 と B1〜B5：モードの列を 4 つに、記録形式のシートを 3 つの組に、写りと LUT の帯を 3 行に、プロの数値の帯を 1 行に、横に持ったプロの表示）：実装した。実機では何も確かめていない。画面の決まりは design-spec §11、確かめることは docs/03 の P284〜P300。

- 2026-12-17 利用者の決定：**最初のリリースはおまかせだけ・約 1,000 円**。プロ（LUT を含む）はいったん無くした：確認用のビルドにも出さない（Experimental.proOffered = false）。サイトも Pro のページを外した（site/src/build.py の PRO_SHOWN）。コードは残してある。プロのあとの出し方は未定。docs/05 §7 の 5。
- 2026-12-17 審査の前の点検と直し（画面に残っていた LUT・プロの文、録画中の「画面を暗くする」はプロだけに、ストアとサイトの文面）。足りないものは scripts/asc-ready.py で出す。docs/05 §11。実機では確かめていない。
- 2026-12-14〜17：「写り」の帯の図 29 個を 1 つずつ描き分けた（LookControls.swift の FigurePen。見本は design/look-icons/）。設定の「音」にマイク、「保存先」に外部ストレージ（docs/03 の P306〜P311）。実機では確かめていない。
- 2026-12-18 App Store の画像：スクリーンショット 5 枚（シミュレータで撮った実際の画面。App/Support/StoreDemo.swift・Actions「store-shots」→ design/store/compose.js → Actions「asc-screenshots」）と、ヘッダー・検索結果の画像（design/store/assets.js → Actions「asc-creative」）を日本語・英語で入れた。docs/05 §12。ストアでの見え方は確かめていない。
- 2026-12-18 利用者が **バージョン 1.0（ビルド 82）を審査に出した**。出すビルドと審査の連絡先は API で入れた（Actions「asc-build」「asc-contact」。docs/05 §12.2）。結果待ち。状態は status-request.txt に 1 行足して push で見られる。
- 2026-12-18 倍率と向きの直し（審査中のビルド 82 には入っていない。TestFlight のビルド 86）：ピンチの上限をいちばん長いレンズの 10 倍まで（望遠 4 倍の機種で 40 倍）、写真の 48MP で 2 倍より先は 12MP のカメラの組に持ち替える（CaptureEngine.swift の Zoom48）、縦持ちの角度を 90 と決め打ちしない（前のカメラで画面の部品が横を向く。uprightAngle）、倍率を変えられない理由を知らせる（tellIfZoomStuck）。実機では確かめていない。前のカメラでつまんで拡大できない原因は分かっていない。docs/03 の P312〜P315。

- 2026-12-19 バージョン 1.0 が App Store で公開された（¥1,000）。**1.0.1（ビルド 90。倍率と向きの直し・縦横比のボタンを残す・カメラごとの同時撮影）を審査に出した**（最初はビルド 87 で出し、利用者の決定で取り下げてビルド 90 に差し替えた。submit-request.txt の最後の行が「90 日時」なら差し替え、「cancel 日時」なら取り下げだけ）（利用者が「君が出していい」と決めた。Actions「asc-submit」＝submit-request.txt に 1 行足して push）。バージョンを作るのと新機能の文は asc-metadata（project.yml の MARKETING_VERSION と store/metadata.json の whatsNew）。X の告知文と画像・動画は design/store/x/（x-card.js・x-promo.js）。カメラごとの同時撮影（F68）は 2026-12-19 から提出用のビルドにも出す（quadAvailable）。無音は実機で未確認。
- 2026-12-22 **1.0.1（ビルド 90）は 2026-12-20 に公開済み**。サイトに App Store へのリンクを入れた。App Store Connect に 1.0.2 がビルドなしである（このリポの作業では作っていない）。docs/05 §12.3。
- 2026-12-22 **1.0.2 の準備**：同時撮影が始まらない不具合（ビルド 91、小窓と 3 つ同時は利用者の iPhone で動いた）、小窓の移動と大きさ、カメラごとのピントとズーム、操作の点検の直し、画面の言葉を標準のカメラ用語に（design-spec の用語集）。確かめることは docs/03 の P315〜P322。審査にはまだ出していない（利用者の確認のあと）。
- 2026-12-24 **全体をなめらかにする直しとバグチェック**（利用者の依頼。1.0.2 に入る）：画面を部品に分けて変わった所だけ描き直す、続けて切り替えたときに途中を省く、写りのプレビューを軽く。撮ったものが失われる不具合、同時撮影の出入り、場所・書類・ビューア・ライトなどの不具合を直した。一覧と、実機で確かめること（P323〜P343）、利用者に決めてもらうことは docs/03 の「2026-12-24」の節。直しを全部入れたビルド 93 を TestFlight に送った（2026-12-24）。どれも実機では確かめていない。
- 2026-12-24 **画面の直し 案1〜3**（利用者が「おすすめでいいよ」と承認。1.0.2 に入る）：撮影方法・ビデオの種類のボタンを倍率の左に、いま使えないボタンは消さずに薄く、横に持ったら知らせも横向きに。
  決まりは design-spec §13、作り方と実機で確かめること（P345〜P349）は docs/03 の「案1〜3」の節。画面は Actions「ui-review」で撮って確かめる。

## 段階ごとの記録（2026-12-10〜12）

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
- F19 写り（カメラ本体とレンズの写り・疑似）：写真の部分（段階 1・2）はビルド 27 で TestFlight に送った。
  残り（ビデオの写り＝段階 3、ポートレートのプレビューのボケ、ポートレートの 48MP、シネマティック＝段階 4、ロック画面での写り）を実装した
  （ビルド 28 で TestFlight に送った。実機では何も確かめていない）。
  プレビュー右下の「写り」、モードの列の「ポートレート」「シネマティック」（対応する機種だけ）。
  作りと確かめることは docs/03「F19 写り（写真）」と「F19 写り（ビデオ・プレビューのボケ・48MP・シネマティック・ロック画面）」。
  いちばん先に確かめるのは音（写りを当てた録画、奥行きの出力をつないだポートレート、48MP のポートレート、シネマティック）。
- F20 年代の写り（60年代風〜ガラケー風の 6 つ、平成デジカメ風・ガラケー風は小さく保存、ビデオは 1080p で見た目だけ、日付の写し込み）：
  実装した（App/Camera/Era.swift ほか。ビルド 35 で TestFlight に送った。実機では何も確かめていない）。作りと確かめることは docs/03「F20 年代の写り」。
- 2026-12-11 の追加（実機の報告を受けて）：ガラケー風を強めた（ビルド 36）、LUT のボタンの折り返し（37）、Liquid Glass（38。design-spec の CamPill どおり
  camGlass）、4 回目の不具合チェック・画素数の表示（48MP が「49MP」、2 倍の ProRAW は 12MP）・ビデオのプレビューの日付を画面に重ねる（39）、5 回目の不具合チェック（書類・ビューア・設定・権限）と音量ボタンの止め方（40）。
  実機の報告：ガラケー風・ProRAW 48MP は無音、ガラケー風の保存は 480×640。詳細は docs/03 の末尾。
- F32 構図の線と枠（線 13・枠 7、SNS の目安を枠に統合、設定の S-12）：実装した（App/Support/Guides.swift・App/Screens/GuideOverlay.swift・GuideSettingsScreen.swift）。実機では何も確かめていない。作りと確かめること P12〜P15 は docs/03「F32 構図の線と枠」。
- プロ（F21〜F30。案 A、LUT はプロのときだけ、課金なし）：実装した（App/Camera/ProTypes.swift・Assist.swift・ExternalStorage.swift、App/Screens/ProControls.swift ほか）。実機では何も確かめていない。手動の明るさの写真・RAW（合成なし）・ブラケットは無音を確かめるまで提出に入れない。作りと確かめること P16〜P22 は docs/03「プロ」。
- プロの追加 F33〜F36（撮影の基本・確認の道具・音と記録の情報・特殊なもの）：実装した（App/Camera/ProVideo.swift・TimelapseRecorder.swift・ProAudio.swift・ProSpecial.swift、App/Screens/FormatSheet+Pro.swift・ProExtraViews.swift・ProAudioScreens.swift・PresetScreens.swift ほか）。実機では何も確かめていない。
  外のモニター（HDMI）・Apple Watch・イヤホンで聞く・TC のトラックは作っていない（理由は docs/03「F33〜F36」）。新しい撮り方は無音を確かめるまで提出に入れない。確かめること P23〜P31 は docs/03。
- 2026-12-11〜12 の追加：横向きで記号を回す（ビルド 48、App/Screens/RotatesWithDevice.swift）、写りの録画は 1080p でも 30fps まで（48）、
  設定の 6 つ F37・レンズの汚れ F38・AirPods でシャッター F39（49）、被写体の追従 F40（50）、夜（重ね撮り）F41（App/Camera/NightStack.swift・NightKernels.metal）。
  どれも実機では確かめていない。確かめることは docs/03 の P32〜P49。ほかのアプリのコードは使っていない（考え方だけ参考）。
- F43〜F47（ほかのカメラの機能を参考に、考え方だけ）：F43 長時間露光（App/Camera/NightStack.swift の StackPlan）・F44 ベストショット（App/Camera/BestShot.swift）・F45 パノラマ（App/Camera/Panorama.swift。モードの列）・F46 星空（夜で三脚を検出すると 15 秒）・F47 構図のアドバイス（App/Camera/CompositionCoach.swift。設定の構図の線）を実装した。実機では何も確かめていない。確かめることは docs/03 の P54〜P63・P67〜P78。
- F49 HDR と奥行きを残す（写真を書き直すときにゲインマップ・マットを引き継ぐ。App/Camera/PhotoAux.swift）、F50 音楽を止めずに録画（設定の「録音」）、F51 AirPods を高音質のマイクに、F52 風の音を減らす（設定の「録音」）、F53 JAN などのバーコード（App/Camera/CodeReading.swift）、F54 海外モデルの正式な消音（いままでの消し方に重ねる）：実装した。実機では何も確かめていない。docs/03「F49」〜「F54」。
- F55 全レンズ・F57 連写を速く／顔のゆがみ補正・F58 録画の一時停止・F59 暗い所のビデオ・F60 ProRes 用の領域・F61 シネマティックのピント直し・F62 空間オーディオ・F63 顔と体の枠・F64 起動とレンズの切替・F65 音量ボタンの役と手のひらタイマー・F66 おまかせのカメラコントロール：実装した（F56 センターフレームは見送り）。実機では何も確かめていない。F55・F57 は無音を確かめるまで提出に入れない。docs/03「F55」〜「F66」（P101〜P132）。
- F48 写真でも前後同時（利用者の決定 2026-12-12。写真のモードの「同時」、合成したコマを HEIF に。App/Camera/DualCamera.swift）：実装した。実機では何も確かめていない。確かめることは docs/03 の P95〜P100。
- 2026-12-12 各モードの点検と直し（LUT・写りの録画、ビデオの形式と音、同時・タイムラプス・夜・ベストショット・パノラマ、シネマティック・ポートレートの 40 件ほど）とパノラマの帯の目安：実装した。実機では何も確かめていない。docs/03「2026-12-12 各モードの点検と直し」の P208〜P224。
- 2026-12-12 6 観点の点検と直し（2 回目。無音・落ちる所・止まったとき・設定・画面と読み上げの 49 件）：実装した。実機では何も確かめていない。docs/03「2026-12-12 6 観点の点検と直し（2 回目）」の P225〜P238。
- アプリのアイコン：利用者が 3 案から B（白い鏡筒のレンズ）を選んだ。App/AppIcon.icon（Blender で描いた層を fresnel でまとめた）。描き方は design/icon/。
- F70 フィルム（ProRAW の光から仮想のネガを作ってスキャンする写り。写真だけ。8 つ。App/Camera/Film.swift・FilmKernels.metal。「写り」の本体の側の「フィルム」）：実装した。実機では何も確かめていない。無音を確かめるまで Experimental だけ。docs/03 の P267〜P273。
- F71 レンズ（計算）（型の処方から光線を追って点の広がりの表を作る。写真だけ。5 つ。App/Camera/LensCompute.swift・LensPrescriptions.swift・LensKernels.metal、処方の確かめは scripts/lens_check.py）：実装した。実機では何も確かめていない。Experimental だけ。docs/03 の P274〜P280。依頼のときの F68・F69 は番号が埋まっていたので F70・F71。

## 実機で確かめる残り（前からの分）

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
   サポートとプライバシーポリシーのページは https://sotto.seventh-well.com/ に公開した（site/、tower 経由の Cloudflare）。
   アプリの設定にもリンクを置いた（ビルド 25）。残る決めごとは価格と出す国・地域（docs/05 §7）。
