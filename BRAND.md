# Naming

- English UI and documents: **Cadenza** (capital C only). Simplified Chinese: **随言**. Traditional Chinese: **隨言**.
- Never show both product names in one UI or document. Exceptions: copyright lines and repository URLs.
- English UI contains no Chinese anywhere, including permission prompts and text written in code.
- English tagline: **Speak where you type.** Chinese tagline: **随口说，随处写。**
- English subtitle: **Open-source voice typing for macOS.** Chinese subtitle: **在光标所在的地方，开口就是输入。**
- Use provider names as text; never use provider logos or imply endorsement.
- New technical identifiers are brand-neutral. Existing ones are frozen.
- The tagline describes the intended experience, not verified compatibility with every application. Documentation must state actual limitations.
- Feature lists and release notes include only implemented behavior, clearly distinguishing integration tests from unit tests.

The names and taglines above are approved editorial choices. There is no Traditional Chinese interface yet; do not claim one.
Finder and Dock may cache display names.

`cadenza/tools/check-rules.py` and `--check-brand-resources` hold the code and the translations to these names.
