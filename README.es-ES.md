<p align="center"><img src="assets/readme-app-icon.webp" alt="Icono de WiFi Lens" width="120" height="120"></p>
<h1 align="center">WiFi Lens</h1>
<p align="center">
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases/latest"><img src="https://img.shields.io/github/v/release/ShiinaLabs/wifi-lens?label=Version&amp;logo=github&amp;color=2563eb" alt="Última versión"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/releases"><img src="https://img.shields.io/github/downloads/ShiinaLabs/wifi-lens/WiFiLens.dmg?label=Downloads&amp;displayAssetName=false&amp;logo=github&amp;color=15803d" alt="Descargas de GitHub"></a>
  <a href="https://github.com/ShiinaLabs/wifi-lens/stargazers"><img src="https://img.shields.io/github/stars/ShiinaLabs/wifi-lens?label=Stars&amp;style=flat&amp;logo=github&amp;color=aa6c10" alt="Estrellas de GitHub"></a>
  <img src="https://img.shields.io/badge/macOS-14.6%2B-2563eb?logo=apple" alt="Requiere macOS 14.6 o posterior">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/ShiinaLabs/wifi-lens?label=License&amp;logo=apache&amp;color=7c3aed" alt="Licencia del repositorio"></a>
</p>

*Una app nativa de macOS para analizar redes Wi-Fi, encontrar canales menos saturados y diagnosticar problemas de conexión.*

#### ¿Problemas de Wi-Fi que van y vienen? Pro puede registrarlos para que los revises más tarde.

## Capturas de pantalla

Una comprobación de conexión en directo, recomendaciones de canales y dos formas de revisar observaciones anteriores.

<p align="center">
  <a href="assets/readme-grid-network-check.webp"><img src="assets/readme-grid-network-check.webp" alt="Network Check: ruta de conexión desde el Mac hasta Internet" width="46%"></a>
  <a href="assets/readme-grid-problem-history.webp"><img src="assets/readme-grid-problem-history.webp" alt="Problem History: ejemplo de un problema con sus evidencias" width="46%"></a>
</p>

<p align="center">
  <a href="assets/readme-grid-channels.webp"><img src="assets/readme-grid-channels.webp" alt="Calidad de canales: puntuaciones y recomendaciones" width="46%"></a>
  <a href="assets/readme-grid-baseline.webp"><img src="assets/readme-grid-baseline.webp" alt="Network Experience: comparación con valores de referencia históricos" width="46%"></a>
</p>

## Obtener WiFi Lens

<p align="center"><a href="README.md">🇺🇸&nbsp;English</a> · <a href="README.de.md">🇩🇪&nbsp;Deutsch</a> · <strong>🇪🇸&nbsp;Español</strong> · <a href="README.fr.md">🇫🇷&nbsp;Français</a> · <a href="README.zh-Hans.md">🇨🇳&nbsp;简&#8288;体&#8288;中&#8288;文</a> · <a href="README.ja.md">🇯🇵&nbsp;日&#8288;本&#8288;語</a> · <a href="README.zh-Hant.md">🇭🇰&nbsp;繁&#8288;體&#8288;中&#8288;文</a></p>

