#!/usr/bin/env bash
# End-to-end test of the packaged app.
#
# Launches build/OpenSignBridge.app headless with `--replay <fixture>`. The app feeds the recorded
# hand frames through its real model in real time (timers, confirmation gate, dry-run delivery,
# HUD), writes what happened, and quits. The app's event stream must match what the core engine
# produces for the same fixture (osb-replay --untimed), and every send must reach the delivery layer.
#
#   scripts/e2e-app.sh              # build, then run all E2E scenarios
#   SKIP_BUILD=1 scripts/e2e-app.sh
set -euo pipefail
cd "$(dirname "$0")/.."

FIXTURES=Tests/OSBCoreTests/Fixtures
SCENARIOS=(
  sentence-two-signs-then-confirm
  sentence-delete-last
  sign-then-confirm-sign
  sign-then-cancel-sign
  confirm-by-hotkey
  auto-send-clamped-to-two-seconds
  stop-gesture-cancels-auto-send
  stop-hotkey-mid-sign
  push-to-sign
  record-sample
  typing-at-keyboard
)
TIMEOUT=40

if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
  scripts/build-app.sh >/dev/null
fi
swift build --product osb-replay >/dev/null
REPLAY="$(swift build --show-bin-path)/osb-replay"
APP_BIN=build/OpenSignBridge.app/Contents/MacOS/OpenSignBridge

WORK="$(mktemp -d -t osb-e2e)"
trap 'rm -rf "$WORK"' EXIT
export OSB_SUPPORT_DIR="$WORK/support"   # never touch the user's vocabulary or targets

pass=0
fail=0
for name in "${SCENARIOS[@]}"; do
  session="$FIXTURES/$name.session.json"
  out="$WORK/$name.app.txt"

  "$APP_BIN" --replay "$session" --events-out "$out" >/dev/null 2>"$WORK/$name.stderr" &
  pid=$!
  waited=0
  while kill -0 "$pid" 2>/dev/null; do
    if (( waited >= TIMEOUT * 10 )); then
      kill "$pid" 2>/dev/null || true
      echo "✘ $name: app didn't finish within ${TIMEOUT}s"
      fail=$((fail + 1))
      continue 2
    fi
    sleep 0.1
    waited=$((waited + 1))
  done

  expected="$("$REPLAY" "$session" --untimed 2>/dev/null)"
  actual="$(grep '^event: ' "$out" | sed 's/^event: //' || true)"

  problems=()
  [[ "$expected" == "$actual" ]] || problems+=("event stream differs from core engine")

  # Every send the engine produced must have reached the delivery layer.
  sends=$(grep -c '^send ' <<<"$expected" || true)
  delivered=$(grep -c '^note: Sent “' "$out" || true)
  [[ "$sends" == "$delivered" ]] || problems+=("$sends send(s) but $delivered delivery note(s)")

  # An emergency stop must be reported to the user.
  if grep -q '^emergency stop' <<<"$expected"; then
    grep -Fqx 'note: Local request cancelled. No stop sent. dry run.' "$out" || problems+=("emergency stop not reported")
  fi

  if (( ${#problems[@]} == 0 )); then
    echo "✔ $name"
    pass=$((pass + 1))
  else
    echo "✘ $name: ${problems[*]}"
    echo "  expected (core):"; sed 's/^/    /' <<<"$expected"
    echo "  app log:";         sed 's/^/    /' "$out"
    fail=$((fail + 1))
  fi
done

echo
echo "$pass passed, $fail failed"
(( fail == 0 ))
