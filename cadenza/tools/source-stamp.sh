#!/bin/bash
# Prints one hash of the Swift sources. build.sh writes it into the package, and with-staged-app.sh compares it, so that
# a package built from other sources (with other rules about asking macOS for permissions) is never launched.
set -euo pipefail
cd "$(dirname "$0")/.."
find src -type f -name '*.swift' | LC_ALL=C sort | while IFS= read -r file; do shasum -a 256 "$file"; done | shasum -a 256 | cut -d' ' -f1
