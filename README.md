<p align="center"><img src="assets/readme-app-icon.webp" alt="WiFi Lens app icon" width="120" height="120"></p>
<h1 align="center">WiFi Lens</h1>
<p align="center">
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases/latest"><img src="https://img.shields.io/github/v/release/ShiinaLabs/wifi-lens?label=Version&amp;logo=github&amp;color=2563eb" alt="Latest version"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases"><img src="https://img.shields.io/github/downloads/ShiinaLabs/wifi-lens/WiFiLens.dmg?label=Downloads&amp;displayAssetName=false&amp;logo=github&amp;color=15803d" alt="GitHub release downloads"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/stargazers"><img src="https://img.shields.io/github/stars/ShiinaLabs/wifi-lens?label=Stars&amp;style=flat&amp;logo=github&amp;color=aa6c10" alt="GitHub stars"></a>
  <img src="https://img.shields.io/badge/macOS-14.6%2B-2563eb?logo=apple" alt="Requires macOS 14.6 or later">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/ShiinaLabs/wifi-lens?label=License&amp;logo=apache&amp;color=7c3aed" alt="Repository license"></a>
</p>

*A macOS Wi-Fi analyzer to find clearer channels and troubleshoot unreliable connections.*

#### Wi-Fi problems that come and go? Pro can keep a record for later.

## Screenshots

A live connection check, channel recommendations, and two ways to review past observations.

<p align="center">
  <a href="assets/readme-grid-network-check.webp"><img src="assets/readme-grid-network-check.webp" alt="Network Check window showing the connection path from This Mac to the internet" width="46%"></a>
  <a href="assets/readme-grid-problem-history.webp"><img src="assets/readme-grid-problem-history.webp" alt="Problem History window with a selected example problem and its evidence" width="46%"></a>
</p>

<p align="center">
  <a href="assets/readme-grid-channels.webp"><img src="assets/readme-grid-channels.webp" alt="Channel quality window showing scores and recommendations" width="46%"></a>
  <a href="assets/readme-grid-baseline.webp"><img src="assets/readme-grid-baseline.webp" alt="Network Experience window with historical baseline comparisons" width="46%"></a>
</p>

## Get WiFi Lens

<p align="center"><strong>🇺🇸&nbsp;English</strong> · <a href="README.de.md">🇩🇪&nbsp;Deutsch</a> · <a href="README.es-ES.md">🇪🇸&nbsp;Español</a> · <a href="README.fr.md">🇫🇷&nbsp;Français</a> · <a href="README.zh-Hans.md">🇨🇳&nbsp;简&#8288;体&#8288;中&#8288;文</a> · <a href="README.ja.md">🇯🇵&nbsp;日&#8288;本&#8288;語</a> · <a href="README.zh-Hant.md">🇭🇰&nbsp;繁&#8288;體&#8288;中&#8288;文</a></p>

