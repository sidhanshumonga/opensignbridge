# OpenSignBridge evaluation

## Reproduce the software checks

On macOS 26 with Xcode 26 or newer, from the repository root run

```sh
swift test
swift build --product osb-replay
python3 scripts/evaluate.py "$(swift build --show-bin-path)/osb-replay" > results.json
scripts/e2e-app.sh
```

The Python command compares every event, including timestamps, to the checked-in transcript for each scripted session. It also counts send events after the first emergency stop. The stop fixtures end before any new intentional request. The script exits nonzero on a mismatch or a post-stop send. Empty transcripts are expected for ignored input. The packaged app runs a smaller set in dry run with isolated settings.

### Local engineering results · December 17, 2026

- 66 Swift tests passed. All 20 engine transcripts matched. Both emergency-stop scenarios produced zero subsequent sends. All 11 packaged app replays passed.
- ChatGPT 26.1212.42035 on one Mac exposed “Speak to Skydive” in text mode. A direct Accessibility value change populated the draft but did not complete the handoff. Process-targeted text events, a field comparison and Return cleared the composer. Calculator and Dictionary each started after their respective test request. This exercised the confirmed-text delivery path without a live signer.
- In one isolated test, a temporary harness asked Skydive to open Font Book and then open Chess after 20 seconds. The harness called the app’s Stop routine after detecting Font Book. The Stop button press succeeded and Chess was absent 24 seconds later. This test did not use a live hand gesture or establish a cancellation rate.
- A separate disposable draft check refused to replace a marker and cleared only its own marker afterward. To repeat, open an empty Skydive composer in text mode with no task running. Run the following from the root after building. This test can bring Skydive forward and mute listening. It never requests submission.

```sh
report="$(mktemp)"
open -gnW build/OpenSignBridge.app --args --check-skydive-draft "$report"
cat "$report"
```

These are regression checks. A cleared composer alone cannot establish successful task completion. No signer accuracy or real-world emergency-stop guarantee follows from these results.

## Pilot with signers · proposed, no participant results

Invite Deaf collaborators to revise the tasks and choose accessible communication and compensation before scheduling. Agree on consent, withdrawal, data retention and permitted uses before any session. Start in dry run with auto-send disabled. Leave debug capture off. Allow pauses and keyboard alternatives at every step.

1. Ask the signer to choose a harmless command and record three examples each of the command, CONFIRM and CANCEL. Record setup time and where help was needed.
2. Randomize five confirm and five cancel trials. Use fresh attempts, separate from training. Log intended action, displayed text, corrections, send event and whether the result matched intent. Count rejections as attempts.
3. Include two minutes of ordinary movement. Count false pending requests, false sends and false stops separately per minute.
4. In dry run only, try three two-hand interruptions during a pending countdown. Log detection and any subsequent send. Stop the session on unintended execution or discomfort.
5. Ask which prompts were confusing, whether the participant felt in control and what they would change. Invite review before sharing summaries.

Report denominators by participant, rejected attempts and missing observations. Use pseudonymous rows. Do not post names, videos, landmark traces, private prompts or screenshots in public issues. Independently verify any live agent outcome. A study intended for publication should undergo appropriate ethics review before recruitment.
