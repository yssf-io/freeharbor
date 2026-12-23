#!/bin/sh
set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT_DIR=$(dirname "$SCRIPT_DIR")
CONFIGURATION=${1:-debug}

cd "$ROOT_DIR"
SDK_VERSION=$(xcrun --show-sdk-version)
SWIFT_LINK_FLAGS="-Xlinker -platform_version -Xlinker macos -Xlinker 14.0 -Xlinker $SDK_VERSION"
swift build -c "$CONFIGURATION" $SWIFT_LINK_FLAGS
BIN_DIR=$(swift build -c "$CONFIGURATION" $SWIFT_LINK_FLAGS --show-bin-path)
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
