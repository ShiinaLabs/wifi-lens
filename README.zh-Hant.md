<p align="center"><img src="assets/readme-app-icon.webp" alt="WiFi Lens 應用程式圖示" width="120" height="120"></p>
<h1 align="center">WiFi Lens</h1>
<p align="center">
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases/latest"><img src="https://img.shields.io/github/v/release/ShiinaLabs/wifi-lens?label=Version&amp;logo=github&amp;color=2563eb" alt="最新版本"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases"><img src="https://img.shields.io/github/downloads/ShiinaLabs/wifi-lens/WiFiLens.dmg?label=Downloads&amp;displayAssetName=false&amp;logo=github&amp;color=15803d" alt="GitHub 下載次數"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/stargazers"><img src="https://img.shields.io/github/stars/ShiinaLabs/wifi-lens?label=Stars&amp;style=flat&amp;logo=github&amp;color=aa6c10" alt="GitHub 星號數"></a>
  <img src="https://img.shields.io/badge/macOS-14.6%2B-2563eb?logo=apple" alt="需要 macOS 14.6 或更新版本">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/ShiinaLabs/wifi-lens?label=License&amp;logo=apache&amp;color=7c3aed" alt="儲存庫授權"></a>
</p>

*適用於 macOS 的原生 Wi-Fi 分析工具，幫你找出較不壅塞的頻道，排查連線問題。*

#### Wi-Fi 時好時壞？Pro 可以保留記錄，方便事後回顧。

## 介面截圖

即時檢查連線、查看頻道建議，以及用兩種方式回顧觀測記錄。

<p align="center">
  <a href="assets/readme-grid-network-check.webp"><img src="assets/readme-grid-network-check.webp" alt="網路自檢：從本機到網際網路的連線路徑" width="46%"></a>
  <a href="assets/readme-grid-problem-history.webp"><img src="assets/readme-grid-problem-history.webp" alt="問題記錄：一筆範例問題與相關證據" width="46%"></a>
</p>

<p align="center">
  <a href="assets/readme-grid-channels.webp"><img src="assets/readme-grid-channels.webp" alt="頻道品質：評分與頻道建議" width="46%"></a>
  <a href="assets/readme-grid-baseline.webp"><img src="assets/readme-grid-baseline.webp" alt="網路體驗：歷史基準比較" width="46%"></a>
</p>

## 取得 WiFi Lens

<p align="center"><a href="README.md">🇺🇸&nbsp;English</a> · <a href="README.de.md">🇩🇪&nbsp;Deutsch</a> · <a href="README.es-ES.md">🇪🇸&nbsp;Español</a> · <a href="README.fr.md">🇫🇷&nbsp;Français</a> · <a href="README.zh-Hans.md">🇨🇳&nbsp;简&#8288;体&#8288;中&#8288;文</a> · <a href="README.ja.md">🇯🇵&nbsp;日&#8288;本&#8288;語</a> · <strong>🇭🇰&nbsp;繁&#8288;體&#8288;中&#8288;文</strong></p>