**WiFi Lens** is free and open source. Download it from [GitHub Releases](https://github.com/ShiinaLabs/wifi-lens/releases/latest) or install it with Homebrew:

```sh
brew tap ShiinaLabs/apps
brew install --cask ShiinaLabs/apps/wifi-lens
```

**WiFi Lens Pro** is a one-time purchase that adds continuous observation and tools for investigating past issues.

<p align="center"><a href="https://apps.apple.com/app/apple-store/id6776590746?pt=128979395&amp;ct=github_readme&amp;mt=8"><img src="assets/appstore-badge-en.svg" alt="Download on the Mac App Store" width="190"></a></p>

Requires macOS 14.6 or later on Apple Silicon or Intel. 6 GHz scanning requires Wi-Fi 6E or Wi-Fi 7 hardware.

## How to use WiFi Lens

Start with **Network Check**. If the issue comes and goes, turn on **Continuous Observation** in Pro to keep a record for later.

### 01 · Troubleshoot now

Inspect the connection path in three stages: **This Mac, LAN, and Internet**. Review gateway, DNS, HTTP/HTTPS, optional IPv6, and proxy-related checks. The results help distinguish confirmed problems from cases where there isn't enough evidence.

When the wireless environment may be involved, **Wi-Fi analysis** shows nearby 2.4 / 5 / 6 GHz networks, signal strength, channel use and congestion, security details, and region-aware channel recommendations.

Both live capabilities are also included in the free open-source edition. Pro builds on them with continuous observation and historical investigation.

### 02 · Keep observing

Some issues last only a few seconds. Instead of repeatedly opening a scanner, keep observing your network when needed and retain records you can review later.

| Capability | What it does |
|---|---|
| **Menu bar status** | Shows your current connection, gateway status, recent changes, and short-term trends. |
| **Continuous Observation** | Optionally collects supported network observations after the Pro app closes. It is off by default and pauses when your Mac sleeps. |
| **Spectrum → Recording** | Records signal changes for a selected AP. You can save and reload recordings for later review. |

### 03 · Investigate history

Pro's historical capabilities center on **Network Experience** and **Problem History**. You can follow the recorded evidence instead of trying to interpret a collection of disconnected charts.

**Network reliability (Network Experience → Reliability)**

Choose a network and time range to review a reliability assessment based on available evidence, including detected problems and when they occurred. Periods with insufficient observation coverage are not treated as proof that the network was healthy.

**Historical baseline (Network Experience → Baseline)**

Compare saved gateway-latency measurements with compatible historical baselines. This shows evidence-based relative changes; a single deviation alone does not establish that the network has failed.

**Problem records (Problem History)**

Review saved problem records, supporting evidence, and subsequent observations. When a finding supports it, you can follow a suggested next check into the relevant tool. Running that check remains a deliberate user action.

## More useful tools

Beyond this workflow, WiFi Lens also offers roaming tests, channel heatmaps, AP Radar, Bluetooth LE scanning, chart export, and local MCP integration.

WiFi Lens Pro also includes **Wi-Fi Calling Test** for carrier-specific scenarios, with carrier presets or custom MCC/MNC values.

## Pro vs. open source

The free open-source edition provides live Wi-Fi analysis and local network diagnostics. **WiFi Lens Pro** builds on those capabilities with continuous observation, historical analysis, and problem investigation.

| Feature | Pro | Open source |
|---|:---:|:---:|
| Wi-Fi analysis, channel quality, and recommendations | ✓ | ✓ |
| Network Check | ✓ | ✓ |
| Roaming tests, AP Radar, and channel heatmaps | ✓ | ✓ |
| Local MCP and chart export | ✓ | ✓ |
| Menu bar status and continuous observation | ✓ | — |
| Network reliability and historical baselines | ✓ | — |
| Problem records and historical investigation | ✓ | — |
| Spectrum recording and Wi-Fi Calling Test | ✓ | — |

---

## Privacy & data

WiFi Lens processes Wi-Fi scan data on your Mac. No account, cloud sync, or usage telemetry is required.

- **Network Check:** Connects to public diagnostic endpoints and, where applicable, checks your configured proxy.
- **Continuous Observation:** Off by default. Observation data stays on your Mac, and collection pauses while your Mac sleeps.
- **Local MCP:** The server binds only to `127.0.0.1`. If your AI client connects to an external service, review that client's data-handling practices separately.
- **System permissions:** macOS requires Location Services permission for apps to read Wi-Fi SSIDs. WiFi Lens does not read your GPS location.

Visit the [official website](https://wifi-lens.shiinalabs.com/?utm_source=github&utm_medium=readme&utm_campaign=github_readme) or see the [full privacy policy](https://wifi-lens.shiinalabs.com/privacy/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

## Integration & development

<details>
<summary><strong>AI / MCP: integration and configuration</strong></summary>

WiFi Lens provides an optional local MCP server. Once enabled, compatible AI tools can read live Wi-Fi scan data, such as nearby channel use and network security information.

The server binds only to `127.0.0.1`. Example MCP client configuration:

```json
{
  "mcpServers": {
    "wifi-lens": {
      "url": "http://127.0.0.1:19840/"
    }
  }
}
```

Codex configuration:

```toml
[mcp_servers.wifi-lens]
url = "http://127.0.0.1:19840/"
```

More examples are available in the [AI workflows guide](https://wifi-lens.shiinalabs.com/ai-mcp/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

</details>

<details>
<summary><strong>Development and contributing</strong></summary>

```sh
git clone https://github.com/ShiinaLabs/wifi-lens
cd wifi-lens

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' build

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' \
  -skipPackageUpdates test -only-testing:WiFiLensTests -only-testing:WiFiLensCoreTests
```

See [docs/](docs/) for architecture documentation and the [contributing guide](.github/CONTRIBUTING.md) for how to report issues, suggest improvements, and submit pull requests.

</details>

## Community & license

Join [Rabbit Hole](https://discord.gg/gH6sTCYaJ7) to discuss WiFi Lens and other projects.

**Contact:** [@WiFiLens](https://x.com/WiFiLens) · [contacts@shiinalabs.com](mailto:contacts@shiinalabs.com)

This project is forked from [tiny-wifi-analyzer](https://github.com/nolze/tiny-wifi-analyzer). MAC vendor data comes from the [IEEE Registration Authority](https://standards.ieee.org/products-programs/regauth/); see [third-party notices](docs/THIRD-PARTY-NOTICES.md).

Apache License 2.0 © 2020 nolze, 2026 ShiinaLabs — see [LICENSE](LICENSE).
