<p align="center"><img src="assets/readme-app-icon.webp" alt="Icône de WiFi Lens" width="120" height="120"></p>
<h1 align="center">WiFi Lens</h1>
<p align="center">
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases/latest"><img src="https://img.shields.io/github/v/release/ShiinaLabs/wifi-lens?label=Version&amp;logo=github&amp;color=2563eb" alt="Dernière version"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases"><img src="https://img.shields.io/github/downloads/ShiinaLabs/wifi-lens/WiFiLens.dmg?label=Downloads&amp;displayAssetName=false&amp;logo=github&amp;color=15803d" alt="Téléchargements sur GitHub"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/stargazers"><img src="https://img.shields.io/github/stars/ShiinaLabs/wifi-lens?label=Stars&amp;style=flat&amp;logo=github&amp;color=aa6c10" alt="Étoiles sur GitHub"></a>
  <img src="https://img.shields.io/badge/macOS-14.6%2B-2563eb?logo=apple" alt="Nécessite macOS 14.6 ou ultérieur">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/ShiinaLabs/wifi-lens?label=License&amp;logo=apache&amp;color=7c3aed" alt="Licence du dépôt"></a>
</p>

*Une application macOS native pour analyser le Wi-Fi, trouver des canaux moins encombrés et diagnostiquer les problèmes de connexion.*

#### Vos problèmes de Wi-Fi vont et viennent ? Pro peut les enregistrer pour que vous puissiez les examiner plus tard.

## Captures d’écran

Une vérification de la connexion en direct, des recommandations de canaux et deux façons de consulter les observations passées.

<p align="center">
  <a href="assets/readme-grid-network-check.webp"><img src="assets/readme-grid-network-check.webp" alt="Network Check : chemin de connexion du Mac à Internet" width="46%"></a>
  <a href="assets/readme-grid-problem-history.webp"><img src="assets/readme-grid-problem-history.webp" alt="Problem History : exemple de problème et éléments observés" width="46%"></a>
</p>

<p align="center">
  <a href="assets/readme-grid-channels.webp"><img src="assets/readme-grid-channels.webp" alt="Qualité des canaux : notes et recommandations" width="46%"></a>
  <a href="assets/readme-grid-baseline.webp"><img src="assets/readme-grid-baseline.webp" alt="Network Experience : comparaison avec les valeurs de référence historiques" width="46%"></a>
</p>

## Obtenir WiFi Lens

<p align="center"><a href="README.md">🇺🇸&nbsp;English</a> · <a href="README.de.md">🇩🇪&nbsp;Deutsch</a> · <a href="README.es-ES.md">🇪🇸&nbsp;Español</a> · <strong>🇫🇷&nbsp;Français</strong> · <a href="README.zh-Hans.md">🇨🇳&nbsp;简&#8288;体&#8288;中&#8288;文</a> · <a href="README.ja.md">🇯🇵&nbsp;日&#8288;本&#8288;語</a> · <a href="README.zh-Hant.md">🇭🇰&nbsp;繁&#8288;體&#8288;中&#8288;文</a></p>

