#!/bin/sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(dirname "$SCRIPT_DIR")
CONFIGURATION=${1:-debug}

cd "$ROOT_DIR"
swift build -c "$CONFIGURATION"
BIN_DIR=$(swift build -c "$CONFIGURATION" --show-bin-path)
APP_DIR="$ROOT_DIR/.build/QBitMac.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/QBitMac" "$APP_DIR/Contents/MacOS/QBitMac"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT_DIR/Resources/catalog.json" "$APP_DIR/Contents/Resources/catalog.json"
chmod +x "$APP_DIR/Contents/MacOS/QBitMac"
codesign --force --sign - "$APP_DIR" >/dev/null
printf '%s\n' "$APP_DIR"
