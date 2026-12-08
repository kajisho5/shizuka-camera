# 無音マナーカメラ（仮称：しずかカメラ）

シャッター音の鳴らない高画質マナーカメラアプリを、Claude に実装させるための設計一式。
参考にした既存アプリは App Store の「mute - 音のしない高画質マナーカメラ」（forYou inc.、¥600）で、
本プロジェクトはその公開されている機能仕様を再現する自作用クローンである。名称・アイコン・文面は自作のものを使う。

## ドキュメント

| ファイル | 内容 |
|---|---|
| docs/01-overall-design.md | 全体設計書（目的・画面・モジュール構成・データの流れ） |
| docs/02-feature-spec.md | 機能仕様書（機能ごとの振る舞いと受け入れ条件） |
| docs/03-technical-design.md | 技術設計（無音化の方式、解像度、書類検出、保存、起動導線） |
| docs/04-build-prompts.md | Claude 向けビルドプロンプト（フェーズ別、そのまま貼れる形） |

## 進め方

1. **Phase 0（検証）**：無音のまま最高解像度で撮れる方式を実機（iPhone 17 Pro Max、日本モデル）で確定する。
   ここが全体の前提なので、他の実装より先にやる。結果で 03 の方式を1つに絞る。
2. **Phase 0.5（デザイン）**：方向性の違う画面案を 3 つ出し、承認を待つ（実装しない）。
3. **Phase 1（MVP）**：無音写真・保存・基本操作。
4. **Phase 2**：ビデオ（4K・60fps・HDR）と 24MP／48MP 切り替え。
5. **Phase 3**：書類モード（検出・自動撮影・傾き補正・PDF）。
6. **Phase 4**：QR・文字認識・ロック画面等からの起動。
7. **Phase 5**：仕上げと App Store 提出準備。

## 前提

- 対象 OS：iOS 27 以降（自分の iPhone 17 Pro Max で動けばよい、が最初のバージョンの前提）
- 言語・フレームワーク：Swift / SwiftUI + AVFoundation
- アカウント登録なし、外部送信なし、端末内だけで完結する
- 秘密情報（API キー等）は不要な設計。リポジトリに秘密を入れない
- リポジトリは公開で作り、後で非公開に切り替える（いつもの手順）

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
