#!/usr/bin/env bash
# Build OpenSignBridge.app from the Swift package.
#
#   scripts/build-app.sh                 # release build, ad-hoc signed
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
#
# Ad-hoc builds pin their designated requirement to the bundle ID, so permission grants survive
# rebuilds. Use a real SIGN_IDENTITY for anything you distribute.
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
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The pretrained ASL model; the app compiles it on first launch.
if [[ -d Models/OSB-ASL.mlpackage ]]; then cp -R Models/OSB-ASL.mlpackage "$APP/Contents/Resources/"; fi

SIGN_ARGS=(--force --options runtime --entitlements Resources/OpenSignBridge.entitlements --sign "$IDENTITY")
if [[ "$IDENTITY" == "-" ]]; then
  # An ad-hoc signature's default designated requirement is the exact code hash, so macOS's
  # Accessibility and Camera grants silently stop matching after every rebuild (the toggle in
  # System Settings still shows ON). Pin the requirement to the bundle identifier instead, so
  # local builds keep their grants. Release builds should use a real SIGN_IDENTITY.
  SIGN_ARGS+=(-r='designated => identifier "org.opensignbridge.OpenSignBridge"')
fi
codesign "${SIGN_ARGS[@]}" "$APP"

echo "Built $APP"
