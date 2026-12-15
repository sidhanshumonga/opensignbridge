# Changelog

All notable changes to this project are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added
- Replayable session format and `osb-replay` CLI.
- Menu › Capture debug session: saves landmarks and inputs (no video) for bug reports.
- Golden-file regression suite: 18 scripted sessions as frozen fixtures, with required and forbidden event checks.
- `scripts/e2e-app.sh`: the packaged app replays fixtures headless (`--replay`) and must match the core engine.
- Always-on delivery safety tests; opt-in Accessibility E2E test typing into TextEdit.
- `OSB_SUPPORT_DIR` to isolate app data (used by tests).
- CONTRIBUTING, Code of Conduct, Security policy, issue and PR templates, CI workflow.

## [0.1.0]

### Added
- Menu-bar app: camera → Apple Vision hand landmarks → on-device DTW matching against the user's own recorded signs.
- Confirm-to-send by default; opt-in auto-send with a 2 s minimum.
- Emergency stop: two open hands held high, or ⌃⌥Esc.
- Editable `targets.json` with dry-run, focused-field and ChatGPT presets.
- Vocabulary window with recording, live skeleton preview and leave-one-out check.
