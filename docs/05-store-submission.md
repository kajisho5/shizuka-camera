# 05. App Store 提出の準備（Phase 5・案）

提出はまだしない。ここにあるのは案で、提出の前に利用者が確かめて決める。
審査に出すボタンは持ち主（利用者）が押す（runway の決まり）。

## 1. 文字数の決まり（Apple の公式ページで確かめた。2026-12-10）

| 項目 | 上限 | 出典 |
|---|---|---|
| アプリ名 | 2〜30 文字 | [App and compliance information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information)、審査ガイドライン 2.3.7 |
| サブタイトル | 30 文字 | 同上 |
| プロモーション用テキスト | 170 文字 | [Platform version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information) |
| 説明 | 4000 文字。HTML は使えない | 同上 |
| キーワード | 100 バイト。1 語 3 文字以上。アプリ名・会社名と重ねない。ほかのアプリ・会社の名前は使えない | 同上 |
| サポート URL | 必須。連絡先が分かるページ | 同上 |
| プライバシーポリシーの URL | 必須（すべてのアプリ）。アプリの中からも開けるようにする | [App privacy details](https://developer.apple.com/app-store/app-privacy-details/)、審査ガイドライン 5.1.1(i) |

未確認：キーワードの区切り方（読んだ部分にはカンマで区切ると書いていなかった。一般にはカンマ区切り）。
上のうち公式ページの後半にある項目は、読み取りの道具が要約した文から取った。提出の前に公式ページで文言を確かめる。

## 2. 文面の案

### アプリ名

App Store の名前：**Sotto カメラ**（2026-12-12、利用者が決定「おすすめで」）。ホーム画面の名前は「Sotto」のまま。
- 理由：日本の App Store に「Sotto」で始まるアプリが 8 つ以上ある（議事録・プライバシーマスク・AV アンプのリモコンなど。iTunes Search API で確認、2026-12-12）。「Sotto」だけでは探しにくく、登録で断られるおそれもあるため（審査ガイドライン 2.3.7）。
- 改名の経緯：2026-12-12、利用者が「しずかカメラ」から「Sotto」に改名。音楽の「sotto voce＝ささやくように」から。

- ホーム画面の名前も Sotto。リポジトリ名・Bundle ID・サイトのドメイン（shizuka-camera）は変えない（変えると TestFlight とサイトがつながらなくなるため）。
- 前のビルドで作られた写真アプリのアルバム「しずかカメラ」は、覚えている識別子で引き続き使う（名前は変えない）。新しく入れた人は「Sotto」で作られる。
- 未確認：App Store で「Sotto」という名前が使えるか（同じ名前のカメラアプリは検索で見つからなかったが、App Store Connect で登録するまで確定しない）。商標の調査はしていない。

### サブタイトル（12 文字）

音を立てずに撮れるカメラ

### プロモーション用テキスト（170 文字以内）

眠っている赤ちゃんやペット、発表会や会議の記録に。シャッターの音を鳴らさずに、写真・ビデオ・書類を撮れます。撮ったものは写真アプリにだけ保存し、外へは送りません。

### 説明（4000 文字以内）

```
Sotto は、シャッターの音を鳴らさずに写真とビデオを撮れるカメラです。

眠っている赤ちゃんやペットを起こさずに撮りたいとき。
静かな発表会や式で、まわりの人のじゃまをしたくないとき。
会議のホワイトボードや配られた資料を、音を立てずに残したいとき。

■ できること
・写真：48MP／24MP、ProRAW、縦横比（4:3・4:5・1:1・16:9）、連写、セルフタイマー
・ビデオ：4K／1080p、24・30・60・120fps、HDR、スローモーション、空間ビデオ、ProRes Log（対応する機種のみ）
・前と後ろのカメラで同時に録るビデオ
・LUT（色の仕上げ）。.cube ファイルの読み込み
・書類：紙の四隅を見つけてまっすぐに補正し、PDF にして共有
・QR コードと写真の中の文字の読み取り
・ロック画面・コントロールセンター・カメラコントロール・音量ボタンからの撮影
・グリッド、水準器、ISO などの数値の表示
・SNS の文字やボタンで隠れやすい場所の目安（ビデオ）

■ プライバシー
・アカウントの登録はありません。
・撮った写真とビデオは、写真アプリの「Sotto」アルバムにだけ保存します。
・このアプリは、写真・ビデオ・撮影場所などのデータを外へ送りません。
・撮影場所の記録は、設定でオンにしたときだけ行います（初めはオフ）。

■ 使うときのお願い
・人の迷惑になる撮影や、許可のない人の撮影はしないでください。
・撮影が禁止されている場所では使わないでください。
・盗撮など、法律や条例に反する使い方は禁止です。
アプリを初めて開いたときにも、この注意をお見せします。

※ 機種によって使えない機能があります。対応しない形式は表示しません。
```

### キーワード（100 バイト以内）

```
無音撮影,赤ちゃん,ペット,寝顔撮影,発表会,書類スキャン,QRコード,LUT
```

「カメラ」はアプリ名に入っているので入れない（重ねないため）。どの語も 3 文字以上にした（「各語は 2 文字より長く」という決まりのため）。

## 3. App Privacy（プライバシーの申告）の案

- 申告：データを集めない（App Store Connect では、集めるデータが無いことを選ぶ）。
- 根拠：Apple の定義では「集める」とは、データを端末の外へ送り、開発者などが一定の期間使える状態にすること。
  端末の中だけで扱うデータは「集める」に当たらず、申告しなくてよい（[App privacy details](https://developer.apple.com/app-store/app-privacy-details/)）。
  このアプリは通信をしない（F12）。撮影場所は写真アプリの写真に付くだけで、外へは送らない。
- 未確認：App Store Connect の画面での選択肢の名前（公式ページには選択肢の名前が書いていなかった）。
- プライバシーマニフェスト（2026-12-12 追加）：App/・Capture/・Widgets/ に PrivacyInfo.xcprivacy を置いた。追跡なし、集めるデータなし。
  理由が要る API と理由のコード（[Apple の一覧](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons)）：
  - UserDefaults：CA92.1（アプリ・拡張それぞれの中だけ。App Group は使っていない）
  - ファイルの情報（録画中のファイルの大きさ）：C617.1（アプリの入れ物の中）
  - 空き容量：E174.1（録る前に足りるか）と 85F4.1（残りの枚数・分数を表示）
  - 起動からの時間（ProcessInfo.systemUptime）：35F9.1（経過時間の計測）
  - Widgets は該当なし。未確認：外部のライブラリは使っていないので追加の申告は無い見込み。Xcode のプライバシーレポート（Archive から作る）での確認は Mac が無いのでしていない。

## 4. プライバシーポリシーの案

すべてのアプリに必須。公開済み（§6.5）。公開したページの文が正本。

```
Sotto プライバシーポリシー

Sotto（以下「本アプリ」）は、利用者の情報を集めません。

1. 集める情報
本アプリは、個人を特定できる情報、写真、ビデオ、撮影場所、使い方の記録などを、開発者や第三者へ送りません。アカウントの登録もありません。

2. 端末の中で使う情報
・カメラとマイク：写真とビデオを撮るために使います。
・写真ライブラリ：撮った写真とビデオを写真アプリに保存し、アプリの中で見返したり削除したりするために使います。
・位置情報：設定で「撮影場所を記録」をオンにしたときだけ、撮った写真とビデオに撮影場所を記録するために使います。
これらは端末の中だけで扱い、外へは送りません。

3. 第三者への提供
本アプリは、利用者の情報を第三者に提供しません。広告や解析の仕組みも入っていません。

4. お問い合わせ
（連絡先：未決）

制定日：（未決）
```

## 5. 審査へのメモ（App Review Information の「メモ」に書く案）

```
This app is a camera that captures photos and videos without the shutter sound.
Intended uses: photographing sleeping babies and pets, and recording quiet events
such as recitals and meetings without disturbing others.

- On first launch, the app shows a screen asking users not to photograph people
  without permission and not to use it where photography is prohibited.
  The same notice is always available in Settings > 使うときの注意.
- While recording video, the app shows a red recording indicator and the elapsed time.
- The app does not change the Ring/Silent switch or the volume buttons' system behavior.
  The volume buttons work as a shutter only while the camera screen is open,
  through Apple's AVCaptureEventInteraction API.
- The app has no account, no network communication, and no analytics.
  Photos and videos are saved only to the user's Photos library.
```

## 6. リジェクトされたときの回答案

審査ガイドラインには、シャッター音を鳴らさないカメラを禁じる項目は見つからなかった（全文を 1 語ずつ探したわけではない。下の未確認）。
問われそうな項目と、答え方の案：

| 問われそうなこと | 関係する項目 | 答え方の案 |
|---|---|---|
| 盗撮に使われるおそれ | 1.1（好ましくない内容）など | 正当な用途（赤ちゃん・ペット・発表会・会議）を示す。初回に注意を必ず 1 回見せること（スキップなし）、設定でいつでも見直せることを、画面の画像を添えて示す |
| 記録していることが分かるか | 2.5.14「録画・記録するときは、利用者の同意をとり、見て分かる・聞いて分かる合図を出す」 | 録画中は赤い印と経過時間を出す。カメラとマイクはシステムの許可を通してから使う。iOS が録画中にカメラ・マイクの使用中の印を出す |
| 消音スイッチなどを変えていないか | 2.5.9「音量ボタンや消音スイッチの働きを変えるアプリは却下」 | 消音スイッチには触れていない。音量ボタンはカメラ画面のあいだだけ、Apple の AVCaptureEventInteraction で撮影に使う |
| 位置情報の扱い | 5.1.5「位置情報を使う前に知らせて同意をとる」 | 撮影場所の記録は初めはオフ。オンにしたときに、用途を書いたシステムの許可を求める。外へは送らない |
| 日本ではシャッター音が鳴る | 法律ではなく、業界の自主的な取り組みと言われている（未確認。公的な出典を見つけていない） | 審査で問われたら、上の用途と注意の画面で説明する。法的な判断が要るなら、利用者が専門家に確かめる |

出典：[App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)（2.5.9・2.5.14・5.1.1・5.1.5。読み取りの道具が要約した文から取ったので、提出の前に文言を確かめる）

## 6.5 公開したページ（2026-12-11）

- サポート URL：https://sotto.seventh-well.com/support
- プライバシーポリシーの URL：https://sotto.seventh-well.com/privacy
- 問い合わせ先：info@seventh-well.com（利用者が決めた）
- 中身は site/public。site/ を push すると Actions「site」が tower の deploy-workers で公開する（Worker「shizuka-camera-site」）。
  DNS とトークンは kajisho5/tower の projects/shizuka-camera.toml。
- アプリの設定「このアプリについて」に、2 つのページへのリンクを置いた。

## 7. 決めること（利用者）

1. ~~ページを置く場所~~ → Cloudflare に決定・公開済み（§6.5）。
2. ~~サポートの連絡先~~ → info@seventh-well.com に決定（§6.5）。
3. 価格：**アプリ自体を約 1,000 円の買い切り**に決めた（2026-12-11、利用者）。アプリ内課金は無い。有料アプリの契約と税・口座の登録は、利用者がほかのアプリで済ませている（2026-12-11、利用者の返事）。残りはアプリの「価格および配信状況」で価格を選ぶこと。出す国・地域はまだ決めていない。
4. スクリーンショット（実機で撮る。架空の被写体だけを使う）。
5. 最初のリリースの中身：**おまかせだけで出す。価格は約 1,000 円のまま**（2026-12-17、利用者）。プロ（手動の操作・確認の表示・LUT）は入れない。
   - 作り：`Experimental.proOffered`（App/Support/Experimental.swift）。提出用のビルド（Actions「testflight」の for_store）では、プロへの切り替えをカメラ画面にも設定にも出さず、覚えていた「プロ」も使わない。確認用のビルドでは、いままでどおりプロを使える。
   - 文面：store/metadata.json の説明・キーワード・審査へのメモからプロと LUT を外した（上の §2 の古い文面ではなく、store/metadata.json が正）。サイトは Pro のページを残し、「準備中。最初のリリースには入っていません」と書いた。
   - プロをあとでどう出すか（同じアプリに足すか、別のアプリか）は未定。別のアプリにするときは、審査の決まり 4.3(a)（同じアプリを複数の Bundle ID で出さない）に当たらないよう、中身を作り分ける必要がある。https://developer.apple.com/app-store/review/guidelines/
   - スクリーンショットはおまかせの画面だけで撮る。
   - 同じ日の追加（利用者「pro を一回無くそう」）：確認用のビルドでもプロを出さない（`Experimental.proOffered = false`）。サイトも Pro のページと入口を外した（site/src/build.py の `PRO_SHOWN = False`。/pro に来た人は最初のページへ 302 で送る）。コードと Pro のページの文面は消していないので、2 つの値を戻せば元に戻る。

## 8. 未確認のこと

- 実機での動作（docs/03 の確認項目）。特に、撮影場所が写真アプリの「情報」に出るか、オフのときに出ないか（F11 の受け入れ条件）。
- 数値の帯の「残り」は目安。写真は直近の 1 枚の大きさ（撮る前は画素数から HEIF 1 画素 0.15 バイト、ProRAW 1.6 バイト）、
  ビデオは録画中の増え方（録る前は HEVC 1 画素 1 コマ 0.1 ビット、ProRes 3.2 ビット）で見積もる。係数は実機の大きさで確かめていない。
- 審査ガイドラインを全文の言葉で探してはいない（読み取りの道具の要約から）。

## 8.5 シャッター音の消し方が却下されたときの備え（2026-12-12、利用者が決定「おすすめで」）

- いまの消し方（システム音 1108 の破棄）は Apple の資料に無い使い方で、却下・配信停止の危険がいちばん高い（Apple の担当者の回答：https://developer.apple.com/forums/thread/813628 ）。
- 備え：写真をすべて「ビデオのコマから作る」形（写真の出力を使わないので必ず無音。画質は約 12MP まで、ProRAW・48MP・ポートレートなどは使えない）に 1 か所の切り替えで変えられるようにする（App/Support/Experimental.swift と同じ考え方）。
- 却下・停止されたら、切り替えを入れて出し直す。審査へのメモの書き方は、そのときに決める。
- 作った（F69、2026-12-12。ふだんは切ってある）。切り替え方：
  1. App/Support/SilentFallback.swift の `static let framesOnly = false` を `true` にする（1 行）。
  2. `Experimental.enabled` を false にしてあるか確かめる（§9）。
  3. Actions の build が通るのを見てから、TestFlight のビルドを作る。docs/03「F69」の P188〜P193 を実機で確かめてから、そのビルドを提出する。
  4. 元に戻すとき（1108 の消し方が通るようになったときなど）は false にしてビルドし直す。
- 切り替えたときに利用者が失うもの：ProRAW・Bayer RAW・24MP・48MP・ポートレート（奥行きつきの写真）・AE ブラケット・全レンズ・連写を速く・顔のゆがみ補正。
  写真はビデオのコマから作るので約 12MP まで（録画中の静止画は録っている大きさ）、写真の出力の合成が無いぶん細部が甘く、暗い所でざらつく。スロー・空間ビデオの録画中の静止画も撮れない。
  ビデオの録画、夜・長時間露光・ベストショット・パノラマ・同時、縦横比・写り・LUT・年代の写りは変わらない。
- 未確認：日本の App Store にある無音カメラのアプリが、どの消し方を使っているか。

## 9. 提出前の確認

- **`Experimental.enabled` を false にしてビルドし直す**（2026-12-12。App/Support/Experimental.swift の 1 行）。TestFlight と App Store は同じバイナリなので、
  確認用のビルドをそのまま提出しない。false にすると、プロの試験の画面と入口、写真の手動の明るさ、RAW（合成なし）、AE ブラケット、全レンズ（F55）、
  連写を速く（F57）、タイムラプス・フリッカー低減・ProRes の種類・H.264・ビットレート・手ぶれ補正の強さ・音の形式・絞り・ピント送り・オープンゲート（F33〜F36）が、
  画面からもカメラの構成からも外れる。実機で無音を確かめたものは、そのつど Experimental に頼らない形に戻す（docs/03「7 観点の調査と直し」A1）。
  下の「プロの試験の画面を消す」は、false にすれば入口が出ないので、ファイルを消すのは後でもよい。
- **プロの試験の画面を消す**（docs/06 §13 の 1。確認用ビルドだけのもの）。消すもの：App/Camera/ProTest.swift、App/Screens/ProTestScreen.swift、
  設定（App/Screens/SettingsScreen.swift）のいちばん下の「プロの試験（P1〜P5）」の行と `proTest` の引数、
  カメラ画面（App/Screens/CameraScreen.swift）で渡している `ProTestHooks`、CameraModel の `proTesting`・`beginProTest`・`endProTest`。
  CaptureEngine の `ShutterSound` は本体の撮影でも使うので残す。
- **プロの無音を実機で確かめる**（docs/03「プロ」の P16）：手動の明るさで撮る写真、RAW（合成なし）、ブラケット。
  鳴るものがあれば、その撮り方を画面に出さないようにしてから提出する（確かめるまで提出に入れない）。

## 10. App Store Connect に入れた設定（2026-12-12、API で。scripts/asc-setup.py）

- 名前：ja「Sotto カメラ」、en-US「Sotto Camera」（前の名前は「ししずかカメラ」と誤字だった）。プライバシーポリシーの URL も各言語に入れた。
- 価格：日本を基準に 1,000 円（ほかの国は Apple が自動で換算）。
- 出す国・地域：日本だけ。新しい国には自動で出さない。増やすときは scripts/asc-setup.py の TERRITORIES を変えて setup-request.txt に 1 行足す。
- API に項目が無いので入れていないもの：Mac（Apple シリコン）と Apple Vision Pro での配信を外すこと。App Store Connect の「価格および配信状況」で持ち主が外す。
- 有料アプリの契約（「ビジネス」）がまだなら、価格を入れても販売はできない。
- 追加（同じ日）：store/metadata.json の文面を scripts/asc-metadata.py で入れた（metadata-request.txt に 1 行足して push）。
  - 文面（説明・プロモーション用テキスト・キーワード・サポート URL・マーケティング URL）を ja と en-US に。サブタイトル、カテゴリ「写真/ビデオ」、権利の申告（ほかの人の作品を使っていない）。
  - 年齢の申告：どれも「なし」。著作権の表記「2026 SEVENTHWELL」（サイトの表記に合わせた）。審査へのメモ（英語）とデモ用のアカウント不要。
  - 文面には、提出で隠す試験中の機能（Experimental）を書いていない。§2 の古い案より store/metadata.json を正とする。
  - 入れていないもの：審査の連絡先（名前・電話・メール。個人の情報なので持ち主が入れる）、App のプライバシー（「データを収集しない」。API に項目が無い）、スクリーンショット（実機で撮る）。
- アプリのバージョンを 0.0.1 から 1.0 にした（App Store のバージョン 1.0 にそろえるため。ビルドの番号は続きから）。
- 提出用のビルド（2026-12-12）：Actions の testflight を手で動かすとき「提出用」にチェックを入れると、App/Support/Experimental.swift の enabled を false にしてからビルドする（コードは書き換えない）。ビルドできるかだけ見るときは、Actions の build を「提出用」にチェックを入れて動かす。§9 の「false にしてビルドし直す」はこれで済む。
- サイトの住所を sotto.seventh-well.com に移した（2026-12-12、利用者の依頼）。旧 shizuka-camera.seventh-well.com は site/src/worker.js が同じパスのまま 301 で転送する。DNS は tower の projects/shizuka-camera.toml（PR #9）。アプリの設定のリンク、App Store Connect のプライバシーポリシー・サポート・マーケティングの URL も新しい住所にした。

## 11. 審査の前の点検（2026-12-17）

提出用の設定（`Experimental.enabled = false`・`proOffered = false`）で、3 つの観点（画面の文と入口、審査の決まり、ストアとサイトの文面）を別々の担当がコードを読んで調べた。実機では確かめていない。

- プロ・LUT・外部ストレージ・試験中の機能に届く入口の漏れは見つからなかった。
- 直したもの（アプリ）：
  - 画面の文に残っていた「LUT」「プロ」（記録形式のシートの注記 8 か所、写りの一覧、設定を最初に戻す確認、写真の解像度の行の名前、セーフエリアの説明、同時撮影でコマが抜けたときの文）。`Experimental.naming` で言い分ける。
  - 設定「顔・体・犬猫の枠」：プロを出さないあいだは「プロのときだけ」を並べない（選んでも何も起きないため）。
  - 提出用のビルドでは、覚えていたフィルム・レンズ（計算）の写りを外す（一覧に無いのに「いまは休みです」と出るため）。
  - 写りの一覧の「1080p は 60fps まで」は誤り（実際は 30fps まで）。直した。
  - **録画中の「画面を暗くする」ボタンをプロのときだけにした**。音を鳴らさないカメラで画面まで暗くできると、審査の決まり 2.5.14（録画していることが見て分かること）で問われやすいため。docs/07 の B7 は見送りだったが、審査のために最初のリリースでは出さない。戻すときは CameraScreen の `model.proActive` の条件を外す。
- 直したもの（ストアの文面とサイト）：枠は 8 種類（7 と書いていた）、「ProRes（Apple Log）」、AirPods は対応する機種のみ、ヘルプのモードの列と解像度（24MP・48MP）と設定の行の名前、プライバシーポリシーに QR の「開く」・手のひら・レンズの汚れ・ファイルアプリに残ったビデオ。
- 審査へのメモ：音量ボタンは SwiftUI の onCameraCaptureEvent（AVCaptureEventInteraction と書いていたのは不正確）、保存できなかったビデオはファイルアプリに残ること、画面は日本語だけであること、ロック画面の拡張があることを足した。
- App Store Connect に足りないもの（scripts/asc-ready.py。status-request.txt に 1 行足して push すると出る）：提出するビルドの選択、審査の連絡先、iPhone のスクリーンショット（ja・en-US）。
- 直していないもの：
  - TestFlight でプロにしたまま更新した人は、プロのときの構図の線が残る（設定で変えられる。確認用のビルドを使った人だけ）。
  - iPad の互換表示での見え方は確かめていない（アプリは iPhone 用・縦だけ）。
  - サイトの lp.js に Pro のページ用のコードが残っている（画面には出ない）。
  - キーワード（ja）は UTF-8 で 102 バイト・40 文字。App Store Connect の API は受け付けた。
- 提出用のビルド：**1.0（82）**（Actions「testflight」を「提出用」で。コミット c6e763d、Xcode 27.2）。これを実機で確かめてから、App Store Connect で選ぶ。
- 審査へのメモの新しい文は、まだ App Store Connect に入っていない（審査の連絡先が空のあいだは API が書き換えを断る。409）。持ち主が連絡先を入れたあと、metadata-request.txt に 1 行足して push する。
- ビルドに使う Xcode を 27.2 に固定した（ランナーに 27.3 のリリース候補が入り、いちばん新しいものを選ぶ作りが拾って失敗したため）。

## 12. スクリーンショットの作り方（2026-12-18）

利用者は撮らない（決定）。シミュレータで、アプリそのものの画面を撮る。

- シミュレータにはカメラが無いので、起動の引数 `-storeScene 1〜5` と `-storeImage <画像>` で、決めた状態の画面を出す（App/Support/StoreDemo.swift、CameraModel.applyStoreDemo）。実機のビルドでは scene は必ず nil で、何もしない。
- プレビューの代わりに出す画像は design/store/demo/（design/store/demo.py で作る）。1・2 は利用者の鳥の写真（モニターの表示は塗って消した）、4（書類）・5（QR）は描いた絵で中身は架空。
- 撮るのは Actions の store-shots（store-shots-request.txt に 1 行足して push）。提出用と同じ構成（Experimental.enabled = false）でビルドする。
- 撮った画面を design/store/shots/ に置き、design/store/compose.js で 1290×2796 の 5 枚（日本語・英語）にして store/screenshots/ に書く。App Store Connect に入れるのは Actions の asc-screenshots（screenshots-request.txt）。
- 画面の部品（ボタン・帯・枠）はアプリが描いた本物。写っている被写体と、機種の値（24MP、倍率 0.5〜4 など）は決めた値。

### 12.1 ヘッダーと検索結果の画像（2026-12-18）

iOS 27 から、App Store の製品ページのいちばん上（ヘッダー）と、検索結果に出す専用の画像を入れられる（スクリーンショットとは別の欄）。

- 寸法：ヘッダー 3840×1646（PNG）、検索結果 3840×2560。大事なものは Apple の「安全な範囲」の中に置く。透明は使えない。
  出典：https://developer.apple.com/help/app-store-connect/reference/app-information/creative-assets-specifications
- 決まり：価格・URL・© を入れない。文は短く、言語ごとに。出典：https://developer.apple.com/app-store/asset-best-practices/
- 作り方：`node design/store/assets.js` → `store/creative/<言語>/header.png`・`search.png`（`--guide` を付けると安全な範囲の線つきの確認用）。
- 入れ方：`creative-request.txt` に 1 行足して push（Actions「asc-creative」→ `scripts/asc-creative.py`。アセットライブラリの API）。
  出典：https://developer.apple.com/documentation/appstoreconnectapi/app-asset-library
- 状態：日本語・英語とも入れた（実行 50205112726）。App Store Connect の画面での見え方と、実際のストアでの切り抜かれ方は確かめていない。
- スクリーンショットは、最初の 3 枚がレンズの絵で横につながる組み方にした（`design/store/compose.js`）。

### 12.2 提出の直前まで API で入れた（2026-12-18）

- 出すビルド：82 を選んだ（`build-request.txt` に「番号 日時」を 1 行足して push → Actions「asc-build」）。
- 審査の連絡先：同じアカウントのほかのアプリの TestFlight の連絡先から写した（`contact-request.txt` → Actions「asc-contact」。値はログに出さない）。そのあと審査へのメモも入れ直した。
- `scripts/asc-ready.py` の結果：足りないもの なし。出す国・地域は日本だけ、価格は 1 件。
- 持ち主に残ること：App のプライバシー・有料アプリの契約・Mac と Vision Pro での配信の確認（API で読めない）、「審査用に追加」→「審査へ提出」。

### 12.3 公開（2026-12-19・20）

- 1.0（ビルド 82）：2026-12-19 に公開。1.0.1（ビルド 90）：審査を通り、2026-12-20 11:22（日本時間）に公開。2026-12-22 に App Store の公開情報で確かめた。
- App Store Connect に 1.0.2 が「提出準備中」である（2026-12-22 に確かめた）。ビルドは選ばれていない。このリポの作業では作っていない。1.0.2 のビルドを作る前に、project.yml の MARKETING_VERSION と store/metadata.json の whatsNew を直す。
- サイトは「近日公開」をやめ、App Store へのリンクにした（site/src/build.py の STORE）。
- TestFlight の落ちた報告は 3 件（2026-12-22）：2 件はビルド 46 の色温度の読み取りで、修正済み（CaptureEngine.temperatureAndTint）。1 件は Phase 0 の検証用アプリ（ビルド 5）。App Store から入れた人の落ちた報告は、ここでは見ていない。
- 同時撮影の向き：DualCamera・QuadCamera は角度を 90 で頼むが、横長で届いたコマは DualCamera.upright が縦へ回す。
  縦持ちの角度が 90 と 0 のカメラ、鏡のあり・なしの 4 通りを計算で確かめ、どれも正立した。コードは変えていない。
  正方形のコマが届く場合は見分けられない。実機では確かめていない（docs/03 の P50）。

### 12.4 1.0.2 を審査に出す（2026-12-24 提出、12-25 公開）

- **バージョン 1.0.2（ビルド 96）を 2026-12-24 23:31（日本時間）に出した**（Actions「asc-submit」）。公開の方法は「審査を通ったら自動で公開」。
- **2026-12-25 に審査を通り、14:23（日本時間）に App Store で公開された**（出してから約 15 時間）。App Store のページで「バージョン 1.0.2」と更新の説明を確かめた。
- ビルド 96 は `for_store=true` で作った（Experimental.enabled = false）。隠したものが出ないことは、同じ設定のシミュレータの画像（Actions「ui-review」の行に `store` と書く）で、iPhone 18 Pro と 18 Pro Max の両方で見た。
- 更新の説明は store/metadata.json の whatsNew（日本語・英語）。説明文・価格・出す国・審査へのメモは 1.0.1 のまま。
- スクリーンショット 5 枚・ヘッダー・検索結果の画像を、1.0.2 の画面で撮り直して入れた（組み方と文は前のまま）。
- 画像の入れ替えの決まり：承認された画像は Apple も消させない。新しい画像を別の名前で上げ、提出の準備中のバージョンの置き場所だけを差し替える（scripts/asc-creative.py）。公開中のページには触らない。
  https://developer.apple.com/help/app-store-connect/manage-app-information/manage-your-app-store-assets
- 出す前に 1.0.1 と見比べたもの：無音の仕組みのコード（同じ）、権限とプライバシーの申告（同じ）、外との通信（増えていない）、保存した設定の読み方（小窓の置き場所だけ形が増え、前の値も読める）。
- 実機で確かめたのは利用者だけ。項目ごとの結果は聞いていない。
