<div align="center">

# ✋ OpenSignBridge

### Sign to your Mac's AI agents.

An open-source macOS menu-bar app that turns sign language into text for the apps and AI agents you already use. Recognition runs entirely on your Mac.

[![CI](https://github.com/sidhanshumonga/opensignbridge/actions/workflows/ci.yml/badge.svg)](https://github.com/sidhanshumonga/opensignbridge/actions/workflows/ci.yml)
![macOS 26+](https://img.shields.io/badge/macOS-26%2B-black?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![On-device](https://img.shields.io/badge/runs-on--device-2ea44f)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[Quick start](#-quick-start) · [How it works](#-how-it-works) · [Safety](#-safety) · [Roadmap: ASL](#-roadmap) · [Contributing](CONTRIBUTING.md)

</div>

---

> [!IMPORTANT]
> **Early software (v0.1).** The pipeline works end to end and is covered by unit, regression and app-level tests, but **Deaf signers haven't tested it yet**. That's the most important next step. If you sign, [your feedback is the most valuable contribution](CONTRIBUTING.md#1-try-it-and-tell-us-whats-wrong).

## Why

AI agents can now operate a computer for you, but almost all of them are driven by typing or by voice. For many Deaf people, a sign language is their first language. OpenSignBridge lets you sign a request, see exactly what will be sent, confirm it, and request a stop with a hand gesture.

## See it work

[Replay demo](https://opensignbridge.vercel.app/#how) · [Evaluation and signer pilot protocol](docs/EVALUATION.md)

1. Raise your hands and sign **OPEN**, then **CALCULATOR**.
2. A floating panel shows the pending message: *"Open calculator."*, rewritten into natural English on your Mac if Apple Intelligence is on.
3. Sign **CONFIRM** (or press ⌃⌥Return). OSB brings up your agent, types the request and sends it.
4. Changed your mind mid-task? Raise **both open hands** and hold them still. Check that Skydive stops. If it continues, select Stop directly in Skydive.

## ✨ Features

| | |
|---|---|
| 🧠 **Learns your signs** | Record a sign 3–5 times and OSB recognizes it. Any sign language, any dialect, your own way of signing. |
| 🇺🇸 **ASL language pack** | About 45 starter ASL glosses for directing a computer (OPEN, SEARCH, EMAIL, TOMORROW, WHAT…), each with a dictionary link. |
| 📝 **Sentences** | Sign several words in a row to build one request. `DELETE-LAST` fixes a mistake; `CONFIRM` sends. |
| ✍️ **Natural English, on-device** | Apple's on-device model rewrites ASL word order into normal English. Leave auto-send off to confirm each preview. |
| 🤖 **Works with agents** | Built-in target for **Skydive** (ChatGPT's computer-use agent), plus any focused text field. Add your own in a JSON file. |
| 🛑 **Hands-up emergency stop** | Both open hands held high, or ⌃⌥Esc. Tuned so that ordinary signing doesn't trigger it. |
| 🔒 **Private by design** | Camera frames never leave your Mac or touch the disk. No network access, no telemetry. |

## 🚀 Quick start

**Requirements:** macOS 26 or later and Xcode 26 or later. There are no prebuilt releases yet.

```bash
git clone https://github.com/sidhanshumonga/opensignbridge.git
cd opensignbridge
scripts/build-app.sh
open build/OpenSignBridge.app
```

1. Switch OSB **on** in its window (or from the ✋ menu-bar icon). macOS asks for camera access.
2. Leave **Send to** on **Dry run** while you set up, so nothing gets typed anywhere.
3. Open **Vocabulary & recording…**. Add the **ASL starter signs** or your own. Pick a sign, press **Record sample**, sign it once, and rest your hands. Do this 3–5 times per sign.
4. Record **CONFIRM** and **CANCEL** too, so you can send or drop a message without the keyboard.
5. Press **Check vocabulary** to find signs that are too alike.
6. Sign something and watch the panel. When you're happy with it, pick a real target and grant Accessibility when asked.

<details>
<summary><b>Signing, permissions and building details</b></summary>

`build-app.sh` signs ad-hoc, with the app's identity pinned to its bundle ID, so the Camera and Accessibility permissions survive rebuilds. If a permission granted to an older build doesn't take effect, reset it and grant it again:

```bash
tccutil reset Accessibility org.opensignbridge.OpenSignBridge
```

To sign with a real identity:

```bash
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/build-app.sh
```

OSB is distributed outside the Mac App Store on purpose: typing into other apps through Accessibility is incompatible with the App Sandbox.

</details>

## 🧩 How it works

```mermaid
flowchart TD
    A[Camera] --> B[Apple Vision hand pose<br/>21 joints × 2 hands per frame]
    B --> S{Stop detector<br/>both open hands held high}
    B --> C[Segmenter<br/>hands rise into the zone → sign starts<br/>hands rest for 1 s → sign ends]
    S -- stop --> X[Emergency stop<br/>drop pending message, request a stop]
    C --> D[Recognizer<br/>time-warped match against your samples<br/>rejects weak or ambiguous matches]
    D --> E[Confirmation gate<br/>one pending message, word by word in sentence mode]
    E -. optional .-> R[On-device rewrite<br/>glosses → natural English]
    R -.-> E
    E -- CONFIRM sign / ⌃⌥Return / Send --> F[Target<br/>focus checked, then text typed and sent]
```

All the logic between the camera and the keystrokes lives in `OSBCore`, a library with no UI and no camera code. That's what lets every behaviour be tested deterministically by replaying recorded sessions.

**What it isn't (yet):** sign-language translation. OSB sees hand landmarks only, not the facial expressions and head movement that carry much of the grammar in ASL, BSL, ISL and other sign languages. It handles tens of distinct signs and short sentences well, not open-ended conversational signing. See the [roadmap](#-roadmap).

## 🛡 Safety

An app that types into other apps, and drives AI agents that act on your computer, has to fail safe.

| | |
|---|---|
| **Nothing sends on its own** | A recognized sign becomes a pending message in a floating panel. You send it by signing `CONFIRM`, pressing ⌃⌥Return or clicking Send. Auto-send is opt-in and its countdown can't be shorter than **2 seconds**. |
| **Emergency stop** | Press ⌃⌥Esc, or raise **both open hands high and hold them still for 0.6 s**. Either one drops the pending message and the sign in progress, cancels an in-flight local delivery and requests a stop from the selected agent. A button press or key event cannot confirm termination or undo completed actions. |
| **No false stops from normal signing** | A single open palm isn't the stop: the flat/5 handshape appears in many everyday signs (HELLO, FINE, MOTHER…). Regression tests check that one palm, two hands moving in normal signing space, and raised fists never trigger it. |
| **No blind typing** | For Skydive, OSB checks the frontmost process, launcher and empty Instructions field. It routes text events to the target process and compares the field with your request before Return. If verification fails after typing, check the draft before retrying. |
| **What you see is what's sent** | The on-device English rewrite only changes the text shown for confirmation. A rewrite that arrives after you've signed more is thrown away. |
| **Clipboard** | When OSB has to paste, it saves your clipboard and restores it afterwards. Its own entry is marked transient so clipboard managers skip it. |
| **Typing hands are ignored** | Signing only counts above an adjustable line in the frame. Hands on the keyboard sit below it. |

## 🙌 Using it

### Shortcuts

| Keys | Does |
|---|---|
| ⌃⌥Esc | Emergency stop |
| ⌃⌥Return | Send the pending message |
| ⌃⌥Delete | Cancel the pending message |
| ⌃⌥S | Start or end a sign (push-to-sign mode) |

### Sign languages and sentences

There's no universal sign language, so OSB supports specific ones through **language packs**. The first is **American Sign Language (ASL)**. In the Vocabulary window, choose *Add American Sign Language (ASL) starter signs* to get about 45 common glosses with their English meanings and a *Look up* link for each. For now you still record each sign yourself (3–5 times); a pretrained ASL model is [next](#-roadmap).

Set **Each sign → Adds a word** to build sentences:

- Every sign adds a word to the pending message, shown word by word (`OPEN CALCULATOR` → "Open calculator.").
- **DELETE-LAST** removes the last sign, **CANCEL** drops the sentence, and **CONFIRM** sends it.
- With *Rewrite into natural English* on, Apple's on-device model (Apple Intelligence, macOS 26+) rewrites the glosses into normal English, because ASL word order differs from English. Nothing leaves your Mac. If Apple Intelligence is off or unavailable, the word-by-word reading is used.

### Segmentation

- **Hands in zone** (default): a sign starts when a hand rises above the signing-zone line and ends after your hands rest for 1 s. A shorter pause mid-sign doesn't split it. Move the line with the slider.
- **Push-to-sign**: press ⌃⌥S, sign, then press ⌃⌥S again. Pick this if your hands move a lot at your desk.

### Targets

Targets are defined in `~/Library/Application Support/OpenSignBridge/targets.json`. Edit the file, then choose **Reload targets** in the menu.

| Preset | Behaviour |
|---|---|
| Dry run | Shows the message in the panel only |
| **Skydive (ChatGPT agent)** | Opens the composer and checks for an empty field and an English “Unmute microphone” or “Speak to Skydive” control before typing. If the mic is listening, tries to mute it first. Missing controls, denied mic permission or different labels can block delivery. Stop tries Skydive’s Stop button first. Tested on ChatGPT 26.1212.42035. |
| ChatGPT window | Types into ChatGPT's main window when it's in front, then presses Return |
| Focused text field | Inserts at the caret in the front app |
| Focused text field + Return | Inserts, then presses Return. Works for most chat-style agent inputs |

<details>
<summary><b>Writing your own target</b></summary>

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

Key codes are macOS virtual key codes (53 Esc, 36 Return, 49 Space). For apps opened by double-tapping a modifier, use `"invokeDoubleTap": "command"` (or `option`, `control`, `shift`) instead of `invoke`.

For apps whose input box can be found through Accessibility, `directInput` types straight into it, `pressBeforeTyping` presses buttons first (by title), `stopButtonTitle` names a button to press for emergency stop, and `launchIfNeeded` opens the app. The Skydive preset in [`Targets.swift`](Sources/OSBCore/Injection/Targets.swift) uses all four.

If you verify a preset for an app, please [contribute it](CONTRIBUTING.md#adding-a-target-preset).

</details>

## 🔒 Privacy

- **Video stays on your Mac.** Frames go to Apple Vision and are discarded straight away. OSB never writes video to disk.
- **What's stored:** your vocabulary (labels, text, and hand-joint coordinates for each sample) in `~/Library/Application Support/OpenSignBridge/`.
- **No network access.** No telemetry, analytics or update checks. The English rewrite uses Apple's on-device model.
- **Debug sessions** (menu › Capture debug session) contain hand-joint coordinates, your inputs and your vocabulary, never images. They're saved locally and shared only if you attach one to an issue.

## 🗺 Roadmap

### Now: American Sign Language

ASL comes first: it has the most open data and research behind it.

- [x] ASL starter vocabulary with dictionary links
- [x] Sentence mode, with `DELETE-LAST` and `CONFIRM`
- [x] On-device rewrite of ASL glosses into natural English
- [ ] **Pretrained ASL recognizer**, so common signs work without recording them first. It's trained on hand and face landmarks from Google's [Isolated Sign Language Recognition](https://www.kaggle.com/competitions/asl-signs) dataset (250 signs, recorded by Deaf signers, CC BY 4.0) and runs on-device with Core ML. *First version trained, switched off in the app:* it gets 54% of all 250 signs right for signers it never saw in the dataset, but in live tests on a MacBook webcam it got none of 12 signs right (the dataset was filmed on phones). Next: use it to help match your own recordings rather than replace them. Details in [`Models`](Models) and [`training/asl`](training/asl).
- [ ] ASL fingerspelling, for names and words outside the vocabulary
- [ ] Face and upper-body landmarks, for the facial grammar and signing space that hands alone miss (started: the ASL model already uses where the hands are relative to the nose and eyes)
- [ ] Testing with Deaf ASL signers, and adjusting to what they find

### Later

- [ ] More sign languages through language packs (Indian Sign Language and British Sign Language are the most requested), built with Deaf partners for each
- [ ] Continuous signing, beyond individual signs and short sentences
- [ ] More verified agent presets
- [ ] Signed, notarized releases

## 🧪 Testing

| Layer | What it covers | Command |
|---|---|---|
| Unit | Hand shape, segmentation, stop gesture, DTW, recognizer, confirmation gate, sentences, language packs, delivery safety | `swift test` |
| Regression | 20 scripted sessions replayed from frozen fixtures and compared with golden transcripts, plus required/forbidden-event checks | `swift test --filter Regression` |
| App E2E | The packaged `.app` replays fixtures in real time through its real model, timers, panel and dry-run delivery. Its event stream must match the core engine | `scripts/e2e-app.sh` |
| Accessibility E2E (opt-in) | The app types into a real TextEdit document using its own permission, and checks the clipboard is restored | `scripts/e2e-accessibility.sh` |

`osb-replay` plays any session file through the pipeline. Use it for bug reports and to check a fix:

```bash
swift run osb-replay ~/Library/Application\ Support/OpenSignBridge/sessions/capture-….json
```

See [CONTRIBUTING.md](CONTRIBUTING.md#testing) for details.

<details>
<summary><b>Project layout</b></summary>

```
Sources/
  OSBCore/                 library: pure logic + macOS injection primitives, no UI
    Landmarks, HandShape   hand data model; finger-extension tests
    Features, DTW          landmarks → feature vectors; time-warped distance
    Recognizer             SignRecognizer protocol; on-device TemplateRecognizer
    Segmenter              SigningZone, SigningSegmenter, FrameBuffer
    StopGesture            two-hand held stop detector
    ConfirmationGate       pending message, sentences, confirm / auto-send policy
    LanguagePacks          sign-language packs (ASL)
    GlossRewriter          on-device glosses → English
    BridgeEngine           frames + inputs → events; no side effects
    Replay                 session format, deterministic runner, transcripts
    Injection/             key events, Accessibility text insertion, targets
  OpenSignBridge/          the app: camera + Vision, panel, hotkeys, vocabulary UI
  osb-replay/              CLI: replay a session file
Tests/OSBCoreTests/        unit, regression (Fixtures/), injection, opt-in AX E2E
training/asl/              notebook and shared feature code for the ASL model
scripts/                   build-app.sh, e2e-app.sh, e2e-accessibility.sh
docs/                      DESIGN-CHANGES.md: how v0.1 differs from the original design and why
```

</details>

## 🤝 Contributing

Contributions are welcome. The most useful right now aren't code: they're **Deaf signers trying OSB** and telling us where it breaks. See [CONTRIBUTING.md](CONTRIBUTING.md) to get started, and the [Code of Conduct](CODE_OF_CONDUCT.md). Security issues: see [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE). The bundled ASL model is trained on data licensed CC BY 4.0 by its creators (Google, with PopSign at Georgia Tech and the Deaf Professional Arts Network).
