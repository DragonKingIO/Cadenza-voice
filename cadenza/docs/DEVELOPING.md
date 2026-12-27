# Developing Cadenza

Everything lives in `cadenza/`. The app is plain Swift (Swift 5 language mode, SwiftUI plus AppKit) compiled with `swiftc`;
there is no Xcode project. Local speech models run through [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx).

## Requirements

- macOS 14 or later (Apple silicon or Intel), with the Xcode Command Line Tools (`xcode-select --install`). The build produces one binary for both chips (`CADENZA_ARCHS=arm64 ./cadenza/build.sh --stage-only` builds only the chip you are on, faster).
- Optional: the sherpa-onnx static library for local models. Without it the app still builds, without local recognition.

## Build

```sh
./cadenza/tools/fetch-sherpa-onnx.sh        # optional, once: downloads the inference library into cadenza/third_party
./cadenza/tools/fetch-qwen-headers.sh       # optional for development, enables the Metal path on Apple silicon
./cadenza/build.sh --stage-only             # builds cadenza/build/stage.noindex/Cadenza.app.zip
```

`--stage-only` installs nothing and works without the maintainer's certificate (the package is signed ad hoc).
`--install` is for maintainers: it replaces the installed app. `CADENZA_SIGN_IDENTITY=<id>` selects another certificate;
`-` means ad hoc.

### Run a staged build

Only one ordinary copy of the app runs at a time (`SingleInstance.swift`): next to the installed app, a staged copy without
flags quits by itself. Self-tests, probes and previews are not affected.

```sh
./cadenza/tools/with-staged-app.sh --inspect-page=1     # a settings page, with a temporary data folder
```

Launch a staged copy only through this helper: it refuses a package built from other sources, accepts only modes that never ask macOS for permissions, and a copy
signed differently from the installed app that asks makes macOS drop the installed app's grants. To keep the data of such a copy from one run to the
next, add `--data-dir="$HOME/Library/Application Support/Cadenza-dev"` (an absolute path). That moves the settings, models,
logs and preferences there and keeps credentials in memory. It does not separate permissions: macOS keeps one record for
each Bundle ID. Turn the same global shortcut or the same local API port on in only one of the two copies.

## Test

Before a pull request:

```sh
python3 cadenza/tools/check-rules.py           # project rules; --list says what each protects
./cadenza/tools/with-staged-app.sh --suites    # every self-test suite, against the staged package
./cadenza/trigger-state-machine/run-tests.sh
```

- `--selftest-models-ui` opens the real settings window on a scratch configuration and an in-memory Keychain, and drives the "My AI models" controls (add, type a name, switch consent, save and delete a key, delete with confirmation) through the accessibility tree, as VoiceOver would. It needs a logged-in graphical session, so it is not in CI; run it by hand after changing that page. `--selftest-sidebar-click` does the same for the sidebar.
- `--selftest-local-model-real` runs a real installed model on speech synthesized by macOS `say`. It skips itself when no
  model is installed. Download models inside the app (Settings → Speech → Local models).
- Tests with a fake recorder or fake socket prove the protocol, not a real microphone or provider. Say which you ran.

### Permission helper and launch location

`PermissionGuide.swift` handles Accessibility, Input Monitoring and Screen Recording: it asks macOS (so that the app is
listed), opens the System Settings page and shows a floating panel whose app icon can be dragged into the list.
`LaunchLocation.swift` asks to move a copy that runs from a disk image, the Downloads folder or a translocated path.
Test and preview runs ask the system nothing and cannot be dragged; to draw the states:

```sh
./cadenza/tools/with-staged-app.sh --preview-brand-page=permission-guide-accessibility --preview-brand-output=/tmp/guide.png
./cadenza/tools/with-staged-app.sh --preview-brand-page=permission-guide-inputMonitoring --preview-permission-state=stale --preview-brand-output=/tmp/stale.png
./cadenza/tools/with-staged-app.sh --preview-brand-page=onboarding-2 --preview-launch-location=downloads --preview-brand-output=/tmp/wizard.png
./cadenza/tools/with-staged-app.sh --preview-brand-page=launch-location-diskImage --preview-brand-output=/tmp/move.png
```

