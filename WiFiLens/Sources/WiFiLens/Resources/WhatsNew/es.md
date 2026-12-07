# Novedades de WiFi Lens 2.1.1

## Diagnósticos de red más claros

* Network Self-Check identifica ahora si un problema de conexión está en la red local, en el router o módem upstream o en el proveedor de Internet, y sugiere qué comprobar.
* La comprobación de puertas de enlace enumera cada nivel con su dirección y respuesta, y destaca la primera puerta de enlace que no responde.

## Diagnóstico dirigido (Pro)

WiFi Lens Pro añade el diagnóstico dirigido. Introduce un dominio simple o elige un servicio predefinido para ejecutar un conjunto de comprobaciones estándar. Después podrás ver el resultado de cada una y, cuando las evidencias lo permiten, la etapa probable del problema y el siguiente paso.

## Otras mejoras

Se ha mejorado el comportamiento del estado de la ventana y algunos detalles de la información de red, junto con varias correcciones.

## Novedades de WiFi Lens 2.1.0

### Una experiencia de análisis renovada

* Análisis ahora ofrece Experiencia de red e Historial de problemas para ayudarte a entender la fiabilidad de la red y sus referencias históricas, y revisar los problemas registrados junto con sus evidencias.
* Statistics e Insights se han retirado.
* Timeline sigue disponible para consultar y exportar los eventos históricos existentes. Está obsoleto y ya no genera nuevos registros ni análisis de Timeline.

### Observación en segundo plano opcional

* Al activarla, WiFi Lens Pro sigue observando tu red mientras la app está cerrada. Esta función está desactivada de forma predeterminada.
* No se recopilan datos mientras el Mac está en reposo; la recopilación continúa automáticamente al reactivarse. Los datos se guardan en el Mac y nunca se cargan.
* Desactiva este ajuste para detener la observación en segundo plano.

### Licencias de código abierto

Puedes consultar en la app información sobre los componentes de código abierto utilizados y sus licencias. Respetamos las licencias de código abierto y agradecemos el trabajo de la comunidad y de quienes mantienen esos proyectos.

## Novedades de WiFi Lens 2.0.1

Esta actualización presenta con más claridad la información que se puede confirmar. Los estados de conexión y las métricas individuales que no se pueden confirmar aparecen como “Desconocido”; las lecturas obsoletas ya no se muestran como valores actuales; y, si falla un escaneo, se vacía la lista de redes para que las lecturas antiguas no se confundan con resultados actuales.

Las pruebas de roaming ahora solo registran un cambio entre muestras que se pueden confirmar de forma continua. Las curvas de señal se interrumpen durante los periodos sin mediciones y, al pasar el cursor, puedes ver las lecturas de todos los AP en ese momento.

En la interfaz, Radar AP y Diagnóstico de red ya no muestran títulos que repetían el título de la ventana, y mejoramos la compatibilidad con VoiceOver de la insignia del título en la barra de herramientas.

## Repaso de WiFi Lens 2.0

WiFi Lens 2.0 mejoró el reconocimiento de la información Wi-Fi y la experiencia de diagnóstico de red.

### Información Wi-Fi más completa

* Mejoramos el análisis de la información anunciada por los puntos de acceso cercanos.
* Ahora se identifica con más precisión el ancho del canal en uso, incluidas las configuraciones de 20, 40, 80, 160 y 80+80 MHz.
* Mejoramos la identificación de WPA3, las suites de cifrado, las capacidades 802.11k/r/v/w, las generaciones Wi-Fi, MCS y los flujos espaciales.
* Cuando la información inalámbrica falta, está truncada o tiene un formato incorrecto, la app indica mejor la incertidumbre en lugar de completar los datos con suposiciones.

### Diagnósticos de red más claros

* Mejoramos Network Self-Check para comprobar la conectividad, DNS, HTTPS, IPv6 y los proxies configurados.
* La información Wi-Fi ahora es más coherente entre Spectrum, Channels, Interfaces, Radar AP y Diagnóstico de red.
* WiFi Lens Pro ahora lee y migra con más fiabilidad el historial existente, para que puedas seguir consultando tus registros después de actualizar.

### IA y MCP

Al activar MCP Server, los clientes de IA compatibles pueden acceder a información Wi-Fi en tiempo real mediante una conexión local.

## Únete a la comunidad

¿Tienes preguntas, comentarios o simplemente quieres hablar sobre WiFi Lens?

**Únete a Discord:** https://discord.gg/gH6sTCYaJ7
