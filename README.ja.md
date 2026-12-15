<p align="center"><img src="assets/readme-app-icon.webp" alt="WiFi Lens のアイコン" width="120" height="120"></p>
<h1 align="center">WiFi Lens</h1>
<p align="center">
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases/latest"><img src="https://img.shields.io/github/v/release/ShiinaLabs/wifi-lens?label=Version&amp;logo=github&amp;color=2563eb" alt="最新バージョン"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases"><img src="https://img.shields.io/github/downloads/ShiinaLabs/wifi-lens/WiFiLens.dmg?label=Downloads&amp;displayAssetName=false&amp;logo=github&amp;color=15803d" alt="GitHub のダウンロード数"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/stargazers"><img src="https://img.shields.io/github/stars/ShiinaLabs/wifi-lens?label=Stars&amp;style=flat&amp;logo=github&amp;color=aa6c10" alt="GitHub のスター数"></a>
  <img src="https://img.shields.io/badge/macOS-14.6%2B-2563eb?logo=apple" alt="macOS 14.6 以降が必要">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/ShiinaLabs/wifi-lens?label=License&amp;logo=apache&amp;color=7c3aed" alt="リポジトリのライセンス"></a>
</p>

*空いているチャネルを探したり、接続の問題を調べたりできる、macOS ネイティブの Wi-Fi 分析ツールです。*

#### Wi-Fi の調子が悪くなったり元に戻ったりするときは、Pro で記録を残し、後から確認できます。

## スクリーンショット

接続のリアルタイム診断、おすすめのチャネル、過去の観測結果を確認する二つの画面です。

<p align="center">
  <a href="assets/readme-grid-network-check.webp"><img src="assets/readme-grid-network-check.webp" alt="Network Check：Mac からインターネットまでの接続経路" width="46%"></a>
  <a href="assets/readme-grid-problem-history.webp"><img src="assets/readme-grid-problem-history.webp" alt="Problem History：問題と観測記録の例" width="46%"></a>
</p>

<p align="center">
  <a href="assets/readme-grid-channels.webp"><img src="assets/readme-grid-channels.webp" alt="チャネル品質：評価とおすすめのチャネル" width="46%"></a>
  <a href="assets/readme-grid-baseline.webp"><img src="assets/readme-grid-baseline.webp" alt="Network Experience：過去の基準値との比較" width="46%"></a>
</p>

## WiFi Lens を入手

<p align="center"><a href="README.md">🇺🇸&nbsp;English</a> · <a href="README.de.md">🇩🇪&nbsp;Deutsch</a> · <a href="README.es-ES.md">🇪🇸&nbsp;Español</a> · <a href="README.fr.md">🇫🇷&nbsp;Français</a> · <a href="README.zh-Hans.md">🇨🇳&nbsp;简&#8288;体&#8288;中&#8288;文</a> · <strong>🇯🇵&nbsp;日&#8288;本&#8288;語</strong> · <a href="README.zh-Hant.md">🇭🇰&nbsp;繁&#8288;體&#8288;中&#8288;文</a></p>

