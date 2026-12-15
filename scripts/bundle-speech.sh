#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
cache="$PWD/.build/speech"
filename=whisper-tiny-Q8_0.gguf
digest=325b9c7997cd1eff81ef709d55766565e71be696130cc3a3d444713798706834
revision=1bd61cda36bbd22c88fc5a33842498a6e1d30f45
mkdir -p "$cache"
verify_model() {
    echo "$digest  $1" | shasum -a 256 --check
}
if [[ ! -f "$cache/$filename" ]] || ! verify_model "$cache/$filename"; then
    temporary="$(mktemp "$cache/model.XXXXXX")"
    trap 'rm -f "$temporary"' EXIT
    curl -fsSL --retry 3 "https://huggingface.co/handy-computer/whisper-tiny-gguf/resolve/$revision/$filename" -o "$temporary"
    verify_model "$temporary"
    mv "$temporary" "$cache/$filename"
fi
if [[ -n "${TARGET_BUILD_DIR:-}" && -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]]; then
    destination="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
    mkdir -p "$destination"
    install -m 644 "$cache/$filename" "$destination/$filename"
fi
