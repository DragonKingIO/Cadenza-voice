<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="cadenza/docs/branding/readme/en-dark.webp">
    <img src="cadenza/docs/branding/readme/en-light.webp" alt="Cadenza — Speak where you type." width="100%">
  </picture>
</p>

<p align="center">
  <b>English</b> · <a href="README.zh-CN.md" title="简体中文">简体中文</a> · <a href="docs/i18n/README.zh-TW.md" title="繁體中文">繁體中文</a> · <a href="docs/i18n/README.ja.md" title="日本語">日本語</a> · <a href="docs/i18n/README.ko.md" title="한국어">한국어</a><br>
  <a href="docs/i18n/README.de.md" title="Deutsch">Deutsch</a> · <a href="docs/i18n/README.es.md" title="Español">Español</a> · <a href="docs/i18n/README.fr.md" title="Français">Français</a> · <a href="docs/i18n/README.pt-BR.md" title="Português (Brasil)">PT-BR</a> · <a href="docs/i18n/README.ru.md" title="Русский">Русский</a>
</p>

<p align="center">
  <strong><a href="https://github.com/DragonKingIO/Cadenza-voice/releases/latest">Download for Mac</a></strong> ·
  <a href="https://dragonkingio.github.io/cadenza-site/">Website</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/getting-started/">Setup guide</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4">15-second demo</a>
  <br>
  macOS 14+ · Apple silicon &amp; Intel · <a href="LICENSE">MIT</a> ·
  <a href="https://github.com/DragonKingIO/Cadenza-voice#start-of-content" title="Go to the top of the repository and click Star"><img src="https://img.shields.io/github/stars/DragonKingIO/Cadenza-voice?style=social&amp;label=Star" alt="Star Cadenza on GitHub" height="20" align="middle"></a>
</p>

**Cadenza is an open-source dictation app for macOS.** Place your cursor in a note, message or email. Hold the left <kbd>⌥ Option</kbd> key, speak, then release to insert your words. Download a local model once and you can dictate offline without an account.

<p align="center">
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4"><img src="cadenza/docs/branding/readme/recording.png" width="180" alt="Plush recording indicator"></a>
  <br>
  <a href="https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.3.14"><b>v1.3.14</b></a> · Qwen3-ASR can now use Metal for offline dictation on supported Apple silicon Macs. A CPU fallback keeps dictation available on other Macs. Short Mandarin phrases benefit from context when words sound alike.
</p>

## <img src="cadenza/docs/branding/readme/keys.webp" width="32" alt=""> Your first dictation

1. **Install.** Open the DMG, drag the app to Applications and launch it there. This preview is signed ad hoc and **is not notarized**. If macOS blocks it, verify the download came from the official release before choosing **System Settings → Privacy & Security → Open Anyway**.
2. **Grant access.** The microphone captures speech. Accessibility lets the app insert text. Input Monitoring detects the shortcut. Only Apple’s built-in engine needs Speech Recognition permission. Screen Recording is optional for screenshots.
3. **Choose a model.** Open settings from the menu bar and download a local model that supports your language. Try it in Notes. Press <kbd>Esc</kbd> to cancel. If text doesn’t appear, copy the last result from the menu bar.

## <img src="cadenza/docs/branding/readme/pen.webp" width="32" alt=""> What you can do

- **Clean up dictation.** Turn “Um, let’s let’s meet at three” into “Let’s meet at three” on your Mac. Teach your vocabulary how to spell names and technical terms.
- **Translate as you speak.** Assign a separate shortcut to insert translated text. You can run a compatible AI model locally with Ollama.
- **Copy text from an image.** Select a screen region to extract text or read a QR code. Apple Vision works on your Mac.
- **Control recording.** Tap once to start and again to stop, or pair a Xiaomi Bluetooth Voice Remote 2 or 2 Pro. Click the menu bar icon to switch microphones and engines.

