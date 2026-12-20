#!/bin/sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(dirname "$SCRIPT_DIR")
CONFIGURATION=${1:-debug}

cd "$ROOT_DIR"
swift build -c "$CONFIGURATION"
BIN_DIR=$(swift build -c "$CONFIGURATION" --show-bin-path)
APP_DIR="$ROOT_DIR/.build/FreeHarbor.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/FreeHarbor" "$APP_DIR/Contents/MacOS/FreeHarbor"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT_DIR/Resources/catalog.json" "$APP_DIR/Contents/Resources/catalog.json"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
chmod +x "$APP_DIR/Contents/MacOS/FreeHarbor"
codesign --force --sign - "$APP_DIR" >/dev/null
touch "$APP_DIR"
printf '%s\n' "$APP_DIR"
