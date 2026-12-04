#!/bin/bash
# Refuses to let this source tree replace an installed app that has interface strings the tree lacks. Such an app is a
# newer build, or a build with features that are not in this tree; installing over it would take their entry points away.
#
#   cadenza/tools/check-install-target.sh <installed.app> <resources directory of the source tree>
#
# CADENZA_ALLOW_REMOVING_STRINGS=1 allows it, for a release that really removed those strings.
set -euo pipefail
APP="${1:?usage: check-install-target.sh <installed.app> <source resources directory>}"
SOURCE="${2:?usage: check-install-target.sh <installed.app> <source resources directory>}"
INSTALLED="$APP/Contents/Resources/en.lproj/Localizable.strings"
[ -d "$APP" ] || exit 0
[ -f "$INSTALLED" ] || { echo "ERROR: cannot read the strings of $APP; not replacing it" >&2; exit 1; }
keys() { plutil -convert xml1 -o - "$1" | sed -n 's|.*<key>\(.*\)</key>.*|\1|p' | LC_ALL=C sort -u; }
WORK=$(mktemp -d "${TMPDIR:-/tmp}/cadenza-target.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
keys "$INSTALLED" > "$WORK/installed"
keys "$SOURCE/en.lproj/Localizable.strings" > "$WORK/source"
LC_ALL=C comm -23 "$WORK/installed" "$WORK/source" > "$WORK/lost"
COUNT=$(wc -l < "$WORK/lost" | tr -d ' ')
if [ "$COUNT" -eq 0 ]; then exit 0; fi
if [ "${CADENZA_ALLOW_REMOVING_STRINGS:-}" = "1" ]; then
    echo "NOTE: replacing an app that has $COUNT strings this tree lacks (CADENZA_ALLOW_REMOVING_STRINGS=1)"
    exit 0
fi
echo "ERROR: $APP has $COUNT interface strings that this source tree does not, for example:" >&2
head -5 "$WORK/lost" | sed 's/^/    /' >&2
echo "It is a newer or a different build. Build from the source tree it came from, or use --stage-only." >&2
exit 1
