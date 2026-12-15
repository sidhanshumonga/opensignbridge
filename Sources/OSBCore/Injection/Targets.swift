import AppKit
import ApplicationServices

/// Where recognized text goes, and how to stop it. Lives in targets.json so users can add apps
/// or fix a shortcut without rebuilding.
public struct TargetConfig: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    /// Bundle-ID prefixes that count as "the target is focused". Empty = any app.
    public var bundleIDPrefixes: [String]
    /// Shortcut that brings the target's input up when it isn't focused. nil = never invoke.
    public var invoke: KeyChord?
    public var invokeDelayMs: Int
    public var submitWithReturn: Bool
    /// Sent on emergency stop, but only while the target is focused.
    public var stopKeys: [KeyChord]
    /// Show in the HUD only; touch nothing.
    public var dryRun: Bool
    public var notes: String?

    public init(
        id: String, name: String, bundleIDPrefixes: [String] = [], invoke: KeyChord? = nil,
        invokeDelayMs: Int = 300, submitWithReturn: Bool = false, stopKeys: [KeyChord] = [],
        dryRun: Bool = false, notes: String? = nil
    ) {
        self.id = id
        self.name = name
        self.bundleIDPrefixes = bundleIDPrefixes
        self.invoke = invoke
        self.invokeDelayMs = invokeDelayMs
        self.submitWithReturn = submitWithReturn
        self.stopKeys = stopKeys
        self.dryRun = dryRun
        self.notes = notes
    }

    public static let dryRunTarget = TargetConfig(
        id: "dry-run", name: "Dry run (HUD only)", dryRun: true,
        notes: "Nothing is typed anywhere. Start here while you record and tune your vocabulary."
    )

    public static let focusedField = TargetConfig(
        id: "focused-field", name: "Focused text field",
        notes: "Inserts text at the caret in whatever app is in front. Doesn't press Return; has no stop keys."
    )

    public static let focusedFieldSubmit = TargetConfig(
        id: "focused-field-submit", name: "Focused text field + Return", submitWithReturn: true,
        notes: "As above, then presses Return. Works with most chat-style agent inputs."
    )

    public static let chatgptDesktop = TargetConfig(
        id: "chatgpt-desktop", name: "ChatGPT desktop (Skydive)",
        bundleIDPrefixes: ["com.openai.chat"],
        invoke: .controlSpace, invokeDelayMs: 350, submitWithReturn: true,
        stopKeys: [.escape, .escape],
        notes: "UNVERIFIED: the invoke shortcut (⌃Space) and Esc×2 stop come from the design doc, not from "
            + "testing against the app. Check them against your install and edit targets.json."
    )

    public static let presets: [TargetConfig] = [dryRunTarget, focusedField, focusedFieldSubmit, chatgptDesktop]
}

public enum DeliveryError: LocalizedError, Equatable {
    case accessibilityNotTrusted
    case wrongApp(expected: String, found: String?)
    case noTextField(role: String?)

    public var errorDescription: String? {
        switch self {
        case .accessibilityNotTrusted:
            "Accessibility permission isn't granted, so OSB can't type. Grant it in System Settings › Privacy & Security."
        case .wrongApp(let expected, let found):
            "\(expected) isn't focused (front: \(found ?? "unknown")). Nothing was typed."
        case .noTextField(let role):
            "The focused element isn't a text field (\(role ?? "none")). Nothing was typed."
        }
    }
}

public enum StopOutcome: Equatable, Sendable {
    case sentKeys(String)
    case skipped(String)
}

/// Performs delivery and stop for a `TargetConfig`. Every keystroke is gated on what's focused:
/// OSB never types blind and never toggles modes it can't read.
@MainActor
public enum TargetDriver {
    public static func deliver(_ text: String, to target: TargetConfig) async throws -> String {
        if target.dryRun { return "dry run" }
        guard AXIsProcessTrusted() else { throw DeliveryError.accessibilityNotTrusted }

        if !target.bundleIDPrefixes.isEmpty, !isFocused(target), let invoke = target.invoke {
            KeyPoster.post(invoke)
            try await Task.sleep(for: .milliseconds(target.invokeDelayMs))
        }
        if !target.bundleIDPrefixes.isEmpty, !isFocused(target) {
            throw DeliveryError.wrongApp(expected: target.name, found: focusedBundleID())
        }
        guard let element = AX.focusedElement(), AX.isTextInput(element) else {
            throw DeliveryError.noTextField(role: AX.focusedElement().flatMap(AX.role))
        }
        guard let method = await TextInserter.insertIntoFocusedElement(text) else {
            throw DeliveryError.noTextField(role: nil)
        }
        if target.submitWithReturn {
            try await Task.sleep(for: .milliseconds(80))
            KeyPoster.post(.returnKey)
        }
        return method.rawValue
    }

    public static func stop(_ target: TargetConfig) -> StopOutcome {
        if target.dryRun { return .skipped("dry run") }
        guard !target.stopKeys.isEmpty else { return .skipped("\(target.name) has no stop keys") }
        guard AXIsProcessTrusted() else { return .skipped("Accessibility not granted") }
        // Esc goes to whatever is in front; only send it when that's the target.
        guard isFocused(target) else {
            return .skipped("\(target.name) isn't in front (front: \(focusedBundleID() ?? "unknown")), so no keys were sent")
        }
        for (i, key) in target.stopKeys.enumerated() {
            if i > 0 { usleep(30_000) }
            KeyPoster.post(key)
        }
        return .sentKeys(target.stopKeys.map(\.description).joined(separator: " "))
    }

    public static func isFocused(_ target: TargetConfig) -> Bool {
        if target.bundleIDPrefixes.isEmpty { return true }
        let ids = [focusedBundleID(), NSWorkspace.shared.frontmostApplication?.bundleIdentifier].compactMap { $0 }
        return ids.contains { id in target.bundleIDPrefixes.contains { id.hasPrefix($0) } }
    }

    public static func focusedBundleID() -> String? {
        AX.focusedElement().flatMap(AX.bundleID(of:)) ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }
}
