# GFlight BLE 0.2.0

GRAVITY FLIGHT v3.43 の iPhone・iPad 向け接続キットです。1つのアプリに Safari 機能拡張と実験画面をまとめました。iOS・iPadOS 18 以降が対象です。

**未署名の開発用ソースです。** App Store の配布版はありません。Xcode でのビルド、署名、実際の端末での起動と無線通信は未検証です。飛行には使わず、プロペラをすべて外して動作を確認してください。タブ切替、画面ロック、無線の切断などで実験が中断します。通信の切断はモーター停止の確認にはなりません。

## 端末ごとの使い方

| 端末 | 接続方法 |
|---|---|
| Windows・Mac・Chromebook・Android の対応版 Chrome | [実験画面](https://scd-ku.github.io/gflight/) で「接続」を押し、機体を選びます。専用アプリは不要です。 |
| iPhone・iPad の Safari | GFlight BLE を導入し、専用拡張を有効にして同じ実験ページの「接続」を押します。拡張を無効にしたままアプリに切り替える方法もあります。 |
| iPhone・iPad の Chrome | 同じページの「GFlight BLE で開く」を押し、専用アプリに切り替えてから「接続」を押します。Chrome 内では Safari 拡張と Web Bluetooth は使えません。 |
| インストールが禁止された iPhone・iPad | ブラウザでデモや保存記録の再生を利用できます。機体とは接続できません。 |

起動リンクはアプリを開くだけです。ブラウザの設定・記録・動画はアプリに引き継がれません。切り替え前に必要なデータを保存してください。起動できないときはホーム画面で GFlight BLE を選び「GRAVITY FLIGHT を開く」をタップします。アプリ内画面はビルド時に同梱された HTML を使用します。Web 版の更新後は、アプリ側も更新する場合に再ビルドしてください。

## Mac での準備

1. [リポジトリ全体を ZIP で取得](https://github.com/scd-ku/gflight/archive/refs/heads/main.zip) して展開するか、Git でクローンします。**親階層の index.html と ios の位置関係を保ちます。** Xcode プロジェクトは同じ HTML をリソースとして参照します。
2. 端末の OS をサポートする Xcode で ios/GFlightBLE.xcodeproj を開きます。外部パッケージの取得は不要です。
3. GFlightBLE と GFlightExtension の両ターゲットで Signing & Capabilities の Automatically manage signing を選び、同じ Team を設定します。Bundle ID の重複が出たら所有する ID に変更し、子の ID には親の ID の末尾に .extension を加えます。Extension/Web/background.js の sendNativeMessage の第1引数も親の ID に揃えます。
4. 開発用 iPhone または iPad を接続し、必要に応じて開発者モードを有効化します。スキーム GFlightBLE と実機を選び、Run でインストールします。親アプリの「利用を確認する」を押し、Bluetooth の利用を許可します。
5. Safari 内で接続する場合だけ「設定 → アプリ → Safari → 機能拡張」から他の Bluetooth 拡張をオフにして GFlight BLE のみをオンにします。Safari の通常タブで https://scd-ku.github.io/gflight/ を開き、scd-ku.github.io にだけアクセスを許可して再読み込みします。URL の末尾にパラメータなどを付けないでください。
6. 「接続」から Crazyflie を選びます。初期設定では「観測のみ」に切り替わります。識別番号末尾は iOS 上の識別子で、製品シリアル番号とは異なります。周囲の対象機体は1台にしてください。
7. 終了時には「切断」を押し、機体の停止と記録の保存を確認します。試験終了後は拡張をオフにします。

学校管理端末では学校・設置者の管理方針に従ってください。児童が直接署名する手順はありません。検証後、学校向けには Apple School Manager でのカスタムアプリ配布と MDM 管理が選択肢です。Apple の審査と学校の承認が必要です。このリポジトリの公開だけでは配布されません。

## 通信と権限

- 親アプリの起動用 URL は `scdkugflightble://lab` だけです。設定値や識別子を渡さず、別の URL やパラメータを受け付けません。独自 URL スキームは他アプリと競合することがあるので、意図したアプリが開くことを確認してください。
- 親アプリでは同梱した HTML を WKWebView で開きます。BLE への入り口は分離した JavaScript 実行環境の最上位フレームに限定し、外部ページへの移動を禁止しています。撮影時にはカメラの許可が必要です。ブラウザ版とはカメラやファイル保存の挙動が異なる場合があります。
- Safari 拡張のホスト権限は scd-ku.github.io です。スクリプト注入とメッセージ処理は /gflight/ と /gflight/index.html のトップフレームに限定しています。同一オリジンの別ページから完全に隔離されるわけではありません。ページの配信元とその管理者を信頼する必要があります。
- 独自サーバーへの送信、広告、解析 SDK、履歴収集、ロック中の自動再接続を組み込んでいません。公開ページを開く場合は GitHub Pages との通信が発生します。
- 探索は「接続」の操作後だけです。サービスを広告しない機体もあるため、CoreBluetooth での探索時には全 BLE 機器が対象ですが、名前が Crazyflie で始まる候補だけを一時保持し、選択した機体の 0201 サービスを照合します。機体名や UUID は機器の真正性を保証しません。
- 0202/0203 への書き込みと 0204/0202 の通知に制限しています。初期状態でもログ取得は双方向通信です。制御用パケットは機体選択時に「今回のみモーターの動作試験を許可します」を選んだ接続でのみ許可します。一度許可するとページはその接続中に複数の制御指令を送信できます。
- ページを離れたときや受信過多、応答の期限超過時には切断する設計です。iOS が処理を停止するとタイマーやコールバックが動かない場合があります。端末の処理時間や通知の遅れは未評価です。

## 開発者用テスト

以下は ios フォルダを作業ディレクトリとします。Mac ではまずビルドとパケット制限の単体テストを実行できます。

```sh
xcodebuild -project GFlightBLE.xcodeproj -target GFlightBLE -sdk iphoneos CODE_SIGNING_ALLOWED=NO build
swiftc Extension/Policy.swift Tests/main.swift -o /tmp/CheckGFlight && /tmp/CheckGFlight
```

Node.js、Playwright、Chromium がある環境では、次のコマンドでブラウザの模擬テストを実行できます。必要に応じて CHROMIUM_BIN に実行ファイルを指定します。

```sh
node Tests/test.cjs ../index.html
```

実施済みの範囲は Swift の構文解析、プロジェクトの構造確認、Chromium と仮の Bluetooth・WebKit 応答を使ったテストです。Chrome の起動リンクは行き先と画面の動作までを確認し、OS への遷移をテスト中は抑止しています。実機での確認項目には、権限拒否、アプリの初回起動と再起動、操作キャンセル、別サイトでの無効化、再接続時の計測専用への復帰、受信欠落・遅延、切断、画面ロック、カメラ、ファイル入出力が含まれます。

- [Google の iPhone・iPad での Web Bluetooth 対応状況](https://support.google.com/chrome/answer/6362090?co=GENIE.Platform%3DiOS&hl=ja)
- [Apple の Safari 拡張の配布手順](https://developer.apple.com/documentation/safariservices/distributing-your-safari-web-extension)
- [Apple の URL スキームに関する説明](https://developer.apple.com/documentation/xcode/defining-a-custom-url-scheme-for-your-app)
