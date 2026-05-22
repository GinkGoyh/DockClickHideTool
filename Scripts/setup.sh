#!/bin/zsh

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ENV_FILE="$ROOT_DIR/.env"
APP_NAME="DockClickHideTool"
BUNDLE_ID="local.mactools.DockClickHideTool.fresh"

if [[ -f "$ENV_FILE" ]]; then
  set -a
  source "$ENV_FILE"
  set +a
fi

APP_INSTALL_DIR="${APP_INSTALL_DIR:-$HOME/Applications}"
OPEN_AFTER_INSTALL="${OPEN_AFTER_INSTALL:-true}"
OPEN_ACCESSIBILITY_SETTINGS="${OPEN_ACCESSIBILITY_SETTINGS:-true}"
RESET_ACCESSIBILITY="${RESET_ACCESSIBILITY:-true}"
TARGET_APP="$APP_INSTALL_DIR/$APP_NAME.app"

cd "$ROOT_DIR"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "This tool only supports macOS."
  exit 1
fi

if ! /usr/bin/xcrun -find swiftc >/dev/null 2>&1; then
  echo "Swift compiler not found. Please install Xcode Command Line Tools first:"
  echo "  xcode-select --install"
  exit 1
fi

if ! /usr/bin/xcrun -find codesign >/dev/null 2>&1; then
  echo "codesign not found. Please install Xcode Command Line Tools first:"
  echo "  xcode-select --install"
  exit 1
fi

echo "Building $APP_NAME..."
/bin/zsh "$ROOT_DIR/Scripts/build-app.sh"

echo "Installing to $TARGET_APP..."
/bin/zsh "$ROOT_DIR/Scripts/install-app.sh"

if [[ "$OPEN_AFTER_INSTALL" == "true" ]]; then
  /usr/bin/pkill -f "$APP_NAME" || true
  /usr/bin/open "$TARGET_APP"
fi

if [[ "$OPEN_ACCESSIBILITY_SETTINGS" == "true" ]]; then
  /usr/bin/open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
fi

echo ""
echo "Setup complete."
echo "Next steps:"
echo "1. In System Settings -> Privacy & Security -> Accessibility, enable $APP_NAME."
echo "2. If $APP_NAME already appears enabled, turn it off and on again."
echo "3. Use the menu bar icon to pause, enable no-sleep, show the control window, or quit."
