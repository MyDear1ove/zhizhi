#!/bin/bash
# Build the native 吱吱 app, generate its icon, and assemble dist/吱吱.app.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
echo "==> Building ZhiZhi ($CONFIG)"
swift build -c "$CONFIG" --product ZhiZhi

SWIFT_BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN="$SWIFT_BIN_DIR/ZhiZhi"
APP="$ROOT/dist/吱吱.app"

if [ ! -f "$ROOT/Resources/AppIcon.icns" ]; then
    echo "==> Rendering application icon"
    ICONSET="$ROOT/.build/AppIcon.iconset"
    rm -rf "$ICONSET"
    swift "$ROOT/scripts/make_icon.swift" "$ICONSET"
    /usr/bin/iconutil -c icns "$ICONSET" -o "$ROOT/Resources/AppIcon.icns"
fi

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ZhiZhi"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"
/usr/bin/plutil -lint "$APP/Contents/Info.plist" >/dev/null
/usr/bin/codesign --force --deep --sign - "$APP" >/dev/null
echo "==> Built $APP"
