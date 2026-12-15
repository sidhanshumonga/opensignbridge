#!/usr/bin/env bash
# Build OpenSignBridge.app from the Swift package.
#
#   scripts/build-app.sh                 # release build, ad-hoc signed
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
#
# Ad-hoc signing changes the app's identity on every build, so macOS will ask for Accessibility
# again after each rebuild. Sign with a stable identity (even a self-signed one) to avoid that.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
IDENTITY="${SIGN_IDENTITY:--}"
APP="build/OpenSignBridge.app"

swift build -c "$CONFIG" --product OpenSignBridge
BIN="$(swift build -c "$CONFIG" --show-bin-path)/OpenSignBridge"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/OpenSignBridge"
cp Resources/Info.plist "$APP/Contents/Info.plist"

codesign --force --options runtime \
  --entitlements Resources/OpenSignBridge.entitlements \
  --sign "$IDENTITY" "$APP"

echo "Built $APP"
