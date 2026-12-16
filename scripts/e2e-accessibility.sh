#!/usr/bin/env bash
# End-to-end Accessibility test, run by the app itself.
#
# Launches OpenSignBridge.app through Launch Services (so macOS checks the APP's own Accessibility
# permission, not your terminal's), types a marker into a temporary TextEdit document through the
# real delivery path, and checks it arrived and the clipboard was restored.
#
#   scripts/e2e-accessibility.sh            # uses build/OpenSignBridge.app (builds it if missing)
#   REBUILD=1 scripts/e2e-accessibility.sh  # rebuild first
#
# The first run asks you to enable OpenSignBridge under System Settings › Privacy & Security ›
# Accessibility. If the switch is ON but the report says the permission is missing, the grant is
# from an older build: `tccutil reset Accessibility org.opensignbridge.OpenSignBridge`, then grant
# again. Don't click anything while it runs: it needs TextEdit to stay in front.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/OpenSignBridge.app
if [[ "${REBUILD:-0}" == "1" || ! -d "$APP" ]]; then
  scripts/build-app.sh >/dev/null
fi

REPORT="$(mktemp -t osb-ax-report)"
trap 'rm -f "$REPORT"' EXIT

# -n: new instance even if OSB is already running; -W: wait for it to exit.
open -n -W "$APP" --args --ax-selftest "$REPORT" || true

if [[ ! -s "$REPORT" ]]; then
  echo "✘ the app produced no report (did it crash, or was it quit?)"
  exit 1
fi
sed 's/^/  /' "$REPORT"
if grep -q '^PASS$' "$REPORT"; then
  echo "✔ Accessibility E2E passed"
else
  echo "✘ Accessibility E2E failed"
  exit 1
fi
