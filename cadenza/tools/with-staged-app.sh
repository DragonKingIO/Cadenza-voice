#!/bin/bash
# Runs the app from the staged package without leaving a launchable copy behind: unpacks into a temporary folder, runs one
# command line, removes the copy and unregisters it from Launch Services.
#
#   cadenza/tools/with-staged-app.sh --selftest
#   cadenza/tools/with-staged-app.sh --suites                       # every self-test suite
#   cadenza/tools/with-staged-app.sh --inspect-page=1               # open a settings page next to the installed app
#
# Only modes that never ask macOS about permissions are accepted (TCC.isolatedPrefixes in src/TCC.swift): a copy signed
# differently from the installed app that asks makes macOS drop the installed app's grants. An --inspect-page run gets
# its own temporary data folder unless you pass --data-dir.
# CADENZA_STAGED_ZIP names another package. A package built from other sources than this checkout's is refused.
set -euo pipefail
cd "$(dirname "$0")/.."
ZIP="${CADENZA_STAGED_ZIP:-$PWD/build/stage.noindex/Cadenza.app.zip}"
[ "$#" -gt 0 ] || { echo "usage: $0 --suites | <isolated mode flag> [arguments]" >&2; exit 64; }

PREFIXES=$(sed -n 's/.*static let isolatedPrefixes = \[\(.*\)\].*/\1/p' src/TCC.swift | tr -d '" ' | tr ',' ' ')
[ -n "$PREFIXES" ] || { echo "ERROR: cannot read the isolated modes from src/TCC.swift" >&2; exit 2; }
if [ "$1" != "--suites" ]; then
    ISOLATED=false
    for argument in "$@"; do
        for prefix in $PREFIXES; do
            case "$argument" in "$prefix"*) ISOLATED=true ;; esac
        done
    done
    [ "$ISOLATED" = true ] || { echo "ERROR: refusing to run a staged copy without an isolated mode ($PREFIXES)" >&2; exit 65; }
fi
[ -f "$ZIP" ] || { echo "ERROR: no staged package at $ZIP (run ./cadenza/build.sh --stage-only)" >&2; exit 66; }

WORK=$(mktemp -d "${TMPDIR:-/tmp}/cadenza-staged.XXXXXX")
cleanup() {
    for copy in "$WORK"/app/*.app; do
        if [ -e "$copy" ]; then /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$copy" >/dev/null 2>&1 || true; fi
    done
    rm -rf "$WORK" || true
}
trap cleanup EXIT
mkdir "$WORK/app"
ditto -x -k "$ZIP" "$WORK/app"
APP=$(ls -d "$WORK"/app/*.app | head -1)
# The isolated modes above were read from this checkout, so the package has to come from the same sources.
BUILT=$(/usr/libexec/PlistBuddy -c 'Print :CadenzaSourceStamp' "$APP/Contents/Info.plist" 2>/dev/null || true)
if [ "$BUILT" != "$(./tools/source-stamp.sh)" ]; then
    echo "ERROR: $ZIP was not built from the sources in this checkout; run ./cadenza/build.sh --stage-only" >&2
    exit 67
fi
# Some suites compare files in the checkout by relative path, so they run from the repository root.
cd ..
if [ "$1" = "--suites" ]; then
    STATUS=0; ./cadenza/tools/run-selftests.sh "$APP" || STATUS=$?
    exit "$STATUS"
fi
EXTRA=()
case " $* " in
    *" --inspect-page="*) case " $* " in *" --data-dir="*) ;; *) EXTRA=("--data-dir=$WORK/data") ;; esac ;;
esac
STATUS=0
"$APP/Contents/MacOS/Cadenza" "$@" ${EXTRA[@]+"${EXTRA[@]}"} || STATUS=$?
exit "$STATUS"
