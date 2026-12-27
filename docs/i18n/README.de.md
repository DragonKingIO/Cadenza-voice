<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../cadenza/docs/branding/readme/de-dark.webp">
    <img src="../../cadenza/docs/branding/readme/de-light.webp" alt="Cadenza — Sprich dort, wo du schreibst." width="100%">
  </picture>
</p>

<p align="center">
  <a href="../../README.md" title="English">English</a> · <a href="../../README.zh-CN.md" title="简体中文">简体中文</a> · <a href="README.zh-TW.md" title="繁體中文">繁體中文</a> · <a href="README.ja.md" title="日本語">日本語</a> · <a href="README.ko.md" title="한국어">한국어</a><br>
  <b>Deutsch</b> · <a href="README.es.md" title="Español">Español</a> · <a href="README.fr.md" title="Français">Français</a> · <a href="README.pt-BR.md" title="Português (Brasil)">PT-BR</a> · <a href="README.ru.md" title="Русский">Русский</a>
</p>

<p align="center">
  <strong><a href="https://github.com/DragonKingIO/Cadenza-voice/releases/latest">Für Mac laden</a></strong> ·
  <a href="https://dragonkingio.github.io/cadenza-site/">Website (EN)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/getting-started/">Anleitung (EN)</a> ·
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4">15-Sekunden-Demo (EN)</a>
  <br>
  macOS 14+ · Apple silicon &amp; Intel · <a href="../../LICENSE">MIT</a> ·
  <a href="https://github.com/DragonKingIO/Cadenza-voice#start-of-content" title="Oben im Repository auf „Star“ klicken"><img src="https://img.shields.io/github/stars/DragonKingIO/Cadenza-voice?style=social&amp;label=Star" alt="Cadenza auf GitHub einen Stern geben" height="20" align="middle"></a>
</p>

**Cadenza wandelt Gesprochenes direkt an der Einfügemarke in Text um.** Klicke in eine Notiz, eine Nachricht oder eine E-Mail. Halte die linke Wahltaste <kbd>⌥ Option</kbd> gedrückt, sprich und lass die Taste dann los. Mit einem lokalen Modell kannst du offline und ohne Konto diktieren.

<p align="center">
  <a href="https://dragonkingio.github.io/cadenza-site/video/intro-en.mp4"><img src="../../cadenza/docs/branding/readme/recording.png" width="180" alt="Plüschwelle bei der Aufnahme"></a>
  <br>
  <a href="https://github.com/DragonKingIO/Cadenza-voice/releases/tag/v1.3.14"><b>v1.3.14</b></a> · Auf unterstützten Macs mit Apple-Chip kann Qwen3-ASR mit Metal offline diktierte Texte erkennen und in kurzen Sätzen auf Mandarin ähnlich klingende Wörter anhand des Kontexts unterscheiden. Intel-Macs und der Einzelthreadmodus verwenden die CPU.
</p>

## <img src="../../cadenza/docs/branding/readme/keys.webp" width="32" alt=""> Dein erstes Diktat

1. **Installieren.** Öffne die DMG-Datei, ziehe die App in den Ordner „Programme“ und starte sie von dort. Diese Vorabversion ist ad hoc signiert und **nicht notarisiert**. Falls macOS die App blockiert, vergewissere dich, dass der Download aus der offiziellen Veröffentlichung stammt. Wähle erst dann **Systemeinstellungen → Datenschutz & Sicherheit → Dennoch öffnen**.
2. **Zugriff erlauben.** Das Mikrofon nimmt deine Stimme auf. Über die Bedienungshilfen kann die App Text einfügen. Die Eingabeüberwachung erkennt den Tastaturkurzbefehl. Nur die integrierte Spracherkennung von Apple benötigt die Berechtigung „Spracherkennung“. Für Bildschirmfotos kannst du optional die Bildschirmaufnahme erlauben.
3. **Modell auswählen.** Öffne die Einstellungen über die Menüleiste und lade ein lokales Modell herunter, das deine Sprache unterstützt. Probiere es in der App „Notizen“ aus. Mit <kbd>Esc</kbd> brichst du das Diktat ab. Falls das Einfügen fehlschlägt, kannst du das letzte Ergebnis über die Menüleiste kopieren.

## <img src="../../cadenza/docs/branding/readme/pen.webp" width="32" alt=""> Was du mit Cadenza machen kannst

