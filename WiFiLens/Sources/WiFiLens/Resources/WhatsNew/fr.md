# Nouveautés de WiFi Lens 2.1.1

## Des diagnostics réseau plus clairs

* Network Self-Check identifie désormais si un problème de connexion vient du réseau local, du routeur ou du modem en amont, ou du fournisseur d’accès Internet, et suggère quoi vérifier.
* La vérification des passerelles liste chaque niveau avec son adresse et sa réponse, et met en évidence la première passerelle qui ne répond pas.

## Diagnostic ciblé (Pro)

WiFi Lens Pro ajoute le diagnostic ciblé. Saisissez un domaine brut ou choisissez un service prédéfini pour lancer une série de vérifications standard. Vous pouvez ensuite consulter le résultat de chacune et, lorsque les éléments le permettent, l’étape probable du problème et la marche à suivre.

## Autres améliorations

Comportement de la fenêtre affiné et quelques détails de l’affichage des informations réseau, ainsi que plusieurs corrections.

## Nouveautés de WiFi Lens 2.1.0

### Une expérience d’analyse repensée

* L’analyse propose désormais Expérience réseau et Historique des problèmes pour vous aider à comprendre la fiabilité du réseau et ses références historiques, ainsi qu’à consulter les problèmes enregistrés et leurs éléments justificatifs.
* Statistics et Insights ont été retirés.
* Timeline reste disponible pour consulter et exporter les événements historiques existants. Cette fonction est obsolète et ne crée plus de nouvelles entrées ni d’analyses Timeline.

### Observation en arrière-plan facultative

* Lorsqu’elle est activée, WiFi Lens Pro continue d’observer votre réseau pendant que l’app est fermée. Cette fonction est désactivée par défaut.
* Aucune donnée n’est collectée lorsque votre Mac est en veille. La collecte reprend automatiquement au réveil. Les données restent sur votre Mac et ne sont jamais envoyées.
* Désactivez ce réglage pour arrêter l’observation en arrière-plan.

### Licences open source

Vous pouvez consulter dans l’app les composants open source utilisés et leurs licences. Nous respectons les licences open source et remercions la communauté ainsi que les personnes qui entretiennent ces projets.

## Nouveautés de WiFi Lens 2.0.1

Cette mise à jour présente plus clairement les informations qui peuvent être confirmées. Les états de connexion et les mesures individuelles qui ne peuvent pas être confirmés apparaissent comme « Inconnu » ; les relevés obsolètes ne sont plus affichés comme des valeurs actuelles ; et un scan qui échoue vide la liste des réseaux afin que d’anciens relevés ne soient pas pris pour des résultats actuels.

Les tests d’itinérance n’enregistrent désormais un changement qu’entre des échantillons pouvant être confirmés de façon continue. Les courbes de signal s’interrompent pendant les périodes sans mesure et le survol permet de voir les relevés de tous les AP à cet instant.

Dans l’interface, AP Radar et Diagnostic réseau n’affichent plus de titres redondants avec celui de la fenêtre, et la compatibilité VoiceOver du badge de titre dans la barre d’outils a été améliorée.

## Rétrospective de WiFi Lens 2.0

WiFi Lens 2.0 a amélioré la reconnaissance des informations Wi-Fi et l’expérience de diagnostic réseau.

### Des informations Wi-Fi plus complètes

* L’analyse des informations annoncées par les points d’accès à proximité a été améliorée.
* La largeur de canal utilisée est détectée plus précisément, notamment pour les configurations 20, 40, 80, 160 et 80+80 MHz.
* La détection de WPA3, des suites de chiffrement, des capacités 802.11k/r/v/w, des générations Wi-Fi, de MCS et des flux spatiaux a été améliorée.
* Lorsque les informations sans fil sont absentes, tronquées ou mal formées, l’app indique mieux l’incertitude au lieu de compléter les données par des suppositions.

### Des diagnostics réseau plus clairs

* Network Self-Check a été amélioré pour vérifier la connectivité, le DNS, HTTPS, IPv6 et les proxys configurés.
* Les informations Wi-Fi sont plus cohérentes entre Spectrum, Channels, Interfaces, AP Radar et les diagnostics réseau.
* WiFi Lens Pro lit et migre plus fiablement l’historique existant, afin que vous puissiez continuer à consulter vos données après une mise à jour.

### IA et MCP

Lorsque MCP Server est activé, les clients d’IA compatibles peuvent accéder aux informations Wi-Fi en direct via une connexion locale.

## Rejoindre la communauté

Une question, un commentaire ou simplement envie de parler de WiFi Lens ?

**Rejoignez-nous sur Discord :** https://discord.gg/gH6sTCYaJ7
