#!/bin/bash
# Only declarations from the same Apache-2.0 release as the linked library.
# Override SHERPA_CXX_HEADERS to use a previously downloaded csrc directory.
set -euo pipefail
cd "$(dirname "$0")/.."
version=v1.13.8
root=third_party/qwen-headers
headers="$root/sherpa-onnx/csrc"
manifest() {
    cat <<'SHAS'
bc3a51c1dfa0d967f97cd3173c21785e9c9f35d3e739e5cfd67197ad0c0675e0  context-graph.h
98d7cced1049d2dcaca085d8b309e7296d8b6f811db8c8f0762907d4fd31d66e  features.h
697f7d53daeee5923eeb802c3da132f849306f262359fc6d31a8b9f67a2c0448  log.h
dbb7f437b0ef88948a33546b00d1c965d6771e1ca0541b6aec739315348c5d11  offline-stream.h
4b47180282c7b1694261d9b42f81c7c494c664b2d38908c04adaec7ec9044a7c  parse-options.h
7ad9db278f04b918ed45f2da6e9ab29805b7c7d5b808b640d18267acdfb19d4c  qwen-asr-tokenizer.h
SHAS
}
if [ "${1:-}" = --verify ]; then
    [ "$(cat "$root/.sherpa-version")" = "$version" ]
    (cd "$headers" && manifest | shasum -a 256 -c -)
    exit
fi
work=$(mktemp -d /tmp/cadenza-qwen.XXXXXX)
trap 'rm -rf "$work"' EXIT
while read -r digest file; do
    if [ -n "${SHERPA_CXX_HEADERS:-}" ]; then
        cp "$SHERPA_CXX_HEADERS/$file" "$work/$file"
    else
        curl -fsSL --retry 3 -o "$work/$file" "https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/$version/sherpa-onnx/csrc/$file"
    fi
    [ "$(shasum -a 256 "$work/$file" | awk '{print $1}')" = "$digest" ] || { echo "Invalid $file" >&2; exit 1; }
done < <(manifest)
mkdir -p "$headers"
cp "$work"/*.h "$headers/"
echo "$version" > "$root/.sherpa-version"
