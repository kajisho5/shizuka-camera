# 技術設計 — 無音マナーカメラ（仮称：しずかカメラ）

バージョン：0.1（2026-12-08）

## 1. 土台

- Swift / SwiftUI、AVFoundation を中心に、Vision（書類・文字）、PhotoKit（保存）、
  CoreMotion（水準器）、App Intents 系（起動導線）で構成する。外部ライブラリは使わない。
- 対象 OS は iOS 27 以降。開発・検証の実機は iPhone 17 Pro Max（日本モデル）。

## 2. 無音化（この設計の核心）

### 2.1 問題

日本モデル iPhone では、通常の静止画撮影 API（AVCapturePhotoOutput）を使うと
システムがシャッター音を鳴らす仕様がある。一方、動画ストリームからフレームを取り出す
方式（AVCaptureVideoDataOutput）は音が鳴らないが、解像度は動画フォーマットの上限に縛られる。
参考アプリは「無音」と「24MP／48MP」を両立させているため、その方式を実機で確定するのが先決。

### 2.2 Phase 0 で検証すること（実装に先立つスパイク）

実機（日本モデル iPhone 17 Pro Max）で次を測り、結果をこの文書に追記してから本実装に入る。

1. AVCapturePhotoOutput で撮影したとき、シャッター音が鳴るか（地域設定・SIM・マナーモードの組み合わせ別）。
   あわせて、AVCapturePhotoOutput.isShutterSoundSuppressionSupported の値と、
   shutterSoundSuppressionEnabled をオンにして撮ったときの音の有無を記録する。
   （このプロパティの存在は Apple の公式資料で確認済み。日本モデルでの値は未確認：
   https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isshuttersoundsuppressionsupported ）
2. AVCaptureVideoDataOutput で取得できる最大フォーマット（寸法・fps）と、そのフレームの実効画質。
3. 写真出力で 24MP／48MP を得るための構成（maxPhotoDimensions、単一カメラ構成）と、
   そのとき音が鳴るかどうか。
4. 録画（AVCaptureMovieFileOutput / AVAssetWriter）で開始・終了音が鳴るかどうか、構成別の差。
   HDR で録ったファイルが Dolby Vision として記録されるか（形式情報）も確認する。

### 2.2.1 検証の進め方（Mac なし）

- 実験アプリは XcodeGen の project.yml から CI 上でプロジェクトを作り、kajisho5/runway の
  共通ワークフローでビルド・署名し、TestFlight で実機に入れる。
- 音の有無はアプリから測れないので、撮影ごとに利用者が「鳴った／鳴らなかった」を押して記録する。
  条件（地域・SIM・マナーモード・音量）もアプリ内で入力し、結果ログを共有シートで書き出す。
- 実験アプリはビルドに使う Xcode の都合で iOS 26 以降を対象にする（iOS 27 の端末で動く）。
  本実装で iOS 27 SDK が必要になったら、そのとき使える Xcode とランナーを確認する。

### 2.2.2 Phase 0 の結果（2026-12-08、1 回目）

条件：iPhone18,2（iPhone 17 Pro Max、日本モデル）、iOS 27.3、地域 JP、SIM あり、音量 0%、
マナーモードのオン・オフ両方。音の有無は利用者が耳で確認した。

| 方式 | 音 | 得られた寸法 | メモ |
|---|---|---|---|
| 写真出力・標準（T1a） | 鳴った（マナーモードのオン・オフとも） | 4032×3024（12MP） | |
| 写真出力・音を消す指定（T1b） | 鳴った | 4032×3024 | isShutterSoundSuppressionSupported = false のため指定できない |
| 写真出力・48MP・メイン単体（T3） | 鳴った | 8064×6048（48MP） | 狙いどおりの寸法で保存できた |
| 写真出力・24MP 指定（T3） | 鳴った | 4032×3024（12MP） | 24MP にならなかった。下の注を参照 |
| 写真出力・48MP・トリプル（T3） | — | — | トリプル（仮想）カメラには 48MP のフォーマットが無い（最大 5712×4284） |
| 動画フレームの切り出し（T2b） | 鳴らなかった | 4224×3024 のフレームは取れたが静止画にできず | 選んだ形式（btp2）が変換できなかった。実験アプリの不具合として直した |
| 録画・MovieFileOutput（T4a） | 開始・終了とも鳴らなかった | 3840×2160、59.97fps | HEVC、HLG／BT.2020、Dolby Vision の情報（dvvC）あり |
| 録画・AssetWriter（T4b） | 開始・終了とも鳴らなかった | 3840×2160、59.98fps | 同上 |

フォーマット一覧（T2a）から分かったこと：
- 動画として取れる一番大きいフォーマットはメインで 4224×3024（btp2 形式、60fps）、通常の 8bit YUV では
  4032×3024（30fps）。つまり**動画フレームの切り出しで無音のまま得られる静止画は最大およそ 12MP**。
- 24MP（5712×4284）と 48MP（8064×6048）は写真出力でしか出せず、写真出力は日本モデルでは必ず音が鳴る。

24MP の注：Apple の開発者フォーラムでの Apple 担当者の回答によると、24MP の指定は
autoDeferredPhotoDeliveryEnabled（撮影後に仕上げる方式）を有効にしたときだけ 24MP で返る
（https://developer.apple.com/forums/thread/771705 ）。いずれにしても写真出力なので音は鳴る見込み（未確認）。

**結論（事実から言えること）**：この端末・条件では「無音」と「24MP 以上」は両立しない。
2.3 の決定ルールの 2 つ目（方式を 2 つに分ける）に当たる。どちらを既定にするかは利用者が決める。

まだ確かめていないこと：SIM なし、地域を日本以外にした場合、音量を上げた場合、
修正後の T2b（12MP の静止画として保存できるか、画質）。

### 2.2.3 Phase 0 の結果（2026-12-08、2 回目：システム音の破棄）

既存の無音カメラアプリが 48MP を無音で撮れていることから、公開資料にない方法を試した。
写真出力の撮影直前（delegate の willCapturePhotoFor）で AudioServicesDisposeSystemSoundID(1108) を呼ぶ。
GitHub の公開コード例（https://gist.github.com/trilliwon/2d39f95f8fe0d5a943421290322111ad ）と同じ方法。

| 方式 | マナーモード | 音 | 得られた寸法 |
|---|---|---|---|
| 写真出力 12MP ＋音の破棄（T5） | オフ | 鳴らなかった | 4032×3024 |
| 写真出力 48MP ＋音の破棄（T5） | オフ | 鳴らなかった | 8064×6048 |
| 写真出力 12MP ＋音の破棄（T5） | オン | 鳴らなかった | 4032×3024 |
| 写真出力 48MP ＋音の破棄（T5） | オン | 鳴らなかった | 8064×6048 |

条件：iPhone18,2、iOS 27.3、地域 JP、SIM あり、音量 0%。

**結論**：2.3 の決定ルールの 1 つ目（無音で 24MP 以上が取れる方式があればそれを正とする）に当たる。
PhotoCapture は「写真出力＋撮影直前のシステム音の破棄」を正とする。

この方式の注意：
- Apple の公式資料に載っていない挙動に頼っている。iOS の更新で効かなくなるおそれがあり、
  審査で問われる可能性もある。PhotoCapture は方式を差し替えられる境界のままにし、
  効かなくなったときは動画フレームの切り出し（無音、最大およそ 12MP）に切り替えられるようにする。
- 音量を上げた状態、SIM なし、地域を変えた場合はまだ確かめていない。
- 24MP は autoDeferredPhotoDeliveryEnabled を有効にしないと 24MP で返らない（2.2.2 の注）。
  そのときに音の破棄が効くかは未確認。
- 実機で音の有無を確かめるテスト（9 章）は、iOS の更新ごとに繰り返す。

### 2.3 方式の決定ルール

- 無音で 24MP 以上が取れる方式があればそれを正とする。
- 無音化と高解像度が両立しない場合は、PhotoCapture を 2 方式の差し替え可能な境界にし、
  「無音優先（フレーム取得）」を既定、「解像度優先」は音が出る旨を明示した設定として分ける。
  どちらを既定にするかの最終判断は検証結果を見てから行う（勝手に決めない）。
- どの方式でも、撮影フィードバックは振動＋画面明滅とし、音に依存しない。

## 3. カメラ構成

- CaptureEngine が AVCaptureSession を専用キューで管理する。画面側はセッションを直接触らない。
- 背面は原則として仮想カメラ（トリプル等）で倍率の滑らかな切り替えをし、
  48MP 時は単一カメラ（メイン／超広角）構成に組み替える（F3 の仕様どおり）。
- 解像度は AVCaptureDevice のフォーマットと AVCapturePhotoOutput.maxPhotoDimensions で制御する。
  24MP = 5712×4284、48MP = 8064×6048 を目安に、機種の実フォーマットから選ぶ。
- ビデオは AVAssetWriter での記録を基本とし、4K・60fps・HDR（10bit）の構成を選べるようにする。
  Dolby Vision での記録可否は 2.2 の検証結果に従い、F2 と揃える。
  開始・終了音の有無は 2.2 の検証結果に従う。
- QR 検出は AVCaptureMetadataOutput（.qr）を同じセッションにぶら下げる。
- 書類検出は AVCaptureVideoDataOutput のフレームを間引いて Vision に渡す（毎フレーム処理しない）。

## 4. 書類モード

- 検出：Vision の矩形検出（VNDetectRectanglesRequest 系）で四隅を得る。
- 自動撮影の判定：検出した四隅のブレが閾値以下で一定時間（目安 0.5 秒）続いたら「止まった」とする。
  閾値と時間は調整可能な定数にする。
- 補正：検出四隅で CIPerspectiveCorrection をかけ、紙だけを切り出して保存する。
- PDF 化：撮影済みの補正画像を撮影順に並べ、UIGraphicsPDFRenderer（または PDFKit）で 1 ファイルにする。
  ページサイズは A4 比率を基本とし、画像の縦横に合わせる。

## 5. 文字認識

- ビューアでは VisionKit の ImageAnalyzer（Live Text）を使い、写真上の文字を選択・コピー可能にする。
  使えない環境では VNRecognizeTextRequest（日本語対応）で代替する。

## 6. 保存とメタデータ

- PhotoKit で専用アルバム「しずかカメラ」を作り（既存なら再利用）、そこへ保存する。
- メタデータは ImageIO で付ける：撮影日時、機種、レンズ、露出情報。
  位置情報は CoreLocation の許可があり、設定が ON のときだけ付ける。
- 保存は非同期。仕上げ中フラグを立て、UI 側はサムネイルの印とシャッターの薄表示に使う（F1）。

## 7. 起動導線とボタン撮影

- ロック画面・カメラコントロール：LockedCameraCapture 拡張（iOS 18 以降の仕組み）で
  ロック解除なしにカメラ画面を開く。
- コントロールセンター：ControlWidget（コントロール）から同様に開く。
- 音量ボタン：AVCaptureEventInteraction で押下を撮影イベントとして受ける（カメラ画面表示中）。
- いずれの導線でも、開いた直後に前回のモード・設定で撮影できる状態にする。

## 8. 水準器

- CoreMotion の重力ベクトルから傾き角を出し、±0.5 度以内で水平として表示を変える。

## 9. テストと検証

- 実機検証が中心（シミュレータではカメラ・音の検証ができない）。
- 受け入れ条件（02）の項目ごとに、実機での確認手順をテスト観点として残す。
- 特に「音が鳴らない」は静かな場所で録音して確認する等、物理的な確認を含める。
- 検証に使った機種・OS・設定（地域、SIM、マナーモード）を結果に必ず添える。

## 10. App Store 審査への備え

- 無音カメラは審査で使途を問われやすい。対策として次を入れる：
  - 初回画面と設定内に、迷惑撮影・撮影禁止場所での使用禁止の注意書き。
  - ストア説明文に正当な用途（赤ちゃん・ペット・発表会・会議）を明記する。
  - データ収集なし、通信なしを申告どおりに実装する（解析 SDK 等を入れない）。

### 2.2.4 Phase 0 の結果（2026-12-08、3 回目：Apple ProRAW）

条件：iPhone18,2、iOS 27.3、地域 JP、SIM あり、マナーモード オフ、**音量 15%**。各 2 回ずつ実施。

| 方式 | 音 | 得られた寸法・形式 |
|---|---|---|
| ProRAW 48MP（音の破棄なし） | 鳴った（2 回とも） | 8064×6048 の DNG、約 53〜55MB |
| ProRAW 48MP ＋音の破棄 | 鳴らなかった（2 回とも） | 8064×6048 の DNG、約 53〜56MB |
| ProRAW 12MP ＋音の破棄 | 鳴らなかった（2 回とも） | 4032×3024 の DNG、約 7.4MB |
| 録画（T4a、音量 15% で再確認） | 開始・終了とも鳴らなかった | 3840×2160、59.97fps、Dolby Vision の情報あり |

- isAppleProRAWSupported = true、ProRAW の形式は l64r。
- 音の破棄は ProRAW でも効き、音量 0% 以外（15%）でも効いた。
- まだ確かめていないこと：T7 の各モード、音量をさらに上げた場合、SIM なし、地域の変更。

### 2.2.5 Phase 0 の結果（2026-12-08、4 回目：そのほかのモード T7）

条件：iPhone18,2、iOS 27.3、地域 JP、SIM あり、マナーモード オン、音量 15%。

| モード | 音 | 結果 |
|---|---|---|
| Live Photos（音の破棄なし） | 鳴った | 4032×3024 ＋動画 2.8 秒で保存できた |
| Live Photos ＋音の破棄 | **鳴った** | 音の破棄が効かない。F13 の決まりにより、別の無音化が見つかるまで入れない |
| 録画中の静止画（4K 30fps 録画中） | 鳴らなかった | 静止画 4224×2376（10MP）。録画の開始・終了も鳴らない |
| 連写 48MP×5＋音の破棄 | 鳴らなかった（利用者の口頭報告） | 3 枚しか保存されず止まった。同時に撮影を頼んだのが原因と見て、1 枚ずつ順に撮るよう直した |
| 前面カメラ | — | 写真の最大は 4032×3024（12MP）。動画は 4K・60fps まで |
| 深度・ポートレート | — | 背面デュアル広角・背面トリプル・前面 TrueDepth のどれも対応 |
| スローモーション 1080p・240fps | 鳴らなかった | 1920×1080、239.91fps で保存できた |
| 空間ビデオ | 鳴らなかった | 録画はできたが movieOutput.isSpatialVideoCaptureSupported = false で、空間ビデオにはならなかった。手ぶれ補正の設定を足して再確認する |
| 4K・120fps／ProRes・Apple Log | — | アプリが落ちた。手順ごとの記録を入れて原因を切り分け中 |

### 2.2.6 Phase 0 の結果（2026-12-08、5 回目：ビルド 9、利用者の口頭報告）

- T7c 連写、T7h 空間ビデオ、T7e1 4K・120fps（SDR）、T7g1 ProRes・Log 4K60、T7g2 ProRes・Log 4K30：音は鳴らなかった。
- T7e2 4K・120fps（HDR・HLG を HEVC で記録）と T7g3（Apple Log を HEVC で 4K60）：アプリが落ちた。
  落ちた手順はログ（「！前回はこの手順の途中で…」の行）で確認待ち。
- 寸法・fps・空間ビデオになったかどうかは、ログを受け取ってから追記する。

### 2.2.7 落ちた原因（T7e2・T7g3）

- T7e2：4K・120fps・HLG のフォーマットとして x422 を選んでいた。x422 で記録できるのは ProRes（apch／apcn／apcs／apco）だけで、
  記録形式を指定しないまま 4K120 の録画を始めた「録画を始める」の手順で落ちた。HEVC で HDR を記録できる x420 を選ぶよう直した。
- T7g3：Apple Log を選べるフォーマットは x422 だけ（T2a の一覧）で、HEVC では記録できない。この端末では Apple Log は ProRes で記録する。
- 空間ビデオ（T7h）：手ぶれ補正を cinematicExtendedEnhanced にすると movieOutput.isSpatialVideoCaptureSupported = true になり、
  1920×1080・29.98fps、付加情報に lhvC（2 つ目の視点の層）が入った。開始・終了とも音は鳴らなかった。
- T7g1（ProRes HQ・Apple Log・4K60）：記録形式 apch を指定したうえで「録画を始める」の手順で落ちた。
  4K60 の ProRes は本体への記録では始められないと見ている（外部の保存先が要る見込み、未確認）。実験アプリでは始めないようにした。
  4K30（T7g2）で記録できるかを確かめて、ProRes の対応範囲を決める。

### 2.2.8 Phase 0 の結果（ビルド 11）

| モード | 音 | 結果 |
|---|---|---|
| 4K・120fps・HDR（x420、HEVC） | 鳴らなかった | 3840×2160、119.95fps、HLG、Dolby Vision の情報あり |
| ProRes HQ・Apple Log・4K30 | 鳴らなかった | 3840×2160、30.00fps、apch で保存できた |
| 空間ビデオ（再確認） | 鳴らなかった | 1920×1080、29.98fps、lhvC あり |

- T7g1（ProRes・4K60）は、最大 120fps のフォーマット（x422）を使ったときに「録画を始める」で落ちていた。
  最大がちょうど 60fps の x422 フォーマットでもう一度試す（落ちる原因が 4K60 の ProRes そのものか、120fps 対応フォーマットかを分けるため）。
- 再試験（ビルド 12）：最大がちょうど 60fps の x422 フォーマットでも、ProRes・4K60 は「録画を始める」で落ちた。
  **ProRes・4K60 は本体への記録では使えない**と判断する（外付けの保存先なら撮れるかは未確認）。

### 2.2.9 Phase 0 のまとめ（方式の確定）

- 写真：写真出力＋撮影直前のシステム音の破棄（2.2.3）。12MP／48MP／ProRAW／連写で無音を確認。
- 動画：AVCaptureMovieFileOutput（HEVC、HLG＋Dolby Vision）。開始・終了音はどの構成でも鳴らなかった。
- 機種の対応（iPhone 17 Pro Max）と F13 の採否は 02 の F13 表に書く。

### Phase 1 の実機確認（2026-12-10、0.0.1 ビルド 14、利用者の口頭報告）

- 利用者の報告：「iPhone で見られて問題なかった」。
- 項目ごとの確認（シャッター音、アルバムの並び、ピントの枠とロック、倍率の一致、削除の反映、設定の復元）は、
  一つずつの報告は受けていない。問題の報告がなかった、として扱う。

### Phase 4（2026-12-10、0.0.1 ビルド 18・19）

- ビルド 18：QR（写真モードで AVCaptureMetadataOutput）、写真の文字（VisionKit の ImageAnalysisInteraction）、
  音量ボタン・カメラコントロールで撮る（SwiftUI の onCameraCaptureEvent）。
- ビルド 19：ロック画面・コントロールセンター・カメラコントロールから開く（F10）。
  - ロック中に開くカメラは LockedCameraCapture の拡張（Capture/、ExtensionKit、拡張点 com.apple.securecapture）。
    画面はアプリのカメラ画面と同じコード（App/Camera・Library・Screens・Support を拡張にも入れる）。
    設定は Apple の見本 AVCam の拡張と同じ（Info.plist は EXAppExtensionAttributes だけ、権限の設定ファイルなし）。
  - コントロールは ControlWidgetButton（Widgets/）。CameraCaptureIntent（Shared/）はアプリ・拡張・コントロールの 3 つに入れる。
  - 拡張はアプリの UserDefaults を読めないので、アプリが設定を変えるたびに CameraCaptureIntent.updateAppContext で渡す。
  - ロック中は UIApplication が使えない。URL・設定アプリ・アプリの設定画面は、ロックを外してアプリを開いてから続ける
    （openApplication に NSUserActivityTypeLockedCameraCapture。続けてする事は userInfo の LockedRequest）。
  - 保存：写真アプリに入れられればそのまま入れ、識別子を置き場（sessionContentURL）に書く。入れられなければデータを置き場に書く。
    次にアプリを開いたとき LockedImport が写真アプリへ移してアルバムに入れ、置き場を消す（移せなかったら残して次回やり直す）。
  - ロック中はビューアは今回撮った分だけ、書類モードは出さない。
- TestFlight で分かったこと：拡張の Bundle ID が未登録のまま Xcode 27.2 の自動署名に任せると、
  拡張の署名用の設定ファイルを毎回作り、そのファイルを見つけられずに archive が止まった。
  Bundle ID を先に App Store Connect API で登録すると通った（scripts/preload-profiles.py を testflight の pre_build で実行）。
- 未確認（実機）：ロック中に開けるか、撮れて写真アプリに入るか、置き場からの移しが働くか、拡張でのメモリ（48MP・4K60）、
  音量ボタンで撮れるか、QR・文字。
- ビルド 19 の実機（利用者、2026-12-10）：ロック画面から開くとカメラ画面は出るが、プレビューが灰色のままで何も映らない。
  ボタンが薄い（カメラの許可の確認より前で止まっている）ので、カメラを動かす処理が呼ばれていないと見た。
  アプリは scenePhase が active になったときに動かすが、ロック中の拡張ではその合図が来ていないと推測（未確認）。
  ビルド 20 で、拡張では画面が出たらすぐ動かすようにした（Apple の見本 AVCam の拡張と同じ）。

### 追加の機能（2026-12-10、0.0.1 ビルド 21〜23。実機での確認待ち）

利用者の依頼「他実装してないやつ入れといて」で、設計済みの未実装分を入れた。

- ビルド 21（写真）：Apple ProRAW（12MP／48MP、DNG）、縦横比（4:3・4:5・1:1・16:9。撮ったあと中央を切り抜いて保存）、
  連写（設定でオン、シャッターを 0.35 秒押し続けると 0.12 秒ごと）。
- ビルド 22（ビデオ）：4K・120fps、スロー（1080p・240fps、背面のメインのカメラ）、ProRes 422 HQ・Apple Log（24／30fps）、
  空間ビデオ（builtInDualWideCamera、手ぶれ補正 cinematicExtendedEnhanced、倍率は固定）、マイクの選択（F17）。
  - フォーマットの選び方は Phase 0 の結果に合わせた：Log は x422 で最大 60fps 以下のもの（T7g1 の落ちた原因を避ける）、
    Log 以外は x422 を使わない（T7e2）、スローは 8bit。
  - ProRes で記録できない・空間ビデオにできないと分かったら、その形式を出さなくして組み直す（偽らない）。
  - マイク：「内蔵（自動）」はこれまでどおりカメラに音声の設定を任せる。ほかを選んだときだけ、アプリが AVAudioSession を
    playAndRecord・videoRecording にして setPreferredInput。外れたら内蔵に戻して知らせる。
- ビルド 23（LUT と前後同時撮影）
  - LUT（F15）：内蔵 6 つは式から 33³ の格子を作る。.cube は一辺 65 まで（上限は仮）。CIColorCubeWithColorSpace（sRGB）と
    CIDissolveTransition（強さ）。プレビューは AVCaptureVideoDataOutput のコマに当てて Metal の層に描く（カメラのプレビューの上に重ねる）。
    写真は撮った画像に当てて書き直す。ビデオは MovieFileOutput の代わりに AVAssetWriter（iOS 27 の inputPixelBufferReceiver）で、SDR の HEVC。
  - 前後同時撮影（F16）：AVCaptureMultiCamSession で背面・前面の広角（1080p・30fps）。Core Image で小窓（角丸・白い枠）を重ね、
    AVAssetWriter で縦向きの 1 本に記録。録画中の静止画は合成した画面を HEIF で保存。

実機で確かめること：

1. 音：ProRAW・連写・4K 120・スロー・ProRes Log・空間ビデオ・外部マイク・LUT を当てた写真と録画・前後同時撮影で鳴らないか。
2. 寸法：縦横比ごとの写真の寸法（48MP の 4:5 は 6048×7560 の見込み）、ProRAW の寸法。
3. ビデオ：4K 120 とスローが写真アプリでなめらかに再生できるか（スローとして扱われるかは未確認）。
   ProRes Log の色が淡い（Log）こと。空間ビデオが写真アプリで空間ビデオとして扱われるか。
4. マイク：一覧に外部マイク・Bluetooth が出るか、内蔵の画面側・カメラ側を選べるか、抜いたときに内蔵に戻るか。
5. LUT：プレビューが上下逆・ずれていないか（Metal の層に描く向きは実機で未確認）、保存した写真・ビデオの色がプレビューと同じか、
   4K 60 でコマを落とさないか（落としたら録画のあとに数を知らせる）、.cube を読み込めるか、発熱。
6. 前後同時撮影：対応機種で「同時」が出るか、小窓が角に動くか、入れ替え、録画中の静止画、発熱、音。


## Phase 5（仕上げ。ビルド 24 に入れる）

- アイコン：利用者が 3 案から B（白い鏡筒のレンズ）を選んだ。App/AppIcon.icon。描き方は design/icon/。
- 撮影場所（F11）：設定「撮影場所を記録」（既定オフ）。オンにしたときに使っている間の位置情報の許可を求める（LocationRecorder）。
  断られていればオフに戻し、注記と「設定アプリを開く」を出す。カメラが動いているあいだだけ場所を追い（10m 程度の細かさ）、
  保存するときに PHAssetCreationRequest.location に入れる。2 分より古い場所は付けない。ロック中の拡張では付けない。
- 数値の帯（DESIGN.md の案 B）：設定「数値を表示」（既定オフ）。上に ISO・シャッター・ホワイト（100K 単位）・露出補正
  （ビデオは記録の方式）、下に残りの目安と水平の角度。0.5 秒ごとに読む。書類と前後同時撮影では出さない。
  デザインのモックと違い、写真でも下の帯をプレビューの中（倍率の下）に置いた（下の操作の高さを変えないため）。
- 設定の並びを design-spec の S-07 に合わせ、「保存先」の行を足した。起動画面を黒地だけにした。
- 提出の準備は docs/05。

実機で確かめること（Phase 5）：

7. 撮影場所：オンにしたときに許可のダイアログが出るか。許可したら写真アプリの「情報」に場所が出るか。オフのとき・断ったときに出ないか。
   ビデオと書類のページにも付くか。
8. 数値の帯：値が動くか（暗い所で ISO が上がる、露出補正で EV が変わる）、帯が倍率やほかの帯と重ならないか、
   「残り」の数が写真アプリの大きさと大きくずれないか。
9. 起動のとき、白い画面が一瞬出ずに黒のままカメラになるか。アイコンがホーム画面でどう見えるか（ライト・ダーク・クリア・ティント）。

### カメラの切り替えの見せ方（ビルド 26）

- 組み直しの間、プレビューに直前の画をぼかして重ね、新しい組み立てが届いたら 0.15 秒待って 0.25 秒で消す（PreviewUIView）。
- 前後の切り替えは裏返す動きを付ける（「視差効果を減らす」がオンなら付けない）。48MP の 0.5 倍の付け替えとモードの変更はぼかしだけ。
- 合図が来なくても 1.5 秒で必ず消す。
- 実機で確かめること：ぼかしに直前の画が映るか（snapshotView がプレビューの層を写すか）、LUT・前後同時のときの見え方、体感。

## F19 写り（写真）（2026-12-11。段階 1・2 を実装。実機での確認待ち）

仕様は docs/02 F19、画面は design/design-spec.md §8。ビデオ（段階 3・4）・プレビューのボケ・ポートレートの 48MP・ロック画面は、
下の「F19 写り（ビデオ・プレビューのボケ・48MP・シネマティック・ロック画面）」に書いた（この節の「まだ」「出さない」のうち、そこで変えたものには印を付けた）。

### 作り

| ファイル | 役目 |
|---|---|
| App/Camera/Look.swift | 本体 5 つ・レンズ 5 つの数値（BodyLook・LensLook・LensSpec）と、いま当てる写り（LookSelection） |
| App/Camera/LookKernels.metal | 計算のもと（Core Image の Metal カーネル）。project.yml の `-fcikernel` で組み込む |
| App/Camera/LookRender.swift | レンズ（ゆがみ・にじみ・光の筋・色のずれ・四隅の暗さ）と本体（色・輪郭・粒）。写真への当て方（LookPhoto・LookWorker） |
| App/Camera/LookBokeh.swift | 背景のボケ（奥行きを読む → ボケの円の大きさ → 層に分けて重ねる） |
| App/Screens/LookControls.swift | 「写り」のボタン・帯・設定の一覧（S-10） |

- 重ねる順は仕様どおり：切り抜き → レンズ（ゆがみ → 背景のボケ → にじみ・光の筋 → 色のずれ → 四隅の暗さ）→ 本体（色 → 輪郭 → 粒）→ LUT。
- プレビューは LUT と同じ経路（LUTPipeline → FramePresenter）で、LUT の手前に同じ計算（LookRender.preview）を通す。
  写真は LookPhoto が 1 回で切り抜き・写り・LUT を当てて、同じ形式で書き直す（PhotoLUT と同じ作り）。
- 大きさはすべて画像の辺（短い辺・対角）に対する割合で持つので、プレビューと写真で同じ見え方になる。
- 計算は線形の光（拡張線形 sRGB、半精度の浮動小数）で行う。にじみ・ボケは光の足し算なので、線形でないと明るい所が正しく広がらない。
- 強さは「当てた画像と元の画像を混ぜる」のではなく、レンズの数値そのもの（ゆがみの量・ボケの大きさなど）に掛ける
  （混ぜると、ゆがみで二重の像になるため）。本体の色だけは色の表（33×33×33）を LUT と同じ部品で混ぜる。
- 写真の加工は 1 枚ずつ順に行う（LookWorker）。連写でも同時に何枚も加工しない。
- 加工に失敗したら、当てずに（LUT・切り抜きは今までどおり当てて）保存し、「写りを当てられなかったので、そのまま保存します」と出す。
- 計算のもと（default.metallib）を読めなかったときは「写り」のボタンを出さない。
- ロック中のカメラ（拡張）でも出す（下の節の「ロック画面」。はじめは出していなかった）。

### ポートレート（背景のボケ）

- モードの列に「ポートレート」（書類と写真の間）。奥行きを取れるカメラがある機種だけ出す。中身は写真のモードの種類（ビデオの「スロー」と同じ持ち方）。
- カメラ：背面は 2 つのカメラの組（builtInDualWideCamera、無ければ builtInDualCamera）、前面は TrueDepth。
- 撮り方は今までの写真と同じ（AVCapturePhotoOutput.capturePhoto。音を消す仕組みも同じ）。違いは、出力と撮影の設定で奥行きを有効にするだけ。
  奥行きは写真のファイルには入れず（embedsDepthDataInPhoto = false）、AVCapturePhoto.depthData を計算に使って捨てる。
- **寸法は機種の標準（12MP）が既定。** 奥行きつきで 48MP を撮れるフォーマットがあるカメラでは 48MP も選べる（下の節の「ポートレートの 48MP」）。
  ProRAW と連写はポートレートでは使わない。QR の読み取りもしない。
- 倍率：奥行きを取るあいだ使える倍率は決まっている（supportedVideoZoomRangesForDepthDataDelivery）。
  範囲の外にすると例外になると Apple の説明にあるので、ポートレートでは倍率をその範囲に丸め、滑らかに変える動きは使わない。
  倍率のボタンは範囲の下の端（と、範囲が続いていればその 2 倍）だけを出す。
- **プレビューの背景のボケ**は、あとから足した（下の節の「プレビューの背景のボケ」）。次の文は、はじめの作り（出せないときの今の形でもある）：
  プレビューには背景のボケを出さない。ボケ以外（本体・四隅の暗さなど）は出す。代わりに上の帯で
  「撮ると背景がぼけます（画面には出ません）」「「写り」でレンズを選ぶと、背景がぼけます」「奥行きを取れません。背景のボケなしで撮ります」と伝える。
  理由：プレビュー用の粗い奥行き（AVCaptureDepthDataOutput）を足すと、出力が増えてカメラの組み立てが変わり、無音と安定を確かめ直す所が増える。
  また、粗い近似のボケは写真のボケと見え方が合わない。実機で写真のボケを確かめてから、プレビューの近似を足すかを決める。

### ボケの計算（LookBokeh）

1. **ボケの円の大きさ（薄いレンズの式）**
   ピントの距離 s、物の距離 d、焦点距離 f、絞り値 N のとき、像の上のボケの円の直径は
   `c = (f² / N) × s / (s − f) × |1/s − 1/d|`。
   - 奥行きは視差（1/距離。単位 1/m）で届くので、`|1/s − 1/d|` は視差の引き算でそのまま出る。
   - f は「35mm 判に換算した、いまの画角の焦点距離」（写真の EXIF の値。無ければ 24mm × 倍率）。N はレンズごとの絞り値（F1.2〜F2.0）。
     つまり「その画角を 35mm 判のカメラとそのレンズで撮ったら、ボケの円が像の上で何 mm になるか」を計算している。
   - c を 35mm 判の対角（43.27mm）で割ると、画像の対角に対する割合になる。これに画像の対角の画素数を掛けて、画素の半径にする。
   - 上限は対角の 4%（それ以上は計算の時間が延びるため）。強さはこの半径に掛ける。
2. **ピントの位置**：タップで合わせた点 → 無ければ、いちばん大きい顔（Vision）→ 無ければ中央。その周りの視差の中央値を s にする。
3. **奥行きの境目を写真に合わせる**：奥行きは写真より粗いので、写真の色が近い画素どうしで視差をならして、境目を写真の縁に寄せる（bokehRefine）。
4. **明るい点を玉にする**：ぼかす前に、線形の光で 0.8 より明るい所を持ち上げる（`y + a(y − 0.8)²`。1.0 で 6 倍）。
   写真では白く飛んだ所は本当はもっと明るかったはずなので、それを推定で戻してからぼかす。ぼかしたあとで逆の式で戻す。
5. **ボケの形**（bokehBlur。円の中の点を集める）
   - 丸い絞り：円の中を同じ重みで集める。
   - 口径食（レモン形）：画面の中心から離れるほど、中心の向きにずらしたもう 1 つの円との重なりだけを集める。四隅で欠ける。
   - 輪のボケ（昔のレンズ風）：円のふちに近い所の重みを上げる。やわらかいボケ（人物風）：ふちへ向かって重みを下げる。
   - 縦長の楕円（映画風）：円を横に 1/1.5 に縮める（縦横 1.5:1）。
6. **手前と奥を分ける**：ボケの半径ごとの層（1.25 画素から 1.33 倍ずつ、片側 12 層まで）に画素を振り分け、層ごとに形で集めて、遠い層から順に重ねる。
   - 奥の層には、ピントの合った物や手前の物の画素は入らない。だから、ピントの合った物の色が背景へにじみ出ない。
   - 重ねたあと、届いた光の重みで割る。だから、ピントの合った物の縁に暗いふちが出ない。
   - ピントの合った所（半径 1.25 画素未満）は元の画素をそのまま使う。
   - 手前のボケは不透明度つきで上に重ねる（手前の物の縁はピントの合った物の上へ半透明に広がる）。
     手前の物の後ろは写っていないので、周りの色を広げて埋める。
7. **大きい写真での工夫**：ボケは長い辺 2016 画素に縮めた画像で計算する（12MP で 1/2、48MP で 1/4）。
   仕上げで元の大きさに戻し、ピントの合った所は元の画素を使う。ぼけている所は細かさが要らないので、縮めても見え方は変わらない。
   半径が 10 画素を超える層は、さらに縮めてから集める（1 回に集める点の数を一定にする）。
   途中の画像は層ごとにバッファへ描いて確定する（計算のつながりを長くしない。メモリを増やさない）。
   手元の試作（Python）で、ふちに暗い線が出ないこと・手前の細い物が半透明にぼけることを画像で確かめた。iPhone の上ではまだ動かしていない。

### 分かっている限界

- 背面の 2 つのカメラの奥行きは「相対的」な精度（Apple の説明：個々の点は実際の距離の良い推定ではない）。
  ボケの大小の順は合うが、大きさが実物のレンズと同じになるとは限らない。前面（TrueDepth）は絶対の精度。
- 奥行きの地図は粗い（数百画素）。髪の毛や細い物の縁は乱れることがある。人物の切り抜き（portraitEffectsMatte）は使っていない。
- LiDAR は使っていない（2 つのカメラの組と TrueDepth だけ）。
- 測れた所が半分に満たない奥行きは使わず、「奥行きを取れなかったので、背景のボケなしで保存します」と出してボケ以外を当てる。
- iPhone 自身のレンズのピント位置と、計算上のピント位置（タップ点・顔・中央）がずれると、元から少しぼけている所が残る。
- 「mm」の付くレンズを選ぶと 1 回だけ倍率を動かす（35mm→1.5 倍、50mm→2 倍）。前面では動かさない。ポートレートでは使える倍率に丸める。

### 使った Apple の部品（公式の説明で確かめたもの）

- 奥行きつきの写真：https://developer.apple.com/documentation/avfoundation/capturing-photos-with-depth
- https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isdepthdatadeliverysupported
- https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isdepthdatadeliveryenabled
- https://developer.apple.com/documentation/avfoundation/avcapturephotosettings/isdepthdatadeliveryenabled
- https://developer.apple.com/documentation/avfoundation/avcapturephotosettings/embedsdepthdatainphoto
- https://developer.apple.com/documentation/avfoundation/avcapturephoto/depthdata
- 使える倍率：https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/supportedvideozoomrangesfordepthdatadelivery
- 奥行きの型・精度：https://developer.apple.com/documentation/avfoundation/avdepthdata/converting(todepthdatatype:) ・
  https://developer.apple.com/documentation/avfoundation/avdepthdata/depthdatamap ・
  https://developer.apple.com/documentation/avfoundation/avdepthdata/depthdataaccuracy
- 熱の状態：https://developer.apple.com/documentation/avfoundation/avcapturedevice/systempressurestate-swift.property
- Core Image のカーネル：https://developer.apple.com/documentation/coreimage/cikernel/init(functionname:frommetallibrarydata:) ・
  https://developer.apple.com/documentation/coreimage/cikernel/apply(extent:roicallback:arguments:) ・
  https://developer.apple.com/documentation/coreimage/cicolorkernel/apply(extent:arguments:) ・
  https://developer.apple.com/documentation/coreimage/ciwarpkernel/apply(extent:roicallback:image:arguments:)
- 計算の色と形式：https://developer.apple.com/documentation/coreimage/cicontextoption/workingcolorspace ・
  https://developer.apple.com/documentation/coreimage/cicontextoption/workingformat
- 向き：https://developer.apple.com/documentation/coreimage/ciimage/oriented(_:)
- 顔：https://developer.apple.com/documentation/vision/vndetectfacerectanglesrequest

確かめたのは「その仕組みがあり、説明がそう書いている」ことまで。この機種で実際に動くか・音・速さは下のとおり未確認。

### 実機で確かめてほしいこと（F19 写真）

1. **ポートレートで撮るときに音が鳴らないか**（背面・前面。奥行きつきの撮影は Phase 0 で確かめていない）。鳴るならポートレートは出さない。
2. モードの列に「ポートレート」が出るか。切り替えたとき落ちないか。倍率のボタンに何が出るか（使える倍率）。保存される寸法。
3. ポートレートでレンズを選んで撮った写真に、背景のボケが付くか。確かめる所：
   人物の縁（髪・肩）が乱れないか、ピントの合った物のまわりに暗いふちやにじみが無いか、手前の物がぼけるか、
   夜の明かりが玉になるか、四隅の玉がレモン形か（50mm F1.4 風）、輪になるか（昔のレンズ風）、縦長か（映画風ボケ）。
4. ボケの大きさが自然か（強すぎる・弱すぎる）。レンズごとの差が分かるか。タップした所にピントが合うか。
5. 撮ってから保存されるまでの時間（ポートレート、48MP の写真）。途中で落ちないか（メモリ）。連写で写りを当てたときの待ち。
6. 写真のモードで、本体 5 つ・レンズ 5 つの見え方が狙いどおりか。プレビューと保存した写真が同じに見えるか。
7. プレビューが重くならないか（カクつき・発熱）。熱くなったとき注意の帯が出るか。
8. 「35mm 街角風」「50mm F1.4 風」を選んだとき倍率が 1.5・2 倍に動くか（48MP のあいだ 1.5 倍にできるか）。
9. 強さ・選んだ写り・帯で見ていた側が、次の起動で戻るか。VoiceOver の読み上げ。
10. LUT と一緒に選んだとき、縦横比を変えたときの写真。

## F19 写り（ビデオ・プレビューのボケ・48MP・シネマティック・ロック画面）（2026-12-11。実装した。実機での確認待ち）

写真の部分（上の節）の続き。どれも GitHub Actions の build（Xcode 27.2、iOS 27 SDK）を通しただけで、**実機では 1 つも動かしていない**（音・見え方・速さは未確認）。

### 段階 3：ビデオで写り（本体の全部と、レンズのボケ以外）

- 経路は LUT（F15）と同じ。カメラのコマ（AVCaptureVideoDataOutput）を LUTPipeline が受け取り、レンズ → 本体 → LUT の順に 1 回で当てて、
  プレビュー（FramePresenter）と記録（LUTMovieWriter。AVAssetWriter、HEVC・SDR の BT.709）に同じ画を渡す。計算は写真と同じ LookRender。
  **録画の始め方・止め方は LUT を当てた録画と同じ**（AVCaptureMovieFileOutput を使わない。新しい出力は足していない）。
- 使える条件：ふつうのビデオで、ProRes Log でなく、4K は 30fps まで・1080p は 60fps まで（CameraModel.lookMaxFps。**仮の値**）。
  超える形式（4K 60 など）では「写り」のボタンは出したまま、帯の見本を薄くして「4K 60 では使えません（4K 30 まで）」と出し、当てない（録画の途中で外さない）。
  HDR を選んでいても、写りを当てるあいだは SDR で録る（記録形式のボタンに「SDR」と出る）。スロー・空間ビデオではボタンを出さない。
- 向き：コマは縦持ちの向き（回転 90）で届く。光の筋・縦長の楕円を「見た向きの横」に合わせるため、端末の向き
  （RotationCoordinator.videoRotationAngleForHorizonLevelCapture）を見て、見た向きに回してから当てて戻す。録画中は始めたときの向きに固定する。
- 録画中は本体・レンズ・強さを変えられない（1 本の中で見た目が変わらないように）。
- 録画中の静止画：写真の出力を使わず、記録しているコマ（写りを当てたあと）を HEIF にして保存する（画面のまま。同時撮影と同じ決まり）。
- 熱（systemPressureState）：serious 以上で、待機中はプレビューの写りを軽くして注意の帯を出す。録画中は軽くしない。
  critical／shutdown になったら、そこまでを保存して録画を止め、理由を知らせる。その状態では写りを当てた録画を始めない。
- 落としたコマ：記録が追いつかずコマを落としたら、録画の終わりに「写りを当てる処理が追いつかず…」と数を知らせる（黙って落とさない）。
- 前後同時撮影（F16）：合成した 1 枚に本体だけを当てる（DualCamera）。レンズの見本は薄くして「同時撮影のあいだ、レンズの写りは使えません。」と出す。
  熱の扱いは上と同じ（背面のカメラの状態を見る）。
- 直した不具合：重ねるプレビュー（FramePresenter）が「LUT を選んでいるときだけ」出る条件になっていて、LUT なしで写りだけ選ぶとプレビューに写りが出なかった
  （ビルド 27 に入っている）。「LUT か写りを当てているとき」に直した。

### プレビューの背景のボケ（ポートレート）

- ポートレートでレンズを選んでいるあいだだけ、粗い奥行きの出力（AVCaptureDepthDataOutput）をつなぐ。
  設定：isFilteringEnabled = true（穴を埋める）、alwaysDiscardsLateDepthData = true（遅れた奥行きは捨てる）。コマと同じキューで受け取り、いちばん新しい奥行きを 1 枚だけ持つ
  （AVCaptureDataOutputSynchronizer は使っていない。少し前の奥行きを使ってよい作りにした）。
- 計算は写真と同じ式・同じ形（LookBokeh.compose を共通に使う）。細かさだけを粗くした（LookBokeh.Quality.live：作業の長い辺 384 画素、層は片側 4 つ、層の比 1.6。**仮の値**）。
  写真にある「奥行きの境目を写真の縁に寄せる」処理はプレビューでは省いている。だから境目は写真より粗い。
  画面には「画面のボケは目安です。写真では境目が細かくなります」と出す（仕様の「画面の説明に書く」）。
- ピント：タップした点 → 顔（0.5 秒ごとに探す）→ 中央。急に変わらないよう、前の値に少しずつ寄せる。
- やめる条件（事実で決める）：
  - 熱が serious 以上 → ボケを止めて「撮ると背景がぼけます（熱いので画面には出しません）」。
  - 1 コマの処理時間の平均（はじめの 15 コマを除く 30 コマ）が 0.1 秒を超えた → 奥行きの出力を外してやめ、
    「処理が重いので、背景のボケを画面に出すのをやめました。撮った写真には付きます」と知らせる。そのあとは帯に「（重いので画面には出しません）」。
  - 計算に 5 回続けて失敗 → 同じく外して「背景のボケを画面に出せませんでした。撮った写真には付きます」。
  - 奥行きの出力をつなげない機種・奥行きがまだ届かないとき → 今までの「撮ると背景がぼけます（画面には出ません）」など。
- 撮った写真のボケは今までどおり（細かい奥行きで計算）。プレビューをやめても写真には付く。
- **無音への影響**：カメラの出力が 1 つ増える（奥行き）。撮り方（capturePhoto）と音を消す仕組みは変えていないが、出力が増えた構成での無音は確かめていない（下の 1）。

### ポートレートの 48MP

- 奥行きつきで 48MP を撮れるかは、**機種・カメラごとに Apple の文書に書かれていない**（確かめた範囲）。そこでフォーマットを調べて決める：
  ポートレートのカメラのフォーマットのうち、supportedMaxPhotoDimensions に 8064×6048 があり、supportedDepthDataFormats が空でないもの（CaptureEngine.portrait48Format）。
  あるときだけ、記録形式のシートのポートレートに「HEIF 標準」「HEIF 48MP」の 2 行を出す（既定は標準）。無い機種・カメラでは今までどおり標準の 1 行だけ。
- 選んだら、そのフォーマットにして 48MP の寸法を出力に設定し、そのあとで isDepthDataDeliverySupported と実際の maxPhotoDimensions を確かめる。
  どちらかが駄目なら、そのカメラでは 48MP を選べなくして標準で組み直す（奥行きなしの 48MP をポートレートと偽らない）。
- Phase 0 の機種では、仮想カメラ（3 つの組）に 48MP のフォーマットが無かった。2 つの組（広角＋超広角）にあるかは未確認。**無ければこの機種では行が出ない**（それが正しい動き）。
- ボケの計算は長い辺 2016 画素で行うので、48MP でも計算の量は 12MP とほぼ同じ。増えるのは、仕上げで元の大きさに戻す所と書き出し。

### 段階 4：シネマティックビデオ（背景をぼかして録る）

- モードの列に「シネマティック」（空間ビデオの右）。録れるフォーマットを持つカメラがある機種だけ出す。ロック中の拡張では出さない。
  仕様では「ビデオの背景のボケ」をふつうのビデオの中で付ける書き方だったが、カメラ・fps・倍率・ピントの決まりがふつうのビデオと違うので、別の種類（VideoKind.cinematic）にした。
- カメラ：背面は広角＋超広角の組（builtInDualWideCamera）、前面は TrueDepth（Apple の説明どおり）。
  フォーマット：isCinematicVideoCaptureSupported が true、videoFrameRateRangeForCinematicVideo に 30fps が入る、1920×1080 か 3840×2160、SDR の色（sRGB か P3）にできるもの。8bit を優先。
  記録形式のシートで 1080p／4K を選ぶ（既定は 1080p）。30fps・SDR の HEVC。
- 有効にする順：フォーマットを決める → 倍率を使える範囲（videoMin／MaxZoomFactorForCinematicVideo）に入れる → input.isCinematicVideoCaptureSupported を確かめる
  → begin／commitConfiguration の中で isCinematicVideoCaptureEnabled = true。有効にできなかったカメラは以後選べなくし、ふつうのビデオに戻して
  「この機種・構成ではシネマティックを使えませんでした。ふつうのビデオにします」と知らせる。
- 構成を組み直すたびに、いったん無効にしてから有効にし直す（カメラ・フォーマットを変えると無効に戻るもの、と Apple の説明にあるため。無効にしてからでないとピントの方式を変えられない）。
- **記録は段階 3 と同じ経路**（ぼかしたコマが video data output に届くので、写り・LUT を当てて AVAssetWriter で記録する）。写り・LUT を選んでいなくてもこの経路で録る。
  だから保存したビデオは「ぼかした画そのもの」で、写真アプリであとからピントやボケを変えることはできない（その情報は入れていない）。シートの説明に書いた。
- 写真の出力（AVCapturePhotoOutput）はシネマティックのあいだ外す。録画中の静止画は、記録しているコマを画面のまま撮る。奥行きの出力（AVCaptureDepthDataOutput）は
  シネマティックと同時に使えない（例外になる、と Apple の説明）ので、つながない（ポートレートは写真のモードなので、同時にはならない）。
- ボケの量：simulatedAperture ＝ 選んだレンズの絞り値 ÷ 強さ を、フォーマットの min〜maxSimulatedAperture に収めた値。レンズを選んでいなければ defaultSimulatedAperture。
  minSimulatedAperture が 0 の機種では変えない（設定すると例外）。録画中は変えない（例外）。帯の説明の行に「背景のボケの量：F2.0（レンズの絞り値と強さで変わります）」と出す。
  **ボケの形（レモン形・輪・縦長の楕円）はシネマティックでは変わらない**（カメラが付ける丸いボケ）。レンズのボケ以外（四隅の暗さ・にじみ・光の筋など）は段階 3 として上に重なる。
- ピント（F4）：有効なあいだ focusMode・focusPointOfInterest には触らない（変えると例外）。
  タップ＝ setCinematicVideoTrackingFocus(at:focusMode: .weak)（その場所の物を追う。目立つ物が出たら移ることがある）、
  長押し＝ setCinematicVideoFixedFocus(at:focusMode: .strong)（その距離に固定）、固定しているあいだのタップ（解除）＝中央を .weak で追う自動に戻す。
  明るさ（タップした所に合わせる・上下になぞる）は今までどおり。
- 倍率：フォーマットの範囲だけ（ボタンは下の端と、範囲に入るカメラの切り替え点）。

### ロック画面（拡張）での写り

- **当てる。ただし写真は機種の標準の大きさ（12MP）で撮る。** ポートレートとシネマティックは拡張に出さない。
- 理由：Apple の LockedCameraCapture の説明には、拡張が使えるメモリの上限の数値が書かれていない（書かれている制約は、通信できない・App Group を使えない・
  終わると入れ物が消える・カメラの画面を出さないと終了、など）。数値が分からないまま 48MP（半精度の途中の画像 1 枚で約 390MB）を拡張の中で加工するのは危ないので、
  12MP（同 約 98MB）に下げた。アプリの中（ロックを外したとき）は今までどおり 48MP。
- 渡し方：アプリが拡張へ渡す設定（CameraCaptureIntent の appContext。4KB まで）に、本体・レンズの名前とそれぞれの強さを足した（省略できる項目）。
  計算のもと（default.metallib）は拡張にも組み込んである（project.yml）。拡張の中で選び直すこともできる（その選択は拡張を閉じると消える）。
- 記録形式のシートには「ロック画面から開いたときは、写りを当てる写真を 12MP で記録します。…」と出し、24MP・48MP の行は出さない。
- ビデオは拡張でも段階 3 と同じ条件で当てる（コマは 4K まで。写真ほどメモリを使わない）。

### 使った Apple の部品（公式の説明で確かめたもの。この節の分）

- シネマティックビデオ：
  https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/iscinematicvideocaptureenabled ・
  https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/iscinematicvideocapturesupported ・
  https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/simulatedaperture
- フォーマットの側：
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/iscinematicvideocapturesupported ・
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/videoframeraterangeforcinematicvideo ・
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/videominzoomfactorforcinematicvideo ・
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/videomaxzoomfactorforcinematicvideo ・
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/minsimulatedaperture ・
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/defaultsimulatedaperture
- ピント：
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/setcinematicvideotrackingfocus(at:focusmode:) ・
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/setcinematicvideofixedfocus(at:focusmode:) ・
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/cinematicvideofocusmode
- 粗い奥行き：https://developer.apple.com/documentation/avfoundation/avcapturedepthdataoutput ・
  https://developer.apple.com/documentation/avfoundation/avcapturedepthdataoutput/isfilteringenabled ・
  https://developer.apple.com/documentation/avfoundation/avcapturedepthdataoutput/alwaysdiscardslatedepthdata ・
  https://developer.apple.com/documentation/avfoundation/avcapturedepthdataoutput/setdelegate(_:callbackqueue:)
- 48MP と奥行き：https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/supporteddepthdataformats ・
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/format/supportedmaxphotodimensions ・
  https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/maxphotodimensions ・
  https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isdepthdatadeliverysupported
- 向き・左右：https://developer.apple.com/documentation/avfoundation/avcapturedevice/rotationcoordinator/videorotationangleforhorizonlevelcapture ・
  https://developer.apple.com/documentation/avfoundation/avcaptureconnection/isvideomirrored
- 熱：https://developer.apple.com/documentation/avfoundation/avcapturedevice/systempressurestate-swift.class/level-swift.property
- ロック中の拡張：https://developer.apple.com/documentation/lockedcameracapture/creating-a-camera-experience-for-the-lock-screen
- 参考（発表の動画。中身は読めていない。上の文書のほうで確かめた）：https://developer.apple.com/videos/play/wwdc2025/319/

確かめたのは「その仕組みがあり、説明がそう書いている」ことまで。文書に書かれていなかったこと：奥行きつきの 48MP に対応する機種・カメラ、
シネマティックのフォーマットが SDR の色を選べるか、シネマティックと写真の出力を同時に使えるか、ピントの専用の方法を呼ぶのに lockForConfiguration が要るか
（要る前提で呼んでいる）、拡張のメモリの上限。

### 実機で確かめてほしいこと（F19 のこの節）

音（いちばん先に。鳴るものは出さない決まり）：

1. **写りを当てたビデオの録画の開始・停止で音が鳴らないか**（ふつうのビデオ 1080p 30・4K 30、前後同時撮影）。録画中の静止画でも鳴らないか。
2. **ポートレートでレンズを選んだ状態（粗い奥行きの出力をつないだ状態）で撮って、音が鳴らないか**（背面・前面）。切り替えたときにも鳴らないか。
3. **ポートレートの 48MP で撮って音が鳴らないか**（行が出る機種だけ）。
4. **シネマティックで、モードを切り替えたとき（有効にしたとき）・録画の開始・停止・録画中の静止画・タップと長押しのピントで音が鳴らないか**（背面・前面）。

動き：

5. ビデオで本体・レンズを選ぶと、プレビューに出て、録ったビデオが同じ見え方になるか。縦持ち・横持ちで光の筋と楕円の向きが合うか。前面で左右が合うか。
6. 4K 30・1080p 60 でコマ落ちしないか（落ちたら録画の終わりに数が出る）。発熱。上限（4K 30・1080p 60）を上げ下げすべきか。
7. 4K 60 で帯に「使えません」が出て当たらないか。HDR を選んでいて写りを当てると SDR で録れるか。録画中に写りを変えられないか。
8. 同時撮影で本体だけ当たり、レンズの見本が薄くなって理由が出るか。
9. ポートレートのプレビューに背景のボケが出るか。速さ（カクつき）。「重いのでやめました」がすぐ出てしまわないか（上限 0.1 秒が合っているか）。
   ピントの点（タップ・顔）がずれていないか。前面で左右が合うか。奥行きの向きが合っているか（ボケる所が 90 度ずれていないか）。
10. プレビューのボケと撮った写真のボケの違いが、説明の文（目安）で足りる程度か。
11. 記録形式のシートのポートレートに「HEIF 48MP」が出るか（出ない機種もある）。出たら、保存される寸法・背景のボケ・保存までの時間・落ちないか。
12. モードの列に「シネマティック」が出るか（出なければ、フォーマットの条件〔SDR の色など〕が合っていない可能性がある）。背景がぼけるか。
    写真アプリで再生できるか。レンズ・強さを変えるとボケの量が変わるか（帯の F の値）。タップで物を追うか、長押しで固定されるか、落ちないか。
    前面に切り替えられるか。倍率のボタン。写り・LUT を重ねたときの見え方。
13. シネマティックからポートレート・写真・ふつうのビデオへ行き来して落ちないか（ピントの方式を変えると例外になる所。組み直しの順）。
14. ロック画面から開いて、選んでいた写りが当たるか（写真は 12MP）。保存されるまで落ちないか。アプリを開くと写真アプリに入るか。ビデオでも当たるか。


### 写真とビデオの切り替え（ビルド 29・30）

- 原因：組み直しを確定（commitConfiguration）したあとでフォーマットを変えていたので、セッションが 2 回組み直されていた。
  あわせて、プレビューの枠（4:3 と 16:9）がいきなり変わり、LUT・写りの画面にはぼかしが掛かっていなかった。
- 直したこと：フォーマット・fps・色を同じ組み直しの中で変える（記録できる形式と写真の寸法は確定のあとで読む）。
  枠を 0.3 秒で伸び縮みさせる（「視差効果を減らす」がオンなら伸び縮みさせない）。LUT・写り・同時撮影の画面にもぼかしを掛ける。
- 残ること：48MP の写真とビデオではカメラそのもの（単体と仮想）が替わる（トリプルには 48MP のフォーマットが無い。§2.2 の T3）ので、組み直しは 1 回残る。
- 実機で確かめること：切り替えが滑らかに見えるか。HDR・ProRes・24MP・ProRAW が今までどおり選べるか（読む順を変えたため）。


### 不具合の修正（3 回目のチェック）

コードレビューで見つかった 12 件。どれもコードを読んで起きることを確かめてから直した。撮影の作り（§2.2）は変えていない。

直したこと：

1. 設定の LUT の管理で、カメラが選んでいる LUT を消すと、カメラは LUT の経路のまま消した LUT で録っていた。
   → 削除を CameraModel.deleteLUT に通し、LUT の中身を外して組み直す（「なし」を選んだときと同じ）。
2. 同時撮影で初めて録るとき、マイクを許可しても同時撮影のセッションにマイクをつながず、1 本目が音なしだった。
   → 許可が出たら DualCamera.refreshAudio でつないでから録画を始める（同じキューなので順番が守られる）。
3. 選んだ側のカメラでシネマティックを有効にできないとき、画面はシネマティックのまま知らせも出ず、次の組み直しで反対側へ黙って移っていた。
   → エンジンが cinematicFailed を立て、画面はふつうのビデオに戻して知らせる。
4. LUT・写り・シネマティックの録画（コマを受け取って記録する経路）に手ぶれ補正が掛かっていなかった。
   → その接続にも、ビデオのあいだは auto（空間ビデオなら cinematicExtendedEnhanced）を掛ける。写真・書類では掛けない（プレビューと写真の画角を合わせる）。
5. ロック中の拡張で 12MP に抑えていたのは写りだけで、LUT と縦横比の切り抜きは 48MP のまま、最大 3 枚を同時に展開していた。
   → LUT・4:3 以外の縦横比（ProRAW を除く）でも 12MP にする。LUT・切り抜きも LookWorker で 1 枚ずつ順に行う（アプリでも同じ）。
6. 後ろに回ってすぐ戻ると、止める途中の「動いている」を見て start() が何もせず、カメラが止まったままになることがあった。
   → stop() で止めるよう頼んだことを覚え、start() は必ず動かし直す。
7. 記録形式のシートで fps などを変えると、カメラが合わせた形式（LUT・写りで SDR にしたもの、前面で近いもの）から作るので HDR・Log の設定が消えた。
   → 設定の形式から作り、変えた項目だけ差し替える。
8. ポートレート・シネマティックで反対側のカメラへ移ったときに、選んでいた前後の設定を書き換えていた。
   → この 2 つでは書き換えない。利用者が前後を切り替えたときは switchCamera で設定を書く。
9. 同時撮影の準備が途中で失敗すると、足した入力・出力・接続を残し、次にオンにしても必ず失敗していた。→ 失敗したら外してから返す。
10. 内蔵（自動）以外のマイクを選んでいると、写真で開くだけで音声を録音の設定にし、ほかのアプリの音楽が止まっていた。
    → マイクを戻すのはビデオに入ったときだけ。マイクの抜き差しもビデオのあいだだけ見る（写真では外付けのマイクが一覧に出ないため）。
11. 書類のまとめで、VoiceOver の「前へ移動」「後ろへ移動」で順番を変えても、PDF を作り直す扱いにならなかった。→ 戻すようにした。
12. ロック中に撮った分を写真アプリへ移す処理が、初回案内の上で写真の許可を尋ねることがあった。
    → 初回案内が終わってから移す（終えたときにも 1 回移す）。

直さなかったもの：なし。

実機で確かめること：

- 音：LUT・写り・シネマティックの録画の開始・停止で鳴らないか（手ぶれ補正を足したため）。同時撮影で初めて録るとき（マイクの許可を出したあと）に鳴らないか。
- 同時撮影で、マイクの許可を初めて出して録った 1 本目に音が入っているか。
- LUT・写りを当てたビデオで手ぶれ補正が効くか。プレビューの遅れ・画角の変化が気にならないか。
- 設定で、選んでいる読み込んだ LUT を消すと、カメラの LUT が「なし」になり、録ったビデオに色が付かないか。
- ロック画面から LUT・16:9 で撮った写真が 12MP で保存され、連写しても落ちないか。
- 外付けのマイクを選んだまま写真で開いて、ほかのアプリの音楽が止まらないか。ビデオに入ると選んだマイクに戻るか。
- 前面でポートレート（前面に奥行きが無い機種）にして写真に戻ると、前面に戻るか。ポートレート・シネマティックの中で前後を切り替えられるか。
- ホームに戻ってすぐアプリに戻ったとき、カメラが動き出すか。

## F20 年代の写り（2026-12-11。実装した。実機での確認待ち）

仕様は docs/02 F20、画面は design-spec の「F20 年代の写り」。年代の 6 つは F19 の本体（BodyLook）に足したので、
プレビュー・写真・ビデオ・前後同時撮影・ロック画面は F19 と同じ経路を通る。名前・見本・コメントにメーカー名・製品名・フィルムの銘柄名は書いていない。

### 作り

- App/Camera/Look.swift：BodyLook に era60・era70・era80・era90・heisei・keitai を足した。帯の並びは `BodyLook.current`（いま）と `BodyLook.eras`（年代）。
  色と明暗は F19 と同じく 33³ の格子（transform）。LookSelection に `date`（日付を写し込む。80・90・平成でスイッチがオンのときだけ true）。
- App/Camera/Era.swift（新しいファイル）：
  - EraSpec：一覧の数値（四隅・フラッシュ・粒・ノイズ・輪郭・保存の大きさ・JPEG の品質・ビデオの画素・ブロック・動き・15fps 相当・日付の可否）。
  - EraRender：年代の写りを当てる。当て先（EraTarget）は 写真の保存／写真のモードのプレビュー／ビデオ（記録・プレビュー・同時撮影）。
    - 60〜90：色・明暗 → 輪郭（60・70 は弱める、80 は強める）→ 四隅（90 は中央を明るく・四隅を急に落とす eraLight）→ 粒 →（ビデオだけ）8 ミリ風・ビデオテープ風。
    - 平成・ガラケー：色・明暗 →（ガラケー）白の揺れ → 四隅 → 縮める（Lanczos）→ 1 画素のノイズ → 輪郭 → 圧縮のあと。
      写真の保存は本当に JPEG（品質 0.45／0.25）に書いて読み戻す。プレビューとビデオはブロックの近似（eraBlocks：平らなブロックほど平均にする）。
      写真のプレビューはなめらかに、ビデオは近い画素（samplingNearest）で元の大きさへ引き伸ばす。
    - 8 ミリ風：コマごとのちらつき（±4%）と、ゆっくりしたコマのゆれ（2 つの正弦の和、短い辺の 0.3%）。ビデオテープ風：eraTape（行ごとの横のゆれ・横の平均・色だけ横にずらしてぼかす・上へ流れる横線）。
    - 乱数のもとと時刻は EraClock。録画ごとにもとを決め、時刻は録画の最初のコマから数える（録画の途中で規則が変わらない）。
  - EraDate：日付 `'26 12 11`（年・月・日で固定）を 7 本の線で描く（CGContext。書体は使わない）。数字の高さは短い辺の 3.2%、右端・下端から 4%。
    にじみは CGContext の影（半径は高さの 15%）。描いた画像は文字列と高さごとに使い回す。
- App/Camera/LookKernels.metal：eraLight・eraNoise・eraBlocks・eraTape を足した（同じファイル。既存の `-fcikernel` の設定のまま）。
- LookRender：body に当て先（era）を足し、年代は EraRender へ渡す。輪郭・粒・四隅を部品（edge・grain・vignette）に分けて F19 と共用にした。
  stampDate（プレビュー・ビデオの 1 コマの右下に日付）。LookPhoto は 縦横比 → レンズ → 本体（年代）→ LUT → 日付 の順。
- LUTPipeline・DualCamera：LUT のあとに日付。録画を始めた日の日付を録画の終わりまで使う。（ガラケー風の 15fps 相当は 2026-12-11 にやめた。halfRate の仕組みは残してあるが、使う写りは無い）。
- CameraModel：
  - 平成・ガラケーの写真は `standardPhoto`（機種の標準 12MP、仮想カメラ）で撮って縮める。設定の「写真の解像度」は変えない。
  - ビデオは 1080p・SDR、fps は 24／30（60 なら 30）。設定の形式は覚えたまま。この 2 つは F19 の上限（4K 30）にかからない。
  - ポートレート・シネマティックでは平成・ガラケーを当てない（eraBlockedNote）。選んでいた年代は設定に残る。
  - 日付のスイッチ（setEraDate、AppSettings.eraDate）。ロック中の拡張にも CaptureContext.eraDate で渡す。
  - 押した時点の日付を ShotStyle に持たせ、仕上げ（LookJob.dateText）で写し込む。
- 画面：LookStrip の本体の列に「いま」「年代」の見出し（押すとその並びへ送る。見えている並びの見出しは左端に残る。VoiceOver の見出し）、並びの間の線、
  日付の行（80・90・平成のときだけ）。使えない見本は 35% に薄くし、押すと説明の行に理由。写りのボタンの読み上げに「日付 オン／オフ」。
  記録形式のボタンは「HEIF 3MP」「HEIF 0.3MP」、ビデオは「1080p 30 SDR」。記録形式のシートは 1080p・24／30 だけ出す。日付がオンのあいだ下の行を 26pt 上げる。
  設定の写りの一覧（S-10）に年代の節と注記。S-07 の「写り」は 16 種類。

### 設計との差（理由）

1. 縦横比で切り抜いた寸法：docs/02 の表は 4:5 を 1229×1536／384×480 としているが、F14 の切り抜き（PhotoCrop。短い辺を残して長い辺を削る）を
   2048×1536 に当てると 1920×1536、640×480 では 600×480 になる。ほかの写真（12MP の 4:5 は 3780×3024）とそろえるため、F14 と同じ切り抜きにした。
   1:1（1536×1536・480×480）と 16:9（2048×1152・640×360）は表のとおり。表の 4:5 の寸法を使いたい場合は知らせてほしい。
2. 平成・ガラケーのノイズは「縮める」の後に付けた（一覧の順は ノイズ → 縮める）。1 画素のノイズを縮める前に付けると、縮めるときにならされて消えるため。
3. 帯の高さは決まった値（224・264pt）ではなく中身の高さに任せた（見出しの行と日付の行の分だけ伸びる）。見出しの位置は見本の幅・間の決まった値から計算している。
4. 端末が熱いあいだ（軽くする）は、年代でも輪郭だけを外す（F19 と同じ）。ブロック・ビデオの動きは外さない（年代らしさの中心のため）。
5. ビデオのプレビューは下の操作の後ろまで伸びるので、16:9 のコマの右下に出る日付は、画面ではシャッターの列に隠れることがある（記録には入る）。

### 実機で確かめること（F20）

- 音（いちばん先に）：
  - 平成デジカメ風・ガラケー風で撮る（12MP で撮って縮める経路。連写も）。60〜90年代風（48MP で撮る経路）も。
  - 年代の写りを当てた録画の開始・停止（とくに 8 ミリ風の 60年代風・ビデオテープ風の 80年代風・ガラケー風）。録画中の静止画。
  - 前後同時撮影で年代の写りを当てて録る。ロック画面から開いて撮る。
  - 年代を選ぶ・変える・日付のスイッチを切り替えるとき（平成・ガラケーとの切り替えはカメラを組み直す）。
- 寸法：平成デジカメ風 2048×1536（縦持ち 1536×2048）、ガラケー風 640×480。縦横比を変えたとき（上の 1.）。48MP を選んでいても小さくなり、ほかの本体に戻すと 48MP に戻るか。
- 記録形式のボタン：「HEIF 3MP」「HEIF 0.3MP」、ビデオで「1080p 30 SDR」。4K 60 を選んでいたビデオで平成・ガラケーにすると 1080p 30 になり、戻すと 4K 60 に戻るか。
- 平成・ガラケーのビデオでブロックが見えるか（写真アプリと SNS に上げたあと）。ガラケー風のビデオがなめらかに動き、色の砂嵐に見えないか。
- 8 ミリ風・ビデオテープ風を当てた 4K 30／1080p 60 の録画でコマを落とさないか、発熱と電池。
- 日付：80・90・平成のときだけ行が出るか。オンで写真・ビデオ・プレビューの右下に `'26 12 11` の形で入るか（縦持ち・横持ち、縦横比、同時撮影は合成の右下）。
  0.3MP（数字の高さ約 15 画素）で読めるか、48MP で大きすぎないか。LUT を重ねてもオレンジのままか。
  前面カメラ：プレビューの日付が左右反転して見えないか（FramePresenter は日付を重ねたあとの画を反転するので、反転して左下に出るおそれ。design-spec F20「状態」は反転させない決まり）。
- ポートレート・シネマティックで平成・ガラケーが薄くなり、押すと理由が出るか。写真に戻ると選んでいた年代に戻るか。
- 帯：「いま」「年代」の見出しが左端に残り、押し出されるか。見出しを押すとその並びへ送られるか。VoiceOver で見出しとして読み、日付のスイッチを操作できるか。
- 低い品質の JPEG を経た画を HEIF で保存したとき、ブロックが残るか（HEIF でならされないか）、ファイルの大きさ。
- 見本の数値（色・粒・四隅・フラッシュ・ブロックの強さ）が狙いどおりか。実機の画像で決め直す。

### 使った Apple の部品（この節で足したもの）

- CILanczosScaleTransform（縮める。scale と aspectRatio で縦横の寸法を合わせる）、CIImage.samplingNearest()（近い画素で引き伸ばす）、
  CIRandomGenerator（ノイズ）、CIColorMatrix（白の揺れ）、CIMultiplyCompositing（2 乗の平均のもと）。
- ImageIO の kCGImageDestinationLossyCompressionQuality（JPEG の品質）と UTType.jpeg。CGContext の setShadow（日付のにじみ）。
- ScrollView の onScrollGeometryChange（帯の見出しを左端に残す）、ScrollViewReader（見出しを押して送る）、ViewThatFits（日付の行の省き方）。

### F20 の実機確認（2026-12-11、ビルド 35、利用者の報告）

- ガラケー風の写真：保存の大きさは 480×640（縦向きの 640×480）で設計どおり。撮るときに音は鳴らなかった（利用者の返事「なってない」）。
- 写りは狙いより控えめ：8 画素のブロックがほとんど見えず、色の浅さ・ざらつきも弱い。強さの設定（100% か）は未確認。
- 未確認：平成デジカメ風の写真、年代の写りを当てた録画の開始・停止の音、日付の写し込み。
- 強めた（2026-12-11、利用者「強さは 100 だった」）：ガラケー風の彩度 0.70 → 0.55、黒の浮き 5% → 8%、明暗の差 −10% → −15%、
  ノイズ 6% → 明るさ 10%・色 9%、JPEG の品質 0.25 → 0.1。写真（保存とプレビュー）は細部を保存の大きさの 0.6 倍まで落としてから
  保存の大きさに戻す（EraSpec.softness。レンズとセンサーの甘さ）。強さを下げると甘さも弱まる。ビデオは変えていない。

## Liquid Glass（2026-12-11、利用者の依頼「Appleのリキッドグラスに対応したら？」）

- design-spec §3 の CamPill は「`.glassEffect` の暗い外観」と決めてあったが、実装は不透明の塗り（Theme.pill・Theme.surf）だった。設計どおりに直した。
- App/Support/Theme.swift の `camGlass(_:fill:fallback:interactive:)`：`glassEffect(.regular.tint(黒 30%).interactive(_), in: 形)`。
  - 選択中の白い地（ライト・タイマーのオン、当てている LUT・写り）はガラスにせず白で塗る（黒い文字の読みやすさ）。
  - 透明度を下げる設定は不透明の地（Theme.pill／Theme.surf）、コントラストを上げる設定は不透明の黒（design-spec §3）。
  - 当てた所：上の行の丸いボタンと記録形式・縦横比のカプセル、モードの列、倍率のカプセル、LUT・写りのボタンと帯、切り替え・入れ替え・録画中の静止画のボタン、QR の帯。
- API は developer.apple.com の資料で確かめた（iOS 26 から。Glass は regular・clear・identity・tint(_:)・interactive(_:)）。
  https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)
  https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views
- 実機で確かめること：明るい被写体の上で白い文字が読めるか（黒 30% の差し色で足りるか）、プレビューのコマ落ち・発熱が増えないか、透明度を下げる・コントラストを上げる設定での見え方。


## 不具合の修正（4 回目のチェック）（2026-12-11）

対象は F20 年代の写り・ガラケー風の強化・LUT のボタンの折り返し・Liquid Glass（camGlass）の変更。どれもコードを読んで起きることを確かめてから直した。
撮影の作り（§2.2）と無音の仕組みは変えていない。

直したこと：

1. ビデオで 4K 60（アプリの既定）などを選んでいると、写りの帯で平成デジカメ風・ガラケー風も薄くなって選べなかった
   （写りの上限「4K は 30 まで」をすべての見本に当てていた）。この 2 つは 1080p の 24／30fps で録るので上限にかからない（docs/02 F20「4K を選んでいても 1080p」）。
   → 帯（LookStrip）で、この 2 つには上限の理由を当てず、ポートレート・シネマティックの理由だけを当てる。選ぶと 1080p になり、「なし」やほかの本体に戻すと元の形式に戻る。
2. 日付の写し込みの年が、端末の暦を和暦などにしていると西暦にならなかった（和暦では `'08 12 11` のようになる）。
   → 暦を西暦（gregorian）に固定し、時間帯は端末の設定のまま（EraDate.gregorian）。VoiceOver の読み方も同じ。
3. 平成デジカメ風・ガラケー風の 1 画素のノイズ（eraNoise）で、乱数の画像を半端な量ずらしていたため、隣の画素と混ぜて読まれ、
   ノイズが弱く粗くなっていた（1 枚ごとに強さが変わる）。→ ずらす量を整数の画素にした。
4. 平成デジカメ風の写真のプレビューで、同じ大きさへの縮小（Lanczos）をコマごとにしていた。→ 同じ大きさなら縮めない。
5. 前面カメラで、受け取るコマが反転していないとき（画面のほうを FramePresenter で左右反転して描くとき）、プレビューの日付が裏返って左下に出ていた。
   録画中も、記録したコマ（日付は正しい向き）をそのまま反転して出すので同じだった。設計（design-spec F20「前面カメラ」）は反転させずに右下。
   → LUTPipeline で、画面が反転するときは、反転したコマに日付を入れてから戻したコマを画面に出す（画面で反転されると読める向きで右下）。
   記録・保存には今までどおり反転しない日付を入れる。録画中はこのときだけ、記録したコマではなく画面用のコマを描く（日付がオンの前面だけ計算が増える）。
   ほかの経路は確かめて問題なし：写真の保存（見たときの向きに直してから右下に入れる）、ビデオの記録（記録するコマに正しい向きで入れる）、
   同時撮影（前面のコマは接続で反転してから合成し、日付は合成のあと。画面は反転して描かない）。

直さなかったもの（起きると確かめられなかったもの）：

- `glassEffect` の `.interactive(true)` をボタンの中の形に当てている。押せる範囲はその外側の `.frame(minHeight: 44).contentShape(Rectangle())` で決まるので変わらない見込みだが、
  ガラスが触れたときの反応でボタンの押し始めが遅れないかは実機でしか分からない。
- 写真のプレビューのガラケー風の白の揺れは画面を開いている間 1 つに決まり、撮った写真は 1 枚ごとに変わる（設計どおり）。プレビューと写真で白の色が少し違うことがある。
- 4K 60 のまま「なし」を選んでいるとき、帯の説明の行は「4K 60 では使えません（4K 30 まで）」のまま（平成デジカメ風・ガラケー風は押せる）。文面は変えていない。

実機で確かめること（この修正の分）：

- ビデオ 4K 60 で写りの帯を開き、平成デジカメ風・ガラケー風を選べるか。選ぶと記録形式が「1080p 30 SDR」になり、「なし」に戻すと 4K 60 に戻るか。録画の開始・停止で音が鳴らないか。
- 設定アプリで暦を和暦にして、日付が `'26 12 11` の形（西暦の下 2 桁）で入るか。
- ガラケー風の写真のざらつきが前のビルドより強く出るか。
- 前面カメラで 80年代風・日付オン：プレビュー（写真・ビデオ、録画中も）で日付が右下に読める向きで出るか。撮った写真・ビデオでも右下か。横持ちでも。

## ビデオのプレビューの日付（2026-12-11、design-spec F20 の案 1。利用者は現場で不在、推奨で進めた）

- ビデオの記録には今までどおり右下に日付が入る。画面では右下がシャッターの列に隠れるため、パイプラインは画面用のコマに日付を入れず
  （LUTPipeline の dateOnScreen。aspect が nil＝ビデオのとき）、カメラの画面が下の行の上の右端に同じ 7 本の線の数字を重ねる（VideoDateMark）。
- 前面カメラの反転の扱いは画面の重ね方では起きない（重ねる日付は反転しない）。
- 同時撮影は合成した画に日付を入れているので、今のまま（画面では隠れることがある。記録には入る）。
- 画面の日付は今日の日付。録画が日付をまたぐと、記録は録画を始めた日、画面は新しい日になる。

## 実機での確認（2026-12-11、利用者の報告）

- ProRAW の 48MP（倍率 2）で撮って音は鳴らなかった。
- 2 倍で撮った ProRAW は 3024×4032（12MP）。48MP の単体カメラで 2 倍にすると、ProRAW はセンサーの中央を切り出すため。
  記録形式のボタンが「RAW 49MP」と出ていた（四捨五入と、倍率を見ていなかったこと）ので、切り捨てにし、倍率で割った画素数を出すようにした。

## 不具合の修正（5 回目のチェック）（2026-12-11）

対象は撮影の流れ以外：書類モード、ビューアと写真の許可、設定、初回案内と権限、ロック画面の拡張・コントロール、QR・文字、音量ボタン、撮影場所、数値の帯。
どれもコードを読んで起きることを確かめてから直した。撮影の作り（§2.2）と無音の仕組みは変えていない。

直したこと：

1. 書類のページを、補正した画像を展開したまま（12MP で 1 枚約 48MB）持っていたので、ページが増えるとメモリが足りなくなって落ちるおそれがあった。
   → ページは縮小画像（長い辺 1200 画素）と JPEG で持つ。PDF は JPEG から 1 枚ずつ読んで作る。
2. 書類で撮った直後に「完了」から PDF を作ると、撮っている・補正しているページが PDF に入らなかった。
   また、そのあいだに閉じる（破棄）と、閉じたあとの新しいまとめに前のページが足されていた。
   → シャッターを押した時点から数え、仕上がるまで「PDF にして共有」を押せなくする（注記「仕上げ中のページがあります」）。閉じる前に撮り始めた分はまとめに足さない（写真アプリには保存する）。
3. 書類のまとめの注記「写真アプリにも N 枚を保存しています」と破棄の確認の文が、写真の許可が無くて保存できなかったときも「保存した」と出ていた。
   → 保存できたページだけを数える（0 枚なら出さない）。保存できなかったページがあるときは、破棄の確認で「残りません」と出す。
4. 写真の許可が「一部の写真」のとき、アルバムを作ることも探すこともできない（PhotoKit の決まり）ので、ビューアとカメラのサムネイルが常に空だった（design-spec の S-06 は「選ばれた分だけ出す」）。
   保存のたびにアルバムを作ろうとして失敗していた。
   → 「一部の写真」のあいだは、選ばれている写真とビデオを出す（このアプリが保存したものはシステムが選ばれた分に入れる）。アルバムへは入れずに覚えておき、すべての写真を許可されたときに入れる。
5. ビューアを開いたまま写真アプリで写真を消して戻ると、消した写真が灰色のまま残り、共有も削除もできなかった（design-spec の S-06「一覧から外して次を出す」）。
   → アプリに戻ったときに読み直し、同じ位置の次の写真を出す。削除は位置ではなく識別子で一覧から外す（確認のダイアログのあいだに読み直すため）。
6. ビューアの共有で、写真アプリで編集した写真は JPEG のデータに元のファイル名（.HEIC など）を付けて渡していた。→ 読めたデータの形式の拡張子にする。
7. 撮影場所で「1 度だけ許可」を選ぶと、次にアプリを開いたときは許可が未決定に戻るが、設定はオンのまま許可を求めず、場所が付かなかった。
   → 設定がオンでカメラが動き出したときに、未決定なら許可を求め直す。
8. 数値の帯の「残り 約 N 枚」が、記録形式を変えたあと（HEIF から ProRAW、48MP から 12MP など）も前の形式の 1 枚の大きさで計算していた。
   → 1 枚の大きさは撮ったときの形式と一緒に覚え、形式が違えば画素数からの目安に戻す。

直さなかったもの（起きると確かめられなかったもの）：

- 設定・記録形式のシート、ビューア・書類のまとめを開いているあいだに音量ボタン・カメラコントロールを押すと、後ろのカメラで撮るかもしれない
  （カメラは動いたまま。シートの後ろの画面に押した合図が届くかは Apple の文書に書かれていない）。書類のまとめでは見えないところでページが増える。
- 書類で、撮った写真から四隅を探し直せず、プレビューで見ていた四隅を使うとき、横持ちで撮った写真には縦持ちの四隅を当てることになる（写真は水平に合わせて回っているため）。
  撮った写真では閾値を下げて探し直すので、ふつうはこの経路を通らない。
- 「一部の写真」のとき、システムが選ぶ写真を増やすかどうかの確認をアプリの起動ごとに 1 回出すことがある（Apple の文書の既定の動き）。カメラの上に出るなら Info.plist で止められる。

実機で確かめること（この修正の分）：

- 書類：20 ページ以上撮って落ちないか。一覧の縮小画像がぼけて見えないか。PDF のページの見え方と大きさ（前のビルドより小さくなる見込み）。
- 書類：撮ってすぐ「完了」を押すと「仕上げ中のページがあります」が出て、仕上がると PDF を作れるか。撮ってすぐ閉じて破棄すると、次のまとめが 0 ページで始まるか。
- 写真の許可を「なし」にして書類を撮ると、注記が出ず、破棄の確認が「残りません」になるか。
- 写真の許可を「一部の写真」にして撮る → ビューアに撮った写真が出るか、削除・共有できるか、カメラのサムネイルが出るか。
  そのあと「すべての写真」にすると、ビューアを開いたときに撮った分がアルバム「しずかカメラ」に入るか。
- ビューアを開いたまま写真アプリで写真を消して戻ると、一覧から消えて次の写真が出るか。ビューアで削除したとき、別の写真が一覧から消えないか。
- 写真アプリで編集した写真をビューアから共有して、受け取った側で開けるか（拡張子）。
- 撮影場所を「1 度だけ許可」にして、アプリを閉じて開き直すと許可を尋ねられるか。
- 数値の帯：HEIF で 1 枚撮ってから ProRAW にすると、残り枚数がすぐ減るか。
- 設定・記録形式のシート・ビューアを開いたまま音量ボタンを押して、写真が撮れてしまうか（上の「直さなかったもの」）。
- 5 回目のチェックの「報告だけ」のうち、シートを開いたままの音量ボタン：`onCameraCaptureEvent(isEnabled:)`（iOS 18 から）に、設定・記録形式・ビューア・書類のまとめを
  開いていないことを渡した。開いているあいだは撮らず、音量ボタンはふつうの音量の操作に戻る（Apple の宣言で isEnabled を確かめた）。


## プロの試験（P1〜P5）（2026-12-11、docs/06 §13 の 1。確認用ビルド）

作り：

- 設定のいちばん下に「プロの試験（P1〜P5）」の行を足した。開くと App/Screens/ProTestScreen.swift。ロック中の拡張では出さない。
- 本体の CaptureEngine は使わず、試験専用の小さなセッション（App/Camera/ProTest.swift の ProTestSession）で撮る。
  本体に手動の露出や優先度「速度」を混ぜると、ふつうの撮影まで変わるおそれがあるため。
  画面を開くと本体のカメラ（前後同時撮影も）を止めてから試験のセッションを動かし、閉じると試験を止めてから本体を動かし直す（CameraModel.beginProTest・endProTest）。
  試験のあいだは、アプリに戻っても本体のカメラを動かさない。
- 無音の処理は本体と同じ。撮影の直前（willCapturePhotoFor）に ShutterSound.suppress()（音 1108 の破棄）を通す。本体の PhotoProcessor もこれを呼ぶように変えた（中身は同じ）。
- P1・P2：レンズ 1 本のカメラ（超広角・広角・望遠のうち機種にあるもの）。比べるために「まとめた」（本体と同じカメラ）も選べる
  （24MP は本体ではまとめたカメラで撮っている。まとめたカメラは手動の露出に対応しないと Apple の文書にあるので、手動のときは理由が出るはず）。手動の露出（setExposureModeCustom）のシャッター速度と ISO を目盛りで選ぶ。
  目盛りはそのレンズとフォーマットの minExposureDuration〜maxExposureDuration、minISO〜maxISO の中だけ。
  形式は HEIF 12MP（写真の標準の設定）、HEIF 24MP（後から仕上げる方式）、HEIF 48MP、ProRAW 12MP・48MP、RAW（合成なし）。どれも優先度「速度」で撮る。
  撮れない組み合わせ（そのレンズに 48MP のフォーマットが無い、ProRAW に対応しない など）は、撮る前に理由を出す。
- 撮った写真は写真アプリ（アルバム「しずかカメラ」）に保存し、撮影の情報の寸法とファイルの画素数を出す。24MP は、24MP で返らなければ返った寸法と理由を出す。
  撮るたびに一覧に 1 行増え、「鳴った／鳴らなかった」を押して記録する。「結果をコピー」で機種・iOS のバージョン・P3〜P5 と一緒にコピーできる。
- P3：レンズごとに、標準と 48MP のフォーマットで RAW（合成なし）の形式（availableRawPhotoPixelFormatTypes のうち isBayerRAWPixelFormat）と ProRAW の対応を出す。寸法は撮ると分かる。
- P4：本体と同じまとめたカメラ（3 眼など）と、レンズ 1 本のカメラの入力を入れ替える組み直しの時間（ms）を、レンズごとに 3 回ずつ測る。
  プレビューが止まって見えた長さは測っていない（目で見て記録する）。
- P5：今のレンズとフォーマットの ISO・シャッター速度の範囲、手動の露出に対応するか、WB の色温度の範囲。
  色温度の範囲を返す API は無いので、色かぶり 0 で 1000〜20000K を 50K ずつ変えて、各色の倍率が 1.0〜maxWhiteBalanceGain に入る端を計算で出す（目安）。

利用者が iPhone で試す手順：

1. 設定 →「プロの試験（P1〜P5）」を開く。レンズを選び、「手動の露出」をオンのまま、シャッター速度と ISO を決める。
2. 形式を順に選んで「撮る」。撮るたびに、音が鳴ったかを一覧のボタンで記録する。マナーモードのオン・オフ、音量 0 と大きめも試す。
3. ほかのレンズでも 2 を繰り返す。「手動の露出」をオフにした場合も 1 回ずつ撮る。
4. 「レンズごとに調べる」（P3）と「測る」（P4）を押す。P4 のあいだプレビューが止まって見えた長さも覚えておく。
5. 「結果をコピー」を押して、そのまま送る。写真アプリで RAW と 24MP の写真が開けるか、見え方も一言添える。

まだ確かめていないこと：実機では何も動かしていない。RAW（合成なし）を優先度「速度」で撮れるか、24MP が「速度」で 24MP になるか、
手動の露出で撮ったときに音が鳴らないか、ProRAW を有効にしたまま入れ替える時間は、どれも未確認（これを試すための画面）。


## F32 構図の線と枠（2026-12-11。実装した。実機での確認待ち）

設計は docs/02 F32・docs/06 §3.4、画面は design-spec §9（S-12）と見本 design/overview/f32-guides.png。

### 作り

- 種類と形：App/Support/Guides.swift。`GuideLine`（線 13 種類。名前・説明・向きの数・描く Path）と `GuideFrame`（枠 7 種類＋なし＋SNS の目安 3 つ）。
  形は見本（design/build.py の guide_lines・spiral_pts・frame_rects）をそのまま Swift にした。らせんは黄金長方形で作り、縦長の枠では立てて、枠の形に合わせて伸ばす。
  SNS の目安の rawValue は SafeZone（F18）と同じ。
- 重ねる：App/Screens/GuideOverlay.swift の `GuideOverlay`（Canvas）。CameraScreen の重ねる順は SNS の目安 → 切り抜き → 枠と線（いままでのグリッドの所）→ 書類の枠 → 水準器。
  いままでの GridLines（プレビュー全体を 3 等分）は消した。線は縦横比で切り抜いた枠（`AspectMask.rect`。切り抜きと同じ計算）の内側に描く。
  縦横比が 4:3 以外のとき・SNS の目安を選んだときは枠を描かない（SNS の目安は今までどおり SafeZoneOverlay がビデオだけで描く）。書類では何も描かない。
  画面の上に描くだけなので、写真・ビデオ・LUT の録画には入らない。読み上げない（accessibilityHidden）。
- 向き：CaptureEngine が RotationCoordinator の `videoRotationAngleForHorizonLevelCapture`（写真とビデオの記録の向きに使っている値）を
  `onCaptureAngle` で CameraModel に渡し、`capturesLandscape`（0 度・180 度に近い）で横持ちを判断する。前後同時撮影はいつも縦で録るので縦のまま。
  横持ちのあいだは、枠と左右対称・地平線を「景色の向きの四角」（縦横を入れ替えた四角）で作り、中心のまわりに 90 度回して描く。
  どれも上下・左右に対称なので、0 度と 180 度で回す向きを分けなくても同じ形になる。三角・らせんは設定の向きのまま。
- 設定：AppSettings に `guideLine`（既定 三分割）、`guideFrame`（既定 なし）、`triangleTurn`・`spiralTurn`（線ごとの向き）を足した。「線を表示」は今までの `grid` をそのまま使う。
  `safeZone` は `guideFrame` から求める読み取り専用にした。
  引き継ぎ：`settings.guideFrame` がまだ保存されていなければ、今までの `settings.safeZone`（TikTok など）を枠の値にして保存し、古い値を消す（AppSettings.loadGuideFrame）。
- S-12：App/Screens/GuideSettingsScreen.swift。設定の「グリッド」の行を「構図の線」（右に選んでいる線の名前。線を表示がオフなら「オフ」）に替え、押すと開く。
  設定の「ビデオ」の節（SNS の目安を表示）は S-12 の「SNS の目安（ビデオ）」へ移した。
  行は小さな図（36pt、縦長 3:4 の地）・名前（Body、選択中は太字）・説明（Footnote）・チェックの印。三角・らせんは選んでいる行の中に「向き」の選択。
  最大の文字（アクセシビリティの大きさ）では、図を左上・チェックを右上に置き、名前と説明を下に折り返して出す（省かない）。
  VoiceOver：行は「名前、説明」を 1 つで読み、選んでいる行に「選択中」（isSelected）。向きは調整可能な部品で、値は「渦の中心が右下」などの言葉。
- ロック中の拡張：受け渡し（CaptureContext、4KB まで）に `guideLine`・`guideFrame`・`triangleTurn`・`spiralTurn` を足した（どれも省略できる形）。
  `safeZone` は前の拡張でも読めるように残し、枠の写しを入れる。前のアプリが渡した設定（`guideFrame` が無い）では `safeZone` から枠を作る。

### 見本と違えた点

- SNS の目安の名前は、見本の「SNS の目安 A・B・C」でなく各サービスの名前（F18 のまま）。説明も「同上（別のサービスの値）」でなく、どの行も 1 行で意味が通る文にした
  （TikTok・YouTube ショート「ビデオで、文字やボタンに隠れやすい所（公式の型紙の値）」、Instagram リール「…（広く使われている目安）」）。読み上げで「同上」だけにならないように。
- S-12 の下の注記に、いままでの設定の「ビデオ」の節にあった SNS の目安の説明（値の出どころ）を足した。
- 向きの選択の小さな図は、縦長の四角（22×26pt）にらせん・三角を描いた。見本は横長に近い形。プレビュー（縦長）での見え方と合わせるため。

### iPhone で確かめること（F32）

- P12 見え方：写真のモードで線 13 種類を 1 つずつ選び、見本（f32-guides.png）と同じ形か。白の 1pt・38% が明るい被写体・暗い被写体の上で見えるか
  （見えにくければ、線の下にごく薄い黒の縁を足す案を決める）。枠 7 種類の外側の暗さ（32%）が、縦横比の切り抜き（55%）と見分けられるか。
  ビデオで縦長 9:16 を選ぶと枠が出ない（映像と同じ形）こと。撮った写真・録ったビデオに線も枠も入っていないこと。
- P13 縦横比と書類：縦横比を 4:5・1:1・16:9 にすると、線が切り抜きの内側に出て、枠が消えるか（らせんが切り抜きの形に伸びるか）。
  4:3 に戻すと枠が戻るか。書類のモードでは線も枠も出ないか。ProRAW では縦横比が無いので枠が出るか。
- P14 向き：写真とビデオで横に持つと、左右対称・地平線・枠（16:9 など）が景色に合わせて回るか。逆さの横持ち・縦の逆さでも合うか。
  三角・らせんは設定の向きのまま回らないか。前後同時撮影では回らない（いつも縦で録る）こと。
- P15 設定と受け渡し：前のビルドで SNS の目安（例 YouTube ショート）を選んでいた端末に入れて、ビデオで同じ目安が出て、S-12 でその行にチェックがあるか。
  S-12 を最大の文字サイズにして重ならないか。VoiceOver で行の読み上げと「選択中」、向きの上下スワイプ。
  ロック画面のコントロールから開いて、アプリと同じ線・枠・向きが出るか（アプリで変えてから、もう一度ロック画面から開く）。

まだ確かめていないこと：実機では何も動かしていない（ビルドが通ることだけ確かめた）。とくに、横持ちの判断（RotationCoordinator の値の届き方）と、
ロック中の拡張に新しい項目が届くかは未確認。


## プロ（F21〜F30。2026-12-11。実装した。実機での確認待ち）

設計は docs/02 F21〜F30・docs/06、画面は design-spec §9 と見本 design/overview/pro-a-detail-1〜3.png。課金なし（購入の画面・StoreKit は作らない）。

**実機で無音を確かめるまで提出に入れない**：手動の明るさで撮る写真（優先度「速度」）、RAW（合成なし）、ブラケット。
どれも撮影の delegate の willCapturePhotoFor で `ShutterSound.suppress()` を通すが、Phase 0 で確かめた撮り方ではない。TestFlight で試せるように入れてある。
鳴ったら、その撮り方を出さないようにしてから提出する（docs/05 §9）。

### 作り

- 型：App/Camera/ProTypes.swift（`CameraLens`・`LensStop`・`ManualValues`・`ManualRanges`・`ProState`・`ControlAssignment`・`PeakingColor`・`VideoMeter`・`AssistOptions`・`LUTLogMode`・`AudioLevel`・目盛りの表 `ProStops`）。
- F21：AppSettings の `pro`・`proLens`・`proPhoto48`（覚える）。CameraModel の `proAllowedMode`（写真・ビデオ・スロー。ポートレート・前後同時・ロック中は不可）と `proActive`。
  CaptureEngine はプロのとき背面のレンズ 1 本（`AVCaptureDevice.default(.builtInUltraWideCamera など)`）を使う。
  レンズの画面の倍率は、まとめたカメラの `virtualDeviceSwitchOverVideoZoomFactors`（先頭に 1 を足す。`constituentDevices` と同じ順）× `displayVideoZoomFactorMultiplier`。
  プロでは 24MP を使わない。48MP はそのレンズが出せるときだけ（記録形式のシートで HEIF 標準と選ぶ）。ピンチはそのレンズの中で 3 倍まで。
  LUT は `lutAllowed` を `proActive` のときだけにした（選んだ LUT は設定に残る）。
- F22〜F24：CaptureEngine の拡張（ファイルの末尾）。手動の値はキューの上の `manual` に持ち、組み直しのあと `carryManual` で §8.2 の決まりどおり持ち越す。
  明るさは `setExposureModeCustom(duration:iso:)`。片方だけ手動は、もう片方に iOS 27 の `AVCaptureDevice.autoExposureDuration`／`autoISO` を渡す（Apple の説明の「優先」の方式）。
  端の値はフォーマットの `min/maxExposureDuration` そのもの（外を渡すと例外）。ビデオのシャッター速度は 1 コマの長さ（`activeVideoMinFrameDuration`）まで。
  手動の明るさのあいだだけ写真の `photoQualityPrioritization` を `.speed`（Apple：custom の値を守らせるには speed）。
  ピントは `setFocusModeLocked(lensPosition:)`（`isLockingFocusWithCustomLensPositionSupported` のときだけ）。
  WB は `deviceWhiteBalanceGains(for:)` で倍率に直し、3 色とも 1〜`maxWhiteBalanceGain` に入るときだけ `setWhiteBalanceModeLocked(with:)`（外は例外なので、変えずに理由を出す）。
  目盛りの色温度は 2600〜8000K のうち色かぶり 0 で範囲に入るものだけ。「いまの色で固定」は `deviceWhiteBalanceGains` を `temperatureAndTintValues(for:)` で直して手動の値にする。
  タップ・被写体の変化（subjectArea）は、手動のピント・明るさを変えない（測る場所だけ替える）。手動から自動に戻した値だけ自動の方式に戻す（タップの AE/AF ロックを外さないため）。
- 画面：App/Screens/ProControls.swift。`ProTopBand`（数値の帯。ビデオは SS を角度、両方手動は EV を「露出計」）、`ProStrip`（操作の帯。カードは幅 416・角丸 24・ガラス）、
  `ProRuler`（目盛り。左右になぞる・「−」「＋」・VoiceOver の上下スワイプ）、`ProMeter`（露出計。`exposureTargetOffset`）、`ProViewStrip`（表示の帯）。
  操作の帯・表示の帯・LUT・写りの帯は同時に 1 つ。帯を開いているあいだレンズのカプセルを隠す。ピントの目盛りに触れているあいだプレビューを 3 倍（線・水準器を隠し「拡大 3×」）。
- F25：App/Camera/Assist.swift の `AssistAnalyzer`。プロで確認の表示のどれかがオンのときだけ、別の AVCaptureVideoDataOutput（`deliversPreviewSizedOutputBuffers`、縦向き、前面は左右反転）をつなぐ。
  0.12 秒ごとに間引き、Core Image（`colorControls` で明るさだけ→`edges`＋`colorThreshold` で縁取り、`colorThreshold`＋`stripesGenerator`＋`blendWithMask` で縞）で描いて画面に重ねる。
  分布と波形は 128 幅に縮めた明るさを 8 ビットで読んで数える。色の管理はしない（記録の値そのもので白とびを見る）。つなげない構成では表示の帯に理由を出す。録画中は組み直さない（止めたらつなぐ）。
- F26：プロのレンズ 1 本・ProRAW オフのとき `availableRawPhotoPixelFormatTypes` から `isBayerRAWPixelFormat` の形式を探す（標準の大きさのフォーマットで、レンズごとに覚える）。
  撮るのは `AVCapturePhotoSettings(rawPixelFormatType:)`。DNG は ProRAW と同じく写真アプリに入れる（切り抜き・LUT・写りをしない）。
- F27：`AVCapturePhotoBracketSettings(rawPixelFormatType:processedFormat:bracketedSettings:)`。3 枚が `maxBracketedCapturePhotoCount` 以下のときだけ出す。
  手動の明るさのあいだは `AVCaptureManualExposureBracketedStillImageSettings`（シャッター速度を半分・そのまま・倍。範囲の外は ISO で補う）、
  自動のあいだは `AVCaptureAutoExposureBracketedStillImageSettings`（−1・0・＋1）。フラッシュ・自動の手ぶれ補正・Live Photos は触らない（Apple：併用できない）。受け取りは `BracketProcessor`。
- F28：シャッター角度＝360 × fps × 秒。音声のレベルは録画の出力の音声のつなぎの `audioChannels` の `averagePowerLevel`（棒）と `peakHoldLevel`（0 dB で黄）。
  Log で LUT を「表示だけ」：記録は MovieFileOutput（Log のまま）、LUT の出力（lut.videoOutput）はプレビューだけ。録画の開始は `lutMonitor` のとき MovieFileOutput の道を通る。
  つなげない構成では理由を出し、記録は Log のまま。LUT の帯に「LUT の当て方」（既定は表示だけ）。Log のあいだ「写り」は出さない（いままでどおり）。
- F29：App/Camera/ExternalStorage.swift。`AVExternalStorageDeviceDiscoverySession.shared` の `externalStorageDevices` を見て、つながっている機器を 1 つ選ぶ。
  録る前に許可（`requestAccess()`）と `nextAvailableURLs(withPathExtensions: ["mov"])`、`startAccessingSecurityScopedResource()`。終わったら止める。写真アプリには入れず、保存した名前を知らせる。
  録画に向かない理由は iOS 27 の `reasonsNotRecommendedForCaptureUse` を言葉にして出す。
- F30：プロのあいだ、`session.supportsControls` なら `AVCaptureSystemExposureBiasSlider` か `AVCaptureSlider`（ISO・シャッター速度・ピント・色温度）を 1 つ足す。
  つまみの動きはセッションのキューで受けて手動の値にする。画面で変えた値はつまみに映す（範囲の中だけ）。delegate（`setControlsDelegate`）を渡す（渡さないと働かない）。全画面の表示のあいだは操作の帯を閉じる。
- 設定（S-07）：撮影の節の先頭に「撮り方」、節「プロの表示」（縁取りの色・縞の明るさ・ビデオの明るさの表示・カメラコントロール（対応機種だけ））。

### 見本と違えた点

- プロのあいだのピンチは、レンズの中だけ 3 倍まで許した（design-spec の未確認の項目。実機で決める）。
- 数値の帯の幅が足りないときの (2)「値を 3 つにして EV とピントをメニューへ」と、あふれメニュー（残す順）は作っていない（いまの画面にあふれメニューが無いため）。(1) 420pt 未満で「表示」を記号だけにするのは作った。
- iPad・Duo のプロの並びは iPhone と同じ（特別な並びは作っていない）。
- シャッター角度の目盛りは 22.5° ごと（数字は 90° ごと）。見本は 90・180・270・360 の数字だけ。
- 表示の帯の下に注意の 1 行（「どれもプレビューに重ねるだけで…」、つなげないときはその理由）を足した。
- カメラコントロールの選び方に「割り当てない」を足した。設定の注記は、行が対応機種だけに出るので「（プロのとき）」にした。
- 外部ストレージに録るとき、記録形式のボタンに「・外部」と出す（見本に無い）。

### Apple の資料で確かめたこと（資料の JSON を読んだ）

autoExposureDuration・autoISO（iOS 27）、setExposureModeCustom（custom の値を写真で守らせるには speed）、exposureTargetBias（custom では測るほうだけに効く）、
setFocusModeLocked(lensPosition:)、setWhiteBalanceModeLocked(with:)（倍率は 1〜maxWhiteBalanceGain、外は例外）、currentWhiteBalanceGains、
AVCapturePhotoBracketSettings の初期化と枚数の上限、manual／auto のブラケットの作り方、maxBracketedCapturePhotoCount、
deliversPreviewSizedOutputBuffers（automaticallyConfiguresOutputBufferDimensions を先に false）、AVCaptureAudioChannel の averagePowerLevel・peakHoldLevel、
AVExternalStorageDevice（許可・nextAvailableURLs は security-scoped・freeSize・displayName・reasonsNotRecommendedForCaptureUse）、
AVCaptureSlider（setActionQueue・value は範囲の中だけ・localizedValueFormat は %@ だけ）、AVCaptureSystemExposureBiasSlider、AVCaptureSessionControlsDelegate の 4 つのメソッド。

確かめられなかったこと：片方だけ手動（優先の方式）で露出補正が明るさに効くか。VideoDataOutput を 2 つ（LUT と確認の表示）同時につなげるか、
MovieFileOutput（ProRes Log）と VideoDataOutput を同時につなげるか（canAddOutput で決め、つなげなければ理由を出す作り）。
つまみの動きを受けるキューが「カメラと同じ排他の実行の場」に当たるか（isSameExclusiveExecutionContext の資料が読めなかった。セッションのキューを渡した）。
ブラケットで maxPhotoDimensions を指定してよいか（資料に禁止の記述は無い）。外部ストレージに Info.plist の項目が要るか（見つからなかった）。

### iPhone で確かめること（プロ）

- P16 無音（いちばん先）：プロで手動の明るさ（片方・両方）の写真、RAW（合成なし）、ブラケット（自動・手動の明るさ）、各レンズ。マナーモードのオン・オフ。鳴ったものは提出に入れない。
- P17 切り替え：おまかせ → プロでいまの倍率に近いレンズになるか。レンズのボタンの数字（0.5・1・4 など）が機種の値と合うか。レンズを替えると「ピントは自動です」が 2 秒出るか。
  書類・ポートレート・シネマティック・空間ビデオ・前後同時・録画中・ロック画面で「プロ」が出ないか。プロ → おまかせで LUT が外れ、戻すとまた当たるか。
- P18 手動の値：シャッター速度・ISO・片方だけ手動・露出計・ピント・WB（プリセット・色温度・色かぶり・いまの色で固定）が写真に効くか（写真アプリの「情報」の値）。
  48MP・HEIF 標準・ビデオ・スローに替えたときに範囲に収まるか、使えないと 1 行出るか。ピントの拡大 3× と縁取り。VoiceOver の上下スワイプ。
- P19 確認の表示：縁取り・縞・分布・波形が出て、撮った写真・ビデオに入っていないか。重さ（コマ落ち・発熱）。つなげない記録形式（4K 60 Log など）で理由が出るか。
- P20 ビデオ：角度の帯の秒の値、音声のレベル（−12・−6 の目印、大きな音で黄）、Log で LUT「表示だけ」のとき記録が Log のままで無音か、プレビューの色が LUT か。
- P21 外部ストレージ：USB-C の SSD をつないで記録先が出るか、許可の画面、録ったファイルが SSD の DCIM に入るか、抜いたとき。
- P22 カメラコントロール（対応機種）：割り当てた値がなぞって変わるか、画面の帯と値が合うか、押して撮るのは今までどおりか。

まだ確かめていないこと：実機では何も動かしていない（ビルドが通ることだけ確かめた）。縁取りのしきい値（0.3）と強さ、波形の濃さ、WB のプリセットの値は仮。

## F33〜F36 プロの追加（2026-12-11。実装した。実機での確認待ち）

設計は docs/02 F33〜F36・docs/06 §3.5、画面は design-spec §10。実機では何も動かしていない（ビルドが通ることだけ確かめた）。

**実機で無音を確かめるまで提出に入れない**：タイムラプス（VideoDataOutput＋AVAssetWriter）、ちらつき防止のシャッター、ProRes の種類・H.264・ビットレートを決めた録画、
手ぶれ補正の強さ、音の形式（リニア PCM・モノ・44.1kHz）、絞りを変えた写真・ビデオ、ピント送り、全面 4:3 の録画。写真の撮影はどれも今までの道（`ShutterSound.suppress()`）を通る。

### 作り

- F33（App/Camera/ProVideo.swift・TimelapseRecorder.swift、CaptureEngine、FormatSheet+Pro.swift、ProExtraViews.swift）
  - フレームレートは呼び名（24 など）と `ntsc`（1000/1001 倍）で持ち、`activeVideoMin/MaxFrameDuration` に 1001/24000 秒などを当てる。おまかせでは近い呼び名に戻す（設定は覚えたまま）。
  - 形式：MovieFileOutput の `availableVideoCodecTypes` にあるものだけ出す。ProRes は 4K 30・1080p 60 まで（Phase 0 の T7g1）。HDR は HEVC だけ。Log は選んだ ProRes の種類（無ければ 422 HQ・422）。
  - ビットレート：`supportedOutputSettingsKeys(for:)` に `AVVideoCompressionPropertiesKey` があるときだけ、形式のキーと一緒に `AVVideoAverageBitRateKey` を渡す。値は 1 画素 1 コマのビット数（最大 0.8・高 0.4・中 0.2・低 0.1）【推測】。
  - 手ぶれ補正：オフ `.off`、標準 `.standard`、シネマティック `.cinematic`、最強 `.cinematicExtendedEnhanced`（無ければ `.cinematicExtended`）。`Format.isVideoStabilizationModeSupported` で出すものを決める。LUT の録画にも同じ方式。
  - ちらつき防止：シャッター速度が自動のあいだ、1 コマに収まる明滅の周期（1/100・1/120 秒）の倍数のいちばん長い値にし、ISO は `autoISO`。`supportsExposureModeCustom` で確かめ、だめなら自動のまま理由を 1 回出す。
  - 明るさの補正：プロの写真・ビデオで ±3（機種の範囲で絞る）。
  - タイムラプス：MovieFileOutput の代わりに VideoDataOutput をつなぎ、間隔ごとに 1 コマを AVAssetWriter（HEVC・30fps）に書く。音は録らない。最初のコマが 3 秒届かなければ閉じて知らせる。長さを決めたらそのコマ数で止める。
  - 撮る向きの固定：いまの `videoRotationAngleForHorizonLevelCapture` を覚え、録画・写真・LUT の向きに使う。表示の帯の「向きを固定」と割り当てるボタン。
  - 画面を暗くする：録画中の右下の月のボタン。黒 88% で覆い、経過時間と文だけを出す。最初に触れたら戻すだけ。
- F34（Assist.swift、GuideOverlay、ProExtraViews.swift、SettingsScreen+ProExtra.swift）
  - 偽色：`CIFilter.colorMap()`（輝度で対応表を引く。Apple の説明）に 256×1 の対応表を渡す。段は 0〜6 紫・7〜25 青・97〜117 緑・143〜168 桃・230〜249 黄・250〜255 赤（8 ビットの値）【推測】。
  - RGB の分布：128 幅の RGBA8 を色ごとに 64 区切りで数える。254 以上が 0.5% を超えた色に印。
  - 構図の線の色と濃さ、セーフエリア（枠の 1 つ `GuideFrame.safe`。表示の帯の − ＋で 5% ずつ）。
  - ピント送り：キューの上で 1/30 秒ごとに `setFocusModeLocked(lensPosition:)` を両端がゆっくりの曲線で動かし、終わったら手動のピントにする。手で変えたら止める。
- F35（ProAudio.swift・ProAudioScreens.swift・VideoFiles.swift）
  - 音：MovieFileOutput の音のつながりに、受け付けるキー（形式・チャンネル・サンプルレート、PCM は 24bit）だけを渡す。プロをやめたら変える前の設定に戻す。LUT・写りの録画は AAC のまま。
  - メーター：VU は `averagePowerLevel`、PPM は `peakHoldLevel` を区切りの棒で。基準に白い目印。
  - 入力の大きさ：外部マイクのとき、`AVAudioSession.isInputGainSettable` なら `setInputGain`（0〜1。dB では示せないので % で出す）。
  - タイムコード：画面に「TC 時:分:秒:コマ」（通しは録った長さを足していく。時刻は 0 時から）。録画のファイルの説明（`quickTimeMetadataDescription`）に始まりの TC とスレートを、題（`quickTimeMetadataTitle`）にファイル名の元を入れる（MovieFileOutput の `metadata`）。
  - スレート：録り終えたらテイクを 1 つ進める。良いテイクは `PHAssetChangeRequest.isFavorite`（読み書きの許可が要る）。
  - ファイル名：写真アプリには `PHAssetResourceCreationOptions.originalFilename`。保存先「ファイルアプリ」は書類のフォルダ（Info.plist に `UIFileSharingEnabled`・`LSSupportsOpeningDocumentsInPlace`）。
  - プロキシ：`AVAssetExportSession`（`AVAssetExportPresetHEVC1920x1080`、`export(to:as:)`）で書類のフォルダの Proxy に作ってから本体を保存する。
- F36（ProSpecial.swift・PresetScreens.swift）
  - レンズの伸ばし：プレビューだけ、景色の縦を 1/倍率に縮めて全体を見せる（記録はそのまま）。
  - 全面 4:3：幅 ×3 ＝ 高さ ×4、高さ 1440 以上・幅 4032 までのいちばん大きいフォーマット。SDR だけ。プレビューを 4:3 にし、9:16 と 16:9 の点線。LUT・写りのあいだは 4K。
  - 絞り（iOS 27）：`Format.min/maxLensAperture` に幅があるときだけ数値の帯に「絞り」。目盛りは `recommendedLensApertureStops`（無ければ 1/3 段）。
    `setExposureModeCustom(lensAperture:duration:iso:)`、手動でないときは `autoLensAperture`。前もって `supportsExposureModeCustom` で確かめる。
  - プリセット：記録形式・形式・ビットレート・手ぶれ補正・ちらつき防止・音・伸ばし・手動の値を JSON で覚える。記録形式のシートの右上から。
  - 割り当てるボタン：プレビューの右端に 3 つ（偽色・白とび・ピントの縁取り・明るさの分布・向き固定・構図の線・なし）。操作の帯を開いているあいだは隠す。

### 見本と違えた点・作っていないもの

- タイムラプスの間隔は、記録形式の横のカプセルから選ぶメニューにした（見本の目盛りの帯ではない）。次の 1 コマまでの輪は出していない。
- ピント送りの目盛りの上の三角は描いていない。
- 音声の帯（情報の行の音声を押して開く）は作らず、音の設定は記録形式のシートの「音」（S-03-audio）にまとめた。入力の大きさは −12〜＋12 dB ではなく 0〜100%（API が dB でないため）。
- イヤホンで聞く：iOS のカメラの音の聞き返しの出力（AVCaptureAudioPreviewOutput）は macOS だけなので作っていない。
- デュアルモノ・4ch：チャンネルの並びの指定を資料で確かめきれず、作っていない（モノ・ステレオだけ）。
- タイムコードのトラック：iOS 26 の AVCaptureTimecodeGenerator は AVAssetWriter 向けで、MovieFileOutput に TC のトラックを足す道が資料に無い。説明の文に入れるだけにした。
- 外のモニター（HDMI）：iOS 27 の `UISceneAccessory.externalNonInteractive` で外の画面のシーンは作れるが、カメラの画を出すには 3 本目の VideoDataOutput と Metal の描画が要り、同じセッションにプレビューの層を 2 つつなぐことは資料に無い。重さ・発熱・無音を確かめられないので後回しにした。
- Apple Watch：watchOS のターゲット・署名・CI の SDK を足す必要があり重いので後回しにした（作るときは WatchConnectivity だけ）。
- 数値の帯で絞りの値が 6 つになるときの (2) の詰め方は作っていない。

### Apple の資料で確かめたこと（JSON を読んだ）

AVCaptureMovieFileOutput の setOutputSettings・supportedOutputSettingsKeys・outputSettings(for:)・metadata、AVVideoCodecType の ProRes 4 種と H.264、
AVCaptureVideoStabilizationMode と isVideoStabilizationModeSupported、supportsExposureModeCustom(lensAperture:duration:iso:)・currentLensAperture・autoLensAperture、
setExposureModeCustom(lensAperture:duration:iso:)、Format の min/max/defaultLensAperture・recommendedLensApertureStops、CIColorMap・colorMap()・CIImage(bitmapData:)、
AVAudioSession の inputGain・isInputGainSettable・setInputGain、AVCaptureAudioPreviewOutput（macOS だけ）、PHAssetResourceCreationOptions.originalFilename、PHAssetChangeRequest.isFavorite、
AVAssetExportPresetHEVC1920x1080・AVAssetExportSession の export(to:as:)、quickTimeMetadataTitle・quickTimeMetadataDescription、UISceneAccessory（externalNonInteractive・cameraCapture は iOS 27.1）。

確かめられなかったこと：内蔵マイクでステレオを指定したときに本当に 2ch になるか。リニア PCM の録画が写真アプリで再生できるか。全面 4:3 のフォーマットがどの機種にあるか。
`recommendedLensApertureStops` が空の機種があるか。ビットレートの目安の値。偽色の段の境目。

### iPhone で確かめること（F33〜F36）

- P23 無音（いちばん先）：タイムラプス（2 秒ごと・長さあり）、ちらつき防止 50Hz・60Hz の録画、ProRes 422・LT・Proxy・H.264 の録画、手ぶれ補正の 4 つ、リニア PCM・モノ・44.1kHz、絞りを変えた写真と録画、ピント送り中の録画、全面 4:3 の録画。マナーモードのオン・オフ。鳴ったものは提出に入れない。
- P24 フレームレート：23.98・25・29.97・48・50・59.94・100 が機種の録れるものだけ出るか。写真アプリ・Mac の情報で値が合うか。おまかせに戻すと 24・30 などに戻るか。
- P25 形式とビットレート：H.264・ProRes の種類で録れて再生できるか。ビットレートの高・低でファイルの大きさが変わるか、「残り 約 N 分」が近いか。
- P26 手ぶれ補正とちらつき防止：強さで画角と揺れが変わるか。蛍光灯・LED の下で縞が消えるか。合わせられないフレームレートで 1 行出るか。
- P27 タイムラプス：間隔と長さ、「N コマ・ビデオ m:ss・あと …」、止めたときの保存、30fps のビデオ。画面を暗くするボタンと戻し方。向きの固定（横で固定して縦に持っても横のまま）。
- P28 確認の道具：偽色と凡例、RGB の分布と白とびの印、線の色と濃さ、セーフエリアの − ＋、ピント送り（覚える・長押しで覚え直す・時間）。どれも記録に写らないか。
- P29 音：AAC・PCM・モノ・ステレオ・44.1・48 がファイルの情報で合うか。VU・PPM と基準の目印。外部マイクで入力の大きさが変わるか。
- P30 記録の情報：TC の表示（通し・時刻、録画中の赤）、ファイルの説明に TC とスレートが入るか、テイクが進むか、良いテイクがお気に入りになるか、ファイル名、保存先「ファイルアプリ」、プロキシ。
- P31 特殊なもの：伸ばしの表示、全面 4:3（記録の寸法・プレビューの点線）、絞り（対応機種）、プリセットの保存・選ぶ・並べ替え・削除、割り当てるボタン。

### 実機の不具合（2026-12-11 夜、ビルド 44〜46）

- ビルド 44：シャッター速度を変えると落ちた → 片方だけ手動の明るさを supportsExposureModeCustom で確かめてから当てる（6338f90、ビルド 45）。
- ビルド 46：起動直後（前回プロのまま閉じたとき）とプロに切り替えたときに落ちた。TestFlight の落ちた報告で、readExposure の
  temperatureAndTintValues(for:) が例外（WB の倍率が 1.0〜maxWhiteBalanceGain の外）と分かった → 倍率を範囲に収めてから直す（e478a65、ビルド 47）。
- 落ちた報告の取り出し：crashlog-request.txt に 1 行足して push すると、Actions「crashlogs」が App Store Connect から落ちた場所だけを出す
  （scripts/crashlogs.py。リポが公開なので、個人に結びつく行は出さない）。

### 横に持ったときの部品の向き（2026-12-11）

- 作り：画面の並びは縦のまま、小さな部品だけを持ち方に合わせて 0.3 秒で回す（App/Screens/RotatesWithDevice.swift。視差効果を減らす設定ではアニメーションなし）。角度は記録の向き captureAngle から、90→0°、0→時計回り 90°、180→反時計回り 90°、270→180°。向きを固定（F33）していれば固定した向き、前後同時撮影は回さない。
- 回すもの：上の丸いボタンの記号、倍率の数字（プロのレンズ名も）、左下のサムネイル、右下の前後切り替え・入れ替え・画面を暗くする、「写り」の文字、「LUT」の文字（名前が付いているときは回さない）、タイマーの数字。
- 回さないもの：記録形式・縦横比のカプセル、無音の表示、経過時間、数値の帯（プロも。横向きにすると帯からはみ出す）、知らせの文、モードの列、シート、プレビュー、構図の線。
- P32 iPhone で確かめること：背面・前面それぞれで左右どちらに倒しても記号と数字が読める向きになるか（前面の向きは資料で確かめられていない）。倒すとき 0.3 秒で回るか、視差効果を減らすとすぐ切り替わるか。向きを固定すると固定した向きのままか。ボタンの押せる範囲が変わらないか。

## F37 撮影の決まり・電池の残り・設定を最初に戻す（2026-12-11。実装した。実機での確認待ち）

作り：

- 設定：AppSettings の lockWBOnRecord・dropAction（DropAction、CaptureTypes.swift）・mirrorFront・distortionCorrection。ロック中の拡張へも CaptureContext で渡す。
  画面は SettingsScreen の ShootingRulesSection と、いちばん下の「設定を最初に戻す」。
- 色の固定：CaptureEngine.startRecording の最初（キューの上）で lockWhiteBalanceForRecording。プロは「いまの色で固定」と同じく、倍率を 1〜maxWhiteBalanceGain に収めてから
  色温度・色かぶりに直し（temperatureAndTint）、wbGains で範囲を確かめてから setWhiteBalanceModeLocked。おまかせは倍率を渡さない whiteBalanceMode = .locked（いまの値のまま固定）。
  録画が終わったら（始められなかったときも）releaseWhiteBalanceAfterRecording で、固定した値のままなら自動に戻す。DualCamera も .locked で同じ。
- コマ落ち：LUTMovieWriter.frameDropped。書き込みの受け口が詰まったコマに加えて、LUTPipeline・DualCamera（後ろのカメラ）の didDrop も数える。
  「止める」は finish(note:)（そこまで保存して、録画のアラートで理由）。「知らせて続ける」は 1 回目だけ CaptureEngine.dropNote を画面の知らせに出す。
  MovieFileOutput（ふつうのビデオ）とタイムラプスはコマ落ちを知らせる仕組みがないので対象外。
- 鏡：CaptureEngine.applyMirroring で、写真・MovieFileOutput・LUT と写りのコマ・タイムラプスの出力のつながりの automaticallyAdjustsVideoMirroring を切り、
  前のカメラのときだけ設定の値にする。LUT のプレビューは今までどおり、受け取るコマの左右から FramePresenter の反転を決める（画面はいつも鏡）。確認の表示の出力は鏡のまま。
  DualCamera は前のカメラのつながりを設定の値にする（プレビュー＝記録の合成なので小窓も同じ左右）。
- 歪み補正：AVCaptureDevice.isGeometricDistortionCorrectionSupported／isGeometricDistortionCorrectionEnabled（iOS 13 から。Apple の資料で名前を確かめた）。
  組み直しの中で lockForConfiguration して切り替える。行を出すかは CameraState.distortionCorrectionAvailable（背面の仮想・メイン・超広角・前面のどれかが対応）。
- 電池：CameraModel.setNumbers で UIDevice.isBatteryMonitoringEnabled を帯と一緒にオン・オフし、2 秒ごとに batteryLevel を読む（-1 は出さない）。
- 設定を最初に戻す：AppSettings.resetToDefaults が Key.all のうち Key.kept（初回案内・プリセット・選んだプリセット・スレート・通しのタイムコード）以外を消して、
  登録した既定を読み直して 1 つずつ当てる。LUT のファイル（LUTStore）とロック中に撮った分の控え（PhotoLibrary の pending）は別の場所なので触らない。
  CameraModel.resetSettings がライトを消し、マイクを内蔵に戻し、applyConfig で組み直す。

確かめること（iPhone で）：

- P33 シャッター音：「撮影の決まり」の 4 つをどれに変えても、写真・録画の開始と停止・録画中の静止画で音が鳴らないか（背面・前面、LUT・写りあり・なし）。
- P34 色の固定：オンで、録画を始めてから照明の色を変えても（白い電球と昼の光など）録画中の色が変わらないか。止めたら自動に戻るか。
  プロで録画中に WB の帯に固定した色温度が出るか。録画中に色温度を手で変えたら、止めてもその色のままか。オフのときは録画中も自動で変わるか。前後同時でも固定されるか。落ちないか（ビルド 46 の読み取りで落ちた件と同じ所を通る）。
- P35 前のカメラの左右：既定（オン）で撮った写真とビデオが、前のビルドと同じ左右か（いままでの左右はコードからは決まっていなかった）。
  オン・オフそれぞれで、写真・ビデオ・録画中の静止画・LUT を当てた写真とビデオ・写りを当てた写真とビデオ・日付を写し込んだ写真とビデオ（日付が読める向きで右下か）・タイムラプス・ポートレートを撮り、
  保存したものの左右が設定どおりか。プレビューはどちらでも鏡のままか。ポートレートのボケの位置が顔に合うか。ロック中の拡張でも同じか。前後同時の小窓の左右。
- P36 コマが落ちたとき：重い写り（1080p 30 で年代の写りなど）で録って、「止める」でそこまで保存されてアラートが出るか、「知らせて続ける」で録画中に 1 回だけ知らせが出て録り続けるか、「何もしない」で何も出ないか。
  軽い LUT だけの録画で、didDrop を数えるようにしたことで落ちたと出すことが増えていないか。
- P37 歪み補正：超広角（0.5 倍）でオフにすると端のゆがみが増え、写る範囲が少し広がるか。行が出ない機種があるか。
- P38 電池：数値の帯に「電池 nn%」が出て、変わっていくか。帯を消すと出ないか。
- P39 設定を最初に戻す：いろいろ変えてから戻すと、既定に戻り、カメラも背面・1 倍・写真で動き直すか。読み込んだ LUT・プリセット・スレートが残っているか。ロック中に撮った分がアプリを開いたときに入るか。
  初回案内が出直さないか。録画中は押せないか。ライト・プロ・前後同時がオンのときに押しても落ちないか。

## F38 レンズの汚れ・F39 AirPods でシャッター（2026-12-11。実装した・確かめた。実機での確認待ち）

作り：

- F38：CaptureEngine.applySmudgeDetection。フォーマットを決めたのと同じ組み直しの中（commitConfiguration の前）で、
  activeFormat.isCameraLensSmudgeDetectionSupported を確かめてから setCameraLensSmudgeDetectionEnabled(_:detectionInterval:)（1 分）を呼ぶ
  （対応しない形式で呼ぶと例外で落ちる。有効にすると組み直しが長くかかるので、単独では呼ばない。Apple の説明）。
  プリセットで決まる形式は確定のあとで分かるので、そのあとで合っていなければ 1 回だけ組み直しの中で当て直す。形式を替えると検出はオフに戻るので、組み直すたびに確かめる。
  結果は cameraLensSmudgeDetectionStatus を KVO で見て（observeSmudge）、smudged で 1 回だけ知らせ、smudgeNotDetected で知らせ直せる状態に戻す。
  設定は AppSettings.smudgeNotice → CaptureConfig.smudgeDetection。行を出すかは CameraState.smudgeDetectionAvailable（いまの形式で使えるか）。
- F39：コードは変えていない。onCameraCaptureEvent（SwiftUI）は AVCaptureEventInteraction と同じ合図を受け、iOS 26 からは AirPods の軸の押し込みもここに届く。
  ほかのボタンと分けずに hardwareShutter に回る。アプリに「音量ボタンで撮る」の切り替えは無く、止めるのはシート・ビューアを開いているときだけなので、AirPods の合図を間違って止める所はない。
  AVCaptureEventInteraction.defaultCaptureSoundDisabled は設定していない（既定 false）ので、AirPods の合図ではシステムが AirPods に撮影の音を鳴らす。event.shouldPlaySound は既定の音が切られているときだけ true なので、アプリで鳴らす必要はない。

確かめること（iPhone で）：

- P40 汚れの知らせ：レンズを指で触って汚してから 1〜2 分カメラを開いておくと、知らせが 1 回だけ出るか。拭くと次の調べで消え、また汚すとまた出るか。
  オフにすると出ないか。行が出ない機種・カメラはどれか。オンにしても写真・録画の開始と停止で音が鳴らないか。切り替えたときにプレビューが長く止まらないか。
- P41 AirPods：AirPods を着けて軸を押すと、写真が撮れるか・ビデオの録画が始まり止まるか。そのとき端末のスピーカーから音が鳴らないか（周りの人に聞こえないか）。
  AirPods の中で撮影の音が聞こえるか。設定のシートを開いているときは撮れないか。ロック中の拡張でも撮れるか。

## F40 被写体の追従（2026-12-11。実装した。実機での確認待ち）

作り（ほかのアプリの作り方の考え方だけを参考にし、コードは使っていない。Apple の資料から自分で書いた）：

- 設定は AppSettings.proTracking（"pro.tracking"、既定オフ。「設定を最初に戻す」で戻る）→ CaptureConfig.tracking（プロのときだけ）。
- CaptureEngine.applyTracking（組み直しのあと）：activeFormat.isContinuousAutoFocusTrackingSupported で使えるかを決め（CameraState.trackingAvailable）、
  追従の結果を受けるために AVCaptureMetadataOutput（QR と同じ出力）に .focusTrackedObject を足す。種類は availableMetadataObjectTypes に出たときだけ渡す
  （形式で出たり消えたりし、使えない種類を渡すと例外。受けないと追従は結果を出さない、と Apple の説明）。出なければ使えないことにする。
- タップ（focus(at:lock: false)）で isContinuousAutoFocusTrackingEnabled = true にしてから、focusPointOfInterest とピントの方式 continuousAutoFocus を当てる＝その所の物を追い始める。
  追っているあいだ（isContinuousAutoFocusTrackingSubjectAcquired を KVO。CameraState.tracking）のタップと長押しは、先に追従を切ってからいつもどおり合わせる。
  手動のピント・ピント送り・組み直し・中央に戻す（resetFocus）でも切る。被写体が変わった知らせ（subjectAreaDidChange）は、追従のあいだは見ない（中央に戻すと外れる）。
- 物の位置：AVMetadataFocusTrackedObject の bounds（メタデータの出力の座標）を、CameraModel でプレビューの層の layerRectConverted(fromMetadataOutputRect:) で画面の枠（trackedRect）にし、
  中心を captureDevicePointConverted(fromLayerPoint:) でカメラの座標にして exposeTracked(at:) で明るさを測る場所にする（手動の明るさのときは何もしない）。
- 写真の撮り方・音の経路には触れていない（ピントの方式を変えるだけ）。

Apple の資料で確かめたこと（JSON を読んだ）：AVCaptureDevice.Format.isContinuousAutoFocusTrackingSupported、AVCaptureDevice.isContinuousAutoFocusTrackingEnabled
（対応しない形式・シネマティックで true にすると NSInvalidArgumentException、ロックせずに変えると NSGenericException）、isContinuousAutoFocusTrackingSubjectAcquired（KVO できる）、
AVMetadataObject.ObjectType.focusTrackedObject・AVMetadataFocusTrackedObject。いずれも iOS 27。

確かめること（iPhone で）：

- P42 追従：プロの写真で「追従」をオンにし、動く物（人・ペット）をタップすると四隅の枠が付いてついていくか。ピントが物に合い続けるか。明るさが物に合うか。
  もう一度タップ・長押しでやめられるか。物が画面から出ると枠が消えるか。ボタンが出る機種・カメラ・倍率・形式はどれか。
- P43 追従とほかの操作：ピントを手動にすると追従がやめになり、ボタンが押せなくなるか。ピント送りのあと戻るか。前後の切り替え・モードの切り替えで枠が残らないか。
  ビデオで追従したまま録画できるか（録画中のタップ）。追従を使っても写真・録画の開始と停止で音が鳴らないか。

## F41 夜（重ね撮り）（2026-12-12。実装した。実機での確認待ち）

作り（ほかのアプリの考え方「計画 → N コマ → 位置合わせ → 重ね → 明るさ」だけを参考にし、コードは使っていない。Apple の資料から自分で書いた）：

- 設定は AppSettings.night（"camera.night"、既定オフ。「設定を最初に戻す」で戻る）→ CameraModel.nightOn（写真・ポートレート以外・ProRAW と RAW（合成なし）以外・ロック中の拡張以外）
  → CaptureConfig.night。nightOn のあいだは standardPhoto（まとめたカメラ・.photo のプリセット）で組み、プロでも 48MP にしない。lookAllowed・lutAllowed は false。
- CaptureEngine.reconfigure：写真で night のとき NightStacker.output（AVCaptureVideoDataOutput）をつなぐ。automaticallyConfiguresOutputBufferDimensions = false・
  deliversPreviewSizedOutputBuffers = false（既定のままだと画面の大きさに縮めて届くことがある、と Apple の説明）、形式は 420f（無ければ 420v）、
  手ぶれ補正は off、前のカメラの左右は applyMirroring で写真と同じ。集めていないあいだは connection.isEnabled = false（大きいコマを流し続けない）。
- captureNight：熱い（state.hot）ときは断る。コマの向きを写真と同じ recordAngle() にし（縦長のコマを待ち、向きを変えた直後の 2 コマは捨てる）、
  明るさ・色・ピントが自動なら locked にして（終わったら自動に戻す）、connection を有効にして NightStacker.start。
- NightStacker（App/Camera/NightStack.swift）：コマが届いたら自分のプールのバッファに memcpy で写し（色の情報は CVBufferPropagateAttachments）、すぐ返す。
  重ねる計算は同じキューの次の順番で行う（alwaysDiscardsLateVideoFrames = true なので、計算中に届いたコマは捨てられ、積み上がらない）。
  1 枚目＝基準：RGBAh の重ねるバッファ（元の大きさ）に「色、1」×1/12 を描き、長い辺 640 の小さい画・明るさの対数平均・Vision 用の 8bit の画を作る。
  2 枚目から：Vision の VNHomographicImageRegistrationRequest（handler＝基準、targeted＝このコマ）→ warpTransform を 16 通りの読み方（逆行列・転置・上下の向き・0〜1 の単位）で
  「基準の点 → このコマの点」に直し、自作の CIWarpKernel（nightWarp）で合わせて、中央 80% の違いの平均（nightDiff → CIAreaAverage）がいちばん小さいものを選ぶ。
  動かさない場合より 2 割以上小さければ、その読み方に固定する（以後は 1 通りだけ試す）。違いの平均が 0.12 以上か、写る所が 85% 未満のコマは使わない。
  重み：違いをぼかして（ガウス 1.5px）、lo＝違いの平均×3（0.02〜0.06）、hi＝lo×3 の間で 1 → 0。小さい画で作って元の大きさへ伸ばす。
  nightMerge で acc + (色×重み, 重み)/12 を、もう 1 枚の RGBAh に描いて入れ替える（同じバッファを読みながら書かない）。
  12 枚か 3 秒で終わり、4 枚未満なら保存しない。nightTone（重みで割る → 明るさの曲線）→ Display P3 の 8bit → CGImageDestination で HEIC（Exif の撮影日時つき）。
- 保存は CameraModel.finish（ふつうの写真と同じ）：縦横比の切り抜き（PhotoCrop）・サムネイル・撮影場所つきで写真アプリへ。写りと LUT は空なので当たらない。
- メモリ：4032×3024 のとき、重ねるバッファ 2 枚で約 195MB、写したコマ（420f）約 18MB×最大 2、小さい画は数 MB。仕上げの CGImage は約 49MB で、そのときは重ねるバッファを手放してから HEIC に書く。

Apple の資料で確かめたこと（JSON を読んだ）：VNHomographicImageRegistrationRequest・VNTranslationalImageRegistrationRequest（iOS 11〜、非推奨の印なし。
Swift の新しい TrackHomographicImageRegistrationRequest は「続けて追う」もので、基準との直接の合わせには使わなかった）、VNImageHomographicAlignmentObservation.warpTransform
（「floating の画を reference に合わせる行列」とだけあり、座標の取り方は書かれていない → 上の 16 通りで確かめる）、VNImageRequestHandler(cvPixelBuffer:options:)、
VNTargetedImageRequest(targetedCVPixelBuffer:options:completionHandler:)、AVCaptureVideoDataOutput の alwaysDiscardsLateVideoFrames・automaticallyConfiguresOutputBufferDimensions・
deliversPreviewSizedOutputBuffers・videoSettings・availableVideoPixelFormatTypes、CVBufferPropagateAttachments、CIImageAccumulator（「保留中の更新」を持つため、
カメラのバッファを長く握らないよう使わず、自分のバッファ 2 枚で入れ替える形にした）。

確かめること（iPhone で）：

- P44 無音：夜で撮るとき（押した・集めている・保存した）、音が鳴らないか。消音スイッチのオン・オフの両方、イヤホンなしで。ふつうの写真に戻して撮っても今までどおり無音か。
- P45 位置合わせ：手持ちで、明かりのある夜の街・室内の暗い所を撮る。二重の像（輪郭が 2 本）になっていないか。四隅もずれていないか。
  歩く人・車を入れたとき、ぶれた半透明の像（ゴースト）が出ないか（その所はざらついたままでよい）。縦持ち・横持ち・前のカメラ（左右の向き）も。
- P46 ざらつき：三脚か置いた状態で、同じ場面をふつうの写真（12MP）と夜で撮り比べ、暗い所のざらつき・色のまだら・細かさ・明るさを見る。
  夜のほうが柔らかすぎないか、持ち上げすぎて不自然でないか。知らせの「◯ 枚を合成しました」の数がおおむね 12 か。
- P47 メモリと熱：続けて 10 回撮って落ちないか・遅くならないか。熱くなったときに断る知らせが出るか。夜をオンにして待っているだけで熱くならないか（コマを流していないか）。
- P48 時間：押してから「動かさないでください」が消えるまでと、サムネイルが出るまでの秒数。保存の寸法（記録形式のボタン・シートの寸法と同じか）と縦横比の切り抜き。
- P49 そのほか：シャッターの 2 回目と「やめる」でやめられ、何も保存されないか。タイマー・音量ボタンで撮れるか。ProRAW を選ぶと夜が外れ、夜をオンにすると ProRAW・連写が外れるか。
  集め終わったあと、明るさ・ピントが自動に戻っているか（タップで固定していたときは固定のままか）。

### 前後同時撮影で小窓が横倒しになる（2026-12-12、ビルド 50 の実機）

- 利用者のスクリーンショット：縦に持った同時撮影で、前のカメラの小窓だけが 90 度倒れていた（頭が左）。後ろの大きい画面は正しい。
- 小窓は縦長の枠に「はみ出すぶんを切って」収めるので、頭が横を向くのは、前のカメラから横長のコマが届いた（つながりの 90 度の回転が効いていない）ときだけ。
  Apple の資料は、データ出力のつながりでは回転したコマを渡すとしているが、効かない理由は確かめられていない（推測：同時撮影の前のカメラで回転が受け付けられていない）。
- 直し：DualCamera.upright で、横長のコマが来たら合成の前に縦へ回す。後ろと鏡にした前は時計回り、鏡にしていない前は反時計回り（前のカメラは逆向きに付いているため）。回転では左右は入れ替わらない。
- 確かめること P50：縦に持った同時撮影で、小窓の顔がまっすぐか。「前のカメラを鏡のまま保存」をオン・オフの両方で、小窓と保存したビデオの顔がまっすぐで、左右が設定どおりか。
- P51（F42）：「録画中に写真を自動で撮る」を 5 秒にして 1 分録る。写真が 12 枚ほど入るか、撮るたびに音が鳴らないか、録画にコマ落ちや音の途切れが出ないか。
- P52（ビューアの拡大、2026-12-12）：撮った写真を 2 本指で広げて拡大できるか（8 倍まで）、2 回たたくで 3 倍・もう一度で戻るか、
  拡大したら細かい画像に替わってぼやけないか、等倍のときは左右にめくれて拡大中はめくれないか、文字の長押しの選択がそのまま使えるか。

## 6 回目の不具合チェック（2026-12-12）

コードを読んで見つけた不具合の直し。どれも実機では確かめていない。

1. ピント送り（F34）：送りの途中でレンズ・カメラを替えると、前のカメラ向けの送りが続き、手動のピントに対応しないカメラで落ちることがあった。
   組み直しで送りを止め、1 歩ごとに「手動のピントに対応するか」を確かめるようにした。確かめること：送りの途中でレンズを替えても落ちず、送りが止まるか。
2. 夜（F41）：コマを集めているあいだにカメラ・レンズを替えられ、別のカメラのコマが混ざり、前のカメラの明るさ・色・ピントが固定のまま残っていた。
   集めているあいだは前後とレンズの切り替えを受け付けず、戻すときは固定したそのカメラに戻すようにした。確かめること：集めている途中で前後・レンズのボタンが効かないか。
3. 夜（F41）：集めているあいだに、追従（F40）の明るさ合わせと「被写体が変わったら中央の自動に戻す」が、固定した明るさを外していた。集めているあいだは両方とも動かさない。
   確かめること：追従をオンにして夜で撮り、明るさがコマの途中で変わらないか（「◯ 枚を合成しました」の数が減らないか）。
4. タイムラプス（F33）：前のカメラで、記録の回転を書き出しの向きの情報だけで付けていたので、左右反転したコマが上下逆さで保存された。
   ほかの出力と同じく、つながりでコマを立てた向きにして受け取るようにした。確かめること：前のカメラのタイムラプスが、縦・横持ちともにまっすぐで、左右が設定どおりか。
5. 録画（F29）：「録画の準備ができていません」で始められなかったとき、外部ストレージの行き先が残り、次の LUT・タイムラプスの録画が断られた。そこでも行き先を消すようにした。
6. プリセット（F36）：絞りを変えられないレンズで絞りの入ったプリセットを選ぶと、手動のシャッター速度・ISO まで自動に戻った。絞りを変えられないレンズでは絞りを持たないようにした。
   確かめること：絞りの入ったプリセットを広角で選ぶと、シャッター速度・ISO が手動のまま入るか。
7. 中断：着信やほかのアプリのカメラで止められたとき、画面は動いているつもりのままだった。中断を受けたら止まったと伝え、夜の集めはやめ、中断が終わったらアプリがカメラを使っているときだけ動かし直す。
   確かめること：撮影中に電話がかかってきて切ったあと、プレビューが戻り、シャッターが押せるか。
8. スレート（F35）：録画中にスレートを開けて、開いているあいだ音量ボタン・カメラコントロールで録画を止められなかった。録画中はスレートのボタンを出さない。
9. ビューア：拡大したまま隣の写真へめくると、戻ったときに拡大したまま・細かい画像を持ったままだった。表示していないページは等倍に戻し、細かい画像を手放す。
   拡大したまま画像が替わったときは細かい画像を読み直す。VoiceOver の拡大・縮小（2 倍ずつ）にも対応。下の一覧の小さい写真は、見た目は 34pt のまま押せる幅を 44pt にした。
   確かめること P53：拡大して隣へめくり、戻ると等倍か。VoiceOver で写真を選び、拡大・縮小の操作で倍率が変わるか。下の一覧の小さい写真を押し損ねないか。
10. ProRAW：前のカメラ（ProRAW を使えない）で、覚えている ProRAW のせいで写り・LUT・夜が出ず、縦横比のボタンだけが出ていた。
    いまのカメラで ProRAW を使えるときだけ ProRAW として扱い、前のカメラでは HEIF と同じにした。確かめること：ProRAW を選んで前のカメラにすると、写り・縦横比が使え、背面に戻すと ProRAW に戻るか。
11. 文言：HDR の説明を記録の方式どおり HLG にした。空間ビデオの説明から製品名を外した。
12. プリセット：選んだ印が、そのあと設定を変えても残っていた。いまの設定がプリセットと同じときだけ印を出す。
13. ロック中の拡張：「録画中に写真を自動で撮る」（F42）が渡っていなかった。ほかの設定と同じく渡すようにした。確かめること：ロック画面から開いて録画し、設定どおりに写真が撮れるか。
14. アルバム：保存が重なると「しずかカメラ」のアルバムが 2 つできることがあった。作る処理を 1 つにまとめ、重なった保存はその結果を待つ。
    確かめること：アルバムを消してから連写して、アルバムが 1 つだけできるか。
15. 共有：共有のために書き出した写真・ビデオの控えが一時フォルダに残り続けた。共有のシートを閉じたら消す。

### ガラケー風のプレビューが色の砂嵐になる（2026-12-12、ビルド 54 の実機の画面）

- 見えたこと：写真のプレビューが、色のついた大きな四角で埋まり、何が映っているか分からない。保存した写真（480×600）はざらつくが形は分かる。
- 原因：プレビューとビデオでは、1 画素のざらつきを付けたあとでブロックを作っていた。ブロックの色は軽い縮小（平均を取らず近くの点を拾う）で決めるので、ノイズの色がそのままブロック全体の色になっていた。保存は JPEG の圧縮が 8×8 で平均するので起きない。
- 直したこと：プレビューとビデオは、ブロックを作ってからざらつきを付ける。保存はこれまでどおり JPEG の前に付ける。
- 実機で確かめること：ガラケー風の写真のプレビューで、ブロックが見えても形が分かるか。ビデオも同じか。保存した写真の見た目は変わっていないか。

## F43 長時間露光（2026-12-12。実装した。実機での確認待ち）

作り（ほかのカメラの機能を参考に、考え方だけ。コードは使っていない）：

- 設定は AppSettings.longExposure（"camera.longExposure"、既定オフ）と longExposureSeconds（"camera.longExposureSeconds"、1・2・4、既定 2）。「設定を最初に戻す」で戻る。
  ロック中の拡張には渡さない（夜と同じく拡張では出さない）。プリセット（F36）にも入れない（夜と同じ）。
- CameraModel.longExposureOn（夜と同じ条件で、夜がオフのとき）→ CaptureConfig.longExposure。夜と長時間露光をまとめて framePhotoOn とし、
  standardPhoto・48MP を使わない・写り／LUT を出さない・連写しない、を夜と同じに当てる。
- CaptureEngine：夜の出力（NightStacker.output）を長時間露光でもつなぐ。captureNight(plan:) で StackPlan（.night・.astro・.longExposure）を渡す。
  長時間露光では lockForNight(longShutter: true) で、自動露出のときだけ setExposureModeCustom にして、露出時間を activeVideoMinFrameDuration
  （とフォーマットの maxExposureDuration）まで延ばし、ISO を同じ割合で下げる（minISO で止める）。終わったら、手動にされていなければ自動に戻す。
- NightStacker：StackPlan で重ね方を変える。長時間露光は重み 1（nightMerge に白い重みを渡す）、明るさの持ち上げなし（maxGain 1）、
  上限 240 枚・秒数＋0.1 秒。止まっていれば位置合わせも小さい画も作らない（写したコマを重ねるバッファに足すだけ）。
  手持ちでは夜と同じ位置合わせ（Vision の射影変換と 16 通りの読み方）。違いの平均の上限は夜より広い 0.2（動く所が広いため）。
- 止まっているか：LevelMonitor（水準器）に、CMDeviceMotion の rotationRate と userAcceleration が小さい（0.01 rad/s・0.02 g 未満）時間を数える stillSeconds を足した。
  CMMotionManager はアプリに 1 つと Apple が勧めているので、水準器をモデル（CameraModel.level）に移し、水準器を出していなくても長時間露光のあいだはモーションを受ける。
  水準器を出していないときは「水平になった」の振動を鳴らさない。押す前に 0.5 秒止まっていれば位置を合わせない。

確かめること（iPhone で）：

- P54 無音：長時間露光で撮るとき（押した・集めている・保存した）、音が鳴らないか。消音スイッチのオン・オフの両方で。
- P55 写り：三脚か置いた状態で、夜の車の光・噴水や川を 2 秒で撮る。光が筋になっているか、筋が点々と途切れていないか、水がなめらかか、止まっている物がぶれていないか。
  「◯ 枚を合成しました」の数が 2 秒でおおむね 60 か（少なければ処理が追いついていない）。
- P56 手持ち：手持ちで同じ場面を撮る。止まっている物（建物）が二重になっていないか。昼の屋外で撮ると、動きが途切れて写ることを確かめる（説明どおりか）。
- P57 明るさ：撮る前と撮ったあとで明るさが変わらないか（シャッター速度を長くしても ISO を下げて同じ明るさか）。終わったあと明るさが自動に戻っているか。プロの手動の明るさで撮ると、その値のままか。
- P58 そのほか：1・4 秒の切り替え、やめる・2 回目のシャッターでやめられ何も保存されないか、夜と長時間露光を交互に選ぶと片方が外れるか、ProRAW を選ぶと外れるか、水準器を出していなくても「止まっている」が効くか（三脚で位置合わせをしない＝早く終わる）。

## F44 ベストショット（2026-12-12。実装した。実機での確認待ち）

作り（ほかのカメラの機能を参考に、考え方だけ。コードは使っていない）：

- 設定は AppSettings.bestShot（"camera.bestShot"、既定オフ）。CameraModel.bestShotOn（夜と同じ条件で、夜・長時間露光がオフのとき）→ CaptureConfig.bestShot。
  framePhotoOn（夜・長時間露光・ベストショット）で、標準の大きさ・写り／LUT なし・連写なしを夜と同じに当てる。拡張・プリセットには入れない。
- BestShotPicker（App/Camera/BestShot.swift）：自分の AVCaptureVideoDataOutput（420f・元の大きさ・手ぶれ補正 off・前のカメラの左右は applyMirroring）。
  記録の向きは connection.videoRotationAngle を recordAngle() にそろえ、向きが変わったら写したコマを捨てる（RotationCoordinator の観察から applyBestShotAngle）。
  受け取ったコマは 1/6 秒ごとに自分のプール（CVPixelBufferPoolCreatePixelBufferWithAuxAttributes の kCVPixelBufferPoolAllocationThresholdKey で最大 11 枚）に写し、
  写すついでに Y の面でラプラシアンの分散を測る。押した時刻は「最後に届いたコマの時刻」（カメラの時計どうしで比べる）。押してから 0.5 秒のコマが届いたら、
  押す前 1 秒からのコマを VNDetectFaceCaptureQualityRequest で測り（顔が無い・測れないコマは顔の点なし）、点の高いコマを Display P3 の 8bit → HEIC（NightStacker.heif）にする。
  選んでいるあいだはコマを写さない。熱いあいだは connection を止める。
- 保存は CameraModel.finish（縦横比の切り抜き・撮影場所はふつうの写真と同じ）。

Apple の資料で確かめたこと：VNDetectFaceCaptureQualityRequest（iOS 13〜。faceCaptureQuality は 0〜1 で、同じ人のコマどうしを比べる値）、
CVPixelBufferPoolCreatePixelBufferWithAuxAttributes と kCVPixelBufferPoolAllocationThresholdKey（上限を超えると kCVReturnWouldExceedAllocationThreshold）。

確かめること（iPhone で）：

- P59 無音：ベストショットで撮るとき、音が鳴らないか（消音スイッチのオン・オフ）。
- P60 選び方：人を撮って、押した瞬間にまばたきしてもらう。目を閉じていない 1 枚が保存されるか。手を振りながら押して、ぶれの少ないコマが選ばれるか。知らせの枚数がおおむね 9 か。
- P61 押す前：動いている物（走る子ども役の人・ペット）で、押す少し前の良いコマが選ばれることがあるか（押した瞬間より前の写真が保存されることがあるか）。
- P62 メモリと熱：オンにしたまま 5 分待つ・続けて 20 回撮る。落ちないか、熱くならないか、電池の減りが大きすぎないか。熱いときに理由が出るか。
- P63 向き：縦・横持ち、前のカメラ（左右の向き）で、保存した写真の向きが正しいか。持ち替えた直後に押しても横倒しの写真が出ないか。


## F49 HDR と奥行きを残す（2026-12-12。実装した。実機での確認待ち）

作り：

- App/Camera/PhotoAux.swift：CGImageSourceCopyAuxiliaryDataInfoAtIndex で補助データ（HDRGainMap・ISOGainMap・Depth・Disparity・PortraitEffectsMatte・
  SemanticSegmentation の Skin・Hair・Teeth・Glasses・Sky）を読み、CGImageDestinationAddImage のすぐあとに CGImageDestinationAddAuxiliaryDataInfo で付ける。
- 切り抜き：補助データは本体と同じ画素の向き（向きの情報を当てる前）で入っているので、本体の画素の座標の切り抜き範囲を補助データの寸法の比で縮め、行ごとに写す。
  1 画素のバイト数は CVPixelFormatDescriptionCreateWithPixelFormatType の BitsPerBlock から決める（ブロックが 1×1・面が 1 つの形式だけ。それ以外は正しく切れないので残さない）。
  寸法（Width・Height・BytesPerRow）を書き換え、メタデータ（ゲインマップの強さなど）はそのまま。
- 使う所：PhotoCrop（縦横比）、PhotoLUT（LUT）、LookPhoto（写り。残す種類は LookPhoto.auxKinds）。どれを残すかと理由は docs/02 F49 の表。
- 夜・長時間露光・ベストショット・前後同時・録画中の静止画は、コマから新しく作る画なので元の補助データが無い（対象外）。

確かめること（iPhone で）：

- P64 HDR：HDR の写真が撮れる明るい場面（空と影）で、4:3 のまま・1:1 に切り抜き・LUT を当てた・写り（本体）を当てた写真を撮る。写真アプリで 4 枚とも「HDR」で明るい所が光るか（4:3 のふつうの写真と比べる）。
  年代の写り（60年代風）とレンズの写りでは光らない（決めたとおり）こと。
- P65 位置：1:1・16:9 に切り抜いた写真で、HDR で光る所が空や照明と合っているか（ずれていると縁が光る）。前のカメラ・横持ちでも。
- P66 そのほか：ポートレートで撮ったとき、写真アプリでいままでと扱いが変わっていないか。書き直しにかかる時間がいままでと大きく変わらないか（48MP）。

## F50 音楽を止めずに録画（2026-12-12。実装した。実機での確認待ち）

作り：

- 設定は AppSettings.mixAudio（"camera.mixAudio"、既定オフ。最初に戻す・ロック中の拡張へ渡す CaptureContext.mixAudio も）。
- マイクが「内蔵（自動）」「音声なし」のとき（カメラのセッションが音声の設定をする）：AVCaptureSession.configuresApplicationAudioSessionToMixWithOthers（iOS 18）を
  CaptureConfig.mixAudio に合わせる（CaptureEngine・DualCamera）。
  https://developer.apple.com/documentation/avfoundation/avcapturesession/configuresapplicationaudiosessiontomixwithothers
- マイクを選んだとき（automaticallyConfiguresApplicationAudioSession を切って MicRouter が音声の設定をする）：カテゴリの選択肢に mixWithOthers を足す。
  セッションの設定は自動で音声の設定をするときだけのものなので、手で設定するときは同じことを選択肢でする（2 つの道で同じ動きにした）。
  https://developer.apple.com/documentation/avfaudio/avaudiosession/categoryoptions-swift.struct/mixwithothers
- 切り替えたとき（CameraModel.mixAudioChanged）：マイクを選んでいるビデオでは音声の設定をし直してから、カメラを組み直す。

確かめること（iPhone で）：

- P79 混ぜる：ミュージックで音楽を流したまま、オンで録画する。音楽が止まらないか、録画に音楽も入るか。オフに戻すと、いままでどおり止まるか。
  内蔵（自動）・内蔵（カメラ側）など選んだマイク・前後同時の 3 つで。
- P80 無音：オンのまま写真・録画の開始と終了で、音が鳴らないか（写真の撮り方は変えていないが念のため）。
- P81 そのほか：音楽を流したまま録った音の大きさ（音楽に合わせて小さくなっていないか）、ロック中の拡張でも止まらないか。

## F51 AirPods を高音質のマイクに（2026-12-12。実装した。実機での確認待ち）

作り（App/Camera/MicRouter.swift だけ）：

- AVAudioSession のカテゴリの選択肢 bluetoothHighQualityRecording（iOS 26）を使う。Apple の説明では、高音質は既定のモード（.default）でだけ求められ、
  allowBluetoothHFP と組み合わせると、高音質にできない機器では HFP になる。
  https://developer.apple.com/documentation/avfaudio/avaudiosession/categoryoptions-swift.struct/bluetoothhighqualityrecording
- 入力の一覧（prepare）は .default ＋ HFP ＋高音質で読む（高音質の機器が高音質の入力として出るように）。
  対応するかは入力の bluetoothMicrophoneExtension の highQualityRecording.isSupported で見る。
- 高音質に対応する Bluetooth のマイクを選んだときだけ、.default ＋ HFP ＋高音質で設定する。それ以外（内蔵の画面側・カメラ側、USB、有線、高音質にできない Bluetooth）は
  いままでどおり .videoRecording ＋ HFP（音楽を止めずに録画 F50 なら mixWithOthers も）。
- 高音質にすると同じ機器でも入力の uid が変わるかは資料に無い。変わっていたら、同じ名前の高音質の入力を使う。前に HFP の uid で選んでいた AirPods は、
  見つからずに内蔵に戻ることがある（知らせが出る。選び直せばよい）。
- 使わなかったもの：AVCaptureSession.configuresApplicationAudioSessionForBluetoothHighQualityRecording（iOS 26）。カメラが音声の設定をする「内蔵（自動）」のときに
  AirPods を選べるようにするものだが、「内蔵（自動）」の意味（内蔵マイク）が変わるので使わない。マイクを選んだときはアプリが音声の設定をするので、この設定は効かない。
  https://developer.apple.com/documentation/avfoundation/avcapturesession/configuresapplicationaudiosessionforbluetoothhighqualityrecording
- Apple は高音質の録音中に着信音で止まらないよう setPrefersNoInterruptionsFromSystemAlerts を勧めているが、着信に気づけなくなるので入れていない。

確かめること（iPhone で）：

- P82 一覧：高音質に対応する AirPods をつなぐと「Bluetooth（高音質）：名前」が出るか。対応しないイヤホンは「Bluetooth：名前」か。
- P83 音：AirPods（高音質）で録った音が、前のビルド（通話用の音質）よりこもっていないか。録画が始められるか、映像と音がずれていないか。
- P84 無音：AirPods を選んだまま写真・録画の開始と終了で、端末からも AirPods からも音が鳴らないか。
- P85 外す：録画していないときに AirPods を外すと内蔵に戻って知らせが出るか。前のビルドで AirPods を選んでいた人が、このビルドで内蔵に戻ったら知らせが出るか。

## F52 風の音を減らす（2026-12-12。実装した。実機での確認待ち）

作り：

- 設定は AppSettings.windNoise（"camera.windNoise"、既定オン。最初に戻す・CaptureContext.windNoise も）。
- AVCaptureDeviceInput.isWindNoiseRemovalSupported を見て、対応するときだけ isWindNoiseRemovalEnabled を設定する（iOS 18）。
  https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/iswindnoiseremovalenabled
  資料には説明文が無く、どの録り方で対応するか（1ch の録音で対応するか）は書かれていない。対応しなければ何もしない。
- 内蔵マイクだけ：CaptureConfig.windNoise を「設定がオン かつ 内蔵マイク（MicRouter.isBuiltIn：内蔵（自動）・画面側・カメラ側）」にする。
- CaptureEngine：マイクをつないだ直後（組み直しのときと、許可が出たあとの refreshAudio）に当てる。
  DualCamera：start とマイクのつなぎ直しで当て、設定を変えたときは動いたまま当てる（setWindNoise）。

確かめること（iPhone で）：

- P86 効くか：外で風のあるときに、オンとオフで録り比べる。オンでボコボコという音が減るか、声が不自然になっていないか。前後同時・LUT を当てた録画でも。
- P87 対応：この機種で効いているかはアプリの画面に出ない。オンとオフで音が変わらなければ、対応していない（または 1ch の録音では効かない）と見て、docs/03 に書く。
- P88 無音：オン・オフどちらでも、録画の開始と終了で音が鳴らないか。

## F53 JAN などのバーコード（2026-12-12。実装した。実機での確認待ち）

作り：

- App/Camera/CodeReading.swift：CodeKind（読む種類と AVMetadataObject.ObjectType の対応）、ReadCode（種類と中身。見出し・開ける URL）、CodeBanner（いままでの QRBanner を移して種類に合わせた）。
- CaptureEngine：metadataObjectTypes に CodeKind.objectTypes のうち availableMetadataObjectTypes にあるものを渡す（追従 F40 の focusTrackedObject はいままでどおり足す）。
  読み取りは AVMetadataMachineReadableCodeObject の最初の 1 つ（中身が空のものは使わない）。
- CameraModel：qrText を readCode に置き換え。見えなくなって 1.5 秒で消す決まりはいままでどおり。
- 種類は Apple の資料で確かめた（どれも iOS 7〜8 から、非推奨でない）：https://developer.apple.com/documentation/avfoundation/avmetadataobject/objecttype
- UPC-A は EAN-13（先頭に 0 を付けた 13 桁）として返る（AVFoundation の決まり）。

確かめること（iPhone で）：

- P89 読む：お菓子などの JAN（13 桁）、本の裏の ISBN と値段のバーコード、宅配の伝票（Code 128 など）を読めるか。読めた数字が印刷の数字と同じか。
- P90 QR：いままでどおり QR が 1 秒ほどで読め、Web サイトは「開く」が出るか。JAN では「開く」が出ないか。
- P91 そのほか：バーコードが写っているあいだバナーが点滅しないか。撮った写真・シャッターの音（無音）・プレビューのなめらかさが変わらないか（読む種類が増えたので重さを見る）。

## F54 海外モデルの正式な消音（2026-12-12。実装した。実機での確認待ち）

作り：

- App/Camera/ShutterSuppression.swift：ShutterSound.requestOfficialSuppression。AVCapturePhotoOutput.isShutterSoundSuppressionSupported が true のときだけ、
  AVCapturePhotoSettings.isShutterSoundSuppressionEnabled = true（どちらも iOS 18）。対応しない出力で true にすると capturePhoto が例外で止まる（Apple の説明）ので、必ず見てから付ける。
  https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isshuttersoundsuppressionsupported
  https://developer.apple.com/documentation/avfoundation/avcapturephotosettings/isshuttersoundsuppressionenabled
- 付ける所：写真を撮る 3 か所の capturePhoto の直前（ふつうの写真・連写など／ブラケット／プロの試験）。どの撮り方でも同じ。
- いままでの方式（willCapturePhotoFor で AudioServicesDisposeSystemSoundID(1108)）は消さずに続ける。重ねてよいと判断した理由：
  正式な指定は撮影の設定（1 回ごと）の 1 項目で、Apple の説明にあるのは組み込みのシャッター音を消すことだけ（ほかへの影響は書かれていない）。
  音の破棄はシステム音の取り扱いで、撮影の設定とは別の所に働く。日本のモデルは Supported が false なので指定が付かず、Phase 0 で確かめた道のまま。
- Live Photos はいままでどおり出さない（Phase 0 で音の破棄が効かなかったため。正式な消音で鳴らないかは海外モデルでしか確かめられない）。

確かめること（iPhone で）：

- P92 日本のモデル：いままでと同じく、写真・48MP・ProRAW・連写・ブラケットで音が鳴らないか（何も変わっていないこと）。
- P93 海外のモデル（手に入るとき）：同じ撮り方で音が鳴らないか。消音スイッチのオン・オフの両方で。

## F45 パノラマ（2026-12-12。実装した。実機での確認待ち）

作り（ほかのカメラの機能を参考に、考え方だけ。コードは使っていない）：

- 設定は AppSettings.panorama（"camera.panorama"、既定オフ。写真のモードの中の種類で、ポートレートと同時にはオンにならない）。
  CameraModel.panoramaOn（写真・ポートレート以外・ロック中の拡張以外）→ CaptureConfig.panorama。framePhotoOn に入れて、写り・LUT・連写・48MP・ProRAW を使わない。
  プロは出さない（proAllowedMode）。縦横比のボタンとタイマーは出さず、保存は 4:3 の扱い（切り抜かない）。
- PanoramaStitcher（App/Camera/Panorama.swift）：自分の AVCaptureVideoDataOutput（420f・元の大きさ・手ぶれ補正 off）。撮っているあいだだけ connection を有効にする。
  startPanorama：記録の向きが縦（90・270 度）でなければ断る。lockForNight で明るさ・色・ピントを固定し、終わったら戻す。
  コマ：縦長のコマを高さ 1920 の BGRA（Display P3）と高さ 360 の小さい画（sRGB）に描いてから返す。小さい画を明るさだけの画にして 3 段（元・1/2・1/4）に縮め、
  手本（最後に貼ったコマ）とのずれを自前で測る：いちばん粗い段で横は幅の 6 割・縦は 1 割まで全部試し（明るさの差の平均。見当＝前のずれ＋前の動きから離れるほど
  少し不利にする）、細かい段へ ±2 画素ずつ詰め、最後に左右・上下の差に放物線を当てて 1 画素より細かくする。差の平均が 24（0〜255）を超えたら位置が合わなかったと数える。
  （2026-12-12 に作り直した。以前は 1 つ前のコマとのずれを Vision で測り、向きを 8 通りから推測していた。上下の向きを逆に決めてしまうと帯が上下に段々にずれ、
  1 コマごとの丸めの誤差も積み重なって、つなぎ目がぐちゃぐちゃになった（利用者の報告）。）
  ずれから位置を出し、前に置いた右端より作業の幅の 1 割以上進んだら、コマの中央の縦の線までを、前に置いた右端の 48 画素手前から置き（その 48 画素は前の画と直線で混ぜる）、
  そのコマを次の手本にする。貼らないまま手本から小さい画の幅の 35% 以上離れたら、手本だけを今のコマに替える。
  置く場所はメモリ上の BGRA（幅の上限 10000 × 高さ 1920＋上下の余白 1 割ずつ）。2026-12-12 の点検（C9）から、最初は 1 コマ分だけ取り、2000 画素ずつ広げる。
  最後のコマの右半分を置いてから、どのコマも写っている行で切り抜き、置き場をそのまま読む画像（写しを作らない）→ HEIC（NightStacker.heif）にする。
- 画面（2026-12-12 に作り直した。ほかのカメラの考え方だけ参考、絵とコードは自前）：プレビューの真ん中に細長い帯（幅は画面の 72%、高さ 64pt、角 6、白 50% の細い縁、黒 35% の地）。
  撮っているあいだ、帯の左からここまでつないだ画（PanoramaStatus.preview。パノラマのキューで高さ 120 に縮めて作る。1 秒に 6 回まで）を帯の高さで並べ、まだの所は空ける。
  真ん中の横線が始めた高さ。矢印（arrowtriangle.right.fill）はつないだ所の右端にあり、上下のずれ（PanoramaStatus.drift。終える余白を 1 とした -1〜1）だけ上下する。
  ずれが 0.35 を超えると矢印を注意の色に。矢印は動きを付けずに置くだけ。帯の下に動かし方か注意の文（2 行まで）。撮る前は空の帯と左端の矢印、「シャッターを押して、右へ動かしてください」。
  VoiceOver は「パノラマ」と進み具合（%）と注意の 1 つ。「やめる」は前と同じ下の列（モードの列の代わり）。撮り方と無音の経路は変えていない。
- 注意：1 コマで作業の幅の 1/4 より大きく動いた（速すぎる）、前に置いた所より 1/8 以上左へ戻った（逆向き）、上下に余白の半分を超えた（上下にずれ）。
  終える：上下に余白を超えた・前に置いた所がこのコマの左端より左（間を埋めるコマが無い）・位置が 8 回続けて合わない・幅の上限。

確かめること（iPhone で）：

- P67 無音：パノラマを撮るとき（押した・動かしている・終えた・保存した）、音が鳴らないか（消音スイッチのオン・オフ）。
- P68 つなぎ目：建物の並ぶ景色を、ゆっくり右へ動かして 180 度ほど撮る。つなぎ目で線がずれていないか、明るさの段が出ていないか、二重になっていないか。保存の寸法が知らせと同じか。
- P207 作り直したつなぎ方（2026-12-12）：手で持って少し上下に揺れながら撮っても、横の線（建物の階・水平線）が段々にならないか。空や白い壁が多い場面で止まらないか。
  動かしている間にプレビューがかくつかないか（照らし合わせはいまのところ 1 コマに数ミリ秒の見込み。実機では測っていない）。
- P69 注意：速く動かす・上下に揺らす・左へ動かす。注意の文が出て、矢印の色が変わるか。上下に大きく動かすと、そこで終えて保存されるか（理由が出るか）。
- P70 そのほか：横持ちで押すと断られるか。押してすぐ押すと「短すぎます」になるか。「やめる」で何も保存されないか。0.5 倍・2 倍でも撮れるか。空・白い壁でどうなるか。
  幅の上限（10000）まで動かすと自動で終えるか、落ちないか（メモリ）。
- P224 帯の目安（2026-12-12）：パノラマを選ぶとプレビューの真ん中に空の帯と左端の矢印が出るか。撮り始めると、帯の左からつないだ画が伸びていくか（かくつかないか）。
  わざと上下に動かすと矢印が上下に付いて動き、大きくずれると注意の色になるか。注意の文が帯の下に出て、2 行に収まるか。VoiceOver で「パノラマ」と % が読まれるか。いままでどおり音が鳴らないか。

## F46 星空（夜の延長）（2026-12-12。実装した。実機での確認待ち）

作り：

- CameraModel.takePhoto：夜のとき、LevelMonitor.stillSeconds が 1 秒以上なら StackPlan.astro(seconds: 15)、そうでなければ .night。
  夜のあいだも端末が止まっているかを見る（motionWanted）。StackProgress に始まりと終わりの時刻を入れ、nightRow で「三脚を検出：15 秒」と Text(timerInterval:) の残り、
  ProgressView(timerInterval:) を出す。
- NightStacker：.astro は上限 300 枚・15 秒・持ち上げ最大 8 倍。ほかは夜と同じ（位置合わせ・動いた所の重み・重ねるバッファ 2 枚の入れ替え）。設定は増やしていない。

確かめること（iPhone で）：

- P71 三脚の判定：三脚か机に置いて夜で押すと「三脚を検出：15 秒」が出て残りが減っていくか。手持ちでは出ずに、いままでの夜（約 3 秒）になるか。
- P72 写り：三脚で夜空・暗い街を撮り、いままでの夜（手持ち）より暗い所のざらつきが減っているか、持ち上げすぎて不自然でないか、星が二重・筋になっていないか。
  知らせの枚数（15 秒で何枚使えたか）を記録する。
- P73 熱とメモリ：続けて 5 回撮って落ちないか、熱くならないか。途中で「やめる」・2 回目のシャッターでやめられ、何も保存されないか。無音（P44 と同じ）。

## F47 構図のアドバイス（2026-12-12。実装した。実機での確認待ち）

作り（ほかのカメラの機能を参考に、考え方だけ。コードは使っていない。AI のサービスは使わない）：

- 設定は AppSettings.compositionCoach（"settings.compositionCoach"、既定オフ。「設定を最初に戻す」で戻る。拡張には渡さない）。GuideSettingsScreen（S-12）のいちばん上の線の切り替えの下に行を足した。
- CameraModel.coachWanted（写真・パノラマ以外・拡張以外）→ CaptureConfig.coach。CaptureEngine が CompositionCoach.output（AVCaptureVideoDataOutput、
  deliversPreviewSizedOutputBuffers = true・420f・縦持ちの 90 度）をつなぐ。持ち方の向きは recordAngle から CGImagePropertyOrientation（0 度 → left・180 → right・270 → down）にして Vision に渡す。
- CompositionCoach（App/Camera/CompositionCoach.swift）：0.5 秒に 1 回、熱の状態が serious 未満のときだけ、VNGenerateAttentionBasedSaliencyImageRequest（salientObjects のいちばん大きい枠と数）と
  VNDetectFaceRectanglesRequest を 1 回の perform で求め、メインスレッドへ渡す。
- CameraModel.coachAdvice（傾き → 頭の上 → 端 → 三分割）で 1 つ選ぶ。傾きは水準器（LevelMonitor.angle。正が右）。水準器を出していなくても、アドバイスのあいだはモーションを受ける。
  2 回続けて同じ助言で、出していなければ出す。3 秒で消す。場面が変わったらすぐ消す。12 秒は同じ助言を出し直さない。撮影中などは消す。
- 画面：CameraScreen の上の帯（知らせと同じ形の小さな札）に 1 つ。知らせを出しているあいだは出さない。薄くなって消える（視差効果を減らす設定ではすぐ消える）。

Apple の資料で確かめたこと：VNGenerateAttentionBasedSaliencyImageRequest（iOS 13〜。VNSaliencyImageObservation.salientObjects は正規化した枠）、
VNDetectFaceRectanglesRequest、AVCaptureVideoDataOutput.deliversPreviewSizedOutputBuffers、ProcessInfo.thermalState。

確かめること（iPhone で）：

- P74 傾き：オンにして、端末を少し（3 度ほど）右・左に傾けると、正しい向きの助言が出るか。水平に戻すと消えるか。水準器をオフにしていても出るか。15 度ほど傾けると出ないか。
- P75 人：人を画面の上の端ぎりぎりに入れると「頭の上が詰まっています」が出るか。横持ちでも正しく出るか（向きの読み違いがないか）。
- P76 物：机の上のカップを画面の左右の端にかけると「端が切れています」、中央と三分割の線のあいだに置くと「三分割の線に寄せると…」が出るか。中央・三分割の線の上では出ないか。
- P77 うるささ：同じ場面で待っていて、同じ助言が何度も出ないか（12 秒あける）、2 つ同時に出ないか、撮る・タイマー・夜・パノラマのあいだに出ないか。
- P78 重さ：オンにして 5 分使って、熱くならないか、プレビューが遅れないか、シャッターの反応が変わらないか。


## F48 写真でも前後同時（2026-12-12。実装した。実機での確認待ち）

作り（利用者の決定 2026-12-12。docs/02 F16 の「写真（F48）」）：

- 設定は AppSettings.dualPhoto（"camera.dualPhoto"、既定オフ。「設定を最初に戻す」で戻る。拡張には渡さない）。ビデオの dual とは別に覚える。
- CameraModel.dualAvailable：写真ではポートレート・パノラマ・ロック中の拡張以外。wantsDual は写真なら dualPhoto、ビデオなら dual。
  toggleDual で写真の同時をオンにすると、ProRAW・RAW（合成なし）・連写・ブラケット・夜・長時間露光・ベストショットを外す。夜の選択（nightChoice）も同時のあいだは出さない。
- 同時のまま写真とビデオを行き来すると、syncBackend → startDual → DualCamera.start(photo:) が後ろのカメラの形式だけ当て直す（セッションは止めない）。写真ではマイクをつながない。
- DualCamera.fitBackFormat：写真は photoFormats（isMultiCamSupported・8bit の 4:2:0・30fps・1200 万画素まで）を、縦長 3:4 に切り抜いたあとの大きさの大きい順に当て、
  hardwareCost が 1 以下になった形式で止める（https://developer.apple.com/documentation/avfoundation/avcapturemulticamsession/hardwarecost ）。
  ビデオは今までどおり 1080p だけ。後ろの出力は写真では 420f（BGRA の半分ほどの行き来）、ビデオは BGRA。
  後ろの出力は automaticallyConfiguresOutputBufferDimensions = false・deliversPreviewSizedOutputBuffers = false（形式の大きさのまま受け取る。夜と同じ）。
- プレビュー：photoComposite を画面の大きさに縮めた土台（presenter.fillScale）で毎コマ作る。土台は後ろのコマの中央 3:4、小窓は aspectArea（AspectMask と同じ中央の枠）の角に、
  枠に対する比率で置く（compose に area を足した。ビデオは area なしで今までどおり）。画面の PiPHandle も同じ枠で置く。
- シャッター：takePhoto → takeDualPhoto → DualCamera.snapshotPhoto。最後に届いた 2 つのコマを元の大きさで合成し直し、写り（本体）→ LUT → 日付（枠の右下）を当て、
  縦横比の枠で切り抜いて HEIF（CIContext.heifRepresentation）。CapturedPhoto.finished なので finish では写り・LUT・切り抜きをしない（撮影場所は付く）。
- 記録形式のボタンは CameraState.formatLabel の写真で dual のとき「HEIF nMP 同時」（土台の画素数）。

確かめること（iPhone で）：

- P95 無音：写真で「同時」をオンにして、オン・オフ・シャッター・入れ替え・小窓を動かすで音が鳴らないか。
- P96 大きさ：記録形式のボタンの画素数（例「HEIF 8MP 同時」）と、保存した写真の寸法が合うか（4:3・4:5・1:1・16:9 それぞれ）。機種ごとの値を記録する。
- P97 小窓：縦横比を 1:1・16:9 にして小窓を 4 つの角に動かし、画面の枠の中の位置と、保存した写真の小窓の位置が同じか。前後を入れ替えて撮っても同じか。
- P98 写り：写り（本体）・日付・LUT（プロ）が保存した写真に入っているか。日付が切り抜いた写真の右下にあるか。
- P99 行き来：同時のまま写真とビデオを行き来して、ビデオは今までどおり 1080p で録れ、写真に戻ると大きい形式に戻るか。ポートレート・パノラマへ移ると同時が切れ、戻ると戻るか。
- P100 重さ：同時の写真のプレビューが遅れないか、続けて 10 枚撮って落ちないか、熱くならないか。

## F55 後ろのレンズ全部で同時（2026-12-12。実装した。実機での確認待ち。実機で無音を確かめるまで提出に入れない）

作り：

- 設定は AppSettings.allLenses（"camera.allLenses"、既定オフ。「設定を最初に戻す」で戻る。拡張には渡さない）。記録形式のシートの撮り方の 1 つで、ほかの撮り方（連写・長時間露光・ベストショット・夜・ProRAW・Bayer RAW・写真の同時）とは選ぶときに片方を外す。
- CameraModel.allLensesWanted（写真・背面・おまかせ・ポートレート／パノラマ／同時／ProRAW／コマから作る撮り方／拡張以外）→ CaptureConfig.allLenses と standardPhoto（まとめたカメラを機種の標準の大きさ・写真のプリセットで使う）。
- CaptureEngine.reconfigure：フォーマットを確定したあとで AVCapturePhotoOutput.isVirtualDeviceConstituentPhotoDeliverySupported を読み、変わるときだけ isVirtualDeviceConstituentPhotoDeliveryEnabled を当てる（組み直しが長くかかる。Apple の説明）。
  https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isvirtualdeviceconstituentphotodeliveryenabled
  出せない構成なら、その後は選べなくし（CameraState.allLensesAvailable = false）、画面が 1 枚に戻して知らせる。
- captureAllLenses：AVCapturePhotoSettings.virtualDeviceConstituentPhotoDeliveryEnabledDevices にまとめたカメラの constituentDevices を全部渡す（iOS 13）。
  https://developer.apple.com/documentation/avfoundation/avcapturephotosettings/virtualdeviceconstituentphotodeliveryenableddevices
  受け取りはブラケットと同じ BracketProcessor（1 回の撮影で何枚も届く。willCapturePhotoFor で ShutterSound.suppress、F54 の正式な消音の指定も同じ）。
  届いた 1 枚ごとに finish（写り・縦横比・撮影場所・保存）。仕上げ中の数はレンズの数だけ増やし、届かなかった分を戻す。
- 記録形式のボタンは「HEIF 全レンズ」。

確かめること（iPhone で）：

- P101 無音：全レンズで撮るとき、音が鳴らないか（消音スイッチのオン・オフ、音量 0% と 50%）。1 回のシャッターでレンズの数だけ合図が出るのか（振動・暗くなる）も見る。
- P102 枚数と中身：1 回押すと、レンズの数（17 Pro Max なら 3 枚）の写真がアルバムに入るか。それぞれの画角（超広角・広角・望遠）と寸法を記録する。倍率を 0.5・1・5 倍にしたときに中身が変わるかも記録する。
- P103 そのほか：縦横比 1:1・写り（本体）が 3 枚とも当たるか。続けて押すと、仕上げ中はシャッターが薄くなり、落ちないか。前面・プロ・ProRAW にすると撮り方の「全レンズ」が出ない（または外れる）か。

## F57 連写を速く・超広角の顔のゆがみ補正（2026-12-12。実装した。実機での確認待ち。実機で無音を確かめるまで提出に入れない）

作り：

- 連写を速く：CaptureConfig.fastBurst（設定の連写がオン・写真・ポートレート／コマから作る撮り方／写真の同時以外）。CaptureEngine.reconfigure でフォーマットを確定したあとに、
  AVCapturePhotoOutput.isResponsiveCaptureEnabled（対応するときだけ）→ それが有効なら isFastCapturePrioritizationEnabled（対応するときだけ）の順に、変わるときだけ当てる（iOS 17）。
  https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isresponsivecaptureenabled
  https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/isfastcaptureprioritizationenabled
  連写を選んでいないときは両方オフ（今までの撮り方を変えない。無音の確認の範囲を連写だけにするため）。CameraState.fastBurst に両方有効かを出す。
- シャッターの準備：CameraModel が AVCapturePhotoOutputReadinessCoordinator（iOS 17）を写真の出力から 1 つ作り、delegate（ReadinessWatcher、メインキューで呼ばれる）で photoReadiness を持つ。
  写真モードで写真の出力を使う撮り方（コマから作る撮り方・前後同時以外）のときだけ、notReadyMomentarily・notReadyWaitingForCapture・notReadyWaitingForProcessing のあいだ shutterEnabled を false にする（連写のループもこれを見る）。sessionNotRunning は cam.running で見ているので止めない。
  startTrackingCaptureRequest は使わない（capturePhoto はセッションのキューで呼ぶので、メインスレッドでの登録と順が合わない）。仕上げ中の数の上限（maxInFlight 3）は今までどおり。
  https://developer.apple.com/documentation/avfoundation/avcapturephotooutputreadinesscoordinator
- 顔のゆがみ補正：AppSettings.contentAwareDistortion（"settings.contentAwareDistortion"、既定オン、「設定を最初に戻す」で戻る。拡張へは渡さない＝拡張では既定のオン）。
  reconfigure で isContentAwareDistortionCorrectionSupported のときだけ isContentAwareDistortionCorrectionEnabled を当てる（iOS 14.1。組み直しが長くかかり、カメラやフォーマットが変わると false に戻ることがあるので、確定のあとで毎回当て直す）。
  https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/iscontentawaredistortioncorrectionenabled
  1 枚ごとに capturePhoto で AVCapturePhotoSettings.isAutoContentAwareDistortionCorrectionEnabled = true（出力で有効なとき・RAW 以外。既定 false、少し遅くなる）。ブラケット・全レンズには付けない。
  https://developer.apple.com/documentation/avfoundation/avcapturephotosettings/isautocontentawaredistortioncorrectionenabled
  設定の行は、対応する構成を一度でも見たら出す（CameraState.contentAwareAvailable）。
- 無音：どれも capturePhoto の同じ流れ（willCapturePhotoFor で ShutterSound.suppress、F54 の正式な消音の指定）。responsive capture では撮影と仕上げが重なるので、Phase 0（T7c）で見た「1 枚ずつ順」とは違う重なり方になる。

確かめること（iPhone で）：

- P104 無音（連写）：連写を選んで 3 秒・10 秒押し続けたとき、1 枚も音が鳴らないか（消音スイッチのオン・オフ、音量 0% と 50%）。連写をオフにした 1 枚も鳴らないか。
- P105 速さ：F57 より前のビルドと比べて、10 秒の連写で撮れた枚数（終わりに出る「〇 枚撮りました」）が増えたか。押し続けている途中でシャッターが薄くなる／戻るのが分かるか。落ちないか。
- P106 顔のゆがみ補正：0.5 倍で人の顔を画面の端に置いて、オン・オフで撮り比べる。オンのほうが顔の形が自然か、写る範囲が変わるか。オンのときに音が鳴らないか。設定の行が出る機種・出ない機種を記録する。

## F58 録画の一時停止・再開（2026-12-12。実装した。実機での確認待ち）

作り：

- CaptureEngine.startRecording（MovieFileOutput の道）で、ふつうのビデオ（VideoKind.normal）だけ CameraState.recordPausable を true にする（録画が始まった通知のとき）。
- setRecordingPaused(_:)：セッションのキューで AVCaptureFileOutput.pauseRecording()／resumeRecording()（iOS 18）。isRecordingPaused を見て二重に呼ばない。
  https://developer.apple.com/documentation/avfoundation/avcapturefileoutput/pauserecording()
  https://developer.apple.com/documentation/avfoundation/avcapturefileoutput/resumerecording()
- 本当に止まった・戻ったかは MovieRecorder の fileOutput(_:didPauseRecordingTo:from:)／didResumeRecordingTo（iOS 18）で CameraState.recordingPaused に出す。録画が止まると呼ばれないことがある（Apple の説明）ので、終わりの通知で recordPausable・recordingPaused を false に戻す。
  https://developer.apple.com/documentation/avfoundation/avcapturefileoutputrecordingdelegate/fileoutput(_:didpauserecordingto:from:)
- CameraModel：recordingPaused が true になった時刻を recordPausedAt に持ち、false に戻ったら止めていた長さだけ recordStart を後ろへずらす。経過時間（ElapsedTime）・通しのタイムコード・録った長さ（takeSeconds。通しのタイムコードに足す）は止めていたあいだを数えない。録画中の自動の写真は止めているあいだ飛ばす。
- 画面：録画のボタンに overlay で右に PauseButton（録画のボタンは真ん中のまま）。前後同時（DualCamera）・LUT／写り／シネマティックの録画（LUTMovieWriter）・タイムラプスでは recordPausable が false なので出ない。
  AVAssetWriter の録画は、止めていたあいだの時刻をずらしてコマを書く作りが要るので今回は入れない。
- 無音：MovieFileOutput の止める・戻すは録画の開始・終了と同じく音を鳴らさない作りのはずだが未確認。

確かめること（iPhone で）：

- P107 無音：録画中に一時停止・再開を 3 回くり返したとき、音が鳴らないか（消音スイッチのオン・オフ、音量 50%）。
- P108 ファイル：止めて 5 秒待って再開、を 2 回して止めた 1 本が、写真アプリで止めていたあいだを飛ばした 1 本になっているか。音と絵がずれないか。経過時間の表示と、写真アプリの長さが合うか。4K 60・HDR・ProRes（プロ）・外部ストレージでも同じか。
- P109 出し分け：スロー・空間ビデオ・シネマティック・タイムラプス・LUT・写り・前後同時の録画中に一時停止のボタンが出ないか。一時停止のまま録画を止めて保存できるか。止めているあいだに録画中の自動の写真が撮られないか。

## F59 暗い所のビデオ（2026-12-12。実装した。実機での確認待ち）

作り：

- 設定は AppSettings.lowLightVideoNR（"settings.lowLightVideoNR"、既定オン）と autoVideoFrameRate（"settings.autoVideoFrameRate"、既定オフ）。どちらも「設定を最初に戻す」で戻る。拡張へは渡さない。
  CaptureConfig.lowLightNR・autoFrameRate（プロのあいだは false）。
- CaptureEngine.applyLowLightVideo（reconfigure の終わり近く、フォーマット・手ぶれ補正・フレームレートを決めたあと）：
  - フレームレートの自動：MovieFileOutput で録るふつうのビデオ（lut.videoOutput をつないでいない）・30 か 60fps・おまかせ・Format.isAutoVideoFrameRateSupported のときだけ AVCaptureDevice.isAutoVideoFrameRateEnabled を true（iOS 18）。それ以外は false に戻す。
    https://developer.apple.com/documentation/avfoundation/avcapturedevice/isautovideoframerateenabled
    有効なまま activeVideoMin/MaxFrameDuration を当てると例外になるので、setActiveFormat と DualCamera（同じ AVCaptureDevice を使う）で、間隔を当てる前に false にする。フォーマットを変えると false に戻る（Apple の説明）ので毎回当て直す。
  - ノイズ低減：MovieFileOutput の映像の接続で AVCaptureConnection.automaticallyEnablesLowLightVideoNoiseReduction を設定の値に（既定 true は MovieFileOutput の接続の既定と同じ）。オフのときは自動を外してから isLowLightVideoNoiseReductionEnabled = false（自動のまま当てると例外）。iOS 27。
    https://developer.apple.com/documentation/avfoundation/avcaptureconnection/automaticallyenableslowlightvideonoisereduction
    https://developer.apple.com/documentation/avfoundation/avcaptureconnection/islowlightvideonoisereductionenabled
    対応（isLowLightVideoNoiseReductionSupported）はフォーマット・手ぶれ補正・フレームレートの自動・最大のフレームレートで変わるので、フレームレートの自動を当てたあとで読む。
  - 設定の行は、対応する構成を一度でも見たら出す（CameraState.lowLightNRAvailable・autoFrameRateAvailable）。
- AVAssetWriter で書く録画（LUT・写り・シネマティック・前後同時）は対象外（ノイズ低減は MovieFileOutput の接続の機能。フレームレートの自動は書く側がコマの間隔を一定と見ている作りがあるため入れない）。

確かめること（iPhone で）：

- P110 ノイズ低減：暗い部屋で 4K 30 のビデオをオン・オフで録り比べ、ノイズの違いが分かるか。オンで録ったときに落ちない・熱くなりすぎないか。設定の行が出る機種を記録する。
- P111 フレームレートの自動：オンにして暗い部屋で 4K 30・1080p 60 を録り、写真アプリの情報（または書き出したファイル）でフレームレートが下がっているか、明るい所では元の値か。オンのまま 24fps・120fps・プロ・前後同時に切り替えても落ちないか（例外にならないか）。
- P112 切り替え：フレームレートの自動をオンにしたまま、写真・夜・長時間露光・プロのシャッター速度を手動にして撮っても落ちないか。

## F60 ProRes を本体に（2026-12-12。実装した。実機での確認待ち）

作り：

- CaptureEngine.applyProVideoStorage（startRecording の MovieFileOutput の道で、録り始める直前。セッションのキュー）：記録の形式が ProRes（state.pro.codec == .prores。Apple Log も ProRes）で外部ストレージでないとき、
  AVCaptureMovieFileOutput.isProVideoStorageSupported が true なら usesProVideoStorage = true（iOS 27。対応しないときに true にすると例外）。それ以外は false。変わるときだけ begin/commitConfiguration で当てる。
  https://developer.apple.com/documentation/avfoundation/avcapturemoviefileoutput/usesprovideostorage
  https://developer.apple.com/documentation/avfoundation/avcapturemoviefileoutput/isprovideostoragesupported
- AVProVideoStorage.shared（対応しなければ nil）の busyReasons が空でないあいだは録り始めが失敗する（Apple の説明）ので、録らずに理由を出す。
  https://developer.apple.com/documentation/avfoundation/avprovideostorage/busyreasons
- 録り終えて写真アプリに入れたあと（CameraModel.recordingFinished の終わり）、この録画で領域を使っていたら replenishCapacity(completionHandler:) で設定アプリで決めた大きさに戻す（できる範囲。失敗したら知らせる）。
  https://developer.apple.com/documentation/avfoundation/avprovideostorage/replenishcapacity(completionhandler:)
- 記録形式のシート（ふつうのビデオ・プロのビデオ）に ProVideoStorageSection：initialCapacity（0 は取っていない、−1 は読めない）と remainingCapacity、openSettings()。アプリに戻ったら読み直す。
- 分からないこと：Apple の説明には、usesProVideoStorage のときに startRecording(to:) に渡す一時ファイルの URL がどう扱われるか（領域の中に置かれるのか）が書かれていない。今までどおり一時フォルダの URL を渡している。
- 4K 60 の ProRes の制限（docs/03 §2.2.8 の T7g1）は変えない。

確かめること（iPhone で。17 Pro など対応する機種）：

- P113 領域なし：設定アプリで領域を取っていない状態で ProRes（4K 30）を録り、今までどおり録れて写真アプリに入るか。シートの「残り」が「取っていません」か。
- P114 領域あり：設定アプリ（ボタンから開く）で領域を取ってから ProRes と Apple Log を 1 分ずつ録る。写真アプリに入るか、録画中の「残り」の減り方と、録り終えたあとに戻るか（シートを開き直して見る）。録り終えてすぐに次を録ると「準備しています」が出るか、少し待つと録れるか。
- P115 4K 60：この領域があるとき、プロの ProRes で 4K 60 を選べないまま（出ない）か。将来広げるかどうかの材料として、写真アプリの標準のカメラで 4K 60 ProRes を本体に録れる機種かを記録する。

## F61 シネマティックをあとからピント直し（2026-12-12。実装した。実機での確認待ち）

作り：

- 設定は AppSettings.cinematicRefocus（"camera.cinematicRefocus"、既定オフ、「設定を最初に戻す」で戻る。拡張ではシネマティック自体を出さない）。CameraModel.cinematicRefocusOn → CaptureConfig.cinematicRefocus。
  オンのあいだ lookAllowed・lutAllowed は false（写り・LUT は lut.videoOutput のコマに当てて AVAssetWriter で書く作りなので、MovieFileOutput の録画には当たらない）。
- CaptureEngine.reconfigure：シネマティックでピント直しのときは lut.videoOutput をつながず MovieFileOutput をつなぐ（ふつうのビデオと同じ道。記録は HEVC）。
  シネマティックを有効にしたあと（フォーマット確定のあと）で AVCaptureMovieFileOutput.isCinematicVideoMetadataCaptureSupported を読み、
  automaticallyAdjustsCinematicVideoMetadataCaptureEnabled = false → isCinematicVideoMetadataCaptureEnabled = true を begin/commitConfiguration の中で当てる（iOS 27。自動のまま当てると例外。自動では入らないことがあると Apple の説明にあるので、必ず入れる側にする）。
  https://developer.apple.com/documentation/avfoundation/avcapturemoviefileoutput/iscinematicvideometadatacaptureenabled
  https://developer.apple.com/documentation/avfoundation/avcapturemoviefileoutput/iscinematicvideometadatacapturesupported
  https://developer.apple.com/documentation/avfoundation/avcapturemoviefileoutput/automaticallyadjustscinematicvideometadatacaptureenabled
  入れられなければ cinematicRefocusUnsupported を立てて組み直し（今までの書き方）、CameraModel がオフに戻して知らせる。ほかの録画では自動（既定）に戻す。
- ピント（タップ・長押し）は今までどおりカメラ側の setCinematicVideoTrackingFocus など（記録の道に関係しない）。
- 録画中の静止画は、シネマティックでは lut.videoOutput のコマを撮る作り（写真の出力はつながない）なので、ピント直しの形では撮れない。白い輪を出さず、自動の写真（F42）も始めない。一時停止（F58）はシネマティックでは出さない（今までどおり）。

確かめること（iPhone で。シネマティックに対応する機種）：

- P116 録画：あとからピント直しをオンにして 4K・1080p で 20 秒ずつ録る。音が鳴らないか、写真アプリに入るか、写真アプリの編集でピントの位置・ボケの量を変えられるか（変えられなければ、どのアプリなら変えられるかを記録）。
- P117 画面：オンのあいだ写り・LUT の帯が出ないか、白い輪が出ないか、タップ・長押しでピントが動くか。オフに戻すと写りが当たる今までの録り方に戻るか。
- P118 出せない機種：シートに「あとからピント直し」が出ない、またはオンにすると「録れませんでした」が出てオフに戻るかを記録する。

## F62 空間オーディオ・オーディオズーム（2026-12-12。実装した。実機での確認待ち）

作り：

- 設定は AppSettings.micChannels（"settings.micChannels"、MicChannelMode：mono・stereo・spatial、既定 mono）と audioZoom（"settings.audioZoom"、既定オン）。「設定を最初に戻す」で戻る。拡張へは渡さない（拡張では既定のモノラル）。
- CameraModel.micChannelsWanted：ビデオ・ふつう・おまかせ・写り／LUT／前後同時でない・内蔵マイク（MicRouter.isBuiltIn）のときだけ設定の値、ほかは mono → CaptureConfig.micChannels・audioZoom。
- CaptureEngine.setMicChannels（マイクをつないだあと、風の音と同じ beginConfiguration の中）：
  AVCaptureDeviceInput.isMultichannelAudioModeSupported(_:) で対応する録り方を調べ（一度でも見たものを設定の行に出す）、MovieFileOutput をつないだふつうのビデオで、対応する値だけを multichannelAudioMode に当てる（iOS 18）。ほかは .none。
  https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/multichannelaudiomode
  空間オーディオ（.firstOrderAmbisonics）は QuickTime のファイルに FOA のトラックと、互換のためのステレオのトラックが入る（Apple の説明）。
  https://developer.apple.com/documentation/avfoundation/avcapturemultichannelaudiomode/firstorderambisonics
  isAudioZoomSupported（iOS 26.4）のときだけ、多チャンネルのあいだ isAudioZoomEnabled を設定の値に（対応しないときに true にすると例外。モノラルでは効かない）。
  https://developer.apple.com/documentation/avfoundation/avcapturedeviceinput/isaudiozoomenabled
- MultiCam（前後同時）では多チャンネルが使えない（Apple の説明）。前後同時は別のセッション（DualCamera）なので触らない。
- 写真アプリへの保存は今までどおり（PhotoLibrary.saveVideo）。

確かめること（iPhone で）：

- P119 録音：ステレオ・空間オーディオで 30 秒ずつ録り、音が鳴らないか（録画の開始・終了）、写真アプリで再生して左右の広がりがあるか。書き出したファイルの音のトラックの数（空間オーディオは 2 本のはず）を記録する。
- P120 オーディオズーム：空間オーディオで、離れた所の声を 1 倍と 5 倍で録り比べ、ズームに合わせて声が大きくなるか。オフにすると変わらないか。
- P121 出し分け：プロ・写り・前後同時・外のマイク（有線・Bluetooth）にしたとき、モノラル（今までどおり）で録れて落ちないか。設定の行が出る機種を記録する。

## F63 顔・体・犬猫の枠でピント（2026-12-12。実装した。実機での確認待ち）

作り：

- 設定は AppSettings.subjectBoxes（"settings.subjectBoxes"、SubjectBoxesMode：off・pro・always、既定 pro。「設定を最初に戻す」で戻る。拡張では出さない）。
  CameraModel.subjectBoxesWanted → CaptureConfig.subjectBoxes。
- CaptureEngine：写真（ポートレート以外）・ふつうのビデオ・シネマティックのとき、QR・追従（F40）と同じ AVCaptureMetadataOutput をつなぐ。
  種類は applyTracking（フォーマット確定のあと）で、availableMetadataObjectTypes にある .face・.humanFullBody（あれば .humanBody は外す）・.catBody・.dogBody を QR・バーコード・focusTrackedObject と一緒に並べる。
  https://developer.apple.com/documentation/avfoundation/avmetadataobject/objecttype
- シネマティック：入力の isCinematicVideoCaptureEnabled を true にするのと同じ begin/commitConfiguration の中で、metadataObjectTypes を requiredMetadataObjectTypesForCinematicVideoCapture にする（ほかの種類では例外。iOS 26）。applyTracking でも同じ値のまま。この出力はシネマティックでは枠を出すときだけつなぐ。
  https://developer.apple.com/documentation/avfoundation/avcapturemetadataoutput/requiredmetadataobjecttypesforcinematicvideocapture
- QRReader（メタデータの delegate）が顔・体・犬猫を DetectedSubject（種類・bounds・objectID）にして、0.1 秒に 1 回まで（無くなったらすぐ）CameraModel へ。
  CameraModel が previewLayer.layerRectConverted(fromMetadataOutputRect:) で画面の座標にし、CameraScreen が薄い角丸の枠を重ねる（タップは受けない）。
- タップ（CameraModel.tap）：枠の中（12pt の余裕。重なれば小さい枠＝顔）なら、シネマティックは AVCaptureDevice.setCinematicVideoTrackingFocus(detectedObjectID:focusMode: .strong)（iOS 26。AVMetadataObject.objectID）、ほかは枠の中心で engine.focus（ピントと明るさ。プロの追従がオンならその物を追い始める）。
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/setcinematicvideotrackingfocus(detectedobjectid:focusmode:)
  https://developer.apple.com/documentation/avfoundation/avmetadataobject/objectid

確かめること（iPhone で）：

- P122 枠：プロで写真・ビデオにして、人の顔・全身・猫・犬に枠が出て、動きに付いてくるか（遅れ・ちらつき）。おまかせでは既定で出ないか、設定を「いつも」にすると出るか。
- P123 タップ：枠をタップすると、その物にピントと明るさが合うか。枠の外のタップは今までどおりか。顔と体が重なるとき顔が選ばれるか。プロの追従をオンにして枠をタップすると追い始めるか。
- P124 シネマティック：枠が出るか、枠をタップするとその人を追ってピントが合い続けるか。シネマティックに切り替えたときに落ちないか（メタデータの種類の例外が出ないか）。あとからピント直し（F61）でも同じか。写真の QR の読み取りが枠と一緒に動くか。

## F64 起動を速く・レンズの自動切替を止める（2026-12-12。実装した。実機での確認待ち）

作り：

- 起動を速く：CaptureEngine.reconfigure の組み直しの中（確定する前）で、セッションにつないだ photoOutput・movieOutput・metadataOutput の isDeferredStartEnabled を、isDeferredStartSupported のときだけ true にする（iOS 26。対応しないときに true にすると例外）。
  https://developer.apple.com/documentation/avfoundation/avcaptureoutput/isdeferredstartenabled
  Apple の説明では、iOS 26 以降でビルドしたアプリは写真と録画（AVCaptureFileOutput）の出力が対応すれば既定で true。今回あらためて足したのはメタデータの出力（QR・バーコード・追従・枠）。
  プレビューに使うコマの出力（lut.videoOutput・同時・夜などの AVCaptureVideoDataOutput）は既定の false のまま（Apple の説明どおり、プレビューに要る出力は false）。
  AVCaptureSession.automaticallyRunsDeferredStart は既定の true のまま（プレビューの最初のコマのあとで自動で用意する。写真を撮るときにまだなら、そのときに用意される）。
  https://developer.apple.com/documentation/avfoundation/avcapturesession/automaticallyrunsdeferredstart
- レンズを自動で切り替えない：AppSettings.lensSwitchOnlyOnZoom（"settings.lensSwitchOnlyOnZoom"、既定オフ、「設定を最初に戻す」で戻る。拡張へは渡さない）→ CaptureConfig.lensSwitchOnlyOnZoom。
  applyLensSwitching（reconfigure の終わり近く）：まとめたカメラ（isVirtualDevice）で activePrimaryConstituentDeviceSwitchingBehavior が unsupported でなければ、
  オンは setPrimaryConstituentDeviceSwitchingBehavior(.restricted, restrictedSwitchingBehaviorConditions: [.videoZoomChanged])、オフは (.auto, [])。変わるときだけ lockForConfiguration して当てる（iOS 15）。
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/setprimaryconstituentdeviceswitchingbehavior(_:restrictedswitchingbehaviorconditions:)
  録画中も同じ（MovieFileOutput の録画用の上書きは使わない）。設定の行は、対応するカメラを一度でも使ったら出す。
  iOS 27 の setPrimaryConstituentDeviceSwitchingBehaviorLockedWith(_:) は使わない（1 本に固定すると倍率がそのレンズの範囲に収められ、画面の 0.5・1・2・5 のボタンと合わない。Apple の説明）。
  https://developer.apple.com/documentation/avfoundation/avcapturedevice/setprimaryconstituentdeviceswitchingbehaviorlockedwith(_:)

確かめること（iPhone で）：

- P125 起動：アプリを閉じてから開いて、プレビューが出るまでの時間が F64 より前のビルドより短いか（ストップウォッチで 5 回ずつ）。開いてすぐ（1 秒以内）にシャッターを押しても撮れて、音が鳴らないか。QR がすぐ読めるか。
- P126 レンズの切り替え：オンにして 2 倍（望遠の機種は 5 倍も）で暗い部屋を写したとき、画面が粗い広角の切り出しに変わらないか（オフでは変わる場面で比べる）。1 倍で 10cm まで寄ったとき、超広角に移らないか。0.5・1・2・5 のボタンは今までどおり効くか。録画中も同じか。

## F65 音量ボタンの上下に別の役・手の形でタイマー（2026-12-12。実装した。実機での確認待ち）

作り：

- 音量を上げるボタン：AppSettings.volumeUp（"settings.volumeUp"、VolumeUpAction：shutter・toggleMode・switchCamera、既定 shutter。「設定を最初に戻す」で戻る。拡張では既定のシャッター）。
  CameraScreen の onCameraCaptureEvent を onCameraCaptureEvent(isEnabled:primaryAction:secondaryAction:)（SwiftUI、iOS 18。UIKit では AVCaptureEventInteraction(primary:secondary:)、iOS 17.2）に替え、
  primary は今までどおり CameraModel.hardwareShutter、secondary は CameraModel.hardwareSecondary（設定の役。録画中・タイマー中・録画の準備中はシャッターと同じ）。
  https://developer.apple.com/documentation/swiftui/view/oncameracaptureevent(isenabled:primaryaction:secondaryaction:)
  https://developer.apple.com/documentation/avkit/avcaptureeventinteraction/init(primary:secondary:)
  Apple の説明には、primary と secondary がどの物理ボタンかが書かれていない（音量を上げる＝secondary、音量を下げる・アクションボタン・カメラコントロール＝primary と考えて作った。P127 で確かめる）。
  音量ボタンの音（F39 の defaultCaptureSoundDisabled）には触らない。
- 手の形でタイマー：AppSettings.handTimer（"settings.handTimer"、既定オフ）→ CameraModel.handTimerWanted（写真・パノラマ／前後同時以外・拡張以外）→ CaptureConfig.handSignal。
  CaptureEngine.reconfigure が写真のあいだ HandSignal.output（AVCaptureVideoDataOutput、画面の大きさのコマ、遅れたコマは捨てる）をつなぐ。つなげなければ CameraState.handSignal = false で使わない。
  HandSignal（App/Camera/HandSignal.swift）：0.15 秒に 1 回、VNDetectHumanHandPoseRequest（手 2 つまで）。指 5 本とも「指先と手首の距離」が「途中の関節と手首の距離」の 1.15 倍より長い（関節の確からしさ 0.5 以上）手を開いた手のひらとし、0.5 秒続いたら 1 回知らせる。知らせたあとは手が見えなくなるまで次を出さない。熱いとき（serious 以上）は見ない。
  https://developer.apple.com/documentation/vision/vndetecthumanhandposerequest
  CameraModel.handSignaled：タイマー中・連写中・重ね撮り中・ベストショット中・シャッターを押せないときは何もしない。押せるときは今までのタイマー（startCountdown）を始める。撮るのは今までのシャッターと同じ道（無音の処理も同じ）。

確かめること（iPhone で）：

- P127 ボタン：音量を上げるボタンを「写真とビデオを切り替え」にして、上げる・下げる・アクションボタン・カメラコントロールをそれぞれ押したとき、何が起きるかを記録する（上げる側だけが切り替えになるはず。逆なら設定の名前を直す）。録画中に上げるボタンで録画が止まるか。音量が変わらないか、音が鳴らないか。
- P128 手のひら：手のひらでタイマーをオンにして、1〜3m 離れて手のひらを見せるとタイマーが始まり撮れるか（音が鳴らないか）。グー・ピース・手を振っただけでは始まらないか。見せ続けても 1 回だけか。暗い所でどうか。
- P129 重さ：手のひらでタイマーをオンにしたまま 5 分プレビューしたとき、熱くなり方・電池の減り方がオフと比べてどうか。夜・ベストショット・構図のアドバイスと一緒にオンにしても出力がつながる（または使えない）か、落ちないか。

## F66 カメラコントロールをおまかせでも（2026-12-12。実装した。実機での確認待ち）

作り：

- CaptureEngine.configureControls：プロの分岐（F30、makeControl）は変えない。おまかせ（!c.pro）の写真・ビデオでは addSimpleControls を呼ぶ。
  - ズーム：AVCaptureSystemZoomSlider(device:action:)（iOS 18）。範囲はフォーマットの systemRecommendedVideoZoomRange で、カメラが videoZoomFactor を直接変える。
    action はメインで呼ばれ、倍率を変えてはいけない（Apple の説明）ので、セッションのキューで画面の倍率の表示（displayZoom = 倍率 × displayScale）とボケの目安・レンズの印を合わせるだけ。
    https://developer.apple.com/documentation/avfoundation/avcapturesystemzoomslider
    https://developer.apple.com/documentation/avfoundation/avcapturesystemzoomslider/init(device:action:)
    倍率に決まりがある構成（depthZoom があるポートレート・in48・zoomLocked の空間ビデオ）とシネマティック（cinematicZoom の範囲）では出さない（範囲の外は例外。画面の倍率とずれる）。
  - レンズ：AVCaptureIndexPicker("レンズ", symbolName:localizedIndexTitles:)（iOS 18）。題は state.zoomPresets（画面の倍率のボタンと同じ）。setActionQueue でセッションのキュー（Apple の説明どおり、カメラを変える action は同じ実行の流れ）で applyZoom(display:ramp: true, allowSwitch: false)。
    https://developer.apple.com/documentation/avfoundation/avcaptureindexpicker
    https://developer.apple.com/documentation/avfoundation/avcaptureindexpicker/setactionqueue(_:action:)
    画面のボタン・ピンチ・ズームのスライダーで倍率が変わったら、applyZoom・zoomChangedByControl が selectedIndex をいちばん近い倍率に合わせる（同じキューから。Apple の説明）。倍率が 1 つしかないとき（前のカメラなど）は出さない。
  - canAddControl が false のときは足さない（プロのときのような知らせは出さない。おまかせで頼んでいない機能の失敗を毎回知らせないため。設定の「カメラコントロール」の行はプロだけ）。

確かめること（iPhone 16 以降で）：

- P130 ズーム：おまかせの写真・ビデオで、カメラコントロールを軽く 2 回押して「ズーム」を選び、なぞって倍率が変わるか。画面の倍率の表示が付いてくるか。撮った写真・録画の画角が画面と同じか。音が鳴らないか。
- P131 レンズ：「レンズ」を選び、0.5・1・2（5）を選べるか。画面のボタンで倍率を変えたあと、カメラコントロールのレンズの印が合っているか。録画中も選べるか。
- P132 出し分け：プロにすると今までどおり割り当てた 1 つだけになるか。ポートレート・48MP・空間ビデオでは何も出ないか、シネマティックではレンズだけか。前のカメラではズームだけか。ロック画面から開いたときも使えるか。

## F67 書類を撮ったあとに直す（2026-12-12。実装した。実機での確認待ち）

作り：

- DocPage（App/Camera/DocumentSession.swift）に、撮ったままの写真 original（撮ったときのデータのまま）、撮ったときの四隅 detected（撮った写真で見つけた四隅。無ければプレビューの四隅）、いまの直し edit（DocEdit：四隅・右へ回した回数・仕上げ）を持たせた。直すときは毎回 original から作り直す。
- DocRender（App/Camera/DocumentEdit.swift）：source（向きを当てた CIImage）→ process（CIPerspectiveCorrection → oriented で 90° ずつ → 仕上げ）→ render（JPEG と一覧の縮小画像）。撮ったときの補正（DocumentSession.correct）も同じ道を通す（四隅の探し方・JPEG の質 0.85 は F7 のまま）。
  https://developer.apple.com/documentation/coreimage/ciperspectivecorrection
- 仕上げ（DocFilter）はどれも Core Image の標準のフィルタ：くっきり＝CIDocumentEnhancer（影を消して紙を白く）＋ 少しコントラスト、グレー＝CIColorControls（彩度 0）、白黒＝CIDocumentEnhancer で明るさのむらをならしてから彩度 0 → CIColorThreshold（0.6）、写真＝CIImage.autoAdjustmentFilters（赤目は外す）。自作のカーネルは使っていない。
  https://developer.apple.com/documentation/coreimage/cifilter/documentenhancer()
  https://developer.apple.com/documentation/coreimage/cifilter/colorthreshold()
- 「ページを直す」（App/Screens/DocumentEditScreen.swift。S-05 のページを押すと全画面で開く。暗い画面）：元の写真の縮小（長い辺 2400px）に四隅の印（44pt の当たり）を重ね、動かしている間は拡大鏡（2.5 倍）を指と反対の隅に出す。
  矢印のボタン（押し続けると繰り返す）と VoiceOver の操作で 0.5% ずつ動かせる。見本は縮小した写真で作る（task(id:) で直しが変わるたびに作り直す）。
- DocumentSession.apply：完了で直しを当て、元の写真から作り直して、写真アプリに新しい 1 枚として保存する（CameraModel が onSaveEdited をつなぐ。撮ったときの写真は消さない）。仕上げ中は processing を進め、PDF を作らせない。同じページを続けて直したとき、遅れて届いた前の直しで上書きしない（revision）。
- applyFilterToAll：全ページに同じ仕上げを当て、filterForNew にしてこれから撮るページにも当てる。
- 撮り直し：retakeID を置いてカメラに戻る。次に add したページをそのページと入れ替え、retakeFinished を進める（CameraScreen がまとめを開き直す）。カメラには「◯ ページ目を撮り直します」と「やめる」。
- 文字を検索できる PDF：makePDF(searchable:) で、各ページの画像に VNRecognizeTextRequest（.accurate、ja-JP・en-US）をかけ、読んだ行を text drawing mode .invisible の Core Text で、画像の同じ場所に幅を合わせて重ねる。端末の中だけで読む（通信しない）。ページの数だけ時間がかかる（PDF のボタンが進み具合を出す）。
  https://developer.apple.com/documentation/vision/vnrecognizetextrequest
- メモリ：original はページごとに撮ったときのデータ（12MP の HEIF で数 MB）をそのまま持つ。

確かめること（iPhone で）：

- P133 四隅：書類で 1 枚撮り、まとめでページを押して「四隅」で角を動かすと、拡大鏡に指の下の角が見えるか。完了で一覧のページがまっすぐになるか。もう一度開くと前の四隅のままで、「検出した四隅に戻す」「写真全体」が効くか。矢印のボタン・VoiceOver の「上へ」などで角が動くか。
- P134 回転と仕上げ：左右に回す、5 つの仕上げで見本がすぐ変わるか。白黒で影のある紙でも文字が残り、紙が白くなるか。くっきりで影が薄くなるか。「すべてのページに当てる」のあと、次に撮るページにも同じ仕上げが付くか。
- P135 写真アプリ：完了のあと、直したページが新しい写真として入り、撮ったときの写真が残っているか。
- P136 撮り直し：「…」→「撮り直す」でカメラに戻り「◯ ページ目を撮り直します」が出るか。撮ると同じ位置のページが入れ替わってまとめが開くか。「やめる」で次の 1 枚が後ろに足されるか。
- P137 消す・並べ替え：「このページを消す」で確認が出て、まとめからだけ消える（写真アプリには残る）か。「編集」の並べ替えのあと PDF の順番が合うか。
- P138 PDF：直したページ（回転・仕上げ）で PDF ができるか。「文字を検索できる PDF にする」をオンにして、ファイルアプリで日本語の言葉を検索して当たるか、文字を選ぶと画像の文字と場所が合うか。10 ページで作るのにかかる時間。オフのとき今までどおり速いか。
- P139 重さ：20 ページ撮って直しても落ちないか（メモリ）。ロック画面から開いた書類でも直せるか。

## ブラッシュアップ（2026-12-12）

利用者の依頼「それぞれの役割のカメラでブラッシュアップできるところはしてください」。コードを読んで、役割ごとに引っかかる所を挙げ、小さく安全なものから直した。
新しい機能・画面の作り直しはしていない。撮る処理（シャッター音の消し方・写真と録画の出力）は変えていない。どれも実機では確かめていない。

見つけたこと（場所は直す前の行）：

| 役割 | 場所 | 何が困るか | どうしたか |
|---|---|---|---|
| おまかせ | App/Camera/CameraModel.swift:2057 `show(notice:)` | 「◯ 枚撮りました」「写真を撮れませんでした」などの知らせが画面に出るだけで、VoiceOver では読まれない | 知らせを出すとき VoiceOver にも読ませる |
| おまかせ | App/Camera/CaptureEngine.swift:2378〜2400（中断）・App/Screens/CameraScreen.swift:818 | 着信・ほかのアプリ・画面の分割・熱でカメラが止まると、プレビューが止まったまま理由が出ない | 止まった理由を 1 行で出す（中断が終われば消える） |
| おまかせ | App/Screens/CameraScreen.swift:1304 `FocusBox` | ピントの枠の縮む動きが「視差効果を減らす」でも動く | 減らす設定では動かさない |
| おまかせ | App/Screens/CameraScreen.swift:1704 `ThumbnailButton` | 読み上げが「写真」だけ（ビデオのときも） | 「撮った写真とビデオ」にする |
| プロ | App/Screens/ProControls.swift:195 | 数値の帯のフォーカスが「自動／手動」、帯を開くと「AF／MF」。プロの用語（docs/02）とずれる | 数値の帯も AF／MF |
| プロ | ProControls.swift:653〜660・ProExtraViews.swift:322・325・ProTypes.swift:157・CaptureEngine.swift:3298・3676・CameraModel.swift:247・CameraModel+ProExtra.swift:49 | プロの画面・知らせ・カメラコントロールに「ピント」が残り、帯の見出し「フォーカス」と混ざる | プロの所だけ「フォーカス」にそろえる（おまかせの文は「ピント」のまま） |
| プロ | ProControls.swift:27〜68 `ProValueCell` | 1 つの値を自動に戻すのに、帯を開いて「自動」を押す 2 手が要り、帯がプレビューを覆う | 数値の帯の値を長押しすると「自動に戻す」（露出補正は「0 に戻す」）。VoiceOver の操作にも出す |
| プロ | ProControls.swift:201 `ProRuler` | 目盛りをなぞっても手に何も返らず、被写体を見たまま段数を数えられない | 1 目盛り動くごとに軽い振動 |
| ビデオ | App/Screens/CameraScreen.swift:779 | 熱の注意は「写り」を当てた待機中だけ。ふつうの録画中に熱くなっても、止まるまで何も出ない | 録画中に熱くなったら注意の帯を出す |
| ビデオ | CameraScreen.swift:1653 `RecordButton` | 読み上げが「録画」だけで、押すと何が起きるか分かりにくい | 「録画を始める」 |
| 書類 | App/Screens/DocumentEditScreen.swift:85 | 四隅を動かしたあとに「キャンセル」を押すと、確かめずに直しが消える | 直しがあるときだけ確かめる |
| 書類 | App/Screens/DocumentReviewScreen.swift:72 | 共有した PDF が一時フォルダに残る（ビューアは 6 回目の 15 で直した） | 共有のシートを閉じたら消す |
| 書類 | DocumentReviewScreen.swift:194 | 共有のあと、PDF にできたかが画面に残らない（閉じるときの確認が出ない理由も分からない） | 「PDF にしました」を下に出す |
| 書類 | App/Camera/DocumentSession.swift:48 | これから撮るページの仕上げの既定が「元の色」 | そのまま。「くっきり」は実機で確かめていない（P134）ので、確かめてから既定を決める（利用者の判断） |
| ロック中 | App/Support/AppSettings.swift:661 `context` | 構図の線の色・濃さ・セーフエリアの大きさ・「数値を表示」を拡張に渡していない。ロック画面ではいつも白・40%、数値の帯なし | 4 つを渡す（前のアプリが渡した設定に無いときは既定） |
| ロック中 | App/Screens/CameraScreen.swift:503 | 設定のボタンはロックを外してアプリを開くが、読み上げでは分からない | ロック中だけ説明を足す |
| ロック中 | CameraScreen.swift:1109〜1125 | 書類・ポートレート・パノラマ・タイムラプス・シネマティックはロック中に黙って出ない | そのまま（F10 の決め。モードの列が長くなるだけなので理由の文は足さない） |
| ビューア | App/Screens/ViewerScreen.swift:221 `share()` | ビデオの書き出しに数秒かかるのに何も出ず、失敗しても黙っている | 書き出しのあいだは共有のボタンを回る印にし、失敗したら知らせる |
| ビューア | ViewerScreen.swift:138 | 下の一覧のスクロールの動きが「視差効果を減らす」でも動く | 減らす設定では動かさない |
| 設定 | App/Screens/SettingsScreen.swift | 並び・言葉に大きな問題は見つからなかった | そのまま |

確かめること（iPhone で）：

- P140 VoiceOver の知らせ：VoiceOver をオンにして、タイマーを押す・連写する・ライトを点けられないときなどに、画面の知らせがそのまま読まれるか。
- P141 中断の理由：撮影中に電話を受ける／画面を分けてほかのアプリを開く、で「ほかのアプリがカメラを使っています」などが出て、戻ると消えるか。
- P142 プロの数値の帯：フォーカスが AF／MF で出るか。ISO などを手動にして、数値の帯の値を長押しすると「自動に戻す」が出て、押すと自動に戻るか。露出補正は「0 に戻す」。VoiceOver の操作にも出るか。
- P143 目盛りの振動：プロの目盛りをなぞると 1 目盛りごとに軽く震えるか。録画中になぞっても、その音が録画に入らないか（入るなら止める）。
- P144 熱の注意：ふつうのビデオで長く録り、熱くなったときに注意の帯が出るか。
- P145 書類のキャンセル：四隅を動かしてから「キャンセル」で確認が出るか、何も変えずに「キャンセル」ではすぐ閉じるか。PDF を共有したあと「PDF にしました」が出るか。
- P146 ロック画面の線と数値：アプリで構図の線の色を赤・濃さを 85%、「数値を表示」をオンにしてから、ロック画面から開くと同じに出るか。
- P147 ビューアの共有：長いビデオで共有を押すと、書き出しのあいだボタンが回る印になり、終わると共有のシートが出るか。

## 7 観点の調査と直し（2026-12-12）

7 つの観点（提出の安全・状態と並行・重さと電池と熱・画面と言葉ほか）で読んだ結果から、直すものを A〜D にまとめて直した。
どれも実機では確かめていない（ビルドが通ることだけ確かめた）。撮る処理に触れたものは「無音の確認」を付けた。

### A. 提出の安全

| 項目 | どうしたか | 確かめること |
|---|---|---|
| A1 実験のしるし | 直した。`App/Support/Experimental.swift` の `Experimental.enabled`（いまは true）。false のとき、プロの試験の入口、写真の手動の明るさ（ISO・SS の値は出すが押せない。カメラコントロールの ISO・SS も外す。ビデオから持ち越した値は自動に戻す）、RAW（合成なし）、AE ブラケット、全レンズ、連写を速く、タイムラプス（前に選んでいたらビデオに戻す）、フリッカー低減、形式（HEVC に固定）・ProRes の種類・ビットレート・手ぶれ補正の強さ・音の形式、絞り、ピント送り、オープンゲートを、画面と `CameraModel.config` の両方から外す。タイムラプスは VideoDataOutput なので鳴らないはずだが、docs/02 の一覧どおり外した | P148 |
| A2 Bayer RAW は「速度」 | 直した。1 枚のときもブラケットのときも、RAW（合成なし）は `photoQualityPrioritization = .speed`。根拠：Apple の AVCapturePhotoSettings の photoQualityPrioritization と capturePhoto(with:delegate:) の説明（https://developer.apple.com/documentation/avfoundation/avcapturephotosettings/photoqualityprioritization 、https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/capturephoto(with:delegate:) ）。この作業ではネットにつなげず、ページを開いて読み直していない（以前に読んだ内容による）。実機で、Bayer RAW が例外で落ちずに撮れることで確かめる | P149（無音の確認） |
| A3 録画中の読み上げ | 直した。マイクで録っているあいだ（マイクなし・タイムラプス・マイクの許可なしは除く）は VoiceOver に知らせを読ませず、ためておいて、録画が止まったら「。」でつないで 1 回で読む | P150 |
| A4 直したページの撮影場所 | 直した。ページ（DocPage）に押したときの場所を持たせ、撮ったときの保存も直したあとの保存もその場所を使う。場所を持っていなければ付けない（直したときにいる場所は使わない） | P151 |
| A5 写真の保存の許可 | 直した。読み書きも追加も断られているとき、カメラ画面に「写真アプリに保存する許可がありません」と「設定アプリを開く」の帯を出し続ける（ロック中の拡張では出さない）。保存で断られたときも帯を出し、知らせに何をすればよいかを添える | P152 |

- P148 実験のしるし：`Experimental.enabled` を false にしたビルドで、上の項目が画面に出ないこと、前にタイムラプス・オープンゲート・H.264 などを選んでいた状態から開いても、ふつうのビデオ・4K・HEVC で録れること。プロの写真で ISO・SS の値が押せないこと。
- P149 Bayer RAW：プロの写真で RAW（合成なし）を 1 枚・ブラケットで撮り、落ちずに DNG が保存されるか。音が鳴らないか。
- P150 録画中の読み上げ：VoiceOver をオンにして、マイクありで録画中に知らせが出る操作（ライトなど）をし、録画に読み上げの声が入らないか、止めたあとにまとめて読まれるか。
- P151 書類の撮影場所：撮影場所の記録をオンにして書類を撮り、場所を移ってから四隅を直す。直したページの写真の場所が撮った場所か。記録をオフで撮ったページは、直しても場所が付かないか。
- P152 保存の許可：設定アプリで写真へのアクセスを「なし」にしてから開くと帯が出るか。「設定アプリを開く」で設定が開くか。許可して戻ると帯が消えるか。

### B. 不具合（状態・並行）

| 項目 | どうしたか | 確かめること |
|---|---|---|
| B1 ベストショットと熱 | 直した。熱でコマの出力を止めるとき、押したあとのコマを待っている途中なら「端末が熱くなったので、ベストショットをやめました」で閉じる（いままでは捨てるだけで、待ちが残った） | P153 |
| B2 同時撮影の中断 | 直した。DualCamera が中断・中断の終わり・実行時のエラーを受け、止まったこと（と理由）を画面に送り、中断が終わった・メディアの仕組みが作り直されたときは、アプリが使っているあいだだけ動かし直す（CaptureEngine と同じ） | P154 |
| B3 録画の開始・停止の途中 | 直した。setMode・setVideoKind・applyConfig・toggleDual・switchCamera は recordBusy のあいだも組み直さない | P155 |
| B4 タイムラプスの見張り | 直した。始まらない見張りに回の番号を持たせ、前の回の見張りが次の回を止めない | P156 |
| B5 写真の同時とプロ | 直した。写真の同時（F48）ではプロを出さない（proAllowedMode に !wantsDual）。数値の帯は同時のあいだ元から出さない。docs/02 の F48・F16 の「LUT は合成した 1 枚に当てる」を、プロのときだけの LUT なので同時では当たらない、に直した | P157 |
| B6 写真の同時とレンズの写り | 直した。lensBlockedNote を写真の同時にも出す | P157 |
| B7 音量ボタンの切り替え | 直した。「写真とビデオを切り替え」「前後を切り替え」は、夜・パノラマ・ベストショット・連写の途中もシャッターとして扱う（切り替えない） | P158 |
| B8 ProRAW と 24MP | 直した。ProRAW のとき 24MP の行は出さず、代わりに「ProRAW 12MP」（押すと今までの 24MP の選択＝機種の標準の大きさで撮る） | P159 |
| B9 settings.raw と rawOn | 一部直した。RAW（合成なし）を選べるかは rawOn で見る。起動して最初に背面で写真を動かしたとき、ProRAW を撮れなければ覚えている ProRAW を外す。CameraModel の解像度の決め方・全レンズ・CaptureEngine の 24MP の扱いは settings.raw のまま：rawOn は組み直したあとのカメラの状態で決まるので、ここに使うと写真に戻った直後などに古い値で組み、組み直しが起きずに食い違う。起動時に外すことで、撮れない機種で settings.raw が残ることは無くなる | P159 |
| B10 プロの ProRes と写り | 直した。プロで ProRes（Log でない）を選んでいるとき、写りのボタンを出さない | P160 |
| B11 年代の写りとプロのビデオのシート | 直した。平成デジカメ風・ガラケー風のあいだは、プロのビデオのシートも 1080p・24／30（23.98・29.97 を含む）だけにし、色の行を隠して理由を出す | P160 |
| B12 写り・LUT と HDR | 直した。写り・LUT（表示だけの Log を除く）のあいだ、おまかせのシートの HDR の行を「写り・LUT を当てているあいだは SDR で録ります」に替え、プロのシートでは HDR を出さない | P160 |
| B13 同時から書類 | 直した。同時撮影から書類へ移って本体のカメラを動かし直すとき 1 倍で始める | P161 |
| B14 ロック画面へ渡す構図の線 | 直した。プロのあいだは、プロに入る前に覚えたおまかせの線・枠を渡す | P162 |
| B15 状態を送る順番 | 直した。CaptureEngine と DualCamera の publish を Task から DispatchQueue.main.async に替え、送った順に届くようにした | — |

- P153 ベストショットと熱：ベストショットで押した直後に端末が熱くなると（長く使って温める）、知らせが出て次が押せるか。
- P154 同時撮影の中断：前後同時のプレビュー中に電話を受ける・画面を分ける。止まった理由が出て、戻るとプレビューが動き直すか。
- P155 録画の始まり：録画ボタンを押してすぐモードの列・前後の切り替え・同時のボタンを押しても、録画が正しく始まり・保存されるか。
- P156 タイムラプスを続けて：タイムラプスを始めてすぐ止め、3 秒以内にもう一度始めても止まらないか。
- P157 写真の同時：同時にするとプロの切り替えが消え、写りのレンズの行に「同時撮影のあいだ、レンズの写りは使えません。」が出るか。
- P158 音量ボタン：音量を上げるボタンを「写真とビデオを切り替え」にし、夜・パノラマ・ベストショット・連写の途中で押すと、モードが替わらずシャッターの動きになるか。
- P159 ProRAW の行：ProRAW のとき記録形式のシートに「ProRAW 12MP」と「ProRAW 48MP」が出て、12MP で撮ると機種の標準の大きさか。ProRAW の無い機種に設定を移して開くと、ProRAW が外れているか。
- P160 シートの絞り込み：プロで ProRes を選ぶと写りのボタンが消えるか。ガラケー風でプロのビデオのシートを開くと 1080p・24／30 だけで理由が出るか。写りを当てるとおまかせのシートの HDR の行が説明に替わるか。
- P161 同時から書類：前後同時のビデオで 2 倍にしてから書類に移ると 1 倍で始まるか。
- P162 ロック画面の線：プロの「表示」で線を替えてから、ロック画面から開くとおまかせの線が出るか。

### C. 重さ・電池・熱

| 項目 | どうしたか | 確かめること |
|---|---|---|
| C1 見えていないカメラを止める | 直した。ビューア・書類のまとめ・設定を出したらカメラを止め、閉じたら動かす。録画中・録画の開始と停止の途中・ロック中の拡張（止めるとシステムに終了させられる）では止めない。止めているあいだに変えた設定は組み直さず、動かすときの構成に入れる | P163 |
| C2 ベストショットの押す前のコマ | 直した（枚数を下げるほう）。押す前は 3 コマ／秒、押したあとは今までどおり 6 コマ／秒で写す。縮めた画で持つ案は、選んだ 1 枚を元の大きさで保存できなくなるので採らなかった | P164（無音の確認） |
| C3 タイムラプスのフレームレート | 直した。撮っているあいだはカメラを 10fps（フォーマットの下限が高ければその値）にし、終わったら元に戻す。フレームレートの自動のあいだは触らない。音の経路は変わらないが、撮り方に触れたので無音も見る | P165（無音の確認） |
| C4 30Hz の作り直し | 直した。水準器（傾きと下の帯）・顔などの枠・追従の枠を小さな部品に分け、その中で値を読む。追従の枠は 1 秒に 12 回まで、ピントの枠を消すのは出ているときだけ | P166 |
| C5 空き容量の問い合わせ | 直した。別のスレッドで 10 秒に 1 回まで読み、直近の値を使う | P167 |
| C6 縮小画像 | 直した。左下の縮小画像は写真に入っている縮小画像を使う（無いときだけ作る） | P168 |
| C7 UserDefaults への書き込み | 直した。倍率・LUT と写りの強さは、変わったときだけ、動かし終えて 0.4 秒後にまとめて書く。裏へ回るときと「設定を最初に戻す」のときは先に書く・捨てる | P169 |
| C8 LUT のフィルター | 直した。CIColorCubeWithColorSpace を LUT が変わるまで使い回す（別々のキューから呼ばれるので lock で守る） | P170 |
| C9 nextDrawable() | 直した。描く処理を別のキューに移し、前のコマをまだ描き始めていなければ次のコマは描かない（録画のキューは待たない）。`allowsNextDrawableTimeout = false` は「待たない」ではなく「いつまでも待つ」設定なので使わなかった | P170 |
| C10 熱いとき | 直した。serious 以上のあいだ、確認の表示・ポートレートの粗い奥行き・QR と顔などの枠の出力を止める（追従とシネマティックは同じ出力を使うので止めない）。熱いあいだに組み直しても止めたまま | P171 |
| C11 書類の縮小画像 | 直した。一覧の縮小画像を 400px に（1 枚約 0.9MB。1200px では約 8MB）。大きな文字で 1 列のときは少し柔らかく見える | P172 |

- P163 カメラを止める：ビューア・設定・書類のまとめを開くと緑の点（カメラ使用中）が消え、閉じるとすぐプレビューが戻るか。設定で解像度・プロ・LUT などを変えて閉じると、変えたとおりに動くか。録画中に設定を開いても録画が続くか。
- P164 ベストショット：押す前のコマから選ばれることがあるか（押す少し前に目を開けていた顔など）。電池の減りと熱が前より穏やかか。音が鳴らないか。
- P165 タイムラプス：撮っているあいだプレビューがゆっくり（10fps）になり、止めると元に戻るか。できたビデオが今までどおりか。音が鳴らないか。
- P166 水準器と枠：水準器をオンにして傾けても、ほかのボタンの反応が遅れないか。追従・顔の枠が付いてくるか。
- P167 残り：写真を何枚か撮ると、10 秒ほどで「残り」が減るか。
- P168 縮小画像：撮ったあと左下の縮小画像が、縦横比・LUT・写りを当てた写真でも正しい画で出るか。
- P169 倍率と強さ：倍率・強さを動かしてすぐアプリを終わらせても、次に開くと動かした値か。
- P170 LUT：LUT を当てたプレビューと録画が今までどおりか。LUT を替えるとすぐ替わるか。長く録ってもコマ落ちが増えていないか。
- P171 熱いとき：熱い状態でプロの確認の表示・QR の読み取りが止まり、冷めると戻るか。
- P172 書類の一覧：ページの縮小画像が見て分かる細かさか（大きな文字のときも）。

C のビルド（2f53820）で、空き容量を読む処理（C5）に Swift 6 で誤りになる警告が 2 つ出た。弱い参照の self を MainActor.run の中で書き換えていたため。メインで値を入れる小さな関数に分けて直した（D と同じコミット）。

### D. 画面・言葉

| 項目 | どうしたか | 確かめること |
|---|---|---|
| D1 文字の大きさ | 直した。カメラ画面の文字は「大」までで止め（design-spec §5）、丸いボタン・モード・記録形式・倍率・録画ボタン・シャッターは長押しで大きな表示（Large Content Viewer）を出す。連写のシャッターは長押しが連写なので付けなかった | P173 |
| D2 AE/AF ロックの読み上げ | 直した。プレビューに VoiceOver の操作「中央で明るさとピントを固定（AE/AF ロック）」を足した（画面の中央で長押ししたのと同じ）。プロのあいだは「フォーカス」と読む | P174 |
| D3 数値の帯とコントラスト | 直した。数値の帯の地は「透明度を下げる」「コントラストを上げる」のとき不透明の黒。Theme.dim と補足の文字に高コントラストの値（ダーク #C7C7CC、ライト #3C3C43） | P175 |
| D4 当たり判定 | 直した。写り・LUT の見出しのボタンと、構図の線の設定の行を 44pt に | P176 |
| D5 用語 | 直した。「白とび」→「ゼブラ」、「ピントを動かせませんでした」→「フォーカスを…」（ラックフォーカスはプロだけ）、「オープンゲートは、」の余計な空白を削った。設定の「ゼブラを出す明るさ」はそのままでよい。design-spec の用語表を docs/02「プロの用語」に合わせた | P176 |
| D6 マイクの許可 | 直した。記録形式のマイクの欄に、許可していないとき「設定アプリを開く」 | P177 |
| D7 ビューアの下の列 | 直した。読み上げを「写真、日付 時刻」「ビデオ、日付 時刻」にし、ビデオには小さなビデオの印を付けた | P178 |
| D8 エラーの知らせ | 直した。プロのビデオの保存（写真アプリは A5 と同じ案内、ファイルアプリは空き容量）、良いテイクの印（フルアクセスの案内）、外部ストレージ（つなぎ直すか記録先を本体に）、手動の値を当てられないとき（少し待って）、同時撮影の設定（切って入れ直す）に、何をすればよいかを足した。理由（localizedDescription）は後ろに残す | P179 |

直さないもの（記録だけ）
- カメラ画面の上の行のあふれ：幅の見積もりは実機で見てから決める（P180）。
- 内蔵 LUT の名前「Shizuka」：アプリ名が Sotto になったので、名前を変えるか利用者に確かめる。

- P173 文字の大きさ：設定アプリで文字を最大にしても、カメラ画面のボタンや文字が重ならないか。「さらに大きな文字」をオンにして丸いボタン・倍率・シャッターを長押しすると、大きな表示が出るか（シャッターは長押しで撮れないか）。
- P174 AE/AF ロック：VoiceOver でプレビューを選び、上下のスワイプで「AE/AF ロック」を選んで実行すると固定されるか。プロのときは「フォーカス」と読むか。
- P175 帯：「透明度を下げる」「コントラストを上げる」で、数値の帯が不透明になり、補足の文字が読みやすくなるか。
- P176 見出しと用語：写り・LUT の見出し、構図の線の設定の行が押しやすいか。ゼブラ・フォーカスの言葉が出るか。
- P177 マイク：マイクの許可を断ったあと、記録形式から「設定アプリを開く」で設定アプリが開くか。
- P178 ビューア：下の列のビデオに印が出て、VoiceOver で「ビデオ」と読むか。
- P179 エラー：外部ストレージを抜いて録画を始めたとき、案内が読めるか（ほかの知らせは出しにくいので、出たときに文が分かるかを見る）。
- P180 上の行：小さな iPhone で、プロ・LUT・写りを入れたとき上の行がはみ出さないか。

## F68 4 枚同時 → カメラごとの同時撮影（2026-12-12。実装した。実機での確認待ち。実機で無音と画質を確かめるまで提出に入れない）

下の「作り」は最初の 4 枚だけの作り。2〜4 つを選べるようにした変更は、この節の終わりの「カメラごと（2〜4 つを選ぶ）」。

作り（docs/02 F68）：

- App/Camera/QuadCamera.swift。AVCaptureMultiCamSession に 4 つのカメラと 4 つの AVCaptureVideoDataOutput（420f、形式の大きさのまま受け取る）をつなぐ。写真の出力はつながない。
- 組み合わせ（QuadCamera.findPlan）：DiscoverySession（超広角・広角・望遠・2 眼・3 眼・TrueDepth、位置は指定なし）の supportedMultiCamDeviceSets から、
  後ろの超広角・広角・望遠と前の広角が 1 つの組に入っているものを先に探す（.separate。入力 4 つ）。無ければ 3 眼のまとめたカメラ＋前の広角の組（.triple）を探し、
  まとめたカメラの入力の ports(for:sourceDeviceType:sourceDevicePosition:) で中の 3 本のつなぎ口を別々の出力につなぐ（形式はまとめたカメラの 1 つを 3 本で使う）。起動後に 1 回だけ調べる（static let plan）。
- 形式（QuadCamera.fit）：受け取るコマの上限を 280 万・160 万・130 万・35 万画素の順、フレームレートを 30・15 の順に試す。各カメラには、同時撮影に使えて（isMultiCamSupported）
  その fps を出せる 8bit の 4:2:0 の形式のうち上限までのものを、4:3 → 大きさ → ビニング（isVideoBinned。負荷が軽い）の順に選ぶ。
  hardwareCost ≤ 1 かつ systemPressureCost ≤ 1 になった最初の段を使う。systemPressureCost が 1 以下になる段が無ければ、hardwareCost ≤ 1 の最初の段に戻す。
  hardwareCost がどの段でも 1 を超えたら QuadCamera.unfit を立て、アプリを閉じるまで「4 枚」を出さない（CameraModel.quadAvailable）。
  ほかのセッションが同じカメラの形式を変えていることがあるので、動かすたびに当て直す。
- プレビュー：広角のコマを時計に、4 つの最後のコマを QuadCamera.grid で 2×2 に並べて FramePresenter に描く（画面と同じ縦横の大きさ。区画の中に保存する範囲＝中央 3:4 を切らずに収める）。
  画面には区画ごとの名前（QuadLabels。VoiceOver では「4 枚同時のプレビュー」と並び）を重ねる。縦横比の覆い・構図の線は出さない。右下の入れ替えのボタンは出さない。
- シャッター：CameraModel.takeQuadPhoto → QuadCamera.snapshot。4 つの最後のコマを、それぞれ中央 3:4 で切り抜いて HEIF にし、CapturedPhoto（finished = false）として
  1 枚ずつ finish に渡す（写り・縦横比・日付・撮影場所はふつうの写真と同じ仕上げ）。4 つのコマは同じ瞬間ではない（それぞれのカメラの最後のコマ。ずれは 1 コマ＝約 33ms 以内の見込み）。
- 切り替え：AppSettings.dualQuad（"camera.dualQuad"、既定オフ）。CameraModel.quadOn = quadAvailable && dualQuad。syncBackend は dualRunning のまま quadRunning を見て、
  DualCamera と QuadCamera を止めてから入れ替える。QuadCamera が形式を変えたあとに小窓の同時を動かすときは DualCamera.formatsChanged で後ろと前の形式を当て直させる。
  QuadCamera が動かせなかったら知らせて dualQuad を外し、小窓に戻す。
- 試験の画面（ProTestScreen の「4 枚同時（F68）」）：試験のセッションを止めてから、別の QuadCamera で組み合わせをつなぎ、段ごとの hardwareCost・systemPressureCost と使う形式を出す（動かさない）。コピーの文にも入る。
- 見込みの大きさ：1920×1440 の形式なら保存は 1440×1920（約 3MP、記録形式は「HEIF 3MP 4 枚」）、1440×1080 なら 1080×1440（約 1.6MP）。望遠・前のカメラは別の大きさになることがある（試験の画面の「使う形式」）。
  ビデオのコマから作るので、写真の出力の画像（複数のコマの合成・ノイズ処理）より細部が甘く、暗い所でざらつく見込み。

確かめること（iPhone で。確認用のビルド）：

- P181 試験の画面：プロの試験の「4 枚同時（F68）」で「調べる」を押し、組み合わせの一覧・4 つの組の有無・hardwareCost・systemPressureCost・使う形式を「結果をコピー」で送る（機種ごとに記録する）。
- P182 出るか：写真で「同時」をオンにし、記録形式のシートの上に「小窓」「4 枚」が出るか（組が無い機種・負荷が上限を超える機種では出ないか）。記録形式のボタンの画素数と、保存した 4 枚の寸法を記録する。
- P183 無音：「4 枚」に切り替える・シャッター・「小窓」に戻すで音が鳴らないか。
- P184 プレビュー：2×2 の並び（左上 超広角・右上 広角・左下 望遠・右下 前）と名前が合っているか、遅れ・止まりが無いか。上の行のボタン・シャッターと重なって見にくくないか。
- P185 保存：1 回押すと写真アプリと「Sotto」アルバムに 4 枚入るか。前のカメラの左右が「鏡のまま保存」の設定どおりか。縦横比（1:1・16:9）と写りが 4 枚に当たるか。
- P186 画質：ふつうの写真と比べて、細部・暗い所のざらつき・色が使える程度か（利用者の判断）。4 枚のずれ（動く物）が気にならないか。
- P187 行き来と熱：小窓 ↔ 4 枚、写真 ↔ ビデオ、ポートレートへ移って戻る、で正しく動き、小窓の同時の大きさが元に戻るか。4 枚のまま 5 分ほど出しておいて熱くならないか、続けて 10 枚撮って落ちないか。

### カメラごと（2〜4 つを選ぶ）（2026-12-12。利用者の依頼「2枚、3枚、4枚でそれぞれインアウトも選べるように。」。実装した。実機での確認待ち）

作り（docs/02 F68）：

- 名前：記録形式のシートの「4 枚」を「カメラごと」にし、その下に「カメラごとに使うカメラ」（超広角・広角・望遠・前のカメラのオン／オフ）を足した（FormatSheet.quadLensRow）。
- 選んだカメラ：AppSettings.dualLenses（"camera.dualLenses"、Lens の rawValue の配列）。nil（まだ選んでいない）のときは QuadCamera.defaultLenses
  （4 つの組があれば 4 つ。無ければ使える組のうちカメラが多いもの、同じ数なら広角を含むもの）。前の「4 枚」（dualQuad がオン）はこれで 4 つともオンのまま動く。
  dualQuad は「カメラごと」のオン／オフとしてそのまま使う。設定を最初に戻すと dualLenses も消える。
- 組み合わせ（QuadCamera.findPlan(_:in:)）：2〜4 つの 11 通りの組ごとに、起動後 1 回だけ調べて QuadCamera.plans に入れる。
  supportedMultiCamDeviceSets の組の中に、選んだレンズの 1 本ずつのカメラ（前は前の広角）が全部あればそれを使う。無ければ、選んだ後ろのレンズを全部中に持つまとめたカメラ
  （2 眼・3 眼のうち中のレンズが少ないもの）＋前の広角の組を探し、まとめたカメラの入力の ports(for:sourceDeviceType:sourceDevicePosition:) でレンズごとのつなぎ口を別々の出力につなぐ。
- 使えるか（QuadCamera.usable）：2 つ未満・組み合わせに無い・負荷で断られた（QuadCamera.isUnfit。組ごとに覚える。アプリを閉じるまで）。
  オン／オフの行は、押したあとの組が使えないときは押せず（.disabled）、理由を行の下に出す（QuadCamera.blockReason。2 つ未満になるときだけは行に出さず、説明の文と VoiceOver のヒントで伝える）。
  そのカメラがどの組にも入らないときは、AVCaptureDevice.default でカメラがあるかを見て「この機種にはありません」か「この機種ではほかのカメラと同時に使えません」。
- つなぎ直し（QuadCamera.start(lenses:mirrorFront:failed:) → prepare）：組が変わったら、動いていれば止め、入力・出力・つなぎを全部外してから新しい組をつなぐ。形式は今までどおり段ごとに当てる（fit）。
  受け取るレンズの並び（active）と最後のコマは、つなぎ直すたびにコマのキューの上で入れ替える。
- CameraModel：setQuadLens(_:on:) で dualLenses を変え、動いていれば startDual でつなぎ直す。断られたとき、負荷で断られた組で、前に動いた組（quadLastGood。状態が running で届いたときに覚える）があれば
  そこへ戻し、無ければ今までどおり dualQuad を外して小窓に戻す。待つあいだに組を変えた・同時をやめたときは、古い結果では何もしない。quadOn は「選んでいる組が使える」も条件にした。
- プレビュー（QuadCamera.cells・fitted・grid）：2 つは上下（区画は全幅×半分の高さ）、3 つは上に 2 つ・下に 1 つ（真ん中）、4 つは 2×2。各区画の中央に保存する範囲（3:4）を切らずに収める。
  時計は広角のコマ（広角を使わないときは最初のカメラ）。名前（QuadLabels）は CameraState.quadLenses の順に同じ区画へ置き、VoiceOver では「上 超広角、下 前のカメラ」のように並びを読む。
- シャッター：QuadCamera.snapshot は動いているカメラ（active）の分だけ HEIF を作り、撮れなかったカメラを missing で返す。CameraModel.takeQuadPhoto は先に 1 つ数え、届いた枚数に合わせて直す（inFlight）。
  仕上げ（縦横比・写り・LUT・撮影場所・向き・前のカメラの左右・「Sotto」アルバム）は今までどおり 1 枚ずつ finish で当てる。
- 記録形式のボタン：「HEIF 3MP 3 枚」のように、受け取っているカメラの数を出す。大きさは広角（無ければ最初のカメラ）の中央 3:4。
- 試験の画面：組み合わせの一覧に、11 通りの組ごとの有無とつなぎ方を出す。「調べる」は使える組を 1 組ずつつないで、段ごとの hardwareCost・systemPressureCost と使う形式を出す（終わったら何もつながない）。
- SilentFallback.framesOnly（F69）：カメラごとは元から写真の出力を使わないので、値に関わらず同じ。Experimental.enabled が false のときは今までどおり出さない。

確かめること（iPhone で。確認用のビルド）：

- P194 試験の画面：「調べる」で、組ごとの有無・つなぎ方・hardwareCost・systemPressureCost・使う形式を「結果をコピー」で送る（機種ごとに記録する。2 つ・3 つの組で大きい形式に収まるか）。
- P195 選ぶ行：「カメラごとに使うカメラ」に 4 つの行が出て、使えない組になる行が押せず理由が出るか（望遠の無い機種では望遠に「この機種にはありません」）。2 つのときにどちらも外せないか。前の「4 枚」を選んでいた状態から上げて、4 つともオンで始まるか。アプリを閉じて開き直しても選んだカメラが残るか。
- P196 2 つ：後ろ 2 つ（例：超広角＋広角）・後ろ 1 つ＋前（例：広角＋前）で、プレビューが上下に並び、名前が合っているか。1 回押して 2 枚入るか。
- P197 3 つ：後ろ 3 つ・後ろ 2 つ＋前で、上に 2 つ・下に 1 つの並びと名前が合っているか。1 回押して 3 枚入るか。
- P198 選び直し：動かしたまま行を入れる・外すと、すぐ新しい組でつなぎ直され、止まったままにならないか。負荷で断られた組では知らせが出て、前の組に戻り、その行が押せなくなるか。
- P199 無音：2 つ・3 つの組で、選び直し・シャッターのどちらでも音が鳴らないか。
- P200 保存の仕上げ：2 つ・3 つの組でも、前のカメラの左右が「鏡のまま保存」どおりか、縦横比（1:1・16:9）・写り・撮影場所が全部の写真に当たるか。記録形式のボタンの枚数・画素数と保存した寸法が合うか。

## F69 無音の備え（コマから写真）（2026-12-12。実装した。ふだんは切ってある。実機での確認待ち）

作り（docs/02 F69・docs/05 §8.5）：

- 切り替え：App/Support/SilentFallback.swift の `SilentFallback.framesOnly`（既定 false）。false のときは今までと同じ（足したところは全部この値で分けてある）。
- コマの出力：App/Camera/FrameStill.swift。AVCaptureVideoDataOutput（元の大きさで受け取る。形式は機種のまま）。頼まれていないあいだはコマを受け取ってすぐ返す。
  頼まれたら次に届いたコマを Display P3 の HEIF にする（長い辺 4032 まで。NightStacker.heif）。向きを変えた直後は合う向きのコマを 0.5 秒まで待ち、2 秒届かなければ「写真を撮れませんでした」。
- CaptureEngine（true のとき）：
  - reconfigure で写真の出力をつながず、FrameStill の出力を写真・書類・ふつうのビデオでつなぐ（シネマティック・スロー・空間ビデオ・タイムラプスではつながない。録画を変えないため）。
  - 写真・書類は写真のプリセットのフォーマットのまま。コマが 4032×3024 より小さければ、4:3・12MP 以下・8bit・30fps まで出せるいちばん大きいフォーマットに替える（useFrameStillFormat）。
  - capturePhoto は captureFromFrame に回す（記録の向きを出力のつなぎ口に当ててから頼む。左右は applyMirroring で写真と同じ）。captureBracket・captureAllLenses は撮らずに断る。
  - 状態：ポートレート・24MP／48MP の一覧・ProRAW・Bayer RAW・ブラケット・プロの 48MP・全レンズを「使えない」にする。写真の大きさ（photoWidth・photoHeight）はコマの大きさ。cam.frameStill はコマの出力をつないだか。
- CameraModel（true のとき）：写真の出力の準備（F57 の readiness）を見ない。構成は機種の標準の大きさ（standardPhoto）、ProRAW・プロの 48MP・連写を速くを外す。portraitOn・bayerWanted・allLensesWanted は false。
  録画中の静止画は、同時・写り・シネマティック（記録しているコマから作る）か、コマの出力をつないだときだけ（stillWhileRecordingAvailable。白い輪もそれで出し分ける）。
- 画面：記録形式のシートは使える行だけ（「HEIF 12MP」の 1 行と、ProRAW・24MP・48MP・ポートレート・AE ブラケットが使えない旨）。設定の「写真の解像度」とプロの試験の行は出ない。
- 仕上げ（縦横比・写り・LUT・年代・日付・撮影場所・アルバム）はふつうの写真と同じ finish を通る。

確かめること（iPhone で。framesOnly を一時的に true にした TestFlight のビルドで。確かめたら false に戻す）：

- P188 無音：写真（シャッター・タイマー・音量ボタン・カメラコントロール・AirPods・手のひらタイマー・連写）、書類（自動・手動）、録画中の静止画・自動の静止画、ロック画面から開いて撮る、のどれでも音が鳴らないか。消音スイッチを切った状態でも確かめる。
- P189 大きさと画質：保存した写真の寸法（背面・前面・プロの各レンズ・書類・4K と 1080p の録画中の静止画）を記録する。記録形式のボタン・シートの画素数と合うか。ふつうの写真と比べて、細部・暗い所のざらつき・色が使える程度か（利用者の判断）。
- P190 向きと左右：縦・横（左右どちら回し）・逆さで撮って、写真アプリで正しい向きか。前面の「鏡のまま保存」（F37）のオン・オフどおりか。持ち替えた直後に撮っても向きがずれないか。
- P191 仕上げ：縦横比（1:1・16:9）・写り・LUT・年代の写り（日付の写し込み・平成デジカメ風とガラケー風の小さい保存）・撮影場所・「Sotto」アルバムがふつうの写真と同じように当たるか。
- P192 出ないもの：記録形式のシートと設定に ProRAW・24MP・48MP・Bayer RAW・AE ブラケット・全レンズが出ないか。モードの列にポートレートが出ないか。プロの試験の行が無いか。スロー・空間ビデオの録画中に白い輪が出ないか。
- P193 録画と重さ：4K 60・HDR・ProRes（プロ）の録画が今までどおり録れるか（コマの出力を足しても落ちない・コマ落ちしないか）。連写を 10 秒続けて落ちないか、熱くならないか。夜・長時間露光・ベストショット・パノラマ・同時が今までどおり動くか。

## プロの確認の表示を Pro の LP に合わせる（2026-12-12。利用者の依頼。実装した。実機での確認待ち）

作り（表示だけ。記録の経路と出力のつなぎ方は変えていない）：

- ピーキング：既定を赤 (1.0, 0.18, 0.12)（LP と同じ）。選べる色は 4 つのまま。登録した既定を変えたので、選び直していない人は赤になる（「設定を最初に戻す」を前に使った人は黄が書いてあり、黄のまま）。
- ヒストグラムとウェーブフォーム：別々のスイッチ（AppSettings.histogram・waveform、表示の帯のチップ・割り当てボタン）。以前の「明るさの分布」がオンの人はヒストグラムをオン、ビデオでウェーブフォームを選んでいたらウェーブフォームもオン（migrateMeters。1 回だけ。古いキーは消す）。
  置き場所は LP と同じ左下・右下（下の操作の上）。LUT・写りの帯を開いているあいだは、右端の割り当てたボタンと重なるので隠す。箱は黒 62% に白 18% の細い縁。数え方と色は LP（site/src/lp.js の scopes・drawHist・drawWave）と同じ。
- ゼブラ：解析は「出す所」の画だけを作り（Assist.swift の zebraMask）、縞は画面で描く（ProExtraViews.swift の ZebraLayer。9pt ごと、1 秒に 0.6 周期、30fps まで）。
- フォルスカラー：段と色を LP と同じに。明るさは Rec.709 の重み（Luma.gray）にしてから対応表を引く。凡例に範囲（%）を足し、2 行に。
- 数値の帯（ProTopBand）：プレビューの上端に接する黒 62% の帯。等幅の 1 行（AF/MF・f/1.78・ISO 400・1/50・5600K・EV・白とび 0.0%・● SILENT）。入りきらない幅では白とび・SILENT（ビデオではシャッター角度）を 2 行目に。
  絞りは lensAperture を小数 2 桁で末尾の 0 を省く。白とびの割合は明るさ 97% 以上の画素で、確認の表示を 1 つでも出しているときだけ出る（解析の出力をつないでいるときだけ測れるため）。
- 解析は今までどおり 0.12 秒ごと・小さな画（縁取り・縞・偽色は幅 480、数えるのは幅 128）。

確かめること（iPhone で）：

- P201 帯：プロに入ると上端に 1 行の帯が出て、AF/MF・f/1.78（機種の値）・ISO・1/50・K・EV が読めるか。値を押すと今までどおり操作の帯が開くか、長押しで戻せるか。6.1 型の縦で 2 行目に白とびと ● SILENT が回るか。VoiceOver で日本語の名前（フォーカス・絞り・ISO・シャッター速度・ホワイトバランス・露出補正・白とび・シャッター音なし）で読まれるか。
- P202 白とび：表示のどれかをオンにすると「白とび 0.0%」が出て、明るい窓に向けると黄色になって増えるか。
- P203 ヒストグラムとウェーブフォーム：写真・ビデオの両方で、片方だけ・両方を出せるか。左下・右下に出て、倍率・シャッター・モードの列と重ならないか（4:3 の写真、16:9 のビデオ、操作の帯を開いたとき）。前のビルドで「明るさの分布」をオンにしていた端末で、更新後にヒストグラム（とウェーブフォーム）がオンになっているか。
- P204 ゼブラ：明るい所に斜めの縞がゆっくり流れるか。設定の 90／95／100% で出る所が変わるか。「視差効果を減らす」で縞が止まるか。録画中もプレビューがかくつかないか、熱くならないか。
- P205 ピーキングとフォルスカラー：更新後に縁取りが赤か（黄を選んでいた人は黄のまま）。フォルスカラーの色と凡例（範囲つき 2 行）が LP と同じ見え方か。
- P206 無音：表示を全部オンにした状態で、写真・録画の開始と終了・録画中の静止画で音が鳴らないか（表示だけの変更だが念のため）。

## 2026-12-12 各モードの点検と直し（4 つの点検の結果。実装した。実機での確認待ち）

LUT・写り・年代・自前の書き込み（A）：
- A1 書き込みの expectsMediaDataInRealTime：入れなかった。iOS 27 で非推奨（代わりの appendImmediately の受け口をもう使っている）。入れると警告が出る。
- A2 録画中にカメラが中断されたら、LUT・写りの録画とタイムラプスをそこまで保存する（「カメラが中断されたので、そこまでを保存しました。」）。
- A3 録り始めから保存が終わるまでをバックグラウンドの作業にした（HostActions.beginBackgroundWork。ロック画面の拡張では何もしない）。MovieFileOutput と自前の書き込みの両方。
- A4 最初のコマより前の音を 1 秒まで取っておき、書き始めたあと時刻の合う分を書く（LUTPipeline の pendingAudio）。
- A5 LUT を当てるフィルタの控えを 4 つまでにした（写りと LUT が毎コマ取り合わない）。
- A6 録画中のプレビューは、自前の小さいバッファに描いてから出す（カメラのバッファをすぐ返す。FramePresenter.present の detach）。
- A7 プレビューの層と描き先の色空間を Display P3 にした。A8 描く大きさは drawable のテクスチャから取る。
- A9 LUT と縦横比の写真は、切り抜きと LUT を 1 回の読み書きで（ゲインマップ・マットは切り抜いて引き継ぐ）。
- A10 HEIF に書く画像は不透明として作る（OpaqueImage。透明の面を持たせない）。

ビデオの形式・音（B）：
- B1 タイムラプスは外部ストレージに録らない。B2 ProRes の領域の補充は録画中にしない（終わったあとに）。
- B3 ProRes の領域を使うかは、組み直しの中で形式を決めた直後に決める。録り始めでは使えない理由（busyReasons）だけ確かめる。
- B4 プロの音の設定を外すときは setOutputSettings(nil)（セッションに任せる）。前の設定を当て直さない。
- B5 マイクのチャンネルを決めてから風の音を減らす設定を当てる（モノラルでは効かないかもしれない。未確認）。
- B6 選んだマイクでほかの音と混ぜるときは本体のスピーカーへ。ビデオを出たら音声を手放してほかのアプリに知らせる。
- B7 LUT を当てる録画は 60fps まで。B8 暗い所の自動のフレームレートは Log・ProRes では使わない。
- B9 空間ビデオは横向きでだけ録る。縦のときは「横に持って撮ってください」を出し、押しても録らない。
- B10 空間ビデオでマイクのチャンネルを選ぶ：見送った。Apple の文書で、空間ビデオと多チャンネルの音を一緒に使えると確かめられなかった。
- B11 外部ストレージの説明を、出している形式（ProRes 4K 30）に合わせた。B12 空間ビデオの形式を 1920×1080・30fps に絞った。
- B13 スローの録画中は静止画のボタンを出さない。B14 4K の H.264 は 60fps まで。

コマから作る撮り方（C）：
- C1 同時・カメラごとの静止画は、コマを受け取るキューでは画だけ取り、HEIF は別のキューで作る。
- C2 同時を止めた・後ろの形式を替えたときは前のコマを捨て、始める前のコマで写真を作らない。
- C3 タイムラプスは最初の 2 コマと、向きの合わないコマを書き込みの大きさを決める前に捨てる。
- C4 同時の写真の形式も、負荷（systemPressureCost）1 以下を先に選ぶ。C5 同時の写真のプレビューも自前の小さいバッファに描く。
- C6 パノラマの終える・やめるもエンジンのキューを通す（すばやい 2 回押しで止まる）。
- C7 ベストショットの控えを片付けで消し、押してから決めた時間＋1 秒で必ず終える（集めた分から選ぶか、失敗にする）。
- C8 夜で 12 枚より多く重ねるとき（星空・長時間露光）は 32 ビットの浮動小数点で足す。
- C9 パノラマの置き場を 2000 画素ずつ広げる。仕上げで置き場の写しを作らない。
- C10 前のカメラではパノラマを出さない。C11 同時・カメラごとの写真は、LUT・写りを当てないときは Display P3 で保存する。
- C12 夜の HEIF に小さい見本の画を入れる。C13 コマから作る写真（無音の備え）の HEIF を別のキューで作る。
  出力を写真を撮るときまで止めておくのは見送った（押してすぐのコマが要る作りのため）。
- C14 ベストショットの顔の写りは、長い辺 1280 に縮めた画で測る。C15 同時撮影は熱いと 24fps、とても熱いと 15fps に下げる。

シネマティック・ポートレート（D）：
- D1 写り・LUT を当てないシネマティックは MovieFileOutput で録る（背景のボケはカメラがコマに付ける）。一時停止できる。録画中の静止画は出さない。
- D2 あとからピント直しを使えないことは、カメラごとに覚える（「このカメラでは…」）。
- D3 反対側のカメラでポートレート・シネマティックを使えないときは、前後の切り替えを出さない。反対側で動いたときは知らせる。設定の前後は本当に変わったときだけ書く。
- D4 組み直しの最後にシネマティックが有効かを確かめ直し、切れていればふつうのビデオにして知らせる。
- D5 ポートレートの奥行きは、形式を決める組み直しの中で有効にする（だめなら今までどおりあとで）。写真の仕上げ中はポートレートの切り替えを断る。
- D6 シネマティックで写りだけを替えたときに組み直さない：直すことがなかった。写りの種類を替えても構成は変わらず組み直さない。写りのオン・オフは D1 で録り方が変わるので組み直しが要る。
- D7 レンズ（ボケ）を当てないポートレートは、奥行きを写真に入れる。D8 ポートレートの 48MP を撮れないときは 12MP に戻して知らせる。
- D9 ポートレートを使えないときに知らせる。D10 プレビューのボケをやめたのは、同じポートレートのカメラのあいだだけ。
- D11 ロック中はシネマティックの形式を使わない（ふつうのビデオの形式）。

確かめること（iPhone で）：

- P208 無音：LUT・写りの録画、シネマティック（写りなし・あり）、ポートレート（レンズなし・あり・48MP）、同時の写真、夜、パノラマ、ベストショットで、撮る・録り始め・止める・保存で音が鳴らないか。
- P209 中断：LUT・写りの録画中とタイムラプスの録画中に電話を受ける（または FaceTime）。そこまでが保存され、知らせが出るか。
- P210 バックグラウンド：録画を止めてすぐホーム画面へ。戻ると写真アプリに録画が入っているか（MovieFileOutput・LUT の両方）。
- P211 音の頭：LUT・写りの録画で、録り始めの直後の声が切れていないか。
- P212 プレビュー：LUT と写りを両方当てて 4K 30 で 1 分録る。かくつき・コマ落ち・画面の色の浅さ（P3 の赤・緑）がないか。
- P213 写真：LUT と 16:9 の写真が 1 回で仕上がり、HDR（ゲインマップ）が残るか。写真アプリの情報で透明の面がないか。
- P214 空間ビデオ：縦では「横に持って撮ってください」が出て録れず、横では録れるか。Vision Pro・写真アプリで立体になるか。
- P215 ProRes：外部ストレージでない ProRes で 2 回続けて録れるか。録画のすぐあとに次の録画を始めても止まらないか。
- P216 マイク：選んだマイクで「ほかの音と混ぜる」をオンにして録ると音が本体のスピーカーから出るか。ビデオから写真に移るとほかのアプリの音楽が戻るか。
- P217 シネマティック（写りなし）：録画を一時停止・再開でき、保存した動画のボケが写真アプリで編集できるか。静止画のボタンが出ないか。
- P218 前後：前だけ・後ろだけがポートレートやシネマティックに対応する機種で、切り替えのボタンが消えるか。反対側で動いたときに知らせが出るか。
- P219 ポートレート：レンズなしで撮った写真を写真アプリで開き、ポートレートの効果（ボケの調整）が使えるか。仕上げ中にモードを替えると断られるか。
- P220 同時：熱いときに 24・15fps に下がっても録画と写真が続くか。止めたあとすぐの写真が前のコマにならないか。
- P221 タイムラプス：横持ちで始めても最初のコマが縦にならないか。
- P222 夜：星空（15 秒）で暗い所の段（縞）が出ないか。写真アプリで小さい見本の画がすぐ出るか。
- P223 パノラマ・ベストショット：パノラマですばやく 2 回押すと止まるか。前のカメラでパノラマが出ないか。ベストショットで押したあと止まったままにならないか。


## 2026-12-12 6 観点の点検と直し（2 回目）（実装した。実機での確認待ち）

無音・落ちる所・止まったとき・設定・画面と読み上げの 6 観点で見直した結果。各 1 行（した／しなかった）。

無音：
- S1 した：録画中の静止画と自動の静止画（F42）は、LUT・写りの録画（AVAssetWriter）とシネマティックでは記録しているコマから作る。写真の出力で撮るのは MovieFileOutput の SDR・60fps まで・ProRes でない・ふつうのビデオだけ。HDR・Log・ProRes・100fps 以上・スロー・空間ビデオでは静止画のボタンを出さない（コマの出力を足すと録画を変えるので、つながない）。
- S2 した：AirPods などのボタン（onCameraCaptureEvent）で撮るとき、録画中は defaultSoundDisabled でシステムの既定の音を消す。https://developer.apple.com/documentation/swiftui/view/oncameracaptureevent(isenabled:defaultsounddisabled:primaryaction:secondaryaction:)
- S3 した：録画中は振動を出さない（撮れた合図・一時停止・水平・プロの目盛り）。

落ちる所：
- C1 した：同時撮影（DualCamera・QuadCamera）のフレームレートは、遅くするときは最長から、速くするときは最短から当てる（setFixedFrameDuration にまとめた）。
- C2 した：長時間露光の露出時間を、フォーマットの最短・最長（CMTime のまま）に収める。
- C3 した：同時撮影から戻ったら、エンジンが入力をつなぎ直してプリセットと形式・フレームレートを当て直す。

止まったとき：
- L1 した：同時撮影の中断・エラーで録画を閉じて保存し、止まる前のコマを捨てる。熱では写りの有無にかかわらず同時撮影の録画を止めて保存する。
- L2 した：LUT・写り・同時・タイムラプスの書き手は 2 秒ごとに断片を書く。失敗したら長さを確かめ、あればそこまでを保存して知らせる。
- L3 した：本体の空きが 300MB を切ったら録画を止めて保存し「空きが少ないので録画を止めて保存しました」。外部ストレージへの録画は除く。
- L4 した：カメラのエラーでも LUT・写りの録画とタイムラプスを閉じて保存。作り直し以外のエラーは 1 回動かし直し、だめなら「カメラが止まりました。もう一度開いてください」（同時撮影も）。
- L5 した：録画中に音の形式（サンプルレート・チャンネル数）が変わったら、書き手を失敗させずにそこからの音を書かず「マイクが変わったため、ここからの音は入っていません」を 1 回出す（LUT・写り・同時）。
- L6 した：ロック中の拡張のふつうの録画は、置き場（sessionContentURL）に直接書く（ロック中は LUT・写りの録画とタイムラプスを出さない）。MovieFileOutput は既定の 10 秒ごとに断片を書く。
- L7 した：ロック中の置き場の読めないビデオは「保存できなかったビデオ」へ移して数を 1 回知らせる。写真の許可が無いときはアプリを開いているあいだ 1 回知らせる。
- L8 した：写真の仕上げ中（0→1 枚）は裏で動き続ける仕事を始め、0 枚で終える。
- L9 した：写真アプリへの保存を断られていれば、シャッター・連写・手のひらタイマーの前に知らせて撮らない。
- L10 した：同時撮影で録画中に録画を頼まれたら失敗を返す（「準備中」が戻る）。色の固定の控えも消さない。
- L11 した：カメラが止まったらタイマーをやめる。数え終わったときに撮れなければ撮らずに知らせる。
- L12 した：起動時に一時フォルダに残った shizuka-*.mov を「保存できなかったビデオ」へ移す（空のものは消す）。
- L13 した：ロック中は同時撮影のビデオと、LUT・写りのビデオを出さない。

設定：
- T1 した：Experimental.enabled が false なら、覚えていたタイムラプスを読み込みでふつうのビデオにし、videoSpec・proAllowedMode・timelapseOn も同じ条件にした。
- T2 した：プリセットの絞りは Experimental.enabled のときだけ当てる。
- T3 した：LUT を当てて録るあいだは、記録形式のシートの形式を「HEVC」と出し「LUT のあいだは HEVC で録ります」。LUT の帯にも出す。ProRes 用の領域・残り時間の見積もりも HEVC として扱う。
- T4 した：LUT・写りの録画のフレームレートは 24・30・60 の近い値（25→24、48・50・100・120→60。のちに 24・30 だけにした。下の「4K 60 の LUT の録画」）。違う値で録るときは LUT の帯に理由を出す。そのあいだはシートに録れる値だけ出す。
- T5 した：設定の「構図の線と枠」で変えたら、プロのあいだはおまかせの控えも同じにする。三角形・らせんの向きも控えて戻す。
- T6 した：前のカメラにポートレートの 48MP が無くても設定を消さない（12MP で撮って、カメラごとに 1 回知らせる）。
- T7 した：外部ストレージに録る設定でつながっていなければ、録る前に「本体に録ります」と知らせる。外部ストレージ・ファイルアプリへ入れる録画では写真アプリの許可を確かめない。
- T8 した：設定の「写真の解像度」に、プロでは使わないことと ProRAW の大きさ（48MP か 12MP）を書いた（行は残した）。
- T9 した：Experimental.enabled が false のとき、カメラコントロールの説明に「ISO とシャッター速度は、ビデオのときだけ」を足した（選択肢は残した。写真ではいままでどおり割り当てない）。
- T10 した：タイムラプスの解像度を、ふつうのビデオとは別に覚える（4K か 1080p）。
- T11 した：スロー・空間ビデオを使えずにふつうのビデオに戻したとき、知らせる。
- T12 した：線の濃さの既定は 40%（docs/02 F32 と GuideOverlay の初めの値）。

画面と読み上げ：
- U1 した：幅 420pt 未満では「無音」を記号だけにし（読み上げは同じ）、タイマー・同時・ライトが 2 つ以上あれば 1 つのメニューにまとめた。記録形式のボタンは文字の幅を保つ。縦横比のボタンは動かしていない。
- U2 した：録画の時間を同じ行に並べ、「無音・マイクなし」と重ならないようにした。
- U3 した：プロの帯と数値の帯の地を黒 85% に。選んでいないモードの名前を白 75% に。
- U4 した：ProValueCell を 44pt 四方、フレームレートの選択を高さ 44pt に。
- U5 した：プロの帯に、値を横に送れる並びを最後の候補として足した（「表示」は右端に残る）。
- U6 した：静止画・一時停止・前後の入れ替え・カメラの切り替え・画面を暗くする・割り当てボタン・プロ・帯の値・帯のボタンに大きな文字の表示を付けた。
- U7 した：SNS の目安の名前とパノラマの説明に黒 50% の地を敷いた。
- U8 した：倍率の選んでいるボタンがいまの倍率を読み、上下のスワイプでとなりの倍率へ移る。
- U9 した：構図のアドバイスと注意の帯を、録画中でなければ VoiceOver で読む。
- U10 した：記録形式のシートで、押しても何も起きない行をボタンでない行（選択中）にした。
- U11 した：ビューアの下の記号を文字の大きさ（title3）に合わせ、「文字を選ぶ」をオン・オフのボタンとして読む。
- U12 した：「Bayer RAW は」に直した。
- 変えていない：プロの帯の「● SILENT」と、内蔵の LUT の英語の名前（利用者の決定）。

確かめること（iPhone で）：

- P225 無音（S1）：HDR・4K 120・ProRes・空間ビデオの録画中に静止画のボタンが出ないか。LUT・写りの録画中の静止画と自動の静止画（F42）で音が鳴らず、LUT・写りの付いた画で保存されるか。ふつうの 4K 30 SDR の録画中の静止画も無音か。
- P226 AirPods（S2）：録画中に AirPods の軸を押して止めたとき、イヤホンにも録画にもシステムの音が入らないか。
- P227 振動（S3）：録画中に静止画・一時停止・水平・プロの目盛りで震えないか。録画していないときは今までどおり震えるか。
- P228 同時のフレームレート（C1・C3）：同時撮影を熱くして 24・15fps に下げても落ちないか。同時をやめたあと、4K 60・48MP の写真が正しい大きさとフレームレートに戻るか。
- P229 長時間露光（C2）：明るい所・暗い所で長時間露光を撮って落ちないか。
- P230 中断とエラー（L1・L4）：同時撮影の録画中に電話を受ける。そこまでが保存され、知らせが出るか。
- P231 断片（L2）：LUT・タイムラプスの録画中にアプリを強制終了し、次の起動で「保存できなかったビデオ」に移った分が再生できるか（L12）。
- P232 空き（L3）：空きを少なくして録画し、300MB を切ったところで止まって保存され、知らせが出るか。
- P233 マイク（L5）：LUT・写り・同時の録画中に AirPods をつなぐ・外す。録画が止まらず、知らせが 1 回出て、そこまでの音が入っているか。
- P234 ロック中（L6・L7・L13）：ロック中に録画を始めて画面を消す・拡張を終わらせる。アプリを開くと写真アプリに入るか、読めない分は「保存できなかったビデオ」に移って知らせが出るか。同時・LUT・写りのビデオが出ないか。
- P235 写真の保存（L8・L9）：撮ってすぐホームに戻っても写真が入るか。写真の許可を断ったときシャッターで知らせが出て撮らないか。
- P236 タイマー（L11）：タイマー中に電話・コントロールセンターでカメラが止まるとタイマーがやめになるか。
- P237 設定（T1〜T11）：タイムラプスの解像度がふつうのビデオと別に残るか。LUT で ProRes を選んでいると「HEVC」と出るか。25・50・120fps で LUT を当てると 24・60fps で録られ、帯に理由が出るか。プロで設定から線を変えてプロを出ても残るか。前のカメラのポートレートのあと後ろで 48MP に戻るか。外部ストレージを外して録ると知らせが出るか。
- P238 画面（U1〜U11）：393pt・402pt・440pt の機種で上の行が重ならず、記録形式が切れないか。メニューからタイマー・同時・ライトを替えられるか。録画中の時間が「マイクなし」と重ならないか。大きな文字でプロの帯の「表示」が押せるか。VoiceOver で倍率をスワイプで替えられ、注意の帯が読まれるか。

### 2026-12-12 実機の報告：4K 60 の LUT の録画でコマが大量に落ちた（ビルド 69）

- 報告：プロで LUT（Sotto）を当て、4K 60 SDR で約 20 秒録ると「LUT を当てる処理が追いつかず、1013 コマを落としました」。ヒストグラム・波形・グリッドを出していた。
- 原因（推測）：LUT の録画は 1 コマずつ Core Image で当てて HEVC に書く。4K 60 ではそれが間に合わない。さらに確認の表示（AssistAnalyzer）が、記録と同じ 4K のコマをもう 1 本受け取っていて、カメラのバッファと処理を取り合っていた。
- 直し：
  - LUT・写りを当てる録画は 24・30fps だけにした（48 以上は 30。T4 の 60 をやめた）。選んだ値と違うときは LUT の帯に理由を出す（writerRateNote）。
  - 確認の表示の出力は、画面の大きさのコマを受け取る（deliversPreviewSizedOutputBuffers。https://developer.apple.com/documentation/avfoundation/avcapturevideodataoutput/deliverspreviewsizedoutputbuffers ）。
- 確かめること：
  - P239：プロで LUT を当て、4K 30 で確認の表示（ヒストグラム・波形・ピーキング・ゼブラ）を全部出して 1 分録り、コマが落ちないか。落ちたら件数を知らせる。
  - P240：確認の表示（ピーキング・ゼブラ・フォルスカラー・ヒストグラム・波形）が、これまでと同じ位置と細かさで出るか。


### 2026-12-12 実機の報告：1080p 30 の LUT の録画でも 4 コマに 1 つ落ちた（ビルド 70）

- 報告：プロで LUT（Sotto）、1080p 30 SDR、ピーキング・ゼブラ・偽色のボタン、ヒストグラム・波形、グリッドを出して約 35 秒録ると「LUT を当てる処理が追いつかず、250 コマを落としました」（約 24%）。1080p 30 の 3D LUT は GPU には軽いので、重さではなく作りが原因。
- 原因の見立て（コードから。実機では測っていない）：
  - いちばん大きいと見るもの：LUTMovieWriter.appendVideo が `context.render(image, to: pb)` を**カメラのキューの上で GPU が終わるまで待っていた**。同じ GPU には画面の描画（FramePresenter）・画面用の写し（detach）・確認の表示（AssistAnalyzer の輪郭・ゼブラ・偽色・測る処理）が積まれるので、待ちが 1 コマの時間（33 ms）を超えることがある。そのあいだカメラのキューは止まり、alwaysDiscardsLateVideoFrames によってカメラが次のコマを捨てる（カメラ側の落ち。同じキューの音も遅れる）。
  - 受け口が詰まる（appendImmediately が false。書き込み側の落ち）：起こりうるが、どれだけ起きているかは分からない。iOS 27 では expectsMediaDataInRealTime は非推奨で、受け口の appendImmediately がその代わり（Xcode の知らせ）なので、付け足すものは無い。今回から数を分けて知らせる。
  - ありうるもの（小）：書くバッファの置き場（CVPixelBufferPool）に最小の数を決めていなかった。足りなければ作るので「無くて落ちる」ことはまず無いが、1 秒使わないバッファは捨てられ、録画の最中に作り直す（4K で 1 枚 30MB ほど）。
  - ありうるもの（小）：カメラのバッファの持ちすぎ（OutOfBuffers）。当てている途中のコマ・画面の写し・出し直すコマ（ガラケー風）がカメラのバッファを持つ。
  - 確認の表示は別のキュー（shizuka.assist）なので、カメラのキューは止めない。GPU を取り合うだけ。
- 直し：
  - GPU で当てる処理は始めるだけにした（`CIContext.startTask(toRender:from:to:at:)` と `CIRenderDestination(pixelBuffer:)`）。待つ・書く・閉じるは書き手の書き込みのキュー（`shizuka.lut.write`、順番どおり）で行う（`CIRenderTask.waitUntilCompleted()`）。当てている途中のコマは 3 つまで（超えたら落として数える）。カメラのバッファは当て終わるまでだけ持つ。
  - 記録の始まり（startSession）・音・コマはどれも書き込みのキューに積むので順番が保たれる。始まる前に届いた音（pendingAudio）は、始まりを積んだあとに積む。止めるときは、積んであるコマ・音を書き終えてから入力を閉じる。
  - 書いたコマを画面に出す・録画中の静止画（lastWritten）・ガラケー風の出し直すコマ（heldFrame）は、書けたときに書き込みのキューから受け取る（次の録画が始まっていたら使わない）。
  - 書くバッファの置き場に最小 6 枚（当てている途中 3＋静止画 1＋出し直し 1＋画面の写し 1）を決め、録画の準備のあいだに作っておく。
  - 確認の表示は、GPU の順番を低くし（`.priorityRequestLow`）、LUT・写りの録画中は 0.25 秒ごと（ふだんは 0.12 秒ごと）、録画のコマを当てている途中は測らない。
  - 前後同時の録画（DualCamera）も同じ書き手なので、同じく待たなくなった。タイムラプスは GPU で当てずにカメラのコマをそのまま書くので変えていない。
  - 落ちたコマは、カメラ側（kCMSampleBufferAttachmentKey_DroppedFrameReason の FrameWasLate・OutOfBuffers・Discontinuity）と書き込み側（順番待ち・受け口の詰まり・バッファ不足・GPU）に分けて数え、知らせに内訳を出す（例：「LUT を当てる処理が追いつかず、250 コマを落としました（カメラ側 200・書き込み側 50。カメラ側は遅れ 200、書き込み側は詰まり 50）。」）。最初のコマを書く前の Discontinuity は数えない。
- 使った Apple の説明：
  - https://developer.apple.com/documentation/coreimage/cicontext/starttask(torender:from:to:at:)
  - https://developer.apple.com/documentation/coreimage/cirendertask/waituntilcompleted()
  - https://developer.apple.com/documentation/coreimage/cicontextoption/priorityrequestlow
  - https://developer.apple.com/documentation/corevideo/kcvpixelbufferpoolminimumbuffercountkey
  - https://developer.apple.com/documentation/coremedia/kcmsamplebufferattachmentkey_droppedframereason
  - https://developer.apple.com/documentation/avfoundation/avcapturevideodataoutput/alwaysdiscardslatevideoframes
- 確かめること：
  - P241：ビルド 70 と同じ条件（プロ、LUT「Sotto」、1080p 30 SDR、ピーキング・ゼブラ・偽色・ヒストグラム・波形・グリッド）で 1 分録る。落ちたら知らせの内訳（カメラ側・書き込み側と理由）を書き写す。
  - P242：同じ条件で 4K 30。落ちたら内訳を書き写す。
  - P243：録ったビデオの最初の 1 秒に音が入っているか、音と口の動きがずれていないか、最後のコマまで入っているか。
  - P244：LUT の録画中に録画中の静止画を撮ると、そのときの画面（LUT を当てたコマ）が写真になるか。
  - P245：ガラケー風・日付ありで録り、画面と記録が 15fps 相当に見えるか、前のカメラで日付が読める向きか。
  - P246：録画中の確認の表示（ヒストグラム・波形・ゼブラなど）が止まらずに動くか（1 秒に 4 回ほどに減る）。
  - P247：前後同時の録画（ビデオ）で 1 分録り、コマが落ちないか、音がずれないか。
  - P248：「コマが落ちたら止める」の設定で録り、落ちたときにそこまでが保存されるか。

### 2026-12-12 実機の報告：LUT の録画で抜けたのはすべて書き込み側の「詰まり」だった（ビルド 72。直した。実機での確認待ち）

- 報告（P241・P242 の内訳。Experimental.enabled の知らせ）：
  - プロ、LUT「Sotto」、1080p 30 SDR、約 69 秒：「LUT の処理が追いつかず、487 コマが抜けました。（試験中の内訳：カメラ側 0・書き込み側 487。書き込み側は詰まり 487）」（約 23%）。
  - 4K 30 SDR、約 115 秒：1010 コマ、すべて書き込み側の詰まり（約 29%）。
  - カメラ側・GPU の順番待ち・バッファ不足は 0。抜けたのは全部、受け口の `appendImmediately` が false を返したコマ。
- 原因（コードと Apple の説明から。実機では測っていない）：
  - iOS 27 で `expectsMediaDataInRealTime` が非推奨になり（説明は「受け口の appendImmediately を使う」）、274d652 で外した。実時間の印が無いと、書き手は音とコマを交互に並べるため、コマの受け口は音が追いつくまで「受け取れない」を返すことがある。
  - 音も `appendImmediately` で書き、受け取れないときは**黙って捨てていた**。音が欠けると音はさらに遅れ、コマの受け口が受け取れない時間が延びる。コマは待たずに落としていたので、4 コマに 1 つほどが抜けた。
  - 同じ作りで、録画の途中でマイクが変わったとき（L5。そこからの音を書かない）は、音の受け口を閉じていなかったので、コマがずっと受け取られないおそれもあった。
- 直し（App/Camera/LUTPipeline.swift の LUTMovieWriter。前後同時の録画 DualCamera も同じ書き手）：
  - 受け取れないコマを落とすのをやめ、受け取れるまで待って書く（`PixelBufferReceiver.append(_:with:)`、音は `SampleBufferReceiver.append(_:)`）。書くのはコマ・音それぞれ 1 つのタスク（AsyncStream で届いた順に）。コマと音を 1 つのタスクにしないのは、コマが音を待っているあいだ、その後ろに並んだ音を書けずに止まってしまうため。
  - GPU で当て終わるのを待つのは、これまでどおり `shizuka.lut.write`（順番どおり）。当て終わったらカメラのバッファを放してから書く列に並べる（書く順番を待つあいだカメラのバッファを持たない）。
  - 書く順番を待てるコマは、時間 0.35 秒まで、数はメモリ 256MB 分まで（4K で 7 枚、1080p で 12 枚。4〜12 枚）。超えたときだけ、新しいコマを落として「書き込み側 順番待ち」と数える。GPU で当てている途中が 3 つを超えたときは「GPU 待ち」。受け口の「詰まり」はもう起きないので、内訳から外した。
  - 音は黙って捨てない。並んだ音が 128 個（2〜3 秒分）を超えたときだけ落として数え、閉じたときに「書き込みが追いつかず、音が途切れた所があります。」を出す（内訳は「音は順番待ち N」）。
  - 書くバッファの置き場の最小の数は、書く順番を待てる数＋3（録画中の静止画・ガラケー風の出し直し・画面の写し）。準備のあいだに作っておく。
  - 記録の始まり（startSession）は、最初に書くコマのときに持ち主のキューで決めてから書くタスクを作る（まだ何も書いていないので順番が保たれる）。始まる前に届いた音（pendingAudio）はそのあと並べる。
  - 止めるとき：受け付けをやめる → 音の列を閉じ、並んだ音を書き終えたら音の受け口を閉じる（書き手が音を待ってコマを止めないように）→ 当て終わりを待っているコマを並べ終えてからコマの列を閉じ、並んだコマを書き終える → endSession・コマの受け口を閉じる・finishWriting。マイクが変わったときも、そこで音の受け口を閉じる。失敗したときは並んだものを書かずに捨ててから閉じる（書けた所までは残す）。
  - 画面に出す・録画中の静止画（lastWritten）・ガラケー風の出し直し（heldFrame）は、当て終わって書く列に並んだコマを使う（並んだコマは、書き手が失敗しない限りすべて書く）。書く順番を待つ分だけ画面が遅れることはない。
  - カメラのキューは書き手を待たない（セマフォで止めない）。
  - タイムラプスは変えていない：受け口が受け取れないときはそのコマを書かず、間隔を進めずに次のカメラのコマで書き直す（黙って抜けない）。音も無く、交互に並べる待ちも起きない。
- 使った Apple の説明：
  - https://developer.apple.com/documentation/avfoundation/avassetwriterinput/pixelbufferreceiver/append(_:with:)
  - https://developer.apple.com/documentation/avfoundation/avassetwriterinput/pixelbufferreceiver/appendimmediately(_:with:)
  - https://developer.apple.com/documentation/avfoundation/avassetwriterinput/samplebufferreceiver/append(_:)
  - https://developer.apple.com/documentation/avfoundation/avassetwriterinput/pixelbufferreceiver/finish()
  - https://developer.apple.com/documentation/avfoundation/avassetwriterinput/expectsmediadatainrealtime
  - https://developer.apple.com/documentation/avfoundation/avassetwriterinput （複数のトラックを交互に並べること）
- 確かめること：
  - P255：ビルド 72 と同じ条件（プロ、LUT「Sotto」、1080p 30 SDR、確認の表示を全部）で 1 分録る。抜けたら知らせの内訳（GPU 待ち・順番待ち・音）を書き写す。
  - P256：同じ条件で 4K 30 を 2 分。抜けたら内訳を書き写す。
  - P257：録ったビデオで、音が途切れず、音と口の動きがずれていないか（最初の 1 秒と最後まで）。「音が途切れた所があります」が出ないか。
  - P258：止めてから保存の知らせが出るまでの時間が、これまでと変わらないか（数秒以上かからないか）。
  - P259：録画中に AirPods をつなぐ・外す。そこから音が無くなってもコマが抜けずに最後まで録れるか、知らせに「途中から音が入っていません」が出るか。
  - P260：録画中の静止画・ガラケー風（15fps 相当）・前後同時の録画（1 分）が、これまでどおり撮れて、コマが抜けないか。
  - P261：「コマが落ちたら止める」の設定で録り、止まったときにそこまでが保存されるか。

### LUT の録画で 4K 30 のコマが抜ける（2026-12-12、ビルド 73 の報告）

- 報告：プロ・LUT（Tobacco）・確認の表示を全部出して 4K 30 SDR で録ると「294 コマが抜けました（カメラ側 0・書き込み側 294。書き込み側は順番待ち 294）」。
  ビルド 72 の 4K 30（1010 コマ、すべて詰まり）からは減ったが、書く受け口が 30fps で受け取り続けられていない。
- 推測した原因：書くコマを BGRA で渡していたため、HEVC の符号化の前に 4K の色の変換が毎コマ要る。2 秒ごとの断片の書き出しのあいだ受け口が止まると、0.35 秒の待ちの列があふれる。
- 直し：
  - 書くコマを YUV 4:2:0（ビデオの範囲、BT.709 の印付き）にした。符号化器がそのまま受け取れ、1 枚の大きさも BGRA の 4 割弱になる。
  - 待てる時間を 0.8 秒、待てる枚数を最大 24 枚（使うメモリは 320MB まで）にした。
- 確かめること：
  - P262：同じ設定（4K 30・LUT・確認の表示を全部）で 2 分録り、抜けたコマの数と内訳。
  - P263：録った動画の色が、録画前の画面と同じか（YUV にしたことで、色がずれたり、暗い所が浮いたりしていないか）。
  - P264：録画中の静止画と、ガラケー風の録画の画面が、前と同じ色で出るか。
- ビルド 74 の報告：フォルスカラーを足すと 3 コマ抜ける（内訳は未受領）。
  - 直し：録画中は縁取り・縞・偽色を幅 360 で描く（ふだんは 480）。1 つ描くごとに録画のコマが GPU を待っていないかを見て、待っていたら残りは描き直さず前の画を出す。
  - P265：4K 30・LUT・確認の表示を全部（フォルスカラーを含む）で 2 分録り、抜けたコマの数と内訳。録画中の縁取り・縞・偽色が粗く見えすぎないか。
- ビルド 75 の報告：4K 30・LUT・確認の表示を全部で、抜けたのは 1 コマ（書き込み側の順番待ち 1）。ビルド 72 の 1010、73 の 294 から減った。
  - 直し：待てる時間を 1.2 秒、待てる枚数を最大 36 枚にした。使うメモリは 480MB まで、かつアプリが使える残りのメモリの 4 分の 1 まで（os_proc_available_memory）。
  - P266：同じ設定で 3 分録り、抜けたコマが 0 か。録画の始めにもたつかないか（始めに 4K のバッファを最大 39 枚作る）。メモリの少ない機種で落ちないか。

## 2026-12-12 知らせの文言の見直し（実装した。実機での確認待ち）

決まり：知らせは出した時点で本当のことだけ。短い日本語 1 文＋あれば次にすること。システムの文（英語のことがある）は画面に出さず、記録（`AppLog`、os.Logger。subsystem `com.seventhwell.ShizukaCamera`）に残す。同じものは同じ言葉（写真アプリ・ファイルアプリ）。

1. 「録画を保存しました」の知らせ（recordingAlert）は、写真アプリ・ファイルアプリに保存できたあとでだけ出す。保存できなかったときは、止めた理由を保存の失敗の知らせの前に添える。「そこまでを保存しました」は止めた理由だけにした（例「端末が熱くなったので、録画を止めました。」「カメラが中断されたので、録画を止めました。」「空き容量が少なくなったので、録画を止めました。」）。
2. タイムラプス：コマが撮れているのに書き手が止まったときは「タイムラプスが途中で止まりました。」（「1 コマも撮らないうちに」と言わない）。保存できたら「録画を保存しました」の題で出す。
3. LUT・写りの録画で抜けたコマ：書き込み側だけなら「LUT の処理が追いつかず、N コマが抜けました。」、カメラ側があれば「録画中に N コマが抜けたので、動きが飛ぶ所があります。」。内訳（カメラ側・書き込み側と理由）は記録にだけ残す。「止める」の設定では知らせを 1 つにした。録画中の知らせは「コマが抜けています。録画は続けます」。
4. 写真アプリの許可がないビデオは、ファイルアプリの「Sotto」の直下に残し「写真アプリに保存する許可がありません。ビデオはファイルアプリの「Sotto」に残しました。設定アプリ→Sotto→写真で許可してください。」。ほかの失敗は「保存できなかったビデオ」に残し、その場所を伝える。写真は「写真アプリに保存できませんでした。空き容量を確かめてください。」。許可がないことを失敗の文に包まずに区別する（PhotoLibrary.SaveError）。「もう一度撮って」は言わない。
5. プロキシを作れなかったときは、保存できたあとの知らせに「プロキシは作れませんでした。」を足す（上書きしない）。
6. LUT を削除できなかったときは、題「LUT を削除できませんでした」・本文「もう一度試してください。」（読み込みの知らせと分けた）。
7. PDF：読めないページがあれば「読めないページがありました。そのページを撮り直してください。」。ほかは空き容量。
8. 1 コマも記録しないうちに中断・停止・熱で止まった録画（LUT・写り・タイムラプス）は「カメラが中断されたので、録画を始められませんでした。」など、止めた理由に合わせる。
9. 「録画が止まりました（）」の空のかっこをやめ、「録画が途中で止まりました。」にした（エラーは記録へ）。
10. 写真を撮れなかったときは「写真を撮れませんでした。もう一度押してください。」（エラーは記録へ）。
11. カメラごとの同時撮影で、機種が返す英語のカメラ名をやめ「広角のカメラをつなげませんでした」のようにレンズの名前で伝える。
12. ピント・色・フレームレート・同時撮影・マイク・ロック中から開くなどの知らせから、かっこの中のシステムの文を外した（記録へ）。同時撮影の設定の失敗は「同時撮影を一度切って、入れ直してください。」。
13. 書類のページを直せなかったときは、直す前のままに戻し、まとめの画面で「ページを直せませんでした。もう一度試してください。」。直したページを保存できなかったときも、まとめの画面で知らせる（カメラの画面は隠れているため）。
14. ロック中に撮った分が許可のほかの理由で写真アプリに入らなかったときは、アプリを開いているあいだ 1 回だけ「ロック中に撮った分の一部を、写真アプリに入れられませんでした。空き容量を確かめてください。」。
15. 録画中にマイクが変わったときは、保存したあとの知らせにも「途中から音が入っていません（マイクが変わったため）。」を足す。
16. LUT のファイルを渡してもらえなかったときも「LUT を読み込めませんでした」を出す（選ぶのをやめたときは出さない）。プリセットを書けなかったときは、プリセットの画面で「プリセットを保存できませんでした。」。
17. お気に入りの印：「写真アプリへのアクセスを「フルアクセス」にしてください。」（「写真ライブラリ」と書かない）。
18. ポートレート・シネマティックが選んだ側のカメラで使えないときは、機能の名前を入れて伝える。
19. 「iCloud にだけある」→「端末にまだ読み込まれていない」、「iPhone の空き容量」→「空き容量」。
20. 「Bayer RAWを」→「Bayer RAW を」。
21. 題と本文で同じことを言わない（1 で「録画を保存しました」の本文から「保存しました」を外した）。

確かめること（無音・撮り方は変えていない）：
- P249：LUT の録画中に端末を熱くする・着信で中断する・空き容量を減らすと、保存できたあとに「録画を保存しました」の題で理由だけが出るか。写真アプリの許可を切ってビデオを録ると、題の知らせは出ず、許可がない知らせ（ファイルアプリの「Sotto」に残した）が出て、そこにビデオがあるか。
- P250：LUT の録画でコマが抜けたとき、知らせが 1 つだけで内訳が出ないか。TestFlight のビルド（Experimental.enabled）では、知らせの終わりに「試験中の内訳」が出るか（P241・P242 の内訳はここを書き写す。利用者は Mac が無く Console.app を読めないため）。提出用のビルドでは出ないか。
- P251：タイムラプスを始めた直後（1 コマ目の前）に着信で中断すると「カメラが中断されたので、録画を始められませんでした。」が出るか。
- P252：LUT の録画中に AirPods をつなぐ・外すと、保存したあとの知らせに「途中から音が入っていません（マイクが変わったため）。」が出るか。
- P253：プロキシをオンにして録り、プロキシを作れないとき（容量が足りないなど）に、保存のあとの知らせに「プロキシは作れませんでした。」が足されるか。
- P254：書類のページを直して完了したあと、写真アプリの許可がないと、まとめの画面に知らせが出るか。

## F70 フィルム（物理特性から現像する写り）（2026-12-13。利用者が承認：写真だけ・新しい「フィルム」の写り。実装した。実機では何も確かめていない）

仕様は docs/02 F70。コードは App/Camera/Film.swift（FilmStock・FilmRender・FilmDevelop・FilmWorker）と App/Camera/FilmKernels.metal。

作り：
1. 撮り方：フィルムを選ぶと CameraModel.config の raw を true にする（利用者の ProRAW の設定は変えない）。解像度は「写真の解像度」が 48MP なら 48MP、ほかは .mp24 を渡し、CaptureEngine が ProRAW と 24MP を組めないので機種の標準（12MP）にする。
   撮影は ProRAW の 1 枚の形のまま（AVCapturePhotoSettings(rawPixelFormatType:)、willCapturePhotoFor で ShutterSound.suppress）。新しい撮り方は足していない。
   ProRAW を撮れるかは、起動して背面の写真で cam.rawAvailable が true になったときに覚える（proRAWDevice）。分かったときにフィルムを選んでいれば組み直す。
2. 現像（CameraModel.finish → FilmWorker → FilmDevelop.run。actor で 1 枚ずつ）：CIRAWFilter（boostAmount 0、localToneMapAmount 0）で線形の光 → 縦横比の切り抜き →
   （レンズ：ゆがみ・にじみ・四隅、またはレンズ（計算）の奥行きの要らない部分）→ FilmRender.apply → Display P3 の 8 ビットに描いて HEIF（品質 0.92、縮小画像入り）。Exif・TIFF・GPS は DNG から写し、向きは 1。
   失敗したら FilmError の文 ＋「ProRAW（DNG）のまま保存します」で DNG を保存する。
3. FilmRender.apply の順番：露光（2^露光補正）→ ハレーション（長い辺 720 に縮めた画で、灰色の 2.5 段上を超えた光をぼかし、赤 1・緑 0.25・青 0 の重みで足す。白黒は全部 0.6）→
   filmNegative（重なりの行列 → log10 の露光 → σ の特性曲線。中央の傾き＝ガンマ、灰色の濃度から中心を決める。リバーサルは逆向き）→
   スキャナーの白（ネガ：長い辺 256 に縮めて均したネガの層ごとの最大の濃度を読み、灰色の +2〜+6 段に収め、決めた目安（灰色の +4.5 段）との平均）→
   filmGrain（ます目ごとに 1 つの粒の点を乱数で置き、画素はいちばん近い粒の中心の濃度を読む。粒ごとの揺れは 2·amount·√(q(1−q))。層ごとに粒の位置は別）→
   filmScan（ネガ：(D − 黒)/(白 − 黒) に S 字、灰色が画面の 0.46 になる乗数、黒の浮き、2.2 乗で線形へ。リバーサル：10^−(D − 地)）→ 色の釣り合い・彩度 → 強さ（元の光と混ぜる）。
4. プレビュー：LookRender.body → FilmRender.preview。同じカーネルを画面のコマに当てる。違い：コマはカメラが明暗を整えたあとの光なので明るい所が 1 で頭打ち（ハレーションのしきい値を 0.8 に下げ 3 倍）、スキャナーの白は目安だけ、粒は半分の強さで 1 画素より小さくしない。端末が熱いとき（light）は粒とハレーションを外す。
5. メモリ：計算は Core Image の流れにまとめて最後に 1 回描く（タイル）。全体を持つのは描いた 8 ビットの画（48MP で約 194MB）と DNG（48MP で約 75MB）。途中の 48MP の画は持たない（cacheIntermediates false）。粒のカーネルは周りの画素を読むので、範囲を粒 2 つ分広げて読む。

確かめること（実機。どれも未確認）：
- P267：フィルムを選んで撮ったとき、無音か（12MP・48MP の両方。日本モデル・海外モデル）。連写のボタンを押し続けても 1 枚で「フィルムでは連写を使えません」が出るか。
- P268：現像の時間。12MP と 48MP で、押してから写真アプリに入るまで何秒か。現像のあいだサムネイルに「現像中」が出て、シャッターが押せるか。3 枚続けたときに止まらないか。
- P269：メモリ。48MP で 3 枚続けて撮っても落ちないか（Xcode が無いので、落ちないことと、知らせが出ないことで見る）。
- P270：写り。8 つのフィルムそれぞれで、灰色・肌・空・夜の街灯を撮り、明るさが合っているか（ProRAW の基準の明るさで灰色が中くらいになるか）、色かぶりが無いか、ハレーションが強い光のまわりだけに出るか、粒が細部を壊しすぎないか。写真の向きが合っているか（CIRAWFilter の向き）。
- P271：プレビューと撮った写真の違い。プレビューで選んだ印象と、保存した写真が大きく違わないか（明るさ・色・粒）。
- P272：失敗の扱い。ProRAW を撮れない構成（前のカメラ・ポートレート・ビデオ）では帯で薄くなって理由が出るか。ProRAW を撮れない機種でフィルムの並びが薄くなり「この機種では使えません（ProRAW が要ります）。」が出るか。
- P273：レンズの写り（ボケ以外）と重ねたとき、四隅の暗さ・ゆがみがフィルムの前に当たり、ハレーションと矛盾しないか。縦横比 1:1・16:9 で切り抜かれるか。

## F71 レンズ（計算）（2026-12-13。利用者が承認：写真だけ・「レンズ（計算）」を足す。実装した。実機では何も確かめていない）

仕様は docs/02 F71（依頼のときの F69。番号が埋まっていたので F71）。コードは App/Camera/LensCompute.swift（LensDesign・LensSystem・LensTableMaker・LensTableCache・ComputedLensRender）、
App/Camera/LensPrescriptions.swift（scripts/lens_check.py --swift-file で作る）、App/Camera/LensKernels.metal。

作り：
1. 処方の確かめ（scripts/lens_check.py。Mac が無いのでここで確かめる）：アプリと同じ式（球面・スネルの法則のベクトル形・分散は 1/λ² の 1 次でアッベ数から）で光線を追い、
   焦点距離・F 値・像面・スポット・通る光・歪曲・縁の厚さ・色ごとの焦点のずれを出す。教科書のダブルガウス（f≈100、F3）で、f と像を結ぶことを先に確かめた。
   有効半径は「開放の軸上の光と画面の 0.6（広角は 0.75）の光が全部通る大きさ」で決め、アプリの表に書き出す。結果は docs/02 F71 の表。
2. 光学系（LensSystem）：F 値ごとに絞りの半径を入射瞳から決める。開放より絞ると羽根の多角形の絞り（羽根の枚数は処方）。像面は軸上の緑のスポットが最小の所に決め直す（球面収差で近軸からずれる）。
   近い物にピントを合わせたときの像面は、近軸の像の位置のずれを足す。
3. 表（LensTableMaker）：層（ピントの層と、ボケの量ごとの層）× 像の高さ 8 段 × 3 色で、入射瞳より 1.3 倍広い 40×40 の格子の光線を追う（層ごとに並べて）。
   緑の重心からのずれを、接線（横）と外向き（縦）の座標で 17×17 のます目に双線形で配り、色ごとの重みにする（層ごとに 1 枚の画像、像の高さの段を横に並べる）。ます目の端は広がりの 98% が入る半径。
   主光線の像の高さからゆがみ（r_in/r_out = k0 + a·r² + b·r⁴）、通る光の割合 × 像の側の主光線の傾きの cos⁴ から周辺の明るさ（1 + c1·r² + c2·r⁴ + c3·r⁶）を最小二乗で。
   同じレンズ・F 値・ピント・層の組み合わせでは作り直さない（LensTableCache、4 つまで）。
4. 当て方（ComputedLensRender.apply）：ゆがみ → ピントの層の表で集める（色のにじみ・四隅の流れ。元の大きさ）→（奥行きがあれば）ボケ → 周辺の明るさ → 強さ。
   集めるカーネル（lensPSF）は、出力の点の像の高さで隣の 2 段を混ぜ、点の向きに合わせて表を回して読む。ます目 1 つが 1 画素より大きいときは縮めて集めて戻す（計算の量を抑える）。
   ボケ：奥行きの層（LookBokeh と同じ分け方・重ね方。手前が奥に食い込まない）ごとに、その層の物の距離で追った表で集める。物の距離は薄いレンズの式でボケの半径から視差に戻して決める。
5. 組み合わせ：写真の仕上げ（LookPhoto.apply）では本体の前にレンズを当てる。フィルム（FilmDevelop.run）では、線形の光にレンズ（奥行きなし）→ フィルム。
6. プレビュー（previewSpec）：表（ピントの層だけ）から口径食・周辺の明るさ・ゆがみを取り出し、F19 のレンズのプレビューに渡す近似。収差のにじみは出さない。表は 1 回だけ作って覚える。
7. メモリ：表は 17×17×8 の小さな画像が層の数だけ。写真は Core Image の流れで最後に 1 回描く（F19 と同じ）。

確かめること（実機。どれも未確認）：
- P274：5 つのレンズそれぞれで、ふつうの写真・ポートレート・フィルムと重ねて撮り、写真が出来るか（落ちない・失敗の知らせが出ない）。仕上げにかかる時間（12MP・ポートレートの 48MP）。
- P275：ポートレートで、タップした所にピントが合い、手前と奥がぼけるか。手前の物のふちが奥のボケに食い込まないか。四隅のボケがレモン形になるか。F 値を絞るとボケが小さくなり、多角形になるか。
- P276：ふつうの写真では背景がぼけず、帯の説明の行に理由が出るか。ゆがみ（広角 28mm のたる形）と周辺の暗さが強すぎないか。
- P277：写りの印象（ペッツバールのまわりの流れ、三枚玉の四隅、ガウス型・中望遠の素直さ）が型の性格らしいか。中央が甘すぎないか（ペッツバールは開放の中央もやわらかい）。
- P278：プレビューと撮った写真の違い（ゆがみ・周辺の明るさ・ボケの量）。選んだとき倍率が焦点距離に合わせて動くか。
- P279：絞りの行の F 値を変えたとき、帯・プレビュー・写真が追いつくか（初めての F 値では表を作るのに時間がかかる。そのあいだ画面が止まらないか）。
- P280：ビデオ・ロック中で見本が薄くなり理由が出るか。Experimental がオフのビルドで並びが出ないか。

### 2026-12-14 画面の見づらさ（ビルド 77 の報告）

- 報告（スクリーンショット）：写真（4:3）で「写り」を開くと、選ぶ帯がプレビューを大きく覆うのに、プレビューの下の黒い帯が空いたまま。
  上の行では、縦横比のボタンがつぶれて空のカプセルになり、「無音」の文字も消えていた（記録形式が「フィルム 12MP」で長いとき。幅 440pt の機種）。
- 直し：
  - 倍率・LUT・写りの行、数値の帯、選ぶ帯（LUT・写り・プロ）を、空いている黒い帯まで下ろす（CameraScreen の covered を負の値のまま渡す。切り取るのはプレビューと確認の表示だけ）。ビデオ（16:9）は今までどおり。
  - 上の行は、入りきらないとき「無音」の文字 → 縦横比のボタン → ボタンをまとめたメニュー、の順に外す（ViewThatFits）。つぶれた部品は出さない。
- 確かめること：
  - P281：写真で、倍率・写りの行が黒い帯に下り、押せるか（プレビューの外にはみ出した部品が押せるか）。幅の狭い機種で行がプレビューに少しかかるのは想定どおり。
  - P282：写りを開いたとき、プレビューの見える範囲が前より広いか。日付の写し込みをオンにしたとき、行が日付を隠さないか。
  - P283：上の行で、空のカプセルが出ないか（フィルム・夜・48MP、同時・タイマー・ライトのボタンが全部出る機種）。

### 2026-12-14 画面の監査の直し（docs/07 の A1〜A17・A20〜A22、B1〜B5）

利用者が 2026-12-14 に承認した分を実装した。実機では何も確かめていない。撮影の経路（CaptureEngine）は触っていない。設定の組み直し（B6・A18・A19）は別の作業（docs/07）。B7 は承認されていないので、縦横比のカプセルと「画面を暗くする」のボタンはそのまま。

作り：
- 黙って外さない（A1〜A6）：CameraModel に、使えない理由（lookOffReason・lutOffReason）と、選んであるが当てていない写り（restingBody・restingLens・filmRestingForLUT）を足した。
  ボタンは薄くして残し、押すと理由を知らせる。記録形式のシートは、外れたもの（dropped）を注記の頭に出す。
- 知らせ（A7・A8）：失敗は CameraModel.failure（show(failure:)）に分け、閉じるまで残る帯（FailureBand）で出す。プレビューの上の注意・知らせ・状態は、
  CameraScreen.topNotes が大事な順に並べて 2 つまで返す。
- モードの列（B1）：列は 4 つ。パノラマは FormatSheet の「枚数と重ね方」から CameraModel.setPanorama／clearPanorama、ビデオの種類は「種類」から CameraModel.setVideoKind
  （どちらも、列にあったときと同じ関数）。列の「写真」は CameraModel.setPhoto（ポートレートだけ外す）。保存している値は変えていないので、前のモードはそのまま開く。
  ロック中の拡張とインテントは settings.mode を使うので変えていない。上の行のカプセルは VideoSpec.label に種類を入れた。
- 記録形式のシート（B3）：FormatSheet を 3 つの組に組み直した（写真は photoSizeSection・photoFileSection・photoShootSection）。夜は ShootKind.night（設定の値は night のまま）。
  プロのビデオは ProSizeSection・ProFileSection と、「音」（AudioSettingsScreen にマイクの行を足した）・「くわしく」（ProMoreScreen）。
  高さは、最初のページの中身の高さ（onScrollGeometryChange）が 520pt 以下なら中身の高さ、超えるなら大。→ 2026-12-24 に、いつも大に変えた（「案1〜3」の節）。
- 写りと LUT の帯（B2）：LookStrip を 3 行に組み直した（StripSwitch は帯の中の切り替えの共通の部品）。LUT は LUTInfo に group（LUTGroup）と ramp（階調の 5 色）を足した。
  読み込んだ LUT は、読み込むときに ramp を作って index.json に入れる（前のバージョンで読み込んだものは色見本の 1 色で出す）。
- プロ（B4）：ProTopBand は 1 行（値は見本の文字の幅で固定）。2 行目は ProStatusRow（中身は CameraScreen.proStatusItems）。ファンクションボタンの初めの値は「なし」
  （AppSettings の init で、初回の案内を終えていて並びを保存していない人には、前の並びを保存してから既定を変える）。操作の帯は ProStripCard に閉じるボタン、
  「自動」のボタンは StripSwitch の「自動｜手動」（手動にするといまの値を入れる。WB は lockWhiteBalanceToCurrent）。
- 横に持ったプロ（B5）：CameraScreen.proHUD。記録の向きから出す角度（DeviceTurn）が ±90 のとき、数値の帯・2 行目・凡例・ファンクションボタン・スコープ・下の情報の帯を
  「長い辺×幅」の入れ物に並べて rotationEffect で回す（中の rotatesWithDevice は deviceTurn を 0 にして止める）。長い辺は、下の固まりの高さ（clusterHeight）を引いた長さ。
  回していないもの：操作の帯・表示の帯・LUT と写りの帯、プレビューの上の知らせ。上下逆さは縦の並びのまま。

確かめること（実機。どれも未確認）：
- P284：モードの列が 書類・写真・ビデオ・ポートレート の 4 つか。写真の「枚数と重ね方」でパノラマを選ぶと撮れ、ほかの行を選ぶと戻るか。
  ビデオの「種類」でスロー・タイムラプス・空間ビデオ・シネマティックに替わり、録れるか（音が鳴らないかも。経路は前と同じだが入口が変わった）。
- P285：上の行のカプセルに種類が出るか（「スロー 1080p 240」など）。最後にシネマティックやパノラマで閉じて開き直すと、ビデオ（種類＝シネマティック）・写真（パノラマ）で開くか。
- P286：ロック画面・コントロールセンター・カメラコントロールから開いたとき、モードが正しいか。ロック中の拡張で「種類」にシネマティック・タイムラプスが出ないか。
- P287：記録形式のシートが、写真・ポートレート・フィルム・同時・パノラマ・ビデオの各種類で 3 つの組（ビデオは 2 つ＋種類）になっているか。選べない組に値と理由が出るか。
- P288：シートの高さ。どのモードでも大きく開くか（2026-12-24 に、いつも大に変えた）。
- P289：夜が「枚数と重ね方」の 1 行で選べ、ProRAW が外れたときに注記の頭に出るか。夜から 1 枚に戻せるか。
- P290：プロのビデオの「音」（マイクと形式）・「くわしく」・保存先（「この iPhone」）が開き、値が効くか。
- P291：写りの帯が 3 行で 180pt 以内に収まるか。いま｜年代｜フィルム の切り替え、点、「すべて外す」、日付と絞りのカプセル、強さが押せるか。説明が読めるか（強さと同じ行なので短くなる）。
- P292：LUT の帯の見出し（読み込み・色・あせた色・白黒）と階調の見本。Log のときの「当て方」の切り替え。
- P293：フィルムを選んで LUT を選ぶ・外すと知らせが出るか。ProRAW・ProRes Log・夜で、写り・LUT のボタンが薄く残り、押すと理由が出るか。
- P294：失敗の帯が消えずに残り、閉じられるか。注意・知らせが 3 つ以上重なる場面で 2 つまでか（大事なものが残るか）。
- P295：幅の狭い機種で、タイマー・同時・ライトがオンのとき「…」の外に出るか。モードの列が選択中へ送られるか。
- P296：プロの数値の帯が 1 行に収まり、値が変わっても並びが動かないか（絞りのある機種・幅 375pt の機種では横に送れるか）。「プロ」の長押しで「全部を自動に」が出て効くか。
  2 行目のスレート・タイムコード・印・SILENT が重ならないか。
- P297：スコープが左下に 120×60 で出て、両方オンのとき押すと入れ替わるか。ファンクションボタンが、新しく入れた端末では出ず、前から使っている端末では前の並びのままか。
- P298：帯を開くとスコープ・凡例・スレート・タイムコードが隠れ、帯がプレビューからはみ出さないか。× で閉じられるか。「自動｜手動」で、手動にするといまの値で止まるか（WB は色が止まるか）。
- P299：フォルスカラーの凡例が 1 行か。録画中に確認の表示をオンにしたとき、注意が切り替えの近くに出るか。
- P300：プロで左右どちらへ倒しても、数値の帯・タイムコード・スコープ・下の帯が正立で出て、見た目のとおりに押せるか。下の倍率・LUT・写りの行や開いた帯と重ならないか。縦に戻したとき元に戻るか。

### 2026-12-14 設定の組み直し（docs/07 の B6・A18・A19）

- 作り：App/Screens/SettingsIndex.swift に `SettingsPage`（画面）・`SettingsRow`（行の名前・検索の言葉・置き場所）・`SettingsContext`（撮り方・機種・録画中から、行を出すかを決める `shows`）。画面の行と検索はどちらもここから作る。
  画面は SettingsScreen.swift（最初の画面・検索）、SettingsSubScreens.swift（ビデオ・音・画面の表示・ボタンと操作・保存先・このアプリについて）、SettingsScreen+ProExtra.swift、GuideSettingsScreen.swift。
- AppSettings の鍵と値は変えていない。「レンズを自動で切り替える」は `lensSwitchOnlyOnZoom` を画面で裏返すだけ。前の行との照らし合わせは docs/07「設定の組み直し（実装）」。
- やっていないこと：マイクの選択と外部ストレージの保存先は設定に置いていない（記録形式のシートの部品を使うため。設定には案内の文だけ）。
- 確かめること：
  - P301：おまかせで最初の画面が 15 行ほどで、プロ専用の行がどの画面にも検索にも出ないか。プロにすると、おまかせ用の行（写真の解像度・数値・内蔵マイクの録り方）が消えてプロの行が出るか。
  - P302：検索（「ゼブラ」「コマ落ち」「TikTok」「バージョン」「振動」）。結果を押すとその画面へ進み、戻ると結果に戻るか。当たらない言葉で「見つかりません」が出るか。
  - P303：前のビルドで変えた設定がそのまま出るか。「レンズを自動で切り替えない」をオンにしていた端末で、「レンズを自動で切り替える」がオフに見え、動きが前と同じか。
  - P304：「線」「枠と SNS の目安」で選んだものがカメラ画面に出るか。線の色・濃さがおまかせでも効くか。
  - P305：位置情報を断った状態で撮影場所をオンにするとオフに戻り「設定アプリを開く」が出るか。録画中に押せない行。最大の文字で行の名前と説明が省かれないか。

### 2026-12-14 「写り」の帯の見本の図（フィルムと計算するレンズ）

- 利用者が見本（design/look-icons/sheet.png）から選んだ：レンズは「断面の線」、フィルムは「パトローネ」。
- 作り：App/Screens/LookControls.swift の BodyFigure（フィルムのときは drawCanister）と LensFigure（計算するレンズのときは drawSection）。
  断面は LensDesign.surfaces をそのまま縮めて描く（絵を別に持たない）。撮影には触れない。
- 実機では確かめていない。
  - P306：「写り」→ 本体の「フィルム」で、8 つがパトローネの図で出るか。帯（52pt）と一覧（28pt）の両方でつぶれないか。
  - P307：「写り」→ レンズの「計算」で、5 本が断面の線で出て、見分けられるか。
- 同日の追加（利用者「ちゃんとそれぞれ個性を持たせて」）：フィルムはラベルの柄を 1 つずつ、レンズは色とうしろのボケを 1 本ずつ変えた（柄の一覧は design-spec）。
  - P308：8 つのフィルムと 5 本のレンズが、名前を読まなくても図で見分けられるか（帯 52pt と一覧 28pt）。
- 2026-12-17 の追加：残りの 16 個（いまの本体 5・年代 6・ふつうのレンズ 5）も 1 つずつ違う図にした。描く道具は LookControls.swift の FigurePen（112 のます目で位置を書く。見本の design/look-icons/build3.py と同じ数字）。
  - P309：本体の「いま」「年代」と、レンズの「ふつう」の 16 個が、見本（sheet3.png）と同じ図で出るか。

### 2026-12-17 設定にマイクの選択と外部ストレージの保存先（設定の組み直しの残り）

- 設定の「音」の先頭に「マイク」（押すとマイクの一覧。記録形式のシートと同じ MicList）。許可が無いときは「設定アプリを開く」。
- 設定の「保存先」に、プロのときだけ「外部ストレージ」（つないでいればこの iPhone か外部ストレージかを選ぶ。つないでいなければ「つないでいません」）と、
  対応する機種では「ProRes 用の領域」（ProVideoStorageSection。ロック中の拡張では出さない）。録画中は選べない。
- 作り：SettingsScreen に model（CameraModel）を渡す。行は SettingsRow の mic・externalStorage（検索にも出る）。設定の値の名前は変えていない。
- 実機では確かめていない。
  - P310：設定の「音」→「マイク」で、つないだマイクを選べて、記録形式のシートの表示と同じになるか。
  - P311：プロで外部ストレージをつないで、設定の「保存先」から保存先を切り替えられるか。つないでいないとき「つないでいません」と出るか。

## 2026-12-18 48MP の写真で 2 倍より先に拡大できない（利用者の報告「拡大ができなくなってる」）

- 分かったこと：写真の 48MP はメインのカメラ 1 つで撮る作りで、ピンチは 2 倍で止めていた（F3 の決まりどおり）。初期値は 48MP。
  24MP を選んでいても、縦横比（4:3 以外）・写りを選ぶと 48MP で撮るので、同じように止まる（CameraModel.config の needsPixels）。ビデオには無い制限。
  利用者の iPhone でどの設定だったかは確かめていない（推測）。
- 直し：48MP で撮れない倍率は、ふつうの写真と同じカメラの組（標準の大きさ・12MP）に持ち替える。
  - 境目は Zoom48（CaptureEngine.swift）。0.95 倍より下は超広角（48MP の機種）、2.05 倍より上は標準の大きさ。
    ピンチで戻るときは 1.05〜1.9 倍まで来てからメインに戻す（境目で何度も組み直さない）。
  - CaptureEngine.applyZoom が持ち替えを決めて reconfigure する。組み直しの終わりの倍率の設定では持ち替えない（switching48）。
  - 画面：持ち替えのあいだはぼかし（CameraModel.zoomSwitchesCamera）。記録形式の表示は「HEIF 12MP」に変わる。最初の 1 回だけ知らせを出す。
    倍率のボタンに望遠などを足した。記録形式のシートの印は 48MP のまま。おまかせのカメラコントロールは、持ち替えているあいだは出さない。
- 確かめること
  - P312：写真・48MP で、ピンチで 2 倍より先（望遠の倍率まで）へ拡大でき、戻すと 48MP に戻るか。持ち替えのときに音が鳴らないか。
    保存される大きさが 2 倍までは 48MP、その先は 12MP か。写りを選んでいるときも同じか。境目でぼかしが何度も出ないか。
- 追記（同じ日）：利用者の画面は前のカメラ・HEIF 12MP・1:1 だった。上の 48MP の話では説明できない。前のカメラで拡大できない原因は分かっていない。
  - 倍率を変えようとして動かせる幅が無いとき（またはセンターフレームが働いているとき）、理由を 1 回知らせるようにした（CaptureEngine.tellIfZoomStuck）。
    確認用のビルドでは数値（画面の範囲・カメラの範囲・形式の上限）も出す。知らせが出なければ、つまむ操作がカメラまで届いていない。
  - P313：前のカメラでつまんだとき、知らせが出るか・何と出るか。後ろのカメラでは拡大できるか。

## 2026-12-18 前のカメラで、縦に持っているのに「写り」のボタンなどが横を向く（利用者の報告）

- 見えたこと：利用者の画面（前のカメラ・写真）で、「写り」のボタンと左下のサムネイルが 90 度回っていた。プレビューは正立していた。
- 見当：画面の部品は「記録の角度が 90 なら縦持ち」と決め打ちして回している（DeviceTurn）。コマを受け取る出力も 90 を決め打ちしていた。
  iPhone 17 系の前のカメラ（正方形のセンサー）は、縦持ちの角度が 0 だという報告がある（https://developer.apple.com/forums/thread/813548 。
  検索の結果で読んだだけで、本文は読めていない。Apple の答えも確かめていない）。利用者の機種も確かめていない。
- 直し：カメラごとの「縦持ちの角度」（CaptureEngine.uprightAngle）を、プレビューを正立させる角度
  （RotationCoordinator.videoRotationAngleForHorizonLevelPreview。画面は縦に固定なので、縦持ちの角度と同じ）から決める。
  - コマを受け取る出力（写り・LUT、奥行き、構図のアドバイス、確認の表示、書類）は 90 の代わりにこの角度で受け取る。
  - 持ち方を見分ける所（画面の部品を回す・横向きかどうか・写りの録画の回し方・空間ビデオとパノラマの持ち方の判定）は、
    「縦持ちが 90」にそろえた角度（standardAngle）を使う。写真・ビデオの出力に渡す角度は今までどおりカメラの値のまま。
  - プレビューの層が届く前に組んだときは 90 で組み、層が届いて違っていたら 1 回組み直す（カメラごとに 2 回まで）。
  - ほとんどのカメラは 90 なので、今までと変わらない。同時撮影（DualCamera・QuadCamera）とプロの試験は 90 のまま（直していない）。
  - 確認用のビルドでは、90 でないカメラを使ったときに「（確認用）このカメラの縦の角度は 0 です」のように 1 回出す。
- 確かめること
  - P314：前のカメラで縦に持ったとき、「写り」のボタン・サムネイル・タイマーの数字が正立しているか。横に持つと回るか。
    「（確認用）」の知らせが出るか（出れば報告のとおり）。前のカメラで写りを当てたプレビューと、撮った写真（1:1 を含む）の向きが正しいか。
    後ろのカメラは今までと変わらないか。

## 2026-12-22 前と後ろの同時撮影が始まらない（1.0.1 の実機、利用者の画面）

- 見えたこと：写真で「同時」を入れると「前と後ろのカメラを同時に動かせませんでした」が出て、ふつうのカメラに戻る。
  この文は、形式を選ぶ所は通ったのに startRunning のあとも動いていないときだけ出る。
- 見つけた誤り：負荷（hardwareCost・systemPressureCost）を beginConfiguration と commitConfiguration のあいだで読んでいた。
  Apple の説明では、確定するまでセッションの構成は変わらず、hardwareCost の初期値は 0。重すぎる 12MP の形式を「収まる」と見て動かし、
  実行時のエラーで始まらなかったと見ている（推測。実機のエラーの番号は見ていない）。カメラごとの同時撮影（QuadCamera）も同じ誤りがあった。
  出典：https://developer.apple.com/documentation/avfoundation/avcapturesession/beginconfiguration() 、
  https://developer.apple.com/documentation/avfoundation/avcapturemulticamsession/hardwarecost
- 直し（DualCamera・QuadCamera）：止めてから形式を当て、確定したあとに負荷を読む。熱の負荷だけ超える形式は、熱の負荷の低い順に使う。
  それでも始まらなければ、次に軽い形式に替えて動かし直す。始まらなかった理由（エラーの番号と負荷）は記録に残し、確認用のビルドでは知らせにも出す。
- 写真の大きさは、いままでの見込み（12MP）より小さくなることがある。記録形式のボタンに出る値が実際の大きさ。
- 上の行の「…」（タイマー・同時・ライト）が利用者の画面で消えていた。メニューのラベルに見た目を描いていたので、選んだとたんに並びが変わると
  隠れたまま戻らないと見て（推測）、見た目をメニューの外に描くようにした。
- 使うカメラの選び方が分からない（利用者）：「同時」を入れたとき「使うカメラは、左上の「HEIF」のボタンで選べます」と知らせる。
- 確かめること
  - P315：写真とビデオで「同時」を入れて動くか。動かなければ、知らせの「（エラー …・負荷 …）」の値。記録形式のボタンの大きさは何 MP か。
  - P316：カメラごと（2・3・4 つ）が動くか、音が鳴らないか。小窓 ↔ カメラごと、写真 ↔ ビデオの切り替えで止まらないか。
  - P317：「同時」を入れたり切ったりしても「…」が残るか。
- 結果（2026-12-22、ビルド 91、利用者の画面）：写真の「同時」が動き、前と後ろが両方映った。小窓の顔はまっすぐ（P50 の小窓も確認）。
  記録形式は「HEIF 6MP 同時」。音が鳴らないかと、カメラごと（2〜4 つ）はまだ聞いていない。
- 小窓をどこにでも置ける（2026-12-22 利用者の希望「シームレスにどこでも」）：いままでは離すと 4 つの角に寄せていた。
  ドラッグのあいだ合成の位置を毎回変えるので、小窓の画そのものが指についてきて、離した所に留まる（PiPSpot・PiPHandle）。
  操作に隠れる所には置けない（つかみ直せなくなるため）。押すと 4 つの角から選べる（読み上げでも同じ）。録画中に動かすと、動きもそのまま記録に入る。
  一度も動かしていない人には、始めてから 8 秒「ドラッグで動かせます」を出す。
  確かめること：指への遅れ（コマの速さで決まる。写真が 15fps のときは目立つことがある）、離した所と保存した写真・ビデオの位置が合うか、
  動かしたあとにアプリを開き直しても同じ場所か、案内が一度動かすと出なくなるか、保存した画に案内が入らないか。

### 2026-12-22 カメラごとの操作・小窓の大きさ・操作と文章の見直し

- カメラごとのピントとズーム（App/Camera/LensControl.swift）：同時撮影の画をタップするとそのカメラのピント、ピンチするとそのカメラだけズーム（8 倍まで。仮想カメラは除く）。ズーム中は「ズーム 1.5×」が出て、押すと戻る。
- 小窓の大きさ：ピンチで 0.6〜2 倍。小窓を押すと位置と大きさを選べる（読み上げでも同じ）。
- 操作の直し：書類は共有まで終えたときだけ PDF にしたとみなす。✕ から「続けて撮る」を選べる。「すべてのページに当てる」は「完了」で効く。
  同時撮影をやめると、休ませた撮り方・形式が戻る。モードの「写真」「ビデオ」をもう一度押すと通常に戻る。写りの帯は画面のタップで閉じる。
  枠がないときの上下のドラッグでも値が見える。録画中に写真を自動で撮れない形式では、録画の始めに知らせる。ビューアの再生はもう一度試せる。
- 文章：標準のカメラの用語（https://support.apple.com/ja-jp/guide/iphone/iph3dc593597/27/ios/27 ほか）に合わせた。名前は design-spec の用語集。「写り」は変えていない（サイトとストアの文にも出ているため）。
- 長押しの連写は「記録形式の奥にあると気づけない」が残っている（見た目を変えるので、利用者に相談してから）。
- 実機で確かめること（どれも未確認）：
  - P318：同時撮影（小窓・2〜4 つ）で、タップした画だけにピントが合い、ピンチした画だけがズームするか。録画中も。音が鳴らないか。
  - P319：小窓のピンチとドラッグが取り違えられないか。大きさが保存した写真・ビデオと合うか。
  - P320：書類の共有を途中でやめて ✕ を押すと、確認が出るか。
  - P321：ProRAW などを選んで同時撮影を入れ、やめると元に戻るか。
  - P322：長くなった名前（ナイトモード・解像度とフレームレートなど）が、大きい文字の設定でも切れないか。

## 2026-12-24 全体をなめらかにする直しとバグチェック（利用者の依頼「構造をもっとスムーズに」「バグチェックも」）

この環境では iPhone を動かして測れないので、速くなった量は測っていない。コードを読んで、余分な仕事と分かったものを外した。画面の見た目は変えていない。

### 画面

- カメラの状態（CameraState）は 1 つの構造体なので、倍率やピントが 1 つ変わるたびに、状態を読む画面の部品が全部描き直されていた。
  項目ごとに知らせる入れ物（CameraBoard）を挟み、変わった項目を読む部品だけを描き直す。同じ値を入れ直したときは知らせない。
- CameraScreen.swift（2,793 行）を、上の行（CameraTopBar）・下の行（CameraBottomBar）・重ねる表示（CameraLayers）に分けた。
  倍率・ピントの枠・水準器・経過時間のように細かく変わるものは、それぞれの小さな部品の中だけで読む。
- ピンチで倍率が変わるたびに、ロック画面用の設定（updateAppContext）を送っていた。落ち着いてから 1 回だけ送る（アプリを離れるときはすぐ送る）。
- ビューア：写真の一覧を画面とは別のスレッドで読む。いま出している 1 枚を写真ごとに探し直していた（枚数の 2 乗の手間）のをやめた。

### 起動と切り替え

- 使うまで要らないもの（同時撮影の 2 つのセッション、夜・パノラマ・ベストショットなどの CIContext）は、初めて使うときに作る。
  プレビューを描く CIContext は 1 つを使い回す。Apple は、CIContext をたくさん作らないように、また複数のスレッドで使ってよいと説明している。
  出典：https://developer.apple.com/documentation/coreimage/cicontext
- 左下のサムネイルは、アルバムの全部を並べずに最新の 1 枚だけを探す。
- カメラの組み方が変わらない設定（1:1 → 16:9 など）では、カメラを組み直さない（CaptureEngine が「いま組んである構成」を返し、同じなら省く）。
  マイクの差し替えのように構成に表れない変化と、倍率を指定した変更は、今までどおり組み直す。
  このため、関係のない設定を変えても AE/AF ロック・明るさの補正・ライトは残る（いままでは戻っていた）。
- 同時撮影に入る・やめる・小窓とカメラごとを入れ替える・写真とビデオを替えるとき、黒い画面が見えていた。
  直前の画をぼかして見せ、新しい画の最初の 1 コマが画面に出てから外す。そのあいだシャッターは受けない（5 秒たっても出なければ外す）。
- ピンチと明るさのドラッグは、カメラのキューが塞がっているあいだに溜まった古い値を捨て、最後の値だけを当てる（LatestValues）。
- モードやカメラをすばやく続けて替えたとき、途中の組み直しを省いて最後の構成だけを組む（CaptureEngine の ask・claim。頼みに番号を付け、
  もっと新しい頼みがあれば組まない）。倍率を言わない頼みは、省いた頼みの倍率を引き継ぐ。ぼかしは、最後に頼んだ構成の画が出るまで外さない。
- 写真の出力の「画質の優先」と「最大の画素数」は、いまと違うときだけ変える。動いているあいだに変えると、もう一度組み直しが起きてプレビューが止まる（Apple の説明）。
  出典：https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/maxphotoqualityprioritization 、
  https://developer.apple.com/documentation/avfoundation/avcapturephotooutput/maxphotodimensions
- 機種で決まること（同時撮影に対応するか、超広角の 48MP、歪み補正）は 1 回だけ調べる。写りと夜の計算のもと（Metal のカーネル）は、起動と同時に別のスレッドで読み始める（Warmup）。

### コマの処理

- 写真のモードで写りを当てるとき、プレビュー用のコマは画面の大きさで受け取る。24MP・48MP の形式では、自動のままだと元の大きさのコマが毎回届いていた。
  保存する写真は写真の出力から来るので、大きさは変わらない。写りを当てて録るビデオは、録るコマそのものなので元の大きさのまま。
  出典：https://developer.apple.com/documentation/avfoundation/avcapturevideodataoutput/deliverspreviewsizedoutputbuffers
- ポートレートのプレビューのぼけで顔を探す処理（0.5 秒ごと）を、コマを描くキューの外に出した。
- 夜の写真は、重ねたバッファ（約 200MB）を手放してから HEIF に書き出す。コマを扱うキューは、1 コマごとに一時的なものを片付ける。
- シャッター：押したときに内側の円が縮む（design-spec の部品の表どおり）。撮れたときの振動は、指が触れたときに用意しておく。

### 直した不具合

撮ったものが失われるもの：
- 撮ってすぐにカメラやモードを替える・サムネイルや設定を開く・アプリを離れると、撮影の途中の写真が取り消されることがあった。受け取り終わるまで待つ（最大 4 秒）。
- 夜・長時間露光・パノラマ・ベストショットの途中でカメラが止まると、集めた分を捨てていた。足りていれば保存する。集めているあいだは、画角や撮り方が変わる操作を受けない（ボタンは薄くする）。
- 写真アプリに入れられなかった写真を捨てていた。ファイルアプリの「Sotto」に残す（同じ秒に何枚残しても、上書きしない）。書類の補正に失敗したときは、撮ったままの写真を残す。
- ロック画面で撮った分：先に置き場へ書いてから写真アプリに入れる。取り込みで置き場を読めないときに消さない。二重に入れない。
- アプリが裏へ回って GPU が描けなかった真っ黒な画を、写真として保存することがあった（一部だけ描けた画も見つける）。
- 夜・星空・長時間露光・ベストショットの途中でホームに戻る・ロックすると、仕上げを GPU で描けず、集めた分が消えるおそれがあった
  （アプリを離れたあとの GPU の仕事は断られる。Apple の説明）。そのときは CPU で同じ計算をして仕上げる（StackTone。12MP の計算は、この環境の Linux で 0.6 秒。iPhone では測っていない）。
  計算が GPU の式と合うことは、乱数の値で確かめた（差は 8 ビットで最大 0.58 段）。iPhone で本当に断られるか、CPU に替わるかは未確認。
  出典：https://developer.apple.com/documentation/metal/preparing-your-metal-app-to-run-in-the-background
- ベストショットを押してすぐ前後を切り替える・持ち替えると、替わったあとのカメラや向きのコマが選ばれていた。替わる前のコマから選ぶ。
- ポートレートのプレビューのボケを、重くてやめるとき、撮影の途中の写真を待っていなかった。

同時撮影：
- 出入りや小窓とカメラごとの切り替えを続けると、前のカメラが止まる前に次を動かしていた。1 回だけ、止まってから動かす。
- ふつうのカメラの倍率・AE/AF ロック・明るさの補正が持ち込まれていた。前に動いた形式を覚え、次からは探さずに始める。
- カメラごと：エラーで止まったら動かし直し、だめなら理由を出す。熱いあいだは 15fps に下げる。着信などで始められないときを失敗として扱わない。
- 電話・熱・ホームへ戻るなどでカメラを止められているあいだに、同時撮影をやめる・写真に替えると、セッションに「止める」と伝えていなかった。
  止められている理由が無くなると、システムがそのセッションを動かし直し、ふつうのカメラと同じカメラを取り合う
  （画面は「ほかのアプリがカメラを使っています」のままになりえた）。止められているときも必ず止める（stopRunning）。ふつうのカメラも同じ。
  出典：https://developer.apple.com/documentation/avfoundation/avcapturesession/interruptionreason/videodevicenotavailableinbackground
- 同時撮影をやめたあとも、iPhone が熱くなる・冷めるたびに、同じカメラのフレームレートを変えていた（スローなどのフレームレートが下がるおそれ）。使っているあいだだけ変える。
- 撮ってすぐアプリを離れて GPU で描けないとき、同時撮影の写真は「撮れませんでした」になっていた。CPU で描き直す（小窓で写りを当てているときは、写りを外して保存する）。
- カメラごとの組を続けて替えると、途中の組の画でぼかしが外れていた。
- 小窓：つまんだ指を片方ずつ離すと飛んでいた。ビデオに替えたとき操作の下に隠れることがあった。

そのほか：
- 場所：動いていないと届かず、2 分たつと付かなくなっていた。ビデオには録り始めた場所を付ける。
- 写真のモードでマイクを選ぶと、ほかのアプリの音楽が止まったままになっていた。
- 書類：撮り直しが別のページと入れ替わる、撮り直すページをまとめで消すとシャッターが効かなくなる、同じ紙を続けて撮る、「すべてのページに当てる」が落ちる、仕上げの途中で確かめずに閉じる。
- パノラマのあとで前後を切り替えると「準備ができていません」になることがあった。前後の切り替えをすばやく 2 回押すと、元に戻らなかった。
- カメラがエラーで止まり続けると、動かし直しを止めどなく繰り返すところだった（3 つのセッションとも）。続けて 3 回までにして、だめなら理由を出す（RestartLimit）。
- 同時撮影で開いてすぐ離れると、選んであった前面カメラが背面に戻ることがあった。
- 着信などのあとライトが消えたままだった。タップした枠が、カメラが自動に戻したあとも残っていた。水準器が、出していないときも震えていた。
- ビューア：撮った直後の写真が並ばない、iCloud にだけある写真が粗いまま理由も出ない、離れたページのビデオが鳴り始めることがあった。
- 一時フォルダの片付けで、共有した控えや起動直後に録り始めた分を「残った録画」と取り違えることがあった。

### 変えなかったもの（利用者に決めてもらう）

- 使い方が変わるもの：QR をいつも探している（電池）、熱いときに夜・パノラマを止めるか、低電力モードのときの動き、書類の仕上げを次の書類にも使うか、
  iCloud にだけある写真をビューアで通信して読むか、シャッターを薄くする決まり（design-spec は「仕上げ中は 45%・押せる」、docs/02 F57 は「次の 1 枚を受けられないあいだ薄くする」。いまのコードは 40%）。
- 見た目が変わるもの：撮り方が「HEIF」の奥にあること、連写の見つけにくさ、使えないボタンを消すか薄く残すか、横に持ったときの知らせの向き
  → 絵を見せ（design/options/2026-12-24-camera/ の案1〜3）、利用者が 2026-12-24 に 3 つとも承認。下の「案1〜3」の節で実装した。
  まだ決めていないもの：小窓の大きさの表示、写りの帯の切り替えの高さ（30pt）。直すときは絵を見せてから。

### 実機で確かめること（どれも未確認）

- P323：同時撮影の出入り・小窓 ↔ カメラごと・写真 ↔ ビデオで、黒い画面が出ず、ぼけた画から替わるか。シャッターが薄くなり、必ず戻るか。すばやく続けて入れたり切ったりしても。
- P324：ピンチと上下のドラッグが、指を止めたあとも動き続けないか。
- P325：設定を閉じた・グリッドを変えたときにプレビューが止まらないか。AE/AF ロックと明るさが残るか。外部マイク 2 本の選び替えが効くか。
- P326：最後の写真を消すとサムネイルが消えるか。枚数が多くてもビューアがすぐ開くか。
- P327：倍率を変えてすぐロックし、ロック画面から開くとその倍率か。
- P328：撮ってすぐに、カメラの切り替え・サムネイル・ホームへ（10 回ずつ）。写真が全部残るか。写りを当てた写真が黒くならないか。
  同時撮影（小窓・カメラごと）でも、撮ってすぐホームへ。
- P329：夜・長時間露光・パノラマの途中で、上の行・サムネイル・切り替え・倍率が薄くなって押せないか。着信などで止まっても、途中までが保存されるか。
  夜・星空・長時間露光の途中でホームに戻る・ロックしても、それまでの分が 1 枚の写真として残り、明るさと色がふつうに仕上がったものと同じか。
- P330：写真の許可を切って書類を撮ると、ファイルアプリの「Sotto」に残るか（ふつうの写真は、許可が無ければ撮る前に知らせて止める）。
  アプリを入れ直してすぐ同時撮影の「別々に保存」で 1 回撮り、許可を「許可しない」にしたとき、2〜4 枚が全部残るか。
- P331：ロック画面で撮ってすぐ消灯し、アプリを開くと写真が入り、二重に入らないか。
- P332：同時撮影：入切を 3 回して、画素数が同じか（2 回目からすぐ始まるか）。前面 2 倍・AE/AF ロック・明るさ +2 のあとに入れて、ふつうに映るか。
  写真で小窓を下の端に置いてビデオに替え、操作に隠れないか。小窓をつまんで片方の指を先に離しても飛ばないか。録画を始めたときに色が変わって見えないか。
- P333：すぐ離れてすぐ戻ったとき、カメラが動くか。
- P334：写真のモードでマイクを選んでも、音楽が止まったままにならないか。
- P335：同じ場所で 2 分より長く撮っても、録画中に画面を離れても、場所が付くか。
- P336：撮ってすぐサムネイルを開くと、「撮ったものを保存しています」から仕上がった写真に進むか。iCloud にだけある写真で理由が出るか。
- P337：着信のあとライトが戻るか。タップした枠が、自動に戻ると消えるか。
- P338：書類の自動撮影で、手がよぎっても同じ紙を撮り直さず、紙を替えると撮るか。撮り直しの途中で 2 枚目を撮るとどうなるか。
- P339：パノラマ → 前面 → 設定の開け閉め → 背面で、パノラマがまた撮れるか。
- P340：モードをすばやく続けて替えると、最後のモードがぼけた画からすぐ出るか。倍率が合うか。
- P341：24MP・48MP で写りを当てたときのなめらかさ。写りを当てたビデオの画素数が、いままでどおりか。ポートレートで、顔にピントが合い続けるか。
- P342：シャッターを押したときの縮みと、振動の手ごたえ。長押しの連写も。
- P343：**音が鳴らないか**（写真・48MP・ProRAW・ナイトモード・ポートレート・同時撮影・録画の始めと終わり。写真のモードでマイクを選んだ直後の 1 枚も）。
- P344：同時撮影の途中で、電話に出る・ほかのアプリでカメラを使う・ホームへ戻るなどして止まり、そのまま同時を切る（または写真とビデオを替える）。
  そのあとカメラがふつうに映り、「ほかのアプリがカメラを使っています」のままにならないか。同時撮影で熱くなったあとに撮ったスローが、選んだフレームレートのままか。

## 2026-12-24 案1〜3：撮影方法のボタン・使えないボタン・横に持ったときの知らせ（利用者が「おすすめでいいよ」と承認。実装した）

画面の決まりは design-spec §13。撮り方（写真・録画の作り方、無音の仕組み）は変えていない。変えたのは入口と見せ方。

- **撮影方法のボタン**（App/Camera/ShootStyle.swift・App/Screens/ShootStyleButton.swift）：
  選べるもの・選べない理由・選んだときに外すものは ShootStyle.swift の 1 か所で決め、ボタンとプロの S-03 が同じものを使う。
  ボタンの見た目はメニューのラベルの中に描かず、背景に描く（「…」のボタンが選んだあとに消えた不具合と同じことを避ける。2026-12-22 の節）。
  一覧は Toggle を並べたメニュー。名前と 1 行の使い方は、ラベルの中の 2 つの Text で出す（Apple の説明どおり、題名と副題になる）。
  出典：https://developer.apple.com/documentation/swiftui/menu 、https://developer.apple.com/documentation/swiftui/menuorder
- **使えないボタン**：出すかどうか（機種と画面で決まる）と、いま使えるかを分けた（showsDual と dualOffReason など）。
  同時撮影のあいだ、カメラの状態は同時撮影のものに入れ替わるので、機種で決まる値（ポートレートに対応するか、ライトがあるか）は前の状態から引き継ぐ（keepDeviceFacts）。
  いままでは、同時撮影に入るとモードの列からポートレートが消えていた。
  同時撮影のまま開いたときは、ふつうのカメラを一度も組んでいないので、止めるときに機種で決まる値だけを調べる（CaptureEngine.stop）。
- 見直しで見つけて直したもの：撮影方法を選べないあいだ（ポートレート・フィルム・同時撮影）は、覚えている「連写」などではなく、いま撮る「1 枚」と出す（shootShown）。
  前面カメラで休ませている ProRAW も、ナイトモードなどを選ぶと外れるので知らせる（いままでは黙って外れていた）。
  全レンズを選んだままフィルムを選ぶと、全レンズの撮り方で撮ろうとしていた（確認用のビルドだけ）。フィルムを優先する。
- **横に持ったときの知らせ**：知らせ・注意・状態、読み取ったコードの帯を、水準器やプロの数値と同じやり方で、画面の中で 90 度回した入れ物に置く。
  縦のときの置き方と部品は同じものを使うので、文や決まりは 1 か所のまま。
- **記録形式のシートが小さく開く不具合**（画面の撮影で見つけた。2026-12-14 の B3 から入っていた）：一覧の中身の高さを測ってシートの高さを決めていたが、
  Pro Max のシミュレータで 1 行しか見えない高さのまま止まった。シートは、高さの候補のうちいちばん小さいものから開くので、行を並べ終える前の小さい値がそのまま使われたと見ている（推測）。
  測るのをやめ、いつも大きく開く。出典：https://developer.apple.com/documentation/uikit/uisheetpresentationcontroller/selecteddetentidentifier
- **縦横比のボタンが消える不具合**（計算で見つけた。前からあった）：同時撮影の「HEIF 12MP 同時」や「長時間露光 12MP」は文字が長く、402pt の画面では、オンのボタンが外に並ぶと入りきらず、
  縦横比のボタンが外れていた。入りきらないときは記録形式の文字を短くする（CameraState.formatLabel(short:)・CameraTopBar.formatText(short:)）。UI テスト test7TopRow で、ボタンが残ること・重ならないこと・画面から出ないことを確かめる。
- **画面の撮影**（Actions「ui-review」。ui-review-request.txt に 1 行足して push）：シミュレータで実際のボタンを押し、画面を画像に残す。
  App/Support/StoreDemo.swift の場面 9（シミュレータだけ。カメラの状態を決めた値で置く）と design/review/UIReview.swift（UI テスト）。アプリの構成（project.yml）には入れていない。
  シミュレータにはカメラが無いので、確かめられるのは並び・文字・押したときの動きだけ。

### 実機で確かめること（どれも未確認）

- P345：倍率の左の「1 枚」を押して、連写・ナイトモード・長時間露光・ベストショット・パノラマを選び、それぞれ撮れるか。戻すと 1 枚になるか。選んだあともボタンが消えないか。**音が鳴らないか**。
- P346：ビデオの「通常」を押して、スロー・空間ビデオ・シネマティックに替え、録れるか。録画中はボタンが消え、止めると戻るか。
- P347：前面カメラで「ライト」が、スローで「カメラの切り替え」が、ProRAW で「4:3」が薄くなり、押すと理由が出るか。背面・通常・HEIF に戻すと濃くなるか。
- P348：横に左右それぞれ持って、AE/AF ロック（長押し）と注意が、持った向きで読めるか。押すとロックが外れるか。QR コードの帯も。
- P349：前面カメラに切り替えた直後や、同時撮影の出入りで、薄い・濃いがちらつかないか。
- P350：写真の「同時」をオンにしたとき（小窓・カメラごと）、タイマーもオンにしたとき、長時間露光・ベストショットでタイマーをオンにしたときに、上の行に縦横比のボタンが残り、押して変えられるか。
