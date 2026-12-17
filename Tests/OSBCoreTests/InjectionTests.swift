import AppKit
import ApplicationServices
import Foundation
import Testing
@testable import OSBCore

/// Safety properties of the delivery layer that hold with or without the Accessibility permission,
/// and never post a keystroke.
@Suite @MainActor struct InjectionSafetyTests {
    static let absent = TargetConfig(
        id: "absent", name: "Absent app", bundleIDPrefixes: ["org.opensignbridge.tests.not-running"],
        invoke: nil, submitWithReturn: true, stopKeys: [.escape, .escape]
    )

    @Test func dryRunNeverTouchesAnything() async throws {
        #expect(try await TargetDriver.deliver("hello", to: .dryRunTarget) == "dry run")
        #expect(TargetDriver.stop(.dryRunTarget) == .skipped("dry run"))
    }

    @Test func stopNeverSendsKeysToAnAppThatIsNotInFront() {
        guard case .skipped = TargetDriver.stop(Self.absent) else {
            Issue.record("stop keys were sent although the target isn't running")
            return
        }
    }

    @Test func deliveryRefusesWhenTargetIsNotFocused() async {
        do {
            _ = try await TargetDriver.deliver("should not appear", to: Self.absent)
            Issue.record("delivery succeeded into an app that isn't running")
        } catch let e as DeliveryError {
            // Without Accessibility it stops even earlier; both are refusals.
            switch e {
            case .accessibilityNotTrusted, .wrongApp: break
            case .unconfirmed, .existingDraft, .muteUnverified, .noTextField, .targetNotRunning, .inputNotFound, .notSubmitted, .typingNotVerified: Issue.record("got past the focus check: \(e)")
            }
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    @Test func targetWithNoStopKeysSkips() {
        #expect(TargetDriver.stop(.focusedField) == .skipped("Focused text field has no stop keys"))
    }

    @Test func stopMessagesReadNaturally() {
        let name = "Skydive (ChatGPT agent)"
        #expect(StopOutcome.pressedButton("Stop Skydive").message(targetName: name)
            == "Stop requested via “Stop Skydive” in Skydive (ChatGPT agent).")
        #expect(StopOutcome.sentKeys("Esc Esc").message(targetName: name)
            == "Stop requested via Esc Esc to Skydive (ChatGPT agent).")
        #expect(StopOutcome.skipped("dry run").message(targetName: name) == "Local request cancelled. No stop sent. dry run.")
    }

    @Test func presetsRoundTripThroughJSON() throws {
        let data = try JSONEncoder().encode(TargetConfig.presets)
        #expect(try JSONDecoder().decode([TargetConfig].self, from: data) == TargetConfig.presets)
    }

    @Test func legacyChatGPTPresetIsReplacedButUserEditsAreKept() {
        let migrated = TargetConfig.merged(withSaved: [.dryRunTarget, .legacyChatGPTPreset])
        #expect(migrated.contains(.skydive))
        #expect(migrated.contains(.chatgptDesktop))
        #expect(!migrated.contains(.legacyChatGPTPreset))

        var edited = TargetConfig.legacyChatGPTPreset
        edited.invokeDelayMs = 900
        #expect(TargetConfig.merged(withSaved: [edited]).contains(edited))
    }

    @Test func targetsWithoutDoubleTapKeyStillDecode() throws {
        let json = #"[{"id":"x","name":"X","bundleIDPrefixes":[],"invokeDelayMs":300,"submitWithReturn":false,"stopKeys":[],"dryRun":false}]"#
        let decoded = try JSONDecoder().decode([TargetConfig].self, from: Data(json.utf8))
        #expect(decoded.first?.invokeDoubleTap == nil)
    }

    @Test func skydivePresetMatchesTheInstalledApp() {
        #expect(TargetConfig.skydive.bundleIDPrefixes == ["com.openai.sky.dive"])
        #expect(TargetConfig.skydive.stopKeys == [.escape, .escape])
        #expect(TargetConfig.skydive.directInput?.showMenuItem == "Show Composer")
        #expect(TargetConfig.skydive.directInput?.role == "AXTextArea")
        #expect(TargetConfig.skydive.stopButtonTitle == "Stop Skydive")
        #expect(TargetConfig.skydive.pressBeforeTyping == ["Mute microphone"])
        #expect(TargetConfig.skydive.launchIfNeeded == true)
    }

