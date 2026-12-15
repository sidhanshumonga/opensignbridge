# OpenSignBridge

A macOS menu-bar app that turns signs you've recorded into text for AI agents and other apps. It runs entirely on your Mac.

> **Status: v0.1, early.** It builds and its core logic is tested with synthetic hand data. **It hasn't been tested by Deaf signers yet.** That testing is the most important next step (see [Contributing](#contributing)).

## What it does (and doesn't)

- **It is** a personal *command vocabulary*. You record your own signs, 3–5 times each, and give each one the English text it should send (`SCROLL-DOWN` → "Scroll down."). Matching runs on-device with Apple Vision hand landmarks and dynamic time warping. There's no model download, no training step and no network access.
- **It is not** sign-language translation. Recognition sees hand landmarks only, not facial expressions or head movement, which carry much of ASL grammar. It's good for tens of distinct command signs, not open-ended sentences.
- **Nothing is sent unless you confirm it.** A recognized sign shows up in a floating HUD as a *pending* message. Send it by signing `CONFIRM`, pressing ⌃⌥Return or clicking Send. Auto-send is opt-in, and its countdown can't be shorter than 2 seconds.

## Safety

| | |
|---|---|
| **Emergency stop** | ⌃⌥Esc, or **both open hands raised high and held still for 0.6 s**. Either one drops the pending message and the current sign. It then sends the target's stop keys, but only if that target app is in front. |
| **Why not one open palm** | The flat/5 handshape is everywhere in ASL (HELLO, FINE, MOTHER, WAIT…), so a one-palm stop would fire mid-sentence. The tests check that one palm, two hands in normal signing space, moving hands and raised fists never fire it. |
| **No blind typing** | Before typing, OSB checks that the target app is focused and that a text field has focus. If not, it shows an error and types nothing. It never toggles modes it can't read. |
| **Clipboard** | When OSB has to paste, it saves your clipboard and puts it back afterwards. It marks its own entry as transient so clipboard managers don't keep it. |
| **Privacy** | Camera frames go to Apple Vision and are thrown away. Only hand-joint coordinates are kept, and only in your recorded samples, in `~/Library/Application Support/OpenSignBridge/`. |

## Build and run

Requires macOS 26+ and Xcode 26+.

```bash
swift test                 # core logic tests
scripts/build-app.sh       # → build/OpenSignBridge.app (ad-hoc signed)
open build/OpenSignBridge.app
```

1. Click the hand icon in the menu bar and switch OSB on (macOS will ask for camera access).
2. The target defaults to **Dry run (HUD only)**, which types nothing anywhere. Leave it there while you set up.
3. Open **Vocabulary & recording…**, pick a sign and press **Record sample**. Raise your hands, sign it once, then rest your hands. Do this 3–5 times per sign. Record `CONFIRM` and `CANCEL` too.
4. Press **Check vocabulary**. It reports any signs the matcher confuses with each other.
5. Switch the target to a real one and grant Accessibility when asked.

Ad-hoc signing gives the app a new identity on every build, so macOS asks for Accessibility again after each rebuild. Set `SIGN_IDENTITY` to a stable certificate to avoid that.

## Targets

Targets live in `~/Library/Application Support/OpenSignBridge/targets.json`. Edit the file, then choose **Reload targets** from the menu. Built-in presets:

- **Dry run**: shows the message in the HUD only.
- **Focused text field**: inserts text at the caret in whatever app is in front.
- **Focused text field + Return**: the same, then presses Return. Works with most chat-style agent inputs.
- **ChatGPT desktop (Skydive)**: bundle `com.openai.chat`, invoke ⌃Space, stop Esc×2. **These values are unverified.** They come from the original design doc, not from testing against the app. Check them against your install.

## Segmentation

- **Hands in zone** (default): a sign starts when a hand rises above the signing-zone line and ends after the hands rest for 1 s. Hands on the keyboard sit below the line and are ignored. You can move the line with the slider in the menu.
- **Push-to-sign**: press ⌃⌥Space, sign, then press ⌃⌥Space again. Use this if presence mode picks up stray movement.

## Layout

```
Sources/OSBCore/          pure logic, tested headless
  Landmarks, HandShape    hand data model, finger-extension tests
  Features, DTW           landmark → vector, time-warped distance
  Recognizer              SignRecognizer protocol + on-device TemplateRecognizer
  Segmenter               SigningZone, SigningSegmenter, FrameBuffer
  StopGesture             two-hand held stop detector
  ConfirmationGate        pending message, confirm / auto-send policy
  BridgeEngine            frames → events; no side effects
  Injection/              KeyChord/KeyPoster, AX text insertion, TargetDriver
Sources/OpenSignBridge/   menu-bar app: camera + Vision, HUD, hotkeys, vocabulary UI
Tests/OSBCoreTests/       synthetic-hand tests for all of the above
```

## Contributing

The most useful contribution right now isn't code. It's **Deaf signers trying OSB and telling us what's wrong**:

- Does segmentation by "hands in zone" fit how you actually sign at a desk?
- Does the stop gesture collide with anything in your signing?
- Which commands would you actually use with an agent?

Other open work: a cloud recognizer for continuous signing (as another `SignRecognizer`), face and body landmarks for non-manual markers, and verified target presets for more apps.

## License

MIT
