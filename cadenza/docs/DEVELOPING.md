# Developing Cadenza

Everything lives in `cadenza/`. The app is plain Swift (Swift 5 language mode, SwiftUI plus AppKit) compiled with `swiftc`;
there is no Xcode project. Local speech models run through [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx).

## Requirements

- macOS 14 or later (Apple silicon or Intel), with the Xcode Command Line Tools (`xcode-select --install`). The build produces one binary for both chips (`CADENZA_ARCHS=arm64 ./cadenza/build.sh --stage-only` builds only the chip you are on, faster).
- Optional: the sherpa-onnx static library for local models. Without it the app still builds, without local recognition.

## Build

```sh
./cadenza/tools/fetch-sherpa-onnx.sh        # optional, once: downloads the inference library into cadenza/third_party
./cadenza/build.sh --stage-only             # builds cadenza/build/stage.noindex/Cadenza.app.zip
```

`--stage-only` installs nothing and works without the maintainer's certificate (the package is signed ad hoc).
`--install` is for maintainers: it replaces the installed app. `CADENZA_SIGN_IDENTITY=<id>` selects another certificate;
`-` means ad hoc.

### Run a staged build

```sh
./cadenza/tools/with-staged-app.sh --inspect-page=1     # a settings page, with a temporary data folder
```

Launch a staged copy only through this helper: it accepts only modes that never ask macOS for permissions, and a copy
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

## Adding a language

The app currently ships English and Simplified Chinese, and the language list is **not yet data-driven**. A translation is
more than a strings file: the list of languages is written out in code in several places. Today a third language needs:

1. `resources/<code>.lproj/Localizable.strings` and `InfoPlist.strings`, translated from `resources/en.lproj`. Keep every key,
   keep `%@`/`%d`/`%.1f` placeholders in the same order, and keep product names out of the strings (they come from
   `Brand.name`).
2. A new case in `AppLanguage` and its title key (`src/Brand.swift`), the language list inside `L10n.verifyResources` (it
   currently compares English with Simplified Chinese only), the bundled copies in `build.sh`, the localized privacy and terms
   documents (`PRIVACY.<code>.md`, `TERMS.<code>.md`, see `PrivacySupport.swift`), and the per-language names in
   `LocalModelCatalog.swift`.
3. `--check-brand-resources` must pass, and the busiest pages should be previewed with `--ui-language=<code>`.

Making the language list data-driven, so that a translation is only a strings file plus one table entry, is on the roadmap
and would be a very welcome contribution. If you want to translate, open an **Add a language** issue first so that we can
coordinate this work.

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
