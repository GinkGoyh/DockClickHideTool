#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"

if [[ -f "$ENV_FILE" ]]; then
  set -a
  source "$ENV_FILE"
  set +a
fi

APP_NAME="DockClickHideTool"
BUNDLE_ID="local.mactools.DockClickHideTool.fresh"
SOURCE_APP="$ROOT_DIR/dist/$APP_NAME.app"
TARGET_DIR="${APP_INSTALL_DIR:-$HOME/Applications}"
TARGET_APP="$TARGET_DIR/$APP_NAME.app"
RESET_ACCESSIBILITY="${RESET_ACCESSIBILITY:-true}"

if [[ ! -d "$SOURCE_APP" ]]; then
  echo "App bundle not found: $SOURCE_APP"
  echo "Run ./Scripts/build-app.sh first."
  exit 1
fi

/bin/mkdir -p "$TARGET_DIR"

if [[ -d "$TARGET_APP" ]]; then
  /bin/mkdir -p "$TARGET_APP/Contents/MacOS" "$TARGET_APP/Contents/Resources"
  /bin/cp "$SOURCE_APP/Contents/MacOS/$APP_NAME" "$TARGET_APP/Contents/MacOS/$APP_NAME"
  /bin/cp "$SOURCE_APP/Contents/Info.plist" "$TARGET_APP/Contents/Info.plist"
  if [[ -d "$SOURCE_APP/Contents/Resources" ]]; then
    /bin/cp -R "$SOURCE_APP/Contents/Resources/." "$TARGET_APP/Contents/Resources/"
  fi
else
  /bin/cp -R "$SOURCE_APP" "$TARGET_APP"
fi

/usr/bin/codesign --force --deep --sign - "$TARGET_APP"

if [[ "$RESET_ACCESSIBILITY" == "true" ]]; then
  echo "Resetting old Accessibility permission for $BUNDLE_ID..."
  /usr/bin/tccutil reset Accessibility "$BUNDLE_ID" || true
fi

echo "Installed app at: $TARGET_APP"
