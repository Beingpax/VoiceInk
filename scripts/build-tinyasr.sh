#!/usr/bin/env bash

# Builds tinyasr.xcframework from the Telegram TinyASR sources, the same way
# `make whisper` prepares whisper.xcframework. The library and its model files
# are versioned together, so the sources are pinned to one commit.

set -euo pipefail

# dkaraush/tinyasr at "Update README.md: Zipformer mention", just after the license changed from GPL-v3 to
# Apache 2.0 and after the API settled on one language per recognition (library version 10).
TINYASR_REVISION="${VOICEINK_TINYASR_REVISION:-c2e03f26442ab2e4b9e14c3919a85eede2f86d84}"
TINYASR_REPOSITORY="${VOICEINK_TINYASR_REPOSITORY:-https://github.com/dkaraush/tinyasr.git}"
DEPS_DIR="${VOICEINK_TINYASR_DEPS_DIR:-$HOME/VoiceInk-Dependencies}"
TINYASR_DIR="$DEPS_DIR/tinyasr"
SOURCE_DIR="$TINYASR_DIR/source"
FRAMEWORK_PATH="$TINYASR_DIR/tinyasr.xcframework"
REVISION_STAMP="$TINYASR_DIR/revision"
TARGETS="${VOICEINK_TINYASR_TARGETS:-aarch64-apple-darwin x86_64-apple-darwin}"

# A revision change rebuilds; otherwise the existing framework is kept, like whisper.xcframework.
if [[ -d "$FRAMEWORK_PATH" && "$(cat "$REVISION_STAMP" 2>/dev/null)" == "$TINYASR_REVISION" ]]; then
    echo "tinyasr.xcframework already built at $FRAMEWORK_PATH, skipping build"
    exit 0
fi

for command in git cargo xcodebuild; do
    if ! command -v "$command" >/dev/null 2>&1; then
        echo "error: $command is not installed" >&2
        [[ "$command" == "cargo" ]] && echo "Install Rust from https://rustup.me, then rerun." >&2
        exit 1
    fi
done

# A full commit hash keeps model files and library in step; a branch name would float.
if [[ ! "$TINYASR_REVISION" =~ ^[0-9a-f]{40}$ ]]; then
    echo "error: TINYASR_REVISION must be a full commit hash" >&2
    exit 1
fi
for target in $TARGETS; do
    if [[ ! "$target" =~ ^[a-z0-9_]+-apple-darwin$ ]]; then
        echo "error: unsupported Rust target: $target" >&2
        exit 1
    fi
done

mkdir -p "$TINYASR_DIR"

echo "Fetching tinyasr sources at $TINYASR_REVISION..."
rm -rf "$SOURCE_DIR"
mkdir -p "$SOURCE_DIR"
git -C "$SOURCE_DIR" init --quiet
git -C "$SOURCE_DIR" remote add origin "$TINYASR_REPOSITORY"
# The models add about 1.3 GB; only the sources are needed to build.
git -C "$SOURCE_DIR" config core.sparseCheckout true
git -C "$SOURCE_DIR" sparse-checkout set --no-cone '/src/' '/include/' '/Cargo.toml' '/LICENSE'
git -C "$SOURCE_DIR" fetch --quiet --depth 1 --filter=blob:none origin "$TINYASR_REVISION"
git -C "$SOURCE_DIR" checkout --quiet FETCH_HEAD

# VoiceInk ships in a closed-source app, so refuse a source tree that predates the relicensing.
if ! grep -q "Apache License" "$SOURCE_DIR/LICENSE"; then
    echo "error: $TINYASR_REVISION is not Apache 2.0 licensed; pick a later revision" >&2
    exit 1
fi

# The x86_64 slice is not installed by default; adding it is idempotent.
if command -v rustup >/dev/null 2>&1; then
    for target in $TARGETS; do
        rustup target add "$target" >/dev/null
    done
fi

LIBRARIES=()
for target in $TARGETS; do
    echo "Building libtinyasr.a for $target..."
    # No embedded bitcode: Rust ships a newer LLVM than Xcode's tools can read, and that bitcode
    # only serves cross-crate inlining, which this single-crate library does not need.
    CARGO_PROFILE_RELEASE_LTO=false RUSTFLAGS="-C embed-bitcode=no" \
        cargo build --manifest-path "$SOURCE_DIR/Cargo.toml" --release --features c-api --target "$target" --quiet
    LIBRARY="$SOURCE_DIR/target/$target/release/libtinyasr.a"
    if [[ ! -f "$LIBRARY" ]]; then
        echo "error: cargo did not produce $LIBRARY" >&2
        exit 1
    fi
    LIBRARIES+=("$LIBRARY")
done

STAGE_DIR="$TINYASR_DIR/stage"
rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR/include"
cp "$SOURCE_DIR/include/tinyasr.h" "$SOURCE_DIR/include/tinylid.h" "$STAGE_DIR/include/"

# A module map lets Swift `import tinyasr` from the static library.
cat >"$STAGE_DIR/include/module.modulemap" <<'EOF'
module tinyasr {
    header "tinyasr.h"
    header "tinylid.h"
    export *
}
EOF

if [[ "${#LIBRARIES[@]}" -gt 1 ]]; then
    lipo -create -output "$STAGE_DIR/libtinyasr.a" "${LIBRARIES[@]}"
else
    cp "${LIBRARIES[0]}" "$STAGE_DIR/libtinyasr.a"
fi

# Fail here rather than at link time if a revision drops or renames the C API.
# Apple's nm cannot read the bitcode Rust bundles from its precompiled std, so it reports errors
# for those members; the symbols of the library itself are listed regardless.
EXPORTED_SYMBOLS="$(nm -gU "$STAGE_DIR/libtinyasr.a" 2>/dev/null || true)"
for symbol in tinyasr_version tinyasr_load_file tinyasr_set_threads tinyasr_file_new tinylid_load tinylid_detect; do
    if ! grep -q " _$symbol\$" <<<"$EXPORTED_SYMBOLS"; then
        echo "error: libtinyasr.a is missing $symbol; check TINYASR_REVISION" >&2
        exit 1
    fi
done

rm -rf "$FRAMEWORK_PATH"
xcodebuild -create-xcframework \
    -library "$STAGE_DIR/libtinyasr.a" -headers "$STAGE_DIR/include" \
    -output "$FRAMEWORK_PATH" >/dev/null
rm -rf "$STAGE_DIR"
echo "$TINYASR_REVISION" >"$REVISION_STAMP"

echo "tinyasr.xcframework is ready at $FRAMEWORK_PATH"
