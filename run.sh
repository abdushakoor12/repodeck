#!/usr/bin/env bash
# Builds RepoDeck and opens it in a macOS window.
#   ./run.sh [path-to-repo]     BUILD_ONLY=1 builds without launching.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
vendor=$here/vendor/flosprey
out=$here/target/macos
mkdir -p "$out"

# Flosprey is not committed here: fetch the pinned commit on first run.
if [ ! -d "$vendor" ]; then
    GIT_LFS_SKIP_SMUDGE=1 git clone -q https://github.com/Nimblesite/flosprey.git "$vendor"
    git -C "$vendor" checkout -q 272c1fc18a39e698087e096b3951280f808e094a
fi

"$("$vendor/scripts/osprey-compiler.sh")" build "$here" --target=macos --memory=arc --quiet --no-warnings -o "$out/app.a"

# Our patched copy of Flosprey's native host (native/README.md): command runner, mouse wheel, desktop window.
capi=$("$vendor/scripts/fetch-ferroui-capi.sh")
xcrun --sdk macosx clang -fobjc-arc -O2 -Wall -Wextra -Werror -target arm64-apple-macos13.0 -I "$capi/include" -I "$here/native" \
    "$here/native/host.c" "$here/native/macos.m" "$out/app.a" \
    -L "$capi/lib" -lferroui_capi -Xlinker -rpath -Xlinker "$capi/lib" \
    -framework AppKit -framework Foundation -framework CoreFoundation -o "$out/repodeck"
[ "${BUILD_ONLY:-0}" = "1" ] && exit 0

fonts=${OSPREY_FLUTTER_FONTS:-}
if [ -z "$fonts" ]; then
    command -v flutter >/dev/null || { echo "set OSPREY_FLUTTER_FONTS or put flutter on PATH" >&2; exit 1; }
    flutter=$(command -v flutter)
    fonts=$(cd "$(dirname "$(readlink -f "$flutter")")/.." && pwd)/bin/cache/artifacts/material_fonts
fi
if [ $# -gt 0 ]; then export REPODECK_REPO=$(cd "$1" && pwd); fi
exec "$out/repodeck" --title "RepoDeck" --fonts "$fonts"
