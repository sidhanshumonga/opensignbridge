# OpenSignBridge

**Sign to your Mac's AI agents.** OpenSignBridge (OSB) is an open-source macOS menu-bar app. It recognizes signs *you* have recorded and sends the matching text to whatever you're working in: a chat box, an AI agent's input, any text field. Everything runs on your Mac.

> **Status: v0.1, early.** The pipeline works end to end and is covered by unit, regression and app-level tests. **Deaf signers haven't tested it yet**, and that's the most important next step. If you sign, [your feedback is the most valuable contribution](CONTRIBUTING.md#1-try-it-and-tell-us-whats-wrong).

---

## Contents

- [What it is, and what it isn't](#what-it-is-and-what-it-isnt)
- [How it works](#how-it-works)
- [Safety](#safety)
- [Install](#install)
- [Quick start](#quick-start)
- [Using it](#using-it)
- [Privacy](#privacy)
- [Testing](#testing)
- [Project layout](#project-layout)
- [Roadmap](#roadmap)
- [Contributing](#contributing) · [Code of conduct](CODE_OF_CONDUCT.md) · [Security](SECURITY.md) · [License](#license)

## What it is, and what it isn't

**It is a personal command vocabulary.** You record each sign 3–5 times and pick the English text it sends:

| Your sign | Sends |
|---|---|
| `SCROLL-DOWN` | "Scroll down." |
| `SUMMARIZE` | "Summarize what's on my screen." |
| `UNDO` | "Undo that last action." |

You choose the signs, in your own sign language and dialect. OSB ships no "correct" sign for anything.

**It is not sign-language translation.** OSB sees hand landmarks only, not facial expressions or head movement, which carry much of the grammar in ASL, BSL, ISL and other sign languages. It handles tens of distinct command signs well. It does not handle continuous, open-ended signing. A cloud recognizer for continuous signing is on the [roadmap](#roadmap), behind the same interface.

## How it works

```
Camera ─► Apple Vision hand pose ─► hand landmarks (21 joints × 2 hands, per frame)
                                         │
              ┌──────────────────────────┼─────────────────────────────┐
              ▼                          ▼                             ▼
     Stop detector             Segmenter                         Frame buffer
     both open hands held      hands rise into the zone → start
     high and still → STOP     hands rest for 1 s → end
                                         │
                                         ▼
                        Recognizer: DTW nearest-neighbour against
                        your recorded samples; rejects weak or ambiguous matches
                                         │
                                         ▼
                        Confirmation gate: one pending message.
                        Send = CONFIRM sign / ⌃⌥Return / HUD button
                                         │
                                         ▼
                        Target: focus checked, then text inserted
                        (Accessibility API, clipboard paste as fallback)
```

All the logic between the camera and the keystrokes lives in `OSBCore`, a library with no UI and no camera code. That's what lets it be tested deterministically from recorded sessions.

## Safety

An app that types into other apps, and drives AI agents that act on your computer, has to fail safe.

| | |
|---|---|
| **Nothing sends on its own** | A recognized sign becomes a pending message in a floating HUD. You send it by signing `CONFIRM`, pressing ⌃⌥Return or clicking Send. Auto-send is opt-in and its countdown can't be shorter than **2 seconds**. |
| **Emergency stop** | Press ⌃⌥Esc, or raise **both open hands high and hold them still for 0.6 s**. Either one drops the pending message and the sign in progress. It then sends the target's stop keys, but **only if that target app is in front**. |
| **No false stops from normal signing** | A single open palm isn't the stop: the flat/5 handshape appears in many everyday signs (HELLO, FINE, MOTHER…). Regression tests check that one palm, two hands moving in normal signing space, and raised fists never trigger it. |
| **No blind typing** | OSB types only after confirming that the target app is focused and that a text field has focus. Otherwise it shows an error and types nothing. |
| **Clipboard** | When OSB has to paste, it saves your clipboard and restores it afterwards. Its own entry is marked transient so clipboard managers skip it. |
| **Typing hands are ignored** | Signing only counts above an adjustable line in the frame. Hands on the keyboard sit below it. |

## Install

Requirements: macOS 26 or later; Xcode 26 or later to build. There are no prebuilt releases yet.

```bash
git clone <this repository>
cd opensignbridge
scripts/build-app.sh
open build/OpenSignBridge.app
```

`build-app.sh` signs ad-hoc, with the app's identity pinned to its bundle ID so the Camera and Accessibility permissions survive rebuilds. If you granted a permission to a build made before this change and it doesn't take effect, reset it with `tccutil reset Accessibility org.opensignbridge.OpenSignBridge` and grant it again. To sign with a real identity:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/build-app.sh
```

OSB is distributed outside the Mac App Store on purpose: typing into other apps through Accessibility is incompatible with the App Sandbox.

## Quick start

1. Click the ✋ icon in the menu bar and switch OSB **on**. macOS asks for camera access.
2. Leave the target set to **Dry run (HUD only)**. Nothing gets typed anywhere while you set up.
3. Open **Vocabulary & recording…**. Pick a sign, set the text it sends, press **Record sample**, raise your hands, sign it once, and rest your hands. Do this 3–5 times per sign.
4. Record **CONFIRM** and **CANCEL** too. They send or drop the pending message without the keyboard.
5. Press **Check vocabulary**. It tells you if two of your signs are too alike for the matcher.
6. Sign a command and watch the HUD. When you're happy with it, switch the target to a real one and grant Accessibility when asked.

## Using it

### Shortcuts

| Keys | Does |
|---|---|
| ⌃⌥Esc | Emergency stop |
| ⌃⌥Return | Send the pending message |
| ⌃⌥Delete | Cancel the pending message |
| ⌃⌥Space | Start or end a sign (push-to-sign mode) |

### Segmentation

- **Hands in zone** (default): a sign starts when a hand rises above the signing-zone line and ends after your hands rest for 1 s. A shorter pause mid-sign doesn't split it. Move the line with the slider in the menu.
- **Push-to-sign**: press ⌃⌥Space, sign, then press ⌃⌥Space again. Pick this if your hands move a lot at your desk.

### Sign languages and sentences

There's no universal sign language, so OSB supports specific ones through **language packs**. The first is **American Sign Language (ASL)**: in the Vocabulary window, choose *Add American Sign Language (ASL) starter signs* to get about 45 common glosses (OPEN, SEARCH, EMAIL, TOMORROW, WHAT…) with their English meanings and a *Look up* link for each.

A pack doesn't include a trained model yet: you still record each sign yourself (3–5 times), ideally as a fluent signer. A pretrained ASL recognizer is the next step on the roadmap.

Set **Each sign → Adds a word** to build sentences:

- Every sign adds a word to the pending message, shown word by word (`OPEN CALCULATOR` → "Open calculator.").
- **DELETE-LAST** removes the last sign; **CANCEL** drops the sentence; **CONFIRM** sends it.
- With *Rewrite into natural English* on, Apple's on-device model (Apple Intelligence, macOS 26+) rewrites the glosses into normal English: ASL word order differs from English. Nothing leaves your Mac. The rewrite only changes what's shown, so you always confirm exactly the text that gets sent; if Apple Intelligence is off or unavailable, the word-by-word reading is used.

### Targets

Targets are defined in `~/Library/Application Support/OpenSignBridge/targets.json`. Edit the file, then choose **Reload targets** in the menu.

| Preset | Behaviour |
|---|---|
| Dry run | Shows the message in the HUD only |
| Focused text field | Inserts at the caret in the front app |
| Focused text field + Return | Inserts, then presses Return. Works for most chat-style agent inputs |
| Skydive (ChatGPT agent) | App `com.openai.sky.dive`. Opens Skydive if it isn't running, shows its composer (Session › Show Composer), mutes the microphone if it's listening, types the text and presses Return. Stop presses Skydive's own Stop button. Checked against ChatGPT 26.1212 |
| ChatGPT window | App `com.openai.codex`. Types into ChatGPT's main window when it's in front, then presses Return |

A target entry looks like this:

```json
{
  "id": "my-agent",
  "name": "My agent",
  "bundleIDPrefixes": ["com.example.agent"],
  "invoke": { "keyCode": 49, "control": true, "option": false, "command": false, "shift": false },
  "invokeDelayMs": 300,
  "submitWithReturn": true,
  "stopKeys": [{ "keyCode": 53, "control": false, "option": false, "command": false, "shift": false }],
  "dryRun": false
}
```

Key codes are macOS virtual key codes (53 Esc, 36 Return, 49 Space). For apps opened by double-tapping a modifier, use `"invokeDoubleTap": "command"` (or `option`, `control`, `shift`) instead of `invoke`. If you verify a preset for an app, please [contribute it](CONTRIBUTING.md#adding-a-target-preset).

## Privacy

- **Video stays on your Mac.** Frames go to Apple Vision and are discarded straight away. OSB never writes video to disk.
- **What's stored:** your vocabulary (labels, text, and hand-joint coordinates for each sample), in `~/Library/Application Support/OpenSignBridge/`.
- **No network access.** OSB has no telemetry, analytics or update checks.
- **Debug sessions** (menu › Capture debug session) contain hand-joint coordinates, your inputs and your vocabulary. They contain no images. They're saved locally and shared only if you attach one to an issue.

## Testing

OSB has four layers of tests. See [CONTRIBUTING.md](CONTRIBUTING.md#testing) for details.

| Layer | What it covers | Command |
|---|---|---|
| Unit | Hand shape, segmentation, stop gesture, DTW, recognizer, confirmation gate, engine | `swift test` |
| Regression | 18 scripted sessions replayed from frozen fixtures and compared with golden transcripts, plus required/forbidden-event checks | `swift test --filter Regression` |
| App E2E | The packaged `.app` replays fixtures in real time through its real model, timers, HUD and dry-run delivery. Its event stream must match the core engine | `scripts/e2e-app.sh` |
| Accessibility E2E (opt-in) | The app types into a real TextEdit document using its own permission, and checks the clipboard is restored | `scripts/e2e-accessibility.sh` |

`osb-replay` plays any session file through the pipeline. Use it for bug reports and to check a fix:

```bash
swift run osb-replay ~/Library/Application\ Support/OpenSignBridge/sessions/capture-….json
```

## Project layout

```
Sources/
  OSBCore/                 library: pure logic + macOS injection primitives, no UI
    Landmarks, HandShape   hand data model; finger-extension tests
    Features, DTW          landmarks → feature vectors; time-warped distance
    Recognizer             SignRecognizer protocol; on-device TemplateRecognizer
    Segmenter              SigningZone, SigningSegmenter, FrameBuffer
    StopGesture            two-hand held stop detector
    ConfirmationGate       pending message; confirm / auto-send policy
    BridgeEngine           frames + inputs → events; no side effects
    Replay                 session format, deterministic runner, transcripts
    Injection/             KeyChord, Accessibility text insertion, TargetDriver
  OpenSignBridge/          menu-bar app: camera + Vision, HUD, hotkeys, vocabulary UI
  osb-replay/              CLI: replay a session file
Tests/OSBCoreTests/        unit, regression (Fixtures/), injection, opt-in AX E2E
scripts/                   build-app.sh, e2e-app.sh
docs/                      DESIGN-CHANGES.md: how v0.1 differs from the original design doc and why
```

## Roadmap

- [ ] **Testing with Deaf signers** (top priority)
- [ ] Verified target presets for popular agent apps
- [ ] Face and upper-body landmarks for non-manual markers
- [ ] A cloud recognizer for continuous signing (another `SignRecognizer`, bring your own key, off by default)
- [ ] Shareable vocabulary packs (labels and prompts only; samples stay personal)
- [ ] Signed, notarized releases

## Contributing

Contributions are welcome. The most useful right now aren't code: they're Deaf signers trying OSB and telling us where it breaks. See [CONTRIBUTING.md](CONTRIBUTING.md) to get started, and the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

[MIT](LICENSE)
