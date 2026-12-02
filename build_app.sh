#!/bin/bash
# Builds DiskSweep.app into ./build
#   ./build_app.sh                  -> universal (runs on Intel AND Apple Silicon M1/M2/M3/M4)
#   ARCH=x86_64 ./build_app.sh      -> Intel only
#   ARCH=arm64  ./build_app.sh      -> Apple Silicon only
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="DiskSweep"
ARCH="${ARCH:-universal}"
APP="build/$APP_NAME.app"

build_arch() {
    echo "▸ Compiling ($1, release)…" >&2
    swift build -c release --arch "$1" >&2
    echo "$(swift build -c release --arch "$1" --show-bin-path)/$APP_NAME"
}

if [ "$ARCH" = "universal" ]; then
    INTEL_BIN="$(build_arch x86_64)"
    ARM_BIN="$(build_arch arm64)"
    mkdir -p build
    lipo -create "$INTEL_BIN" "$ARM_BIN" -output "build/$APP_NAME-universal"
    BIN="build/$APP_NAME-universal"
else
    BIN="$(build_arch "$ARCH")"
fi

if [ ! -f Resources/AppIcon.icns ]; then
    echo "▸ Generating app icon…"
    TMP="$(mktemp -d)"
    swift scripts/make_icon.swift "$TMP/icon_1024.png" >/dev/null
    ICONSET="$TMP/AppIcon.iconset"
    mkdir -p "$ICONSET"
    for s in 16 32 128 256 512; do
        sips -z $s $s "$TMP/icon_1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
        sips -z $((s*2)) $((s*2)) "$TMP/icon_1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
    rm -rf "$TMP"
fi

echo "▸ Assembling $APP…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

echo "▸ Signing (ad-hoc)…"
codesign --force --sign - "$APP"

echo "✔ Built $APP ($(lipo -archs "$APP/Contents/MacOS/$APP_NAME"))"
echo "  Run it:      open \"$APP\""
echo "  Install it:  cp -R \"$APP\" /Applications/"
