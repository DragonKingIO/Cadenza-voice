# onnxruntime C API headers (vendored)

Interface declarations only, MIT License, Copyright (c) Microsoft Corporation (see the header of each file).
Version: onnxruntime v1.28.2, the same version as the static library inside the pinned sherpa-onnx archive.

They are kept in this repository because the upstream raw-file URLs started returning 404 on 2026-11-27, which broke
`tools/fetch-sherpa-onnx.sh` and CI. `tools/fetch-sherpa-onnx.sh` still checks the pinned SHA-256 of every file.
