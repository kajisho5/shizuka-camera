# Sotto

シャッターの音を鳴らさずに、写真とビデオを撮れる iPhone のカメラアプリ。
眠っている赤ちゃんやペットを起こしたくないとき、静かな発表会や会議で使うために作っている。

- App Store：https://apps.apple.com/jp/app/id6844407632 （日本のみ・買い切り）
- サイト・ヘルプ：https://sotto.seventh-well.com/

## できること

- 写真：48MP／24MP、ProRAW、連写、ベストショット、夜の重ね撮り、長時間露光、パノラマ、ポートレート
- ビデオ：4K・60fps・HDR、スローモーション、シネマティック、空間ビデオ、録画中の写真
- 同時撮影：前と後ろのカメラ、または 2〜4 つのカメラ
- 書類：四隅の検出、傾きの補正、PDF。QR コードと文字の読み取り
- 写り：カメラ本体・レンズ・年代の雰囲気（疑似）

使える機能は iPhone の機種によって違う。

## 前提

- 対象 OS：iOS 27 以降
- 言語・フレームワーク：Swift／SwiftUI、AVFoundation
- アカウント登録も広告も外部への送信もない。撮ったものは端末の中だけに残る
- 秘密の情報（API キーなど）はリポジトリに入れない
- 名前は「しずかカメラ」から変えた。リポジトリ名と Bundle ID は前のまま

## ドキュメント

| ファイル | 内容 |
|---|---|
| docs/01-overall-design.md | 全体設計書（目的・画面・モジュール構成・データの流れ） |
| docs/02-feature-spec.md | 機能仕様書（機能ごとの振る舞いと受け入れ条件） |
| docs/03-technical-design.md | 技術設計と、実機で確かめることの一覧 |
| docs/04-build-prompts.md | 段階ごとのビルドの指示 |
| docs/05-store-submission.md | App Store への提出と公開の記録 |
| DESIGN.md、design/design-spec.md | 画面の設計 |

## Phase 0 の実験アプリ（`Spike/`）

検証用の最小アプリ。本実装ではない。

- 試し方：TestFlight アプリから「しずかカメラ」を入れる → 上の「条件」を入力 → 各テストのボタンを押す →
  音が鳴ったかを「鳴った／鳴らなかった」で記録 → 一番下の「ログを書き出す」で結果を共有する。
- 撮った写真・動画は写真アプリに保存される（寸法を後から確かめられるように）。

## TestFlight への配布

Mac は使わない。`kajisho5/runway` の共通ワークフローでビルド・署名・送信する。

- 初回の手作業（済み）：Bundle ID `com.seventhwell.ShizukaCamera` の登録（runway の apple-bundle-id）、
  App Store Connect のアプリ記録の作成。
- 送り方：`testflight-request.txt` に 1 行足して main か `claude/**` に push する。
  または Actions → testflight → Run workflow（https://github.com/kajisho5/shizuka-camera/actions/workflows/testflight.yml ）。
- プロジェクトファイルは CI 上で XcodeGen（`project.yml`）から作る。
