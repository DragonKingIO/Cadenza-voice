# Naming

- English UI and documents: **Cadenza** (capital C only). Simplified Chinese: **随言**. Traditional Chinese: **隨言**.
  Every other interface language uses **Cadenza**.
- Never show both product names in one UI. Exceptions: copyright lines and repository URLs.
- English tagline: **Speak where you type.** Chinese tagline: **随口说，随处写。**
- English subtitle: **Open-source voice typing for macOS.** Chinese subtitle: **在光标所在的地方，开口就是输入。**
- English UI must contain no Chinese, including provider names, permission prompts, errors, tooltips, and accessibility announcements.
  The same holds for every other interface that is not written with Chinese characters (Japanese and Chinese are).
- Use provider names as text; never use provider logos or imply endorsement.
- User-visible product names in code must come from `Brand.name`; sentences use localized `%@` placeholders. Names belong in localization resources, not Swift literals.
- New technical identifiers must be brand-neutral. The Bundle ID (`local.cadenza.app`), executable (`Cadenza`), Keychain service (`Cadenza`) and support folder (`~/Library/Application Support/Cadenza`) were renamed from the historical name on 2026-10-06 at the maintainer's request; `LegacyMigration` carries existing data across. These, the signing identity, and the installed path are compatibility identities again from now on: freeze them. Do not rename them during localization or branding.
- Localized display names may change; technical identities must not change with the language.
- The tagline describes the intended experience, not verified compatibility with every application. Documentation must state actual limitations.
- Feature lists and release notes include only implemented behavior, clearly distinguishing integration tests from unit tests.

## Localization

The names and taglines above are approved editorial choices. `Brand.swift` reads the localized name and tagline from the language resources.

Every interface language (English, Simplified and Traditional Chinese, Japanese, Korean, German, Spanish, French, Brazilian
Portuguese, Russian) must have complete `Localizable.strings` and `InfoPlist.strings`. The Traditional Chinese tagline is
**隨口說，隨處寫。** Only the English and Simplified Chinese wording is approved editorial copy; the other translations,
taglines included, are machine-produced and not yet reviewed by native speakers. Say so when listing languages.

The build must explicitly copy `.lproj` directories into `Contents/Resources`; validate the packaged strings and preview the languages you touched after building. Finder and Dock may cache display names.
