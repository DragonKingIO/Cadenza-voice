# Naming

- English UI and documents: **Cadenza** (capital C only). Simplified Chinese: **随言**. Traditional Chinese: **隨言**.
  Every other interface language uses **Cadenza**.
- Never show both product names in one UI or document. Exceptions: copyright lines and repository URLs.
- English UI contains no Chinese anywhere, including permission prompts and text written in code.
  The same holds for every other interface that is not written with Chinese characters (Japanese and Chinese are).
- English tagline: **Speak where you type.** Chinese tagline: **随口说，随处写。**
- English subtitle: **Open-source voice typing for macOS.** Chinese subtitle: **在光标所在的地方，开口就是输入。**
- Use provider names as text; never use provider logos or imply endorsement.
- New technical identifiers are brand-neutral. Existing ones are frozen.
- The tagline describes the intended experience, not verified compatibility with every application. Documentation must state actual limitations.
- Feature lists and release notes include only implemented behavior, clearly distinguishing integration tests from unit tests.

The Traditional Chinese tagline is **隨口說，隨處寫。** Only the English and Simplified Chinese wording above is approved
editorial copy; the other translations, taglines included, are machine-produced and not yet reviewed by native speakers.
Say so when listing languages. Preview the languages you touched after building. Finder and Dock may cache display names.

`cadenza/tools/check-rules.py` and `--check-brand-resources` hold the code and the translations to these names.
