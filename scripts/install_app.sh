#!/bin/bash
# Build and install 吱吱, then register the installed copy with Launch Services.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

"$ROOT/scripts/build_app.sh" "${1:-release}"

APP_SRC="$ROOT/dist/吱吱.app"
# Prefer the standard /Applications folder when this account can write to it;
# otherwise install per-user, which still appears in Launchpad and Spotlight.
if [ -n "${ZHIZHI_INSTALL_DIR:-}" ]; then
    APP_DEST_DIR="$ZHIZHI_INSTALL_DIR"
elif [ -w "/Applications" ]; then
    APP_DEST_DIR="/Applications"
else
    APP_DEST_DIR="$HOME/Applications"
fi
APP_DEST="$APP_DEST_DIR/吱吱.app"
mkdir -p "$APP_DEST_DIR"

echo "==> Installing to $APP_DEST"
if [ -e "$APP_DEST" ] && [ "$APP_DEST" != "$APP_SRC" ]; then
    echo "Replacing the previously installed copy of 吱吱."
fi
rm -rf "$APP_DEST"
/usr/bin/ditto "$APP_SRC" "$APP_DEST"
# Register with Launch Services so Spotlight and Launchpad find it right away.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DEST" >/dev/null 2>&1 || true

echo "==> Installed. Open it from Launchpad / Spotlight, or run: open \"$APP_DEST\""
