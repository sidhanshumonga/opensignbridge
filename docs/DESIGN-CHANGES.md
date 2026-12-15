# Changes from the original OSB design doc

| Original doc | v0.1 | Why |
|---|---|---|
| Single open palm = emergency stop | Two open hands, raised high, held still for 0.6 s, plus a global ⌃⌥Esc hotkey | The flat/5 handshape is common in ASL; a one-palm stop would misfire mid-sentence |
| 0.5 s cancel window, then send | Confirm-to-send by default; auto-send opt-in with a 2 s minimum countdown | Too short to read a sentence and react before an agent acts on it |
| 800 ms cooldown ends a phrase | 1.0 s cooldown, plus an optional push-to-sign mode | Signers pause mid-sign |
| Skydive-specific injector (blind ⌃Space, ⌘D toggle) | Generic `TargetConfig` in editable JSON; the Skydive preset is one entry and marked unverified | Undocumented shortcuts break silently; blind toggles can flip the wrong way |
| Esc×2 always sent on stop | Esc only when the target app is focused | Esc goes to whatever app is in front |
| Pretrained CoreML command model | Per-user recorded templates matched with DTW, plus a leave-one-out vocabulary check | No trustworthy open dataset; the signer's own signs, language and dialect come first |
| Sign-Speak cloud client | Not included; `SignRecognizer` protocol left open for it | Can't verify that API from here; cloud sends face video off-device |
| Virtual-mic "Live Steer" mode | Dropped | Two lossy conversions, added latency, needs a third-party audio driver |
| Deaf contributors at v1.0 | Asked for first, in the README | Nothing about us without us |