## <img src="cadenza/docs/branding/readme/layers.webp" width="32" alt=""> Choose a local model

| Model | Download | Best fit |
| --- | ---: | --- |
| **SenseVoice** | 164 MB | Mandarin, Cantonese, English, Japanese and Korean |
| Paraformer | 244 MB | Mandarin mixed with English words, without punctuation |
| Parakeet TDT v3 | 488 MB | 25 European languages |
| FireRedASR2 | 521 MB | Mandarin and English, without punctuation |
| Qwen3-ASR 0.6B | 879 MB | Multilingual dictation with punctuation, higher memory use |

Sizes are approximate. Start with SenseVoice if it covers your language. The other four are experimental. Use [Compare models with my voice](https://dragonkingio.github.io/cadenza-site/compare-models/) to see how often each model makes mistakes and how long it takes on the same clips. The interface and recognition languages are separate settings.

## <img src="cadenza/docs/branding/readme/lock.webp" width="32" alt=""> What leaves your Mac?

- **Local recognition** keeps audio on your Mac. There is no telemetry. The app stores credentials in Keychain and keeps the latest result in memory. It saves no recordings.
- **Cloud recognition** sends audio to a provider you authorize. Vocabulary hints may go with it. Cancelling cannot recall audio already sent. You can configure a compatible local model as a fallback.
- **Cloud polishing and translation** send recognized text to the service you choose, even when speech recognition is local. Both features are optional. Learn [what each option sends](cadenza/PRIVACY.md).

**Early preview.** Direct insertion depends on the receiving app. Password fields are excluded. The app and this README have ten language versions. The eight translations beyond English and Simplified Chinese are machine-generated and await native-speaker review.

[Local model notes](cadenza/docs/LOCAL-MODELS.md) · [Accuracy benchmarks](cadenza/docs/ACCURACY.md) · [Screenshot tools](cadenza/docs/SCREENSHOT.md) · [Release history](https://dragonkingio.github.io/cadenza-site/changelog/)

## <img src="cadenza/docs/branding/readme/code.webp" width="32" alt=""> For developers

The [local API](cadenza/docs/LOCAL-API.md) is off by default and listens only on `127.0.0.1`. A program on your Mac can submit audio and receive text. Give each [device bridge](cadenza/docs/HARDWARE-INTEGRATION.md) a separate, revocable token.

<details>
<summary><b>Build from source</b></summary>

Install the Xcode Command Line Tools with `xcode-select --install`. The commands below build a universal ZIP without installing the app.

```sh
git clone https://github.com/DragonKingIO/Cadenza-voice.git
cd Cadenza-voice
./cadenza/tools/fetch-sherpa-onnx.sh
./cadenza/tools/fetch-qwen-headers.sh
./cadenza/build.sh --stage-only
```

The archive is written to `cadenza/build/stage.noindex/Cadenza.app.zip`. See the [development guide](cadenza/docs/DEVELOPING.md) for isolated previews and self-tests.

</details>

<details>
<summary><b>Compatibility and test coverage</b></summary>

The [CI workflow](.github/workflows/ci.yml) runs self-tests on Apple silicon and Intel with macOS 15 and 26. macOS 14 is the supported minimum and is outside the current CI matrix. Day-to-day use has been verified on Apple silicon with macOS 26. Manual testing on Intel and older macOS versions is still needed.

iFLYTEK and Deepgram have been tested online with synthetic speech. Other providers have been tested with simulated network responses. Provider names describe integrations and imply no affiliation or endorsement. See [platform support](cadenza/docs/PLATFORMS.md).

</details>

[Contribute](CONTRIBUTING.md) · [Code of conduct](CODE_OF_CONDUCT.md) · [Report a security issue privately](SECURITY.md)

[MIT](LICENSE) · [Privacy](cadenza/PRIVACY.md) · [Terms](cadenza/TERMS.md) · [Third-party notices](cadenza/THIRD_PARTY_NOTICES.md)
