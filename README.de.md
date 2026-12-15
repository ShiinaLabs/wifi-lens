<p align="center"><img src="assets/readme-app-icon.webp" alt="WiFi Lens App-Symbol" width="120" height="120"></p>
<h1 align="center">WiFi Lens</h1>
<p align="center">
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases/latest"><img src="https://img.shields.io/github/v/release/ShiinaLabs/wifi-lens?label=Version&amp;logo=github&amp;color=2563eb" alt="Neueste Version"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases"><img src="https://img.shields.io/github/downloads/ShiinaLabs/wifi-lens/WiFiLens.dmg?label=Downloads&amp;displayAssetName=false&amp;logo=github&amp;color=15803d" alt="GitHub-Downloads"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/stargazers"><img src="https://img.shields.io/github/stars/ShiinaLabs/wifi-lens?label=Stars&amp;style=flat&amp;logo=github&amp;color=aa6c10" alt="GitHub-Sterne"></a>
  <img src="https://img.shields.io/badge/macOS-14.6%2B-2563eb?logo=apple" alt="Erfordert macOS 14.6 oder neuer">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/ShiinaLabs/wifi-lens?label=License&amp;logo=apache&amp;color=7c3aed" alt="Repository-Lizenz"></a>
</p>

*Eine native macOS-App für WLAN-Analyse und Netzwerkdiagnose: Finde weniger ausgelastete Kanäle und untersuche Verbindungsprobleme.*

#### WLAN-Probleme, die kommen und gehen? Pro kann sie für die spätere Untersuchung aufzeichnen.

## Screenshots

WLAN-Verbindung live prüfen, freie Kanäle finden und frühere Beobachtungen auf zwei Arten auswerten.

<p align="center">
  <a href="assets/readme-grid-network-check.webp"><img src="assets/readme-grid-network-check.webp" alt="Network Check: Verbindungspfad vom Mac zum Internet" width="46%"></a>
  <a href="assets/readme-grid-problem-history.webp"><img src="assets/readme-grid-problem-history.webp" alt="Problem History: Beispielproblem mit Belegen" width="46%"></a>
</p>

<p align="center">
  <a href="assets/readme-grid-channels.webp"><img src="assets/readme-grid-channels.webp" alt="Kanalqualität: Bewertungen und Kanalempfehlungen" width="46%"></a>
  <a href="assets/readme-grid-baseline.webp"><img src="assets/readme-grid-baseline.webp" alt="Network Experience: Vergleich mit historischen Basiswerten" width="46%"></a>
</p>

## WiFi Lens erhalten

<p align="center"><a href="README.md">🇺🇸&nbsp;English</a> · <strong>🇩🇪&nbsp;Deutsch</strong> · <a href="README.es-ES.md">🇪🇸&nbsp;Español</a> · <a href="README.fr.md">🇫🇷&nbsp;Français</a> · <a href="README.zh-Hans.md">🇨🇳&nbsp;简&#8288;体&#8288;中&#8288;文</a> · <a href="README.ja.md">🇯🇵&nbsp;日&#8288;本&#8288;語</a> · <a href="README.zh-Hant.md">🇭🇰&nbsp;繁&#8288;體&#8288;中&#8288;文</a></p>