**WiFi Lens** est gratuit et open source. Téléchargez-le depuis [GitHub Releases](https://github.com/ShiinaLabs/wifi-lens/releases/latest) ou installez-le avec Homebrew :

```sh
brew tap ShiinaLabs/apps
brew install --cask ShiinaLabs/apps/wifi-lens
```

**WiFi Lens Pro**, disponible en achat unique, ajoute l’observation continue et des outils pour examiner les problèmes passés.

<p align="center"><a href="https://apps.apple.com/app/apple-store/id6776590746?pt=128979395&amp;ct=github_readme&amp;mt=8"><img src="assets/appstore-badge-en.svg" alt="Obtenir WiFi Lens Pro sur le Mac App Store" width="190"></a></p>

Nécessite macOS 14.6 ou ultérieur, sur Apple Silicon ou Intel. L’analyse en 6 GHz nécessite du matériel Wi-Fi 6E ou Wi-Fi 7.

## Utiliser WiFi Lens

Commencez par **Network Check**. Si le problème est intermittent, activez l’observation continue dans Pro pour pouvoir l’examiner plus tard.

### 01 · Diagnostiquer maintenant

Utilisez **Network Check** pour examiner le chemin de connexion en trois étapes : **This Mac, LAN et Internet**. Consultez les vérifications de la passerelle, du DNS, de HTTP/HTTPS, d’IPv6 en option et du proxy configuré. Les résultats permettent de distinguer les problèmes confirmés des situations où les éléments disponibles sont insuffisants.

Si l’environnement sans fil peut être en cause, l’**analyse Wi-Fi** affiche les réseaux proches en 2,4 / 5 / 6 GHz, la puissance du signal, l’utilisation et l’encombrement des canaux, les détails de sécurité et des recommandations de canaux adaptées à la région.

Ces deux fonctions en direct sont également incluses dans l’édition open source gratuite. Pro les complète avec l’observation continue et l’enquête historique.

### 02 · Observer dans la durée

Certaines anomalies ne durent que quelques secondes. Plutôt que de relancer sans cesse un scanner, vous pouvez observer votre réseau lorsque nécessaire et conserver des relevés à consulter plus tard.

| Fonction | Ce qu’elle permet |
|---|---|
| **État dans la barre des menus** | Affiche la connexion actuelle, l’état de la passerelle, les changements récents et les tendances à court terme. |
| **Continuous Observation** | Peut continuer à recueillir les observations réseau prises en charge après la fermeture de l’app Pro. Désactivée par défaut ; la collecte est suspendue lorsque votre Mac est en veille. |
| **Spectrum → Recording** | Enregistre les variations du signal d’un AP sélectionné. Vous pouvez sauvegarder les enregistrements et les recharger pour les consulter ultérieurement. |

### 03 · Enquêter dans l’historique

Les fonctions historiques de Pro s’articulent autour de **Network Experience** et de **Problem History**. Vous pouvez suivre les éléments enregistrés au lieu d’essayer d’interpréter une série de graphiques sans lien entre eux.

**Fiabilité du réseau (Network Experience → Reliability)**

Choisissez un réseau et une période pour consulter une évaluation de la fiabilité fondée sur les éléments disponibles, notamment les problèmes détectés et leur date. Les périodes dont la couverture d’observation est insuffisante ne sont pas considérées comme la preuve que le réseau fonctionnait normalement.

**Référence historique (Network Experience → Baseline)**

Comparez les mesures de latence de passerelle enregistrées avec des références historiques compatibles. Vous obtenez ainsi des variations relatives étayées par des données ; un écart isolé ne suffit pas à prouver une panne du réseau.

**Enregistrements de problèmes (Problem History)**

Consultez les problèmes enregistrés, les éléments qui les étayent et les observations ultérieures. Lorsque les éléments le justifient, vous pouvez suivre une suggestion de vérification vers l’outil correspondant. Le lancement de cette vérification reste une action volontaire de l’utilisateur.

## D’autres outils utiles

En plus de ce flux de travail, WiFi Lens propose des tests d’itinérance, des cartes thermiques des canaux, AP Radar, l’analyse Bluetooth LE, l’export des graphiques et une intégration MCP locale.

WiFi Lens Pro inclut également **Wi-Fi Calling Test** pour les scénarios propres aux opérateurs, avec des profils prédéfinis ou des valeurs MCC/MNC personnalisées.

## Pro et open source


L’édition open source gratuite fournit l’analyse Wi-Fi en direct et le diagnostic réseau local. **WiFi Lens Pro** complète ces fonctions avec l’observation continue, l’analyse historique et l’enquête sur les problèmes.

| Fonction | Pro | Open source |
|---|:---:|:---:|
| Analyse Wi-Fi, qualité des canaux et recommandations | ✓ | ✓ |
| Network Check | ✓ | ✓ |
| Tests d’itinérance, AP Radar et cartes thermiques des canaux | ✓ | ✓ |
| MCP local et export des graphiques | ✓ | ✓ |
| État dans la barre des menus et observation continue | ✓ | — |
| Fiabilité du réseau et références historiques | ✓ | — |
| Enregistrements de problèmes et enquête historique | ✓ | — |
| Enregistrement du spectre et Wi-Fi Calling Test | ✓ | — |

---

## Confidentialité et données

WiFi Lens traite les données de scan Wi-Fi localement sur votre Mac. Aucun compte, aucune synchronisation cloud ni télémétrie d’utilisation ne sont nécessaires.

- **Network Check :** Se connecte à des destinations de diagnostic publiques et, le cas échéant, vérifie le proxy configuré.
- **Continuous Observation :** Désactivée par défaut. Les données d’observation restent sur votre Mac et la collecte s’interrompt pendant la veille.
- **MCP local :** Le serveur écoute uniquement sur `127.0.0.1`. Si votre client IA se connecte à un service externe, vérifiez séparément la façon dont ce client traite les données.
- **Autorisations système :** macOS exige l’autorisation des services de localisation pour que les apps puissent lire les SSID Wi-Fi. WiFi Lens ne lit pas votre position GPS.

Consultez la [politique de confidentialité complète](https://wifi-lens.shiinalabs.com/fr/privacy/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

<a href="https://wifi-lens.shiinalabs.com/fr/?utm_source=github&amp;utm_medium=readme&amp;utm_campaign=github_readme">Site officiel</a>

## Intégration et développement

<details>
<summary><strong>IA / MCP : intégration et configuration</strong></summary>

WiFi Lens fournit un serveur MCP local facultatif. Une fois activé, les outils d’IA compatibles peuvent lire les données de scan Wi-Fi en direct, par exemple l’utilisation des canaux proches et les informations de sécurité des réseaux.

Le serveur écoute uniquement sur `127.0.0.1`. Exemple de configuration d’un client MCP :

```json
{
  "mcpServers": {
    "wifi-lens": {
      "url": "http://127.0.0.1:19840/"
    }
  }
}
```

Configuration de Codex :

```toml
[mcp_servers.wifi-lens]
url = "http://127.0.0.1:19840/"
```

D’autres exemples sont disponibles dans le [guide des workflows IA](https://wifi-lens.shiinalabs.com/fr/ai-mcp/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

</details>

<details>
<summary><strong>Développement et contribution</strong></summary>

```sh
git clone https://github.com/ShiinaLabs/wifi-lens
cd wifi-lens

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' build

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' \
  -skipPackageUpdates test -only-testing:WiFiLensTests -only-testing:WiFiLensCoreTests
```

Consultez [docs/](docs/) pour la documentation de l’architecture et le [guide de contribution](.github/CONTRIBUTING.md) pour signaler des problèmes, proposer des améliorations et envoyer des pull requests.

</details>

## Communauté et licence

Rejoignez [Rabbit Hole](https://discord.gg/gH6sTCYaJ7) pour discuter de WiFi Lens et d’autres projets.

**Contact :** [@WiFiLens](https://x.com/WiFiLens) · [contacts@shiinalabs.com](mailto:contacts@shiinalabs.com)

Ce projet est un fork de [tiny-wifi-analyzer](https://github.com/nolze/tiny-wifi-analyzer). Les données des fabricants MAC proviennent de l’[IEEE Registration Authority](https://standards.ieee.org/products-programs/regauth/) ; consultez les [mentions relatives aux composants tiers](docs/THIRD-PARTY-NOTICES.md).

Apache License 2.0 © 2020 nolze, 2026 ShiinaLabs — voir [LICENSE](LICENSE).