**WiFi Lens** 免費且開放原始碼，可從 [GitHub Releases](https://github.com/ShiinaLabs/wifi-lens/releases/latest) 下載，也可透過 Homebrew 安裝：

```sh
brew tap ShiinaLabs/apps
brew install --cask ShiinaLabs/apps/wifi-lens
```

**WiFi Lens Pro** 採一次性購買，在開放原始碼版本的基礎上新增持續觀測與歷史調查工具。

<p align="center"><a href="https://apps.apple.com/app/apple-store/id6776590746?pt=128979395&amp;ct=github_readme&amp;mt=8"><img src="assets/appstore-badge-en.svg" alt="在 Mac App Store 取得 WiFi Lens Pro" width="190"></a></p>

支援搭載 Apple Silicon 或 Intel 的 Mac，需使用 macOS 14.6 或更新版本。掃描 6 GHz 需使用 Wi-Fi 6E 或 Wi-Fi 7 硬體。

## 如何使用 WiFi Lens

先用 **網路自檢（Network Check）** 檢查連線。如果問題時好時壞，可以先開啟 Pro 的持續觀測，方便事後回顧記錄。

### 01 · 即時排查

使用 **Network Check**，分別檢查 **This Mac、LAN、Internet** 三個階段的連線路徑。你可以查看閘道、DNS、HTTP/HTTPS、選用的 IPv6，以及已設定的代理伺服器檢查結果，區分已確認的問題與證據不足的情況。

如果問題可能與無線環境有關，**Wi-Fi 分析**會顯示附近 2.4 / 5 / 6 GHz 網路、訊號強度、頻道使用與壅塞情況、安全性資訊，以及依地區提供的頻道建議。

這兩項即時功能也包含在免費開源版中。Pro 在此基礎上提供持續觀測與歷史調查工作流程。

### 02 · 持續觀測

有些異常只會持續幾秒。與其不斷開啟掃描器，不如在需要時持續觀測網路，並保留日後可以回顧的紀錄。

| 功能 | 可以做什麼 |
|---|---|
| **選單列狀態** | 查看目前連線、閘道狀態、近期變化與短期趨勢。 |
| **Continuous Observation** | 可選擇在 Pro App 關閉後繼續收集受支援的網路觀測結果。預設關閉；Mac 進入睡眠時會暫停。 |
| **Spectrum → Recording** | 錄製選定 AP 的訊號變化，之後可以儲存並重新載入紀錄以供檢視。 |

### 03 · 歷史調查

Pro 的歷史功能以 **Network Experience** 和 **Problem History** 為核心，讓你沿著已記錄的證據繼續調查，而不必自行解讀一堆彼此無關的圖表。

**網路可靠性（Network Experience → Reliability）**

選擇網路與時間範圍，查看根據現有證據形成的可靠性評估，包括偵測到的問題及其發生時間。觀測涵蓋不足的時段，不會被當成網路正常的證明。

**歷史基準（Network Experience → Baseline）**

將已儲存的閘道延遲測量值與相容的歷史基準比較。這能呈現有證據支持的相對變化；單次偏差本身並不足以證明網路故障。

**問題紀錄（Problem History）**

查看已儲存的問題紀錄、佐證資料與後續觀測結果。當發現有足夠證據支持時，可以依照建議進入相應工具執行下一步檢查；檢查仍由使用者主動執行。

## 更多實用工具

除了上述工作流程，WiFi Lens 也提供漫遊測試、頻道熱圖、AP Radar、Bluetooth LE 掃描、圖表匯出與本機 MCP 整合。

WiFi Lens Pro 另提供適用於電信業者情境的 **Wi-Fi Calling Test**，支援業者預設值或自訂 MCC/MNC。

## Pro 與開源版


免費開源版提供即時 Wi-Fi 分析與本機網路診斷。**WiFi Lens Pro** 則在此基礎上增加持續觀測、歷史分析與問題調查能力。

| 功能 | Pro | 開源版 |
|---|:---:|:---:|
| Wi-Fi 分析、頻道品質與建議 | ✓ | ✓ |
| Network Check | ✓ | ✓ |
| 漫遊測試、AP Radar、頻道熱圖 | ✓ | ✓ |
| 本機 MCP、圖表匯出 | ✓ | ✓ |
| 選單列狀態與持續觀測 | ✓ | — |
| 網路可靠性與歷史基準 | ✓ | — |
| 問題紀錄與歷史調查 | ✓ | — |
| 頻譜錄製、Wi-Fi Calling Test | ✓ | — |

---

## 隱私與資料

WiFi Lens 在 Mac 本機處理 Wi-Fi 掃描資料，不需要帳號、不使用雲端同步，也不收集使用遙測資料。

- **Network Check：** 會連線至公開的診斷目標，並在適用時檢查已設定的代理伺服器。
- **Continuous Observation：** 預設關閉。觀測資料保存在 Mac 本機，Mac 進入睡眠時會暫停收集。
- **本機 MCP：** 伺服器僅繫結至 `127.0.0.1`。如果 AI 用戶端連線至外部服務，請另外確認該用戶端的資料處理方式。
- **系統權限：** macOS 要求 App 取得定位服務權限才能讀取 Wi-Fi SSID；WiFi Lens 不會讀取 GPS 位置。

詳見 [完整隱私權政策](https://wifi-lens.shiinalabs.com/zh-Hans/privacy/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

<a href="https://wifi-lens.shiinalabs.com/zh-Hans/?utm_source=github&amp;utm_medium=readme&amp;utm_campaign=github_readme">官方網站</a>

## 整合與開發

<details>
<summary><strong>AI / MCP：整合與設定</strong></summary>

WiFi Lens 提供可選用的本機 MCP 伺服器。啟用後，相容的 AI 工具可以讀取即時 Wi-Fi 掃描資料，例如附近的頻道使用情況與網路安全資訊。

伺服器僅繫結至 `127.0.0.1`。MCP 用戶端設定範例：

```json
{
  "mcpServers": {
    "wifi-lens": {
      "url": "http://127.0.0.1:19840/"
    }
  }
}
```

Codex 設定：

```toml
[mcp_servers.wifi-lens]
url = "http://127.0.0.1:19840/"
```

更多範例請參閱 [AI 工作流程指南](https://wifi-lens.shiinalabs.com/zh-Hans/ai-mcp/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

</details>

<details>
<summary><strong>開發與貢獻</strong></summary>

```sh
git clone https://github.com/ShiinaLabs/wifi-lens
cd wifi-lens

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' build

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' \
  -skipPackageUpdates test -only-testing:WiFiLensTests -only-testing:WiFiLensCoreTests
```

架構文件位於 [docs/](docs/)。歡迎參閱[貢獻指南](.github/CONTRIBUTING.md)，回報問題、提出改進建議或提交 PR。

</details>

## 社群與授權

加入 [Rabbit Hole](https://discord.gg/gH6sTCYaJ7)，與大家討論 WiFi Lens 和其他專案。

**聯絡方式：** [@WiFiLens](https://x.com/WiFiLens) · [contacts@shiinalabs.com](mailto:contacts@shiinalabs.com)

本專案 Fork 自 [tiny-wifi-analyzer](https://github.com/nolze/tiny-wifi-analyzer)。MAC 廠商資料來自 [IEEE Registration Authority](https://standards.ieee.org/products-programs/regauth/)，詳見[第三方聲明](docs/THIRD-PARTY-NOTICES.md)。

Apache License 2.0 © 2020 nolze, 2026 ShiinaLabs — 詳見 [LICENSE](LICENSE).
