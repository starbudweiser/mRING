#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

VERSION="${1:-1.0.0}"
BUILD_NUM="${2:-4}"

echo "=== Tests unitaires ==="
CLANG_MODULE_CACHE_PATH=/tmp/mring-clang-cache SWIFTPM_MODULECACHE_OVERRIDE=/tmp/mring-swift-cache \
    swift test --build-system native --disable-sandbox --scratch-path /tmp/mring-build

echo "=== Compilation et installation locale ==="
"$ROOT/scripts/build.sh" "$VERSION" "$BUILD_NUM" local

echo "=== Notarisation Apple ==="
DIST="$ROOT/dist" "/Volumes/OWC 6To/TAF/DEV/_TOOLS/notarize_app.sh" "$HOME/Applications/Applications Personnelles/mRING.app"

echo "=== Release prête : $ROOT/dist/mRING.zip ==="
