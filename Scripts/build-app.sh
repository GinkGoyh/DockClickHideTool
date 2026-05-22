#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="DockClickHideTool"
APP_BUNDLE_PATH="$ROOT_DIR/dist/$APP_NAME.app"
SOURCE_FILE="$ROOT_DIR/Sources/DockClickHideTool/main.swift"
BIN_PATH="$APP_BUNDLE_PATH/Contents/MacOS/$APP_NAME"

cd "$ROOT_DIR"

/bin/rm -rf "$APP_BUNDLE_PATH"
/bin/mkdir -p "$APP_BUNDLE_PATH/Contents/MacOS" "$APP_BUNDLE_PATH/Contents/Resources"

xcrun swiftc -O "$SOURCE_FILE" \
    -framework AppKit \
    -framework ApplicationServices \
    -framework IOKit \
    -o "$BIN_PATH"

/bin/cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE_PATH/Contents/Info.plist"
/bin/chmod +x "$BIN_PATH"

/usr/bin/codesign --force --deep --sign - "$APP_BUNDLE_PATH"

echo "Built app bundle at: $APP_BUNDLE_PATH"
