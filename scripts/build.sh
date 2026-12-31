#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

VERSION="${1:-1.0.0}"
BUILD_NUM="${2:-1}"
MODE="${3:-both}" # dev | local | both

echo "Compilation Swift (release)…"
CLANG_MODULE_CACHE_PATH=/tmp/mring-clang-cache SWIFTPM_MODULECACHE_OVERRIDE=/tmp/mring-swift-cache \
    swift build -c release --build-system native --disable-sandbox --scratch-path /tmp/mring-build

BIN="/tmp/mring-build/release/mRING"
[ -x "$BIN" ] || { echo "Binaire introuvable : $BIN" >&2; exit 1; }

make_bundle() {
    local TARGET_APP="$1"
    local BUNDLE_ID="$2"
    local DISPLAY_NAME="$3"

    rm -rf "$TARGET_APP"
    mkdir -p "$TARGET_APP/Contents/MacOS" "$TARGET_APP/Contents/Resources"
    cp "$BIN" "$TARGET_APP/Contents/MacOS/mRING"
    chmod +x "$TARGET_APP/Contents/MacOS/mRING"

    if [ -f "$ROOT/assets/AppIcon.icns" ]; then
        cp "$ROOT/assets/AppIcon.icns" "$TARGET_APP/Contents/Resources/AppIcon.icns"
    fi
    if [ -d "$ROOT/assets/fonts" ]; then
        mkdir -p "$TARGET_APP/Contents/Resources/fonts"
        cp -R "$ROOT/assets/fonts/"* "$TARGET_APP/Contents/Resources/fonts/"
    fi

    cat > "$TARGET_APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>fr</string>
    <key>CFBundleExecutable</key>
    <string>mRING</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${DISPLAY_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUM}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>mRING lit la sélection Finder pour proposer la roue de conversion adaptée au type de fichier.</string>
    <key>NSServices</key>
    <array>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>Ouvrir dans mRING</string>
            </dict>
            <key>NSMessage</key>
            <string>openInMRing</string>
            <key>NSPortName</key>
            <string>mRING</string>
            <key>NSSendTypes</key>
            <array>
                <string>public.file-url</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

    if [ -x "/Volumes/OWC 6To/TAF/DEV/_TOOLS/sign_app.sh" ]; then
        "/Volumes/OWC 6To/TAF/DEV/_TOOLS/sign_app.sh" "$TARGET_APP" "$VERSION"
    else
        codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$TARGET_APP"
    fi
}

if [ "$MODE" = "dev" ] || [ "$MODE" = "both" ]; then
    rm -rf "$HOME/Library/Application Support/mRING-dev"
    mkdir -p "$ROOT/build"
    make_bundle "$ROOT/build/mRING.dev.app" "fr.stephan.mring.dev" "mRING Dev"
    echo "Build .dev prêt : $ROOT/build/mRING.dev.app"
fi

if [ "$MODE" = "local" ] || [ "$MODE" = "both" ]; then
    DEST="${INSTALL_DIR:-$HOME/Applications/Applications Personnelles}"     # publication : ailleurs que dans les applis
    mkdir -p "$DEST"
    make_bundle "$DEST/mRING.app" "fr.stephan.mring" "mRING"
    echo "Installation locale prête : $DEST/mRING.app"
fi
