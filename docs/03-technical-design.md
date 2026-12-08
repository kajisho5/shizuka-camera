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