**WiFi Lens** は無料のオープンソースアプリです。[GitHub Releases](https://github.com/ShiinaLabs/wifi-lens/releases/latest) からダウンロードするか、Homebrew でインストールできます。

```sh
brew tap ShiinaLabs/apps
brew install --cask ShiinaLabs/apps/wifi-lens
```

**WiFi Lens Pro** は買い切り版です。継続観測や、過去の問題を調べる機能が追加されます。

<p align="center"><a href="https://apps.apple.com/app/apple-store/id6776590746?pt=128979395&amp;ct=github_readme&amp;mt=8"><img src="assets/appstore-badge-en.svg" alt="Mac App StoreでWiFi Lens Proを入手" width="190"></a></p>

Apple Silicon または Intel 搭載の Mac と macOS 14.6 以降が必要です。6 GHz 帯のスキャンには Wi-Fi 6E または Wi-Fi 7 対応機器が必要です。

## WiFi Lens の使い方

まず **Network Check** で接続を確認します。問題が断続的に起きる場合は、Pro の継続観測を有効にすると、後から記録を確認できます。

### 01 · 今すぐ診断

**Network Check**では、**This Mac、LAN、Internet**の3段階で接続経路を確認できます。ゲートウェイ、DNS、HTTP/HTTPS、オプションのIPv6、設定済みプロキシに関するチェック結果を確認し、問題が確認されたケースと、判断に十分な証拠がないケースを区別できます。

無線環境が関係している場合は、**Wi-Fi分析**で周辺の2.4 / 5 / 6 GHzネットワーク、信号強度、チャネルの使用状況と混雑度、セキュリティ情報、地域に応じたチャネルの推奨を確認できます。

これら2つのリアルタイム機能は、無料のオープンソース版にも含まれています。Proでは、継続観測と履歴調査のワークフローを追加しています。

### 02 · 継続観測

一部の問題は数秒で解消します。何度もスキャナーを開く代わりに、必要に応じてネットワークを観測し、後から確認できる記録を残せます。

| 機能 | できること |
|---|---|
| **メニューバーの状態表示** | 現在の接続、ゲートウェイの状態、最近の変化、短期的な傾向を表示します。 |
| **Continuous Observation** | Proアプリを終了した後も、対応するネットワーク観測データを任意で収集します。初期状態ではオフで、Macのスリープ中は収集を一時停止します。 |
| **Spectrum → Recording** | 選択したAPの信号変化を記録します。記録を保存し、後から読み込んで確認できます。 |

### 03 · 履歴を調査

Proの履歴機能は、**Network Experience**と**Problem History**を中心に構成されています。関連のないグラフを自分で読み解くのではなく、記録された証拠をたどって調査できます。

**ネットワークの信頼性（Network Experience → Reliability）**

ネットワークと期間を選択し、利用可能な証拠に基づく信頼性評価を確認できます。検出された問題とその発生時刻も表示されます。観測範囲が不十分な期間は、ネットワークが正常だった証拠として扱われません。

**過去の基準値（Network Experience → Baseline）**

保存されたゲートウェイ遅延の測定値を、比較条件を満たす過去の基準値と比較します。根拠のある相対的な変化を確認できますが、単独の偏差だけでネットワーク障害と断定するものではありません。

**問題の記録（Problem History）**

保存された問題の記録、裏付けとなる証拠、その後の観測結果を確認できます。証拠に基づく場合は、次に行うチェックの提案から該当するツールに進めます。チェックの実行は、引き続きユーザーが明示的に行います。

## そのほかの便利なツール

このワークフローに加えて、WiFi Lensにはローミングテスト、チャネルヒートマップ、AP Radar、Bluetooth LEスキャン、グラフのエクスポート、ローカルMCP連携も用意されています。

WiFi Lens Proには、通信事業者向けのシナリオに対応する**Wi-Fi Calling Test**も含まれています。事業者プリセットまたはカスタムMCC/MNC値を使用できます。

## Proとオープンソース版


無料のオープンソース版では、リアルタイムのWi-Fi分析とローカルネットワーク診断を利用できます。**WiFi Lens Pro**は、それらに継続観測、履歴分析、問題調査の機能を追加します。

| 機能 | Pro | オープンソース版 |
|---|:---:|:---:|
| Wi-Fi分析、チャネル品質、推奨 | ✓ | ✓ |
| Network Check | ✓ | ✓ |
| ローミングテスト、AP Radar、チャネルヒートマップ | ✓ | ✓ |
| ローカルMCP、グラフのエクスポート | ✓ | ✓ |
| メニューバーの状態表示と継続観測 | ✓ | — |
| ネットワークの信頼性と過去の基準値 | ✓ | — |
| 問題の記録と履歴調査 | ✓ | — |
| スペクトラム録画、Wi-Fi Calling Test | ✓ | — |

---

## プライバシーとデータ

WiFi LensはWi-FiスキャンデータをMac上で処理します。アカウント、クラウド同期、利用状況のテレメトリーは必要ありません。

- **Network Check：** 公開されている診断先に接続し、該当する場合は設定済みのプロキシを確認します。
- **Continuous Observation：** 初期状態ではオフです。観測データはMac上に保存され、スリープ中は収集を一時停止します。
- **ローカルMCP：** サーバーは`127.0.0.1`のみにバインドします。AIクライアントが外部サービスに接続する場合は、そのクライアントのデータ取り扱いを別途確認してください。
- **システム権限：** macOSでは、アプリがWi-FiのSSIDを読み取るために位置情報サービスの許可が必要です。WiFi LensはGPS位置情報を読み取りません。

詳しくは [プライバシーポリシー](https://wifi-lens.shiinalabs.com/ja/privacy/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

<a href="https://wifi-lens.shiinalabs.com/ja/?utm_source=github&amp;utm_medium=readme&amp;utm_campaign=github_readme">公式サイト</a>

## 連携と開発

<details>
<summary><strong>AI / MCP：連携と設定</strong></summary>

WiFi Lensには、任意で有効にできるローカルMCPサーバーがあります。有効にすると、互換性のあるAIツールからリアルタイムのWi-Fiスキャンデータを読み取れます。たとえば、周辺のチャネル使用状況やネットワークのセキュリティ情報を確認できます。

サーバーは`127.0.0.1`のみにバインドします。MCPクライアントの設定例：

```json
{
  "mcpServers": {
    "wifi-lens": {
      "url": "http://127.0.0.1:19840/"
    }
  }
}
```

Codexの設定：

```toml
[mcp_servers.wifi-lens]
url = "http://127.0.0.1:19840/"
```

詳しくは [AIワークフローガイド](https://wifi-lens.shiinalabs.com/ja/ai-mcp/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

</details>

<details>
<summary><strong>開発とコントリビュート</strong></summary>

```sh
git clone https://github.com/ShiinaLabs/wifi-lens
cd wifi-lens

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' build

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' \
  -skipPackageUpdates test -only-testing:WiFiLensTests -only-testing:WiFiLensCoreTests
```

アーキテクチャのドキュメントは[docs/](docs/)にあります。問題の報告、改善案、プルリクエストについては[コントリビューションガイド](.github/CONTRIBUTING.md)をご覧ください。

</details>

## コミュニティとライセンス

[Rabbit Hole](https://discord.gg/gH6sTCYaJ7)に参加して、WiFi Lensやその他のプロジェクトについて話しましょう。

**お問い合わせ：** [@WiFiLens](https://x.com/WiFiLens) · [contacts@shiinalabs.com](mailto:contacts@shiinalabs.com)

このプロジェクトは[tiny-wifi-analyzer](https://github.com/nolze/tiny-wifi-analyzer)からフォークされています。MACベンダーデータは[IEEE Registration Authority](https://standards.ieee.org/products-programs/regauth/)に由来します。詳しくは[第三者ライセンス表記](docs/THIRD-PARTY-NOTICES.md)をご覧ください。

Apache License 2.0 © 2020 nolze, 2026 ShiinaLabs — 詳細は [LICENSE](LICENSE).