**WiFi Lens** ist kostenlos und quelloffen. Lade es über [GitHub Releases](https://github.com/ShiinaLabs/wifi-lens/releases/latest) herunter oder installiere es mit Homebrew:

```sh
brew tap ShiinaLabs/apps
brew install --cask ShiinaLabs/apps/wifi-lens
```

**WiFi Lens Pro** ist ein Einmalkauf und ergänzt kontinuierliche Beobachtung sowie Werkzeuge zur Untersuchung früherer Probleme.

<p align="center"><a href="https://apps.apple.com/app/apple-store/id6776590746?pt=128979395&amp;ct=github_readme&amp;mt=8"><img src="assets/appstore-badge-en.svg" alt="WiFi Lens Pro im Mac App Store laden" width="190"></a></p>

Erfordert macOS 14.6 oder neuer auf Apple Silicon oder Intel. Für 6-GHz-Scans ist WLAN-Hardware mit Wi-Fi 6E oder Wi-Fi 7 erforderlich.

## WiFi Lens verwenden

Beginne mit **Network Check**. Tritt das Problem nur gelegentlich auf, aktiviere die kontinuierliche Beobachtung in Pro, um es später nachvollziehen zu können.

### 01 · Jetzt prüfen

Mit **Network Check** prüfst du den Verbindungspfad in drei Stufen: **This Mac, LAN und Internet**. Die Ergebnisse umfassen Gateway, DNS, HTTP/HTTPS, optional IPv6 und den konfigurierten Proxy. So kannst du bestätigte Fehler von Fällen unterscheiden, in denen nicht genügend Belege vorliegen.

Wenn die Funkumgebung eine Rolle spielen könnte, zeigt die **WLAN-Analyse** Netzwerke in der Nähe auf 2,4 / 5 / 6 GHz, Signalstärke, Kanalnutzung und Auslastung, Sicherheitsdetails sowie regionsabhängige Kanalempfehlungen.

Beide Live-Funktionen sind auch in der kostenlosen Open-Source-Edition enthalten. Pro ergänzt sie um kontinuierliche Beobachtung und historische Untersuchungen.

### 02 · Weiter beobachten

Manche Störungen dauern nur wenige Sekunden. Statt immer wieder einen Scanner zu öffnen, kannst du dein Netzwerk bei Bedarf beobachten und die Ergebnisse später nachvollziehen.

| Funktion | Was sie ermöglicht |
|---|---|
| **Menüleistenstatus** | Zeigt die aktuelle Verbindung, den Gateway-Status, jüngste Änderungen und kurzfristige Trends. |
| **Continuous Observation** | Erfasst optional unterstützte Netzwerkbeobachtungen weiter, nachdem die Pro-App geschlossen wurde. Standardmäßig deaktiviert; während des Ruhezustands deines Mac pausiert die Erfassung. |
| **Spectrum → Recording** | Zeichnet Signaländerungen eines ausgewählten AP auf. Aufzeichnungen lassen sich speichern und später erneut laden. |

### 03 · Verlauf untersuchen

Die historischen Funktionen von Pro konzentrieren sich auf **Network Experience** und **Problem History**. Du kannst den aufgezeichneten Hinweisen folgen, statt voneinander getrennte Diagramme selbst interpretieren zu müssen.

**Netzwerkzuverlässigkeit (Network Experience → Reliability)**

Wähle ein Netzwerk und einen Zeitraum aus, um die Zuverlässigkeit anhand der verfügbaren Belege zu bewerten. Dazu gehören erkannte Probleme und deren Zeitpunkt. Zeiträume mit unzureichender Beobachtungsabdeckung gelten nicht als Beweis für ein fehlerfreies Netzwerk.

**Historische Basiswerte (Network Experience → Baseline)**

Vergleiche gespeicherte Gateway-Latenzmessungen mit kompatiblen historischen Basiswerten. So erkennst du belegte relative Veränderungen; eine einzelne Abweichung beweist für sich genommen keinen Netzwerkausfall.

**Problemaufzeichnungen (Problem History)**

Sieh dir gespeicherte Problemaufzeichnungen, zugehörige Belege und spätere Beobachtungen an. Wenn ein Befund es rechtfertigt, kannst du einer vorgeschlagenen nächsten Prüfung zum passenden Werkzeug folgen. Die Prüfung selbst wird weiterhin bewusst vom Nutzer gestartet.

## Weitere nützliche Werkzeuge

Zusätzlich zu diesem Arbeitsablauf bietet WiFi Lens Roaming-Tests, Kanal-Heatmaps, AP Radar, Bluetooth-LE-Scans, Diagrammexport und lokale MCP-Integration.

WiFi Lens Pro enthält außerdem **Wi-Fi Calling Test** für betreiberspezifische Szenarien – mit Betreiberprofilen oder frei konfigurierbaren MCC/MNC-Werten.

## Pro und Open Source


Die kostenlose Open-Source-Edition bietet Live-WLAN-Analyse und lokale Netzwerkdiagnose. **WiFi Lens Pro** erweitert diese Funktionen um kontinuierliche Beobachtung, historische Analyse und die Untersuchung von Problemen.

| Funktion | Pro | Open Source |
|---|:---:|:---:|
| WLAN-Analyse, Kanalqualität und Empfehlungen | ✓ | ✓ |
| Network Check | ✓ | ✓ |
| Roaming-Tests, AP Radar und Kanal-Heatmaps | ✓ | ✓ |
| Lokales MCP und Diagrammexport | ✓ | ✓ |
| Menüleistenstatus und kontinuierliche Beobachtung | ✓ | — |
| Netzwerkzuverlässigkeit und historische Basiswerte | ✓ | — |
| Problemaufzeichnungen und historische Untersuchung | ✓ | — |
| Spektrumaufzeichnung und Wi-Fi Calling Test | ✓ | — |

---

## Datenschutz und Daten

WiFi Lens verarbeitet WLAN-Scandaten lokal auf deinem Mac. Ein Konto, Cloud-Synchronisierung oder Nutzungs-Telemetrie sind nicht erforderlich.

- **Network Check:** Verbindet sich mit öffentlichen Diagnosezielen und prüft, sofern zutreffend, den konfigurierten Proxy.
- **Continuous Observation:** Standardmäßig deaktiviert. Beobachtungsdaten bleiben auf deinem Mac; während des Ruhezustands pausiert die Erfassung.
- **Lokales MCP:** Der Server ist ausschließlich an `127.0.0.1` gebunden. Wenn dein KI-Client einen externen Dienst nutzt, prüfe dessen Datenverarbeitung separat.
- **Systemberechtigungen:** macOS verlangt die Berechtigung für Ortungsdienste, damit Apps WLAN-SSIDs lesen können. WiFi Lens liest keine GPS-Position aus.

Weitere Informationen findest du in der [vollständigen Datenschutzerklärung](https://wifi-lens.shiinalabs.com/de/privacy/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

<a href="https://wifi-lens.shiinalabs.com/de/?utm_source=github&amp;utm_medium=readme&amp;utm_campaign=github_readme">Offizielle Website</a>

## Integration und Entwicklung

<details>
<summary><strong>KI / MCP: Integration und Konfiguration</strong></summary>

WiFi Lens bietet einen optionalen lokalen MCP-Server. Nach der Aktivierung können kompatible KI-Tools Live-WLAN-Scandaten lesen, etwa zur Kanalbelegung in der Nähe und zu Netzwerksicherheitsinformationen.

Der Server ist ausschließlich an `127.0.0.1` gebunden. Beispielkonfiguration für einen MCP-Client:

```json
{
  "mcpServers": {
    "wifi-lens": {
      "url": "http://127.0.0.1:19840/"
    }
  }
}
```

Codex-Konfiguration:

```toml
[mcp_servers.wifi-lens]
url = "http://127.0.0.1:19840/"
```

Weitere Beispiele findest du im [Leitfaden zu KI-Workflows](https://wifi-lens.shiinalabs.com/de/ai-mcp/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

</details>

<details>
<summary><strong>Entwicklung und Mitwirken</strong></summary>

```sh
git clone https://github.com/ShiinaLabs/wifi-lens
cd wifi-lens

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' build

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' \
  -skipPackageUpdates test -only-testing:WiFiLensTests -only-testing:WiFiLensCoreTests
```

Die Architektur ist unter [docs/](docs/) dokumentiert. In der [Mitwirkungsanleitung](.github/CONTRIBUTING.md) findest du Hinweise zum Melden von Fehlern, Vorschlagen von Verbesserungen und Einreichen von Pull Requests.

</details>

## Community und Lizenz

Tritt [Rabbit Hole](https://discord.gg/gH6sTCYaJ7) bei, um über WiFi Lens und andere Projekte zu sprechen.

**Kontakt:** [@WiFiLens](https://x.com/WiFiLens) · [contacts@shiinalabs.com](mailto:contacts@shiinalabs.com)

Dieses Projekt ist ein Fork von [tiny-wifi-analyzer](https://github.com/nolze/tiny-wifi-analyzer). Die MAC-Herstellerdaten stammen von der [IEEE Registration Authority](https://standards.ieee.org/products-programs/regauth/); siehe [Hinweise zu Drittanbieterkomponenten](docs/THIRD-PARTY-NOTICES.md).

Apache License 2.0 © 2020 nolze, 2026 ShiinaLabs — siehe [LICENSE](LICENSE).