Whether System Settings accepts the drag can only be checked by hand, with a copy that has its own Bundle ID. Never do it
with a staged build under `local.cadenza.app`: it would replace the installed app's entry.

## Measure accuracy

`--accuracy-benchmark` speaks a fixed Mandarin corpus with several system voices under several conditions and scores each
installed model (and, if you name them, cloud providers) with the character error rate. See
[ACCURACY.md](ACCURACY.md) for options and the current results. Use it to justify any change to recognition settings or any
new model: keep a change only if it measurably helps.

## Preview the interface

```sh
./cadenza/tools/with-staged-app.sh --preview-brand-page=engines --preview-engine-tab=tuning \
       --preview-brand-output=/tmp/engines.png --preview-brand-height=1100 --ui-language=zh-Hans
```

Pages are listed in `src/BrandPreview.swift`. Previews render off-screen with temporary configuration: no shortcut
listeners, no recording, no network.

## Interface languages

The interface ships in English, Simplified Chinese, Traditional Chinese, Japanese, Korean, German, Spanish, French,
Brazilian Portuguese and Russian. "Follow system" (the default) takes the first language of the macOS list that the app has,
and English when it has none; see `AppLanguage.bestMatch` in `src/Brand.swift`.

The recognition language (`recognitionLocale`) is a separate setting. A new configuration takes the first language of the macOS
list that `SFSpeechRecognizer` supports, else `en-US` (`src/RecognitionLanguage.swift`). It does not follow the interface
language chosen in the app, and saved configurations are never changed.

Only English and Simplified Chinese were written by the maintainer. **The other translations were produced by machine and have
not been reviewed by native speakers**; corrections are very welcome. The privacy notice and terms exist in English and
Simplified Chinese only, and every other interface shows the English ones.

### Adding or changing a string

Add the key to `resources/en.lproj` and `resources/zh-Hans.lproj`, then run `tools/sync-strings.py`: it copies the English
text into the other languages under a "Not translated yet" comment. Translate what you can. A translation may reorder
arguments (`%2$@`), but not add, drop or retype them.

### Adding a language

1. `resources/<code>.lproj/` with `Localizable.strings`, `InfoPlist.strings` (app name and permission prompts) and
   `Catalog.strings` (the `model.<id>.name` and `.summary` of every built-in model).
2. A case in `AppLanguage` (`src/Brand.swift`), the code in `CFBundleLocalizations` (`build.sh`), and `language.self` in the
   new table: the name of the language in that language. Chinese and Japanese names also need `language.name.<code>` in
   every table, for interfaces that do not use Chinese characters.
3. Optionally, the language in the `name` and `description` of the packs in `vocab/` (missing ones show in English).
4. `--check-brand-resources` must pass, and the busiest pages should be previewed with `--ui-language=<code>`.

Right-to-left languages need layout work first. If you want to translate, open an **Add a language** issue so that we can
coordinate.

## Adding a local model

Edit `LocalModelCatalog.builtin` (and `docs/models-manifest.example.json`, which a test compares with it). A model
needs a compatible license, download size, SHA-256 of every file, the files the loader requires and the languages it
covers. Run `--accuracy-benchmark` against the recommended model and put the numbers in your pull request; also report
speed, memory and whether it writes punctuation. The app never downloads a model without the user's action.

## Adding a cloud provider

A provider needs: a wire implementation in `ASRWire.swift` or its own file, option validation in `ASRSettings.swift`,
credential fields in `ASRCore.swift` (stored in the Keychain), the configuration sheet, an upload-consent check, and
wire-level tests with a fake socket covering consent, request construction, partial/final handling, cancellation and errors.
Check the official documentation for every parameter you send. Mark in the pull request that the provider was tested with
a fake transport unless you also ran it against a real account.

## Code style

Match the surrounding code: naming, comment density and idioms. User-facing strings go through `L10n.tr`. Do not add
dependencies without discussing them first; third-party code needs a license entry.
