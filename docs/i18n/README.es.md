<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../cadenza/docs/branding/readme/es-dark.webp">
    <img src="../../cadenza/docs/branding/readme/es-light.webp" alt="Cadenza — Habla donde escribes." width="100%">
  </picture>
</p>

<p align="center">
  <a href="../../README.md" title="English">English</a> · <a href="../../README.zh-CN.md" title="简体中文">简体中文</a> · <a href="README.zh-TW.md" title="繁體中文">繁體中文</a> · <a href="README.ja.md" title="日本語">日本語</a> · <a href="README.ko.md" title="한국어">한국어</a><br>
  <a href="README.de.md" title="Deutsch">Deutsch</a> · <b>Español</b> · <a href="README.fr.md" title="Français">Français</a> · <a href="README.pt-BR.md" title="Português (Brasil)">PT-BR</a> · <a href="README.ru.md" title="Русский">Русский</a>
</p>

<p align="center">
  <strong><a href="https://github.com/DragonKingIO/Cadenza-voice/releases/latest">Descargar para Mac</a></strong> ·
  <a href="https://dragonkingio.github.io/cadenza-site/">Sitio web (EN)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/getting-started/">Guía (EN)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4">Demo de 15 s (EN)</a>
  <br>
  macOS 14+ · Apple silicon &amp; Intel · <a href="../../LICENSE">MIT</a> ·
  <a href="https://github.com/DragonKingIO/Cadenza-voice#start-of-content" title="Ve al inicio del repositorio y haz clic en Star"><img src="https://img.shields.io/github/stars/DragonKingIO/Cadenza-voice?style=social&amp;label=Star" alt="Dale una estrella a Cadenza en GitHub" height="20" align="middle"></a>
</p>

**Cadenza convierte tu voz en texto donde tengas el cursor.** Haz clic en una nota, un mensaje o un correo electrónico. Mantén pulsada la tecla <kbd>⌥ Opción</kbd> izquierda, habla y suéltala. Con un modelo local, puedes dictar sin conexión y sin necesidad de una cuenta.

<p align="center">
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4"><img src="../../cadenza/docs/branding/readme/recording.png" width="180" alt="Onda de peluche al grabar"></a>
  <br>
  <a href="https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.3.14"><b>v1.3.14</b></a> · En los Mac compatibles con chip de Apple, Qwen3-ASR puede usar Metal para el dictado sin conexión y distinguir por el contexto palabras de sonido similar en frases cortas en mandarín. Los Mac con Intel y el modo de un solo hilo usan la CPU.
</p>

## <img src="../../cadenza/docs/branding/readme/keys.webp" width="32" alt=""> Tu primer dictado

1. **Instala la app.** Abre el DMG, arrastra la app a Aplicaciones y ábrela desde allí. Esta versión preliminar tiene una firma ad hoc y **no está notarizada por Apple**. Si macOS la bloquea, comprueba que la descarga procede de la versión oficial antes de elegir **Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente**.
2. **Concede los permisos.** El micrófono capta tu voz. Accesibilidad permite que la app inserte texto. Monitorización de entrada detecta el atajo de teclado. Solo el motor integrado de Apple necesita el permiso de Reconocimiento de voz. El permiso de Grabación de pantalla es opcional y sirve para hacer capturas.
3. **Elige un modelo.** Abre los ajustes desde la barra de menús y descarga un modelo local compatible con tu idioma. Pruébalo en Notas. Pulsa <kbd>Esc</kbd> para cancelar. Si no se inserta el texto, copia el último resultado desde la barra de menús.

## <img src="../../cadenza/docs/branding/readme/pen.webp" width="32" alt=""> Qué puedes hacer

- **Depurar el dictado.** Elimina muletillas y repeticiones de forma local. Añade nombres y términos técnicos a tu vocabulario.
- **Traducir mientras hablas.** Asigna otro atajo de teclado para insertar el texto traducido. Puedes ejecutar un modelo de IA compatible en tu Mac con Ollama.
- **Copiar texto de una imagen.** Selecciona una zona de la pantalla para extraer texto o leer un código QR. Apple Vision funciona en tu Mac.
- **Cambiar la forma de grabar.** Puedes pulsar una vez para empezar a grabar y otra para detener la grabación, o enlazar un Xiaomi Bluetooth Voice Remote 2 o 2 Pro.

## <img src="../../cadenza/docs/branding/readme/layers.webp" width="32" alt=""> Elige un modelo local

| Modelo | Descarga | Uso recomendado |
| --- | ---: | --- |
| **SenseVoice** | 164 MB | Mandarín, cantonés, inglés, japonés y coreano |
| Paraformer | 244 MB | Mandarín con palabras en inglés, sin puntuación |
| Parakeet TDT v3 | 488 MB | 25 idiomas europeos |
| FireRedASR2 | 521 MB | Mandarín e inglés, sin puntuación |
| Qwen3-ASR 0.6B | 879 MB | Dictado multilingüe con puntuación y mayor consumo de memoria |

Los tamaños son aproximados. Empieza con SenseVoice si es compatible con tu idioma. Los otros cuatro modelos son experimentales. Compáralos dictando las mismas frases con tu propia voz. Cambiar el idioma de la interfaz no cambia el idioma de reconocimiento.

## <img src="../../cadenza/docs/branding/readme/lock.webp" width="32" alt=""> ¿Qué datos salen de tu Mac?

Con el reconocimiento local, el audio permanece en tu Mac. La app no recopila datos de análisis ni guarda grabaciones. El reconocimiento en la nube requiere tu autorización para cada proveedor y también puede enviar sugerencias de vocabulario. Cancelar el dictado no permite retirar el audio que ya se ha enviado. Las funciones opcionales de mejora del texto y traducción en la nube envían el texto reconocido al servicio elegido, incluso si usas el reconocimiento local. Las credenciales permanecen en el llavero de macOS.

**Versión preliminar en fase inicial.** Algunas apps no admiten la inserción directa de texto. Los campos de contraseña quedan excluidos. Las traducciones a los ocho idiomas adicionales al inglés y al chino simplificado se han generado automáticamente y están pendientes de revisión por hablantes nativos.

## <img src="../../cadenza/docs/branding/readme/code.webp" width="32" alt=""> API local

La API para desarrolladores está desactivada por defecto y solo admite conexiones desde este Mac. [API local](../../cadenza/docs/LOCAL-API.md) · [Hardware](../../cadenza/docs/HARDWARE-INTEGRATION.md)

<details>
<summary><b>Compilar desde el código fuente</b></summary>

macOS 14+ · Xcode Command Line Tools (`xcode-select --install`)

```sh
git clone https://github.com/DragonKingIO/Cadenza-voice.git
cd Cadenza-voice
./cadenza/tools/fetch-sherpa-onnx.sh
./cadenza/tools/fetch-qwen-headers.sh
./cadenza/build.sh --stage-only
```

`cadenza/build/stage.noindex/Cadenza.app.zip` · [Compilar desde el código fuente (EN)](../../cadenza/docs/DEVELOPING.md)

</details>

[Contribuir](../../CONTRIBUTING.md) · [Informar de un problema de seguridad en privado](../../SECURITY.md)

[MIT](../../LICENSE) · [Privacidad](../../cadenza/PRIVACY.md) · [Condiciones](../../cadenza/TERMS.md) · [Avisos de terceros](../../cadenza/THIRD_PARTY_NOTICES.md)