**WiFi Lens** es gratuito y de código abierto. Descárgalo desde [GitHub Releases](https://github.com/ShiinaLabs/wifi-lens/releases/latest) o instálalo con Homebrew:

```sh
brew tap ShiinaLabs/apps
brew install --cask ShiinaLabs/apps/wifi-lens
```

**WiFi Lens Pro** es de pago único y añade observación continua y herramientas para investigar problemas anteriores.

<p align="center"><a href="https://apps.apple.com/app/apple-store/id6776590746?pt=128979395&amp;ct=github_readme&amp;mt=8"><img src="assets/appstore-badge-en.svg" alt="Obtener WiFi Lens Pro en el Mac App Store" width="190"></a></p>

Requiere macOS 14.6 o posterior en Apple Silicon o Intel. El análisis de 6 GHz requiere hardware Wi-Fi 6E o Wi-Fi 7.

## Cómo usar WiFi Lens

Empieza con **Network Check**. Si el problema aparece y desaparece, activa la observación continua en Pro para poder revisarlo más tarde.

### 01 · Diagnosticar ahora

Usa **Network Check** para revisar la ruta de conexión en tres etapas: **This Mac, LAN e Internet**. Consulta las comprobaciones del gateway, DNS, HTTP/HTTPS, IPv6 opcional y el proxy configurado. Los resultados ayudan a distinguir los fallos confirmados de los casos en los que no hay evidencias suficientes.

Si el entorno inalámbrico puede estar implicado, el **análisis Wi-Fi** muestra las redes cercanas de 2,4 / 5 / 6 GHz, la intensidad de señal, el uso y la congestión de los canales, los detalles de seguridad y recomendaciones de canales adaptadas a la región.

Estas dos capacidades en directo también están incluidas en la edición gratuita de código abierto. Pro las amplía con observación continua e investigación histórica.

### 02 · Mantener la observación

Algunas incidencias solo duran unos segundos. En lugar de abrir un analizador una y otra vez, puedes observar tu red cuando lo necesites y conservar registros para revisarlos más tarde.

| Capacidad | Qué permite hacer |
|---|---|
| **Estado en la barra de menús** | Muestra la conexión actual, el estado del gateway, los cambios recientes y las tendencias a corto plazo. |
| **Continuous Observation** | Recopila opcionalmente observaciones de red compatibles después de cerrar la app Pro. Está desactivada de forma predeterminada y se pausa cuando el Mac entra en reposo. |
| **Spectrum → Recording** | Registra los cambios de señal de un AP seleccionado. Puedes guardar las grabaciones y volver a cargarlas para revisarlas más tarde. |

### 03 · Investigar el historial

Las capacidades históricas de Pro se centran en **Network Experience** y **Problem History**. Así puedes seguir las evidencias registradas en lugar de intentar interpretar por tu cuenta una colección de gráficos desconectados.

**Fiabilidad de red (Network Experience → Reliability)**

Elige una red y un intervalo de tiempo para consultar una evaluación de fiabilidad basada en las evidencias disponibles, incluidos los problemas detectados y cuándo ocurrieron. Los periodos con una cobertura de observación insuficiente no se consideran una prueba de que la red funcionara correctamente.

**Referencia histórica (Network Experience → Baseline)**

Compara las mediciones guardadas de latencia del gateway con referencias históricas compatibles. Esto muestra cambios relativos respaldados por evidencias; una desviación aislada no demuestra por sí sola que la red haya fallado.

**Registros de problemas (Problem History)**

Consulta los registros de problemas guardados, sus evidencias y las observaciones posteriores. Cuando las evidencias lo justifiquen, puedes seguir una sugerencia de comprobación hasta la herramienta correspondiente. La ejecución de esa comprobación sigue siendo una acción que realiza el usuario de forma explícita.

## Más herramientas útiles

Además de este flujo de trabajo, WiFi Lens ofrece pruebas de roaming, mapas de calor de canales, AP Radar, escaneo Bluetooth LE, exportación de gráficos e integración MCP local.

WiFi Lens Pro también incluye **Wi-Fi Calling Test** para escenarios específicos de operadores, con perfiles predefinidos o valores MCC/MNC personalizados.

## Pro y código abierto


La edición gratuita de código abierto ofrece análisis Wi-Fi en directo y diagnóstico de red local. **WiFi Lens Pro** amplía esas capacidades con observación continua, análisis histórico e investigación de problemas.

| Función | Pro | Código abierto |
|---|:---:|:---:|
| Análisis Wi-Fi, calidad de canales y recomendaciones | ✓ | ✓ |
| Network Check | ✓ | ✓ |
| Pruebas de roaming, AP Radar y mapas de calor de canales | ✓ | ✓ |
| MCP local y exportación de gráficos | ✓ | ✓ |
| Estado en la barra de menús y observación continua | ✓ | — |
| Fiabilidad de red y referencias históricas | ✓ | — |
| Registros de problemas e investigación histórica | ✓ | — |
| Grabación de espectro y Wi-Fi Calling Test | ✓ | — |

---

## Privacidad y datos

WiFi Lens procesa los datos de escaneo Wi-Fi en tu Mac. No requiere cuenta, sincronización en la nube ni telemetría de uso.

- **Network Check:** Se conecta a destinos públicos de diagnóstico y, cuando corresponde, comprueba el proxy configurado.
- **Continuous Observation:** Está desactivada de forma predeterminada. Los datos de observación permanecen en tu Mac y la recopilación se pausa durante el reposo.
- **MCP local:** El servidor solo se enlaza a `127.0.0.1`. Si tu cliente de IA se conecta a un servicio externo, revisa por separado cómo gestiona los datos ese cliente.
- **Permisos del sistema:** macOS exige permiso de Localización para que las apps puedan leer los SSID Wi-Fi. WiFi Lens no lee tu ubicación GPS.

Consulta la [política de privacidad completa](https://wifi-lens.shiinalabs.com/es/privacy/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

<a href="https://wifi-lens.shiinalabs.com/es/?utm_source=github&amp;utm_medium=readme&amp;utm_campaign=github_readme">Sitio web oficial</a>

## Integración y desarrollo

<details>
<summary><strong>IA / MCP: integración y configuración</strong></summary>

WiFi Lens ofrece un servidor MCP local opcional. Al activarlo, las herramientas de IA compatibles pueden leer datos de escaneo Wi-Fi en directo, como el uso de canales cercanos y la información de seguridad de las redes.

El servidor solo se enlaza a `127.0.0.1`. Ejemplo de configuración para un cliente MCP:

```json
{
  "mcpServers": {
    "wifi-lens": {
      "url": "http://127.0.0.1:19840/"
    }
  }
}
```

Configuración de Codex:

```toml
[mcp_servers.wifi-lens]
url = "http://127.0.0.1:19840/"
```

Encontrarás más ejemplos en la [guía de flujos de trabajo de IA](https://wifi-lens.shiinalabs.com/es/ai-mcp/?utm_source=github&utm_medium=readme&utm_campaign=github_readme).

</details>

<details>
<summary><strong>Desarrollo y contribución</strong></summary>

```sh
git clone https://github.com/ShiinaLabs/wifi-lens
cd wifi-lens

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' build

xcodebuild -project WiFiLens.xcodeproj -scheme "WiFi Lens" \
  -configuration Debug -destination 'platform=macOS' \
  -skipPackageUpdates test -only-testing:WiFiLensTests -only-testing:WiFiLensCoreTests
```

Consulta [docs/](docs/) para la documentación de arquitectura y la [guía de contribución](.github/CONTRIBUTING.md) para informar de errores, proponer mejoras y enviar pull requests.

</details>

## Comunidad y licencia

Únete a [Rabbit Hole](https://discord.gg/gH6sTCYaJ7) para hablar sobre WiFi Lens y otros proyectos.

**Contacto:** [@WiFiLens](https://x.com/WiFiLens) · [contacts@shiinalabs.com](mailto:contacts@shiinalabs.com)

Este proyecto es un fork de [tiny-wifi-analyzer](https://github.com/nolze/tiny-wifi-analyzer). Los datos de fabricantes MAC proceden de [IEEE Registration Authority](https://standards.ieee.org/products-programs/regauth/); consulta los [avisos de terceros](docs/THIRD-PARTY-NOTICES.md).

Apache License 2.0 © 2020 nolze, 2026 ShiinaLabs — consulta [LICENSE](LICENSE).