- **Diktate bereinigen.** Entferne Füllwörter und Wiederholungen lokal. Ergänze dein Wörterbuch um Namen und Fachbegriffe.
- **Beim Sprechen übersetzen.** Lege einen eigenen Tastaturkurzbefehl fest, um übersetzten Text einzufügen. Mit Ollama kannst du ein kompatibles KI-Modell lokal ausführen.
- **Text aus einem Bild kopieren.** Wähle einen Bildschirmbereich aus, um Text zu extrahieren oder einen QR-Code zu lesen. Apple Vision arbeitet direkt auf deinem Mac.
- **Aufnahme steuern.** Stelle die Aufnahme so ein, dass du die Taste zum Starten und Stoppen jeweils einmal drückst. Alternativ kannst du eine Xiaomi Bluetooth Voice Remote 2 oder 2 Pro koppeln.

## <img src="../../cadenza/docs/branding/readme/layers.webp" width="32" alt=""> Ein lokales Modell auswählen

| Modell | Downloadgröße | Besonders geeignet für |
| --- | ---: | --- |
| **SenseVoice** | 164 MB | Mandarin, Kantonesisch, Englisch, Japanisch und Koreanisch |
| Paraformer | 244 MB | Mandarin mit eingestreuten englischen Wörtern, ohne Satzzeichen |
| Parakeet TDT v3 | 488 MB | 25 europäische Sprachen |
| FireRedASR2 | 521 MB | Mandarin und Englisch, ohne Satzzeichen |
| Qwen3-ASR 0.6B | 879 MB | Mehrsprachiges Diktieren mit Satzzeichen, höherer Arbeitsspeicherbedarf |

Die Größenangaben sind Näherungswerte. Beginne mit SenseVoice, wenn es deine Sprache unterstützt. Die anderen vier Modelle sind experimentell. Vergleiche die Modelle, indem du jeweils dieselben Sätze mit deiner eigenen Stimme diktierst. Ein Wechsel der Sprache der Benutzeroberfläche ändert die Erkennungssprache nicht.

## <img src="../../cadenza/docs/branding/readme/lock.webp" width="32" alt=""> Welche Daten verlassen deinen Mac?

Bei der lokalen Spracherkennung bleiben die Audiodaten auf deinem Mac. Die App erhebt keine Analysedaten und speichert keine Aufnahmen. Für die Spracherkennung in der Cloud musst du jedem Anbieter einzeln deine Zustimmung geben. Dabei können auch Hinweise aus deinem Wörterbuch übertragen werden. Bereits gesendete Audiodaten lassen sich durch einen Abbruch nicht zurückholen. Die optionale Textüberarbeitung und Übersetzung in der Cloud senden den erkannten Text an den gewählten Dienst, auch bei lokaler Spracherkennung. Deine Zugangsdaten bleiben im macOS-Schlüsselbund.

**Frühe Vorabversion.** Einige Apps unterstützen das direkte Einfügen nicht. Passwortfelder sind ausgeschlossen. Die acht weiteren Sprachfassungen neben Englisch und vereinfachtem Chinesisch wurden maschinell übersetzt. Die Prüfung durch Muttersprachler steht noch aus.

## <img src="../../cadenza/docs/branding/readme/code.webp" width="32" alt=""> Lokale API

Die Entwickler-API ist standardmäßig deaktiviert und nimmt nur Verbindungen von diesem Mac an. [Lokale API](../../cadenza/docs/LOCAL-API.md) · [Hardware](../../cadenza/docs/HARDWARE-INTEGRATION.md)

<details>
<summary><b>Aus dem Quellcode bauen</b></summary>

macOS 14+ · Xcode Command Line Tools (`xcode-select --install`)

```sh
git clone https://github.com/DragonKingIO/Cadenza-voice.git
cd Cadenza-voice
./cadenza/tools/fetch-sherpa-onnx.sh
./cadenza/tools/fetch-qwen-headers.sh
./cadenza/build.sh --stage-only
```

`cadenza/build/stage.noindex/Cadenza.app.zip` · [Aus dem Quellcode bauen (EN)](../../cadenza/docs/DEVELOPING.md)

</details>

[Mitwirken](../../CONTRIBUTING.md) · [Sicherheitsproblem vertraulich melden](../../SECURITY.md)

[MIT](../../LICENSE) · [Datenschutz](../../cadenza/PRIVACY.md) · [Nutzungsbedingungen](../../cadenza/TERMS.md) · [Drittanbieterhinweise](../../cadenza/THIRD_PARTY_NOTICES.md)