    @Test func keyChordDescriptions() {
        #expect(KeyChord.controlSpace.description == "⌃Space")
        #expect(KeyChord.paste.description == "⌘V")
        #expect(KeyChord(keyCode: 53, option: true, control: true).description == "⌃⌥Esc")
    }
}

/// Real typing into TextEdit through the Accessibility API, from the test process. Opt-in: it opens
/// a TextEdit window, and macOS checks the permission of the app that launched the tests (Terminal,
/// iTerm, Xcode…), which must be enabled and then restarted.
///
///     OSB_E2E_AX=1 swift test --filter AccessibilityE2E
///
/// `scripts/e2e-accessibility.sh` runs the same check inside OpenSignBridge.app instead, using the
/// app's own permission. That's usually easier, and it's the permission that matters for real use.
@Suite("AccessibilityE2E", .enabled(if: ProcessInfo.processInfo.environment["OSB_E2E_AX"] == "1"), .serialized)
@MainActor struct AccessibilityE2ETests {
    @Test func typesIntoTextEditAndRestoresClipboard() async {
        let report = await AccessibilitySelfTest.run()
        #expect(report.passed, "\(report.lines.joined(separator: "\n"))\nTip: scripts/e2e-accessibility.sh runs this inside the app instead.")
    }
}

@Suite @MainActor struct HandoffTests {
    @Test func cancelBeforeStart() async {
        let session = DeliverySession()
        var submitted = false
        let accepted = session.begin(to: .skydive) { submitted = true }
        #expect(accepted)
        #expect(session.cancel() == .skydive)
        await session.waitForCompletion()
        #expect(!submitted)
    }

    @Test func cancelWhilePreparing() async {
        let session = DeliverySession()
        var submitted = false
        var started = false
        let accepted = session.begin(to: .skydive) {
            started = true
            do {
                try await Task.sleep(for: .seconds(5))
                try Task.checkCancellation()
                submitted = true
            } catch {}
        }
        #expect(accepted)
        while !started { await Task.yield() }
        let overlap = session.begin(to: .focusedField) { submitted = true }
        #expect(!overlap)
        #expect(session.cancel() == .skydive)
        await session.waitForCompletion()
        #expect(!submitted)
        let retry = session.begin(to: .dryRunTarget) { submitted = true }
        #expect(retry)
        await session.waitForCompletion()
        #expect(submitted)
    }

    @Test func muteMustBeObservable() async throws {
        var muted = false
        var presses = 0
        for _ in 0..<2 {
            try await SkydiveControls.verifyMute(
                hasButton: { $0 == (muted ? "Unmute microphone" : "Mute microphone") },
                pressMute: { presses += 1; return true }, wait: { muted = true })
        }
        #expect(presses == 1)
    }

    @Test func unknownOrUnchangedMuteStateFailsClosed() async {
        for button in ["", "Mute microphone", "both"] {
            do {
                try await SkydiveControls.verifyMute(hasButton: { button == "both" || $0 == button },
                    pressMute: { true }, wait: {})
                Issue.record("Unverified microphone allowed")
            } catch { #expect(error as? DeliveryError == .muteUnverified) }
        }
    }

    @Test func skydiveTextModeNeverEnablesVoice() async throws {
        try await SkydiveControls.verifyMute(hasButton: { $0 == "Speak to Skydive" },
            pressMute: { Issue.record("Unexpected toggle"); return false }, wait: {})
        #expect(!SkydiveControls.textModeAvailable { ["Speak to Skydive", "Mute microphone"].contains($0) })
    }

    @Test func protectComposerDraft() {
        #expect(!SkydiveControls.allowsEscape(skydive: true, focusKnown: true, editing: true))
        #expect(!SkydiveControls.allowsEscape(skydive: true, focusKnown: false, editing: false))
        #expect(SkydiveControls.allowsEscape(skydive: true, focusKnown: true, editing: false))
    }
}
