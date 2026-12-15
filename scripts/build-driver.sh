#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="${TIPTOUR_RUST_BIN:-$HOME/.cargo/bin}:$PATH:/opt/homebrew/bin:/usr/local/bin"
if ! command -v cargo >/dev/null; then
    echo "error: Install Rust 1.97.1 with rustup before building TipTour." >&2
    exit 1
fi
if ! command -v cmake >/dev/null; then
    echo "error: Install CMake to build local speech support." >&2
    exit 1
fi
version=0.76.3
digest=559349d1270b7de4ca7805f30aaf694c0320fe815c63e555ece7697dbcc38b70
cache="$PWD/.build/cua"
mkdir -p "$cache"
if [[ ! -f "$cache/$digest" || ! -d "$cache/rust" ]]; then
    temporary="$(mktemp -d "$cache/download.XXXXXX")"
    trap 'rm -rf "$temporary"' EXIT
    curl -fsSL --retry 3 "https://codeload.github.com/trycua/cua/tar.gz/refs/tags/cua-driver-rs-v$version" -o "$temporary/source.tgz"
    echo "$digest  $temporary/source.tgz" | shasum -a 256 --check
    tar -xzf "$temporary/source.tgz" -C "$temporary" --strip-components 3 '*/libs/cua-driver/rust'
    if [[ -d "$cache/rust" ]]; then mv "$cache/rust" "$temporary/previous"; fi
    mv "$temporary/rust" "$cache/rust"
    touch "$cache/$digest"
fi
# Homebrew and rustup can report the same compiler version but ship different macOS runtimes.
toolchain=$(rustc --print sysroot | shasum | cut -c1-12)
export CARGO_TARGET_DIR="$cache/target-$toolchain"
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-14.2}"
libraries=()
profile=debug
flags=()
if [[ "${CONFIGURATION:-Debug}" == Release ]]; then
    profile=release
    flags+=(--release)
fi
for architecture in ${ARCHS:-$(uname -m)}; do
    case "$architecture" in
        arm64) target=aarch64-apple-darwin ;;
        x86_64) target=x86_64-apple-darwin ;;
        *) echo "Unsupported architecture $architecture" >&2; exit 1 ;;
    esac
    if [[ ! -d "$(rustc --target "$target" --print target-libdir)" ]]; then
        echo "error: Missing Rust target. Run rustup target add $target." >&2
        exit 1
    fi
    cargo build --locked --manifest-path RustDriver/Cargo.toml --target "$target" ${flags[@]+"${flags[@]}"}
    libraries+=("$CARGO_TARGET_DIR/$target/$profile/libtiptour_driver.a")
done
output="${BUILT_PRODUCTS_DIR:-$cache}"
mkdir -p "$output"
lipo -create "${libraries[@]}" -output "$output/libtiptour_driver.a"
scripts/bundle-speech.sh
