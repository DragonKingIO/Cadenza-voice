#!/usr/bin/env python3
"""Copy keys that exist in the English table but not in another language into that language, with the English text.

    cadenza/tools/sync-strings.py            add the missing keys
    cadenza/tools/sync-strings.py --check    only list them; exit 1 if there are any

Every language must have every key (--check-brand-resources). Run this after adding a string, then translate what you can;
text that stays English is listed under the "Not translated yet" comment at the end of each file.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent / "resources"
# An entry may be followed on its line by a comment.
ENTRY = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"(?:[^"\\]|\\.)*";[ \t]*(?:/\*.*?\*/[ \t]*)*(?://[^\n]*)?$', re.M)
NOTE = "/* Not translated yet */"


def entries(path):
    return {m.group(1): m.group(0).rstrip() for m in ENTRY.finditer(path.read_text(encoding="utf-8"))}


def main():
    check = "--check" in sys.argv[1:]
    english = entries(ROOT / "en.lproj" / "Localizable.strings")
    missing_total = 0
    for table in sorted(ROOT.glob("*.lproj/Localizable.strings")):
        have = entries(table)
        missing = [line for key, line in english.items() if key not in have]
        if not missing:
            continue
        missing_total += len(missing)
        print(f"{table.parent.name}: {len(missing)} missing")
        if check:
            for line in missing:
                print("  " + line)
        else:
            text = table.read_text(encoding="utf-8").rstrip("\n")
            if NOTE not in text:
                text += "\n\n" + NOTE
            table.write_text(text + "\n" + "\n".join(missing) + "\n", encoding="utf-8")
    if missing_total == 0:
        print("every language has every key")
    return 1 if check and missing_total else 0


if __name__ == "__main__":
    sys.exit(main())
