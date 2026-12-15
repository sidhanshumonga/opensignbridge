## What and why

<!-- What does this change, and why? Link the issue. -->

## Behaviour changes

<!-- If any Fixtures/*.expected.txt changed, paste the diff and explain it. Otherwise write "none". -->

## Safety checklist

- [ ] `swift test` passes
- [ ] `scripts/e2e-app.sh` passes
- [ ] Touches `OSBCore/Injection`? Then I ran `OSB_E2E_AX=1 swift test --filter AccessibilityE2E` → result:
- [ ] No safety invariant in CONTRIBUTING.md is weakened
- [ ] No new network access, telemetry or dependency (or it's discussed in the linked issue)

## Signer impact

<!-- Does this change how signing is detected, recognized or confirmed? Has a signer tried it? -->
