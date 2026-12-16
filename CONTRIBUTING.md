# Contributing to OpenSignBridge

Thanks for helping. OSB exists for Deaf and hard-of-hearing people who sign, so this guide starts with the contributions that help them most. Code comes after.

- [1. Try it and tell us what's wrong](#1-try-it-and-tell-us-whats-wrong)
- [2. Report a bug](#2-report-a-bug)
- [3. Contribute code](#3-contribute-code)
- [Testing](#testing)
- [Safety invariants](#safety-invariants)
- [Adding a target preset](#adding-a-target-preset)
- [Pull requests](#pull-requests)

Everyone taking part agrees to the [Code of Conduct](CODE_OF_CONDUCT.md).

## 1. Try it and tell us what's wrong

If you sign, your experience shapes this project more than any pull request. Open a **Signer feedback** issue and tell us, in whatever detail you like:

- which sign language you use (ASL, BSL, ISL, LSF, Auslan…), and whether you're Deaf, hard of hearing, CODA, an interpreter or a learner;
- whether "hands in zone" segmentation fits how you sign at a desk, or whether push-to-sign works better;
- whether the stop gesture (both open hands raised high and held still) clashes with anything in your signing;
- which commands you would actually use with an AI agent;
- anything that felt wrong, slow, patronizing or inaccessible.

Written English isn't required. Video links, or feedback through an interpreter, are welcome.

## 2. Report a bug

Recognition bugs are much easier to fix when we can replay them:

1. In the menu, choose **Capture debug session**.
2. Reproduce the problem.
3. Choose **Stop capture and save**. Finder opens on the saved `.json` file.
4. Attach the file to a **Bug report** issue.

A session contains **hand-joint coordinates, your inputs and your vocabulary. It contains no video and no images.** Still, it's a record of your signing. Attach one only if you're comfortable with that.

Maintainers replay it with:

```bash
swift run osb-replay path/to/capture.json
```

## 3. Contribute code

### Setup

macOS 26+ and Xcode 26+. No other dependencies.

```bash
swift build                 # library, app, CLI
swift test                  # unit + regression tests
scripts/build-app.sh        # build/OpenSignBridge.app
scripts/e2e-app.sh          # end-to-end tests against the packaged app
```

Opening `Package.swift` in Xcode works for editing and running tests. To run the app itself, use `scripts/build-app.sh`: the camera and Accessibility permissions need a real `.app` bundle with its Info.plist.

### Where things go

- **`OSBCore`** holds all decision logic: what counts as a sign, a stop, a match, a send. It has no SwiftUI and no camera code. If you're changing *behaviour*, the change belongs here, where it can be tested.
- **`OpenSignBridge`** (the app) wires camera frames into `BridgeEngine` and engine events into the HUD and delivery. Keep logic out of it.
- **`OSBCore/Injection`** is the only code that sends keystrokes or touches other apps. Changes here get extra review (see [Safety invariants](#safety-invariants)).

### Style

- Follow the style of the surrounding code: Swift API Design Guidelines, small types, no force-unwraps outside tests.
- Comments explain *why*, especially for a threshold or a safety check. A number like `0.6` needs a sentence explaining it.
- No new dependencies without discussing it in an issue first.
- User-facing text: plain and short. Never speak of signers as "patients" or "impaired", and don't write as if signing is a lesser substitute for speaking.

## Testing

### The four layers

| Layer | Where | Runs in CI |
|---|---|---|
| **Unit**: one component at a time | `Tests/OSBCoreTests/CoreTests.swift`, `InjectionTests.swift` | yes |
| **Regression**: whole sessions against golden transcripts | `RegressionTests.swift`, `Scenarios.swift`, `Fixtures/` | yes |
| **App E2E**: the packaged `.app` replays fixtures in real time | `scripts/e2e-app.sh` | yes |
| **Accessibility E2E**: real typing into TextEdit | `scripts/e2e-accessibility.sh` (or `AccessibilityE2E` in `InjectionTests.swift`) | no (needs a permission grant) |

### Regression tests and goldens

Each scenario in `Scenarios.swift` is a scripted session, for example "sign RAISE, rest, sign CONFIRM". It's stored as a frozen fixture (`Fixtures/<name>.session.json`) next to the exact transcript the pipeline produced (`Fixtures/<name>.expected.txt`):

```
[ 0.20] segment started
[ 1.87] recognized RAISE
[ 1.87] pending RAISE "Scroll up."
[ 2.63] segment started
[ 4.23] recognized CONFIRM
[ 4.23] send "Scroll up."
```

Each scenario also declares checks that must hold however the timings shift, for example *must contain "send" after "recognized CONFIRM"* or *must never contain "emergency stop"*.

If your change **intentionally** alters behaviour:

```bash
OSB_UPDATE_GOLDENS=1 swift test --filter Regression
git diff Tests/OSBCoreTests/Fixtures/*.expected.txt
```

Read that diff carefully and explain it in your PR. A golden diff is a behaviour change users will notice. Never regenerate goldens just to make a failing test pass without understanding why it failed.

**Adding a scenario:** add an entry to `Scenarios.all` with notes, `mustContainInOrder` and `mustNotContain`, then regenerate. **Adding a real captured session:** drop `<name>.session.json` into `Fixtures/` with a hand-checked `<name>.expected.txt` (`swift run osb-replay <file> > <name>.expected.txt`, then review it). Get the signer's consent before committing their session.

### App E2E

`scripts/e2e-app.sh` builds the app and, for each listed fixture, launches it with `--replay <fixture>`. In that mode the app skips the camera and feeds the recorded frames through its real `AppModel` in real time, using the same timers, confirmation gate, HUD and dry-run delivery. It then writes its event log and quits. The script checks that:

- the app's event stream is identical to `osb-replay --untimed` on the same fixture;
- every `send` reached the delivery layer;
- every emergency stop was reported to the user.

Replay mode uses a temporary `OSB_SUPPORT_DIR`, so it never touches your real vocabulary or targets.

### Accessibility E2E (opt-in)

```bash
scripts/e2e-accessibility.sh
```

This launches OpenSignBridge.app in a self-test mode. It opens a temporary TextEdit document, types a marker through the real delivery path, checks the marker arrived and that your clipboard was restored, then closes the document without saving. Run it before merging any change to `OSBCore/Injection`, and don't click anything while it runs.

The first run asks you to enable **OpenSignBridge** under System Settings › Privacy & Security › Accessibility; then run it again. If the switch is ON but the test still says the permission is missing, the grant belongs to an older build: run `tccutil reset Accessibility org.opensignbridge.OpenSignBridge` and grant it again.

You can also run the same check from the test process with `OSB_E2E_AX=1 swift test --filter AccessibilityE2E`. Then macOS checks the app you launched the tests from (Terminal, iTerm, Xcode), which must be enabled **and restarted** first.

## Safety invariants

These must never regress. Each is covered by a test, and PRs that weaken one will be declined:

1. **Nothing is delivered without an explicit confirm**, unless the user turned on auto-send. Auto-send never waits less than 2 s. (`GateTests`, `confirm-policy-never-auto-sends`, `auto-send-clamped-to-two-seconds`)
2. **Emergency stop always clears pending state**, whatever else happens. (`stop-gesture-cancels-auto-send`, `stop-hotkey-mid-sign`)
3. **A single open palm, two hands signing normally, or raised fists never trigger the stop.** (`StopGestureTests`, `single-open-palm-held-high`, `two-open-hands-in-signing-space`)
4. **Stop keys go only to the target app, and only when it's in front.** (`stopNeverSendsKeysToAnAppThatIsNotInFront`)
5. **No typing unless the target is focused and a text field has focus.** (`deliveryRefusesWhenTargetIsNotFocused`)
6. **The user's clipboard is restored after a paste.** (`AccessibilityE2E`)
7. **Hands below the signing zone never start a sign.** (`typing-at-keyboard`)
8. **No network access in the default build.** A future cloud recognizer must be opt-in, off by default, and clearly labelled in the UI.

## Adding a target preset

Presets live in `TargetConfig.presets` (`Sources/OSBCore/Injection/Targets.swift`). A new preset needs:

- the app's real bundle ID, plus any helper process that owns its input field;
- shortcuts you have **tested**, with the app version you tested, in `notes`;
- `submitWithReturn` and `stopKeys` only if you've confirmed what they do in that app.

If you can't verify a value, say so in `notes`, as the ChatGPT preset does.

## Pull requests

- One topic per PR. Open an issue first for anything larger than a bug fix.
- Run `swift test` and `scripts/e2e-app.sh` before pushing. If you changed `Injection/`, run `scripts/e2e-accessibility.sh` as well.
- Fill in the PR template, including the safety checklist.
- Commits: imperative mood, with a first line under ~72 characters (`Add BSL two-hand stop variant`). Explain *why* in the body.
- By contributing, you agree your work is released under the [MIT License](LICENSE).
