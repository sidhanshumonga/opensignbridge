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
            case .noTextField: Issue.record("got past the focus check: \(e)")
            }
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    @Test func targetWithNoStopKeysSkips() {
        #expect(TargetDriver.stop(.focusedField) == .skipped("Focused text field has no stop keys"))
    }

    @Test func presetsRoundTripThroughJSON() throws {
        let data = try JSONEncoder().encode(TargetConfig.presets)
        #expect(try JSONDecoder().decode([TargetConfig].self, from: data) == TargetConfig.presets)
    }

    @Test func keyChordDescriptions() {
        #expect(KeyChord.controlSpace.description == "⌃Space")
        #expect(KeyChord.paste.description == "⌘V")
        #expect(KeyChord(keyCode: 53, option: true, control: true).description == "⌃⌥Esc")
    }
}

/// Real typing into TextEdit through the Accessibility API. Opt-in because it opens a TextEdit
/// window and needs Accessibility granted to whatever runs the tests (Terminal, Xcode, …):
///
///     OSB_E2E_AX=1 swift test --filter AccessibilityE2E
@Suite("AccessibilityE2E", .enabled(if: ProcessInfo.processInfo.environment["OSB_E2E_AX"] == "1"), .serialized)
@MainActor struct AccessibilityE2ETests {
    static let textEdit = TargetConfig(id: "e2e-textedit", name: "TextEdit", bundleIDPrefixes: ["com.apple.TextEdit"])

    @Test func typesIntoTextEditAndRestoresClipboard() async throws {
        try #require(AXIsProcessTrusted(), "Grant Accessibility to the app running the tests, then re-run.")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("osb-e2e-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("osb-e2e.txt")
        try "".write(to: file, atomically: true, encoding: .utf8)
        defer {
            closeTextEditDocument(named: file.lastPathComponent)
            try? FileManager.default.removeItem(at: dir)
        }

        let pb = NSPasteboard.general
        let clipboardBefore = "osb-clipboard-\(UUID().uuidString.prefix(6))"
        pb.clearContents()
        pb.setString(clipboardBefore, forType: .string)

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await NSWorkspace.shared.open([file], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"), configuration: config)
        try await waitUntil(seconds: 8) {
            TargetDriver.isFocused(Self.textEdit) && AX.focusedElement().map(AX.isTextInput) == true
        }

        let marker = "osb-e2e-\(UUID().uuidString.prefix(8))"
        let method = try await TargetDriver.deliver(marker, to: Self.textEdit)
        try await Task.sleep(for: .milliseconds(400))

        let value = AX.focusedElement().flatMap { AX.string($0, kAXValueAttribute) } ?? ""
        #expect(value.contains(marker), "TextEdit doesn't contain the marker (method: \(method)); value: \(value)")
        #expect(pb.string(forType: .string) == clipboardBefore, "clipboard was not restored")
    }

    private func waitUntil(seconds: Double, _ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while !condition() {
            guard Date() < deadline else {
                Issue.record("timed out waiting for TextEdit to be focused")
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(150))
        }
    }

    private func closeTextEditDocument(named name: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "tell application \"TextEdit\" to close (every document whose name is \"\(name)\") saving no"]
        try? p.run()
        p.waitUntilExit()
    }
}
