import AppKit
import ApplicationServices

/// Types a marker into a temporary TextEdit document through the real delivery path, then checks
/// that it arrived and that the clipboard was restored. Used by the app (`--ax-selftest`, run via
/// `scripts/e2e-accessibility.sh`) and by the opt-in AccessibilityE2E test.
@MainActor
public enum AccessibilitySelfTest {
    public struct Report: Sendable {
        public var passed: Bool
        public var lines: [String]
    }

    static let textEdit = TargetConfig(id: "selftest-textedit", name: "TextEdit", bundleIDPrefixes: ["com.apple.TextEdit"])

    public static func run() async -> Report {
        var lines: [String] = []
        func fail(_ why: String) -> Report {
            lines.append("FAIL: " + why)
            return Report(passed: false, lines: lines)
        }

        guard AXIsProcessTrusted() else {
            if let id = Bundle.main.bundleIdentifier {
                return fail("\(ProcessInfo.processInfo.processName) (\(id)) doesn't have Accessibility permission. "
                    + "Enable it in System Settings › Privacy & Security › Accessibility, then run again.")
            }
            return fail("The app you ran the tests from (Terminal, iTerm, Xcode…) doesn't have Accessibility permission, "
                + "or wasn't quit and reopened after you enabled it.")
        }
        lines.append("ok: Accessibility granted to \(processDescription)")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("osb-selftest-\(UUID().uuidString)")
        let file = dir.appendingPathComponent("osb-selftest.txt")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try "".write(to: file, atomically: true, encoding: .utf8)
        } catch {
            return fail("couldn't create a temp file: \(error.localizedDescription)")
        }
        defer {
            closeTextEditDocument(named: file.lastPathComponent)
            try? FileManager.default.removeItem(at: dir)
        }

        let pb = NSPasteboard.general
        let savedClipboard = pb.string(forType: .string)
        let clipboardMarker = "osb-clipboard-\(UUID().uuidString.prefix(6))"
        pb.clearContents()
        pb.setString(clipboardMarker, forType: .string)
        defer {
            // Put the user's own clipboard text back whatever happened.
            pb.clearContents()
            if let savedClipboard { pb.setString(savedClipboard, forType: .string) }
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        do {
            _ = try await NSWorkspace.shared.open([file], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"), configuration: config)
        } catch {
            return fail("couldn't open TextEdit: \(error.localizedDescription)")
        }

        let deadline = Date().addingTimeInterval(8)
        while !(TargetDriver.isFocused(textEdit) && AX.focusedElement().map(AX.isTextInput) == true) {
            if Date() > deadline {
                return fail("TextEdit never got focus with a text field (front: \(TargetDriver.focusedBundleID() ?? "unknown")). Don't click elsewhere while the test runs.")
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
        lines.append("ok: TextEdit focused")

        let marker = "osb-selftest-\(UUID().uuidString.prefix(8))"
        let method: String
        do {
            method = try await TargetDriver.deliver(marker, to: textEdit)
        } catch {
            return fail("delivery failed: \(error.localizedDescription)")
        }
        try? await Task.sleep(for: .milliseconds(400))

        let value = AX.focusedElement().flatMap { AX.string($0, kAXValueAttribute) } ?? ""
        guard value.contains(marker) else {
            return fail("TextEdit doesn't contain the typed text (method: \(method)). Field value: \"\(value.prefix(80))\"")
        }
        lines.append("ok: text arrived in TextEdit via \(method)")

        guard pb.string(forType: .string) == clipboardMarker else {
            return fail("the clipboard wasn't restored after typing")
        }
        lines.append("ok: clipboard unchanged")
        lines.append("PASS")
        return Report(passed: true, lines: lines)
    }

    static var processDescription: String {
        Bundle.main.bundleIdentifier.map { "\(ProcessInfo.processInfo.processName) (\($0))" } ?? "the app that launched the tests"
    }

    static func closeTextEditDocument(named name: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "tell application \"TextEdit\" to close (every document whose name is \"\(name)\") saving no"]
        try? p.run()
        p.waitUntilExit()
    }
}
