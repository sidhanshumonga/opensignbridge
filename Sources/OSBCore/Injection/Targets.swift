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
    /// Alternative to `invoke` for apps opened by double-tapping a modifier (e.g. ⌘⌘). Optional in JSON.
    public var invokeDoubleTap: ModifierKey?
    public var invokeDelayMs: Int
    public var submitWithReturn: Bool
    /// Sent on emergency stop, but only while the target is focused.
    public var stopKeys: [KeyChord]
    /// Show in the HUD only; touch nothing.
    public var dryRun: Bool
    public var notes: String?
    /// Type straight into a known text field of the target app via Accessibility, instead of
    /// relying on whatever has keyboard focus. Optional in JSON.
    public var directInput: DirectInput?
    /// Title of a button in the target app to press for emergency stop. Pressed directly, so it
    /// works even when the target isn't in front. Optional in JSON; falls back to `stopKeys`.
    public var stopButtonTitle: String?
    /// Buttons (by title/description) pressed if present before typing, e.g. Skydive's
    /// "Mute microphone" to take it out of listening mode. Optional in JSON.
    public var pressBeforeTyping: [String]?
    /// Open the target app if it isn't running. Optional in JSON.
    public var launchIfNeeded: Bool?

    public init(
        id: String, name: String, bundleIDPrefixes: [String] = [], invoke: KeyChord? = nil,
        invokeDoubleTap: ModifierKey? = nil, invokeDelayMs: Int = 300, submitWithReturn: Bool = false, stopKeys: [KeyChord] = [],
        dryRun: Bool = false, notes: String? = nil,
        directInput: DirectInput? = nil, stopButtonTitle: String? = nil,
        pressBeforeTyping: [String]? = nil, launchIfNeeded: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.bundleIDPrefixes = bundleIDPrefixes
        self.invoke = invoke
        self.invokeDoubleTap = invokeDoubleTap
        self.invokeDelayMs = invokeDelayMs
        self.submitWithReturn = submitWithReturn
        self.stopKeys = stopKeys
        self.dryRun = dryRun
        self.notes = notes
        self.directInput = directInput
        self.stopButtonTitle = stopButtonTitle
        self.pressBeforeTyping = pressBeforeTyping
        self.launchIfNeeded = launchIfNeeded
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

    /// Skydive, ChatGPT's computer-use agent, runs as its own app next to ChatGPT.
    /// Checked against ChatGPT 26.1212 (Dec 2026): the app ID and the Esc×2 stop come from the
    /// installed app itself; the double-⌘ launcher is inferred from ChatGPT's key monitor.
    public static let skydive = TargetConfig(
        id: "skydive", name: "Skydive (ChatGPT agent)",
        bundleIDPrefixes: ["com.openai.sky.dive"],
        invokeDelayMs: 600, submitWithReturn: true,
        stopKeys: [.escape, .escape],
        notes: "Opens Skydive and its composer if needed, mutes its microphone if it's listening, types into its launcher box "
            + "and presses Return. Stop presses Skydive's own Stop button.",
        directInput: DirectInput(
            windowTitleContains: "Launcher", role: "AXTextArea",
            showMenuItem: "Show Composer", hideMenuItem: "Hide Composer"
        ),
        stopButtonTitle: "Stop Skydive",
        pressBeforeTyping: ["Mute microphone"],
        launchIfNeeded: true
    )

    /// ChatGPT's main window (not Skydive).
    public static let chatgptDesktop = TargetConfig(
        id: "chatgpt-desktop", name: "ChatGPT window",
        bundleIDPrefixes: ["com.openai.codex"],
        submitWithReturn: true,
        notes: "Types into ChatGPT's main window when it's in front, then presses Return. Doesn't open it for you."
    )

    /// The v0.1 guess (wrong app ID and shortcut). Replaced on load if the user never edited it.
    public static let legacyChatGPTPreset = TargetConfig(
        id: "chatgpt-desktop", name: "ChatGPT desktop (Skydive)",
        bundleIDPrefixes: ["com.openai.chat"],
        invoke: .controlSpace, invokeDelayMs: 350, submitWithReturn: true,
        stopKeys: [.escape, .escape],
        notes: "UNVERIFIED: the invoke shortcut (⌃Space) and Esc×2 stop come from the design doc, not from "
            + "testing against the app. Check them against your install and edit targets.json."
    )

    /// Merge saved targets with the built-in presets: add missing presets, and replace any
    /// built-in preset the user never edited with its current version.
    /// Earlier built-in versions of presets. A saved entry identical to one of these was never edited
    /// by the user, so it's upgraded to the current preset with the same id.
    public static let supersededPresets: [TargetConfig] = [
        legacyChatGPTPreset,
        TargetConfig(
            id: "skydive", name: "Skydive (ChatGPT agent)",
            bundleIDPrefixes: ["com.openai.sky.dive"],
            invokeDelayMs: 600, submitWithReturn: true,
            stopKeys: [.escape, .escape],
            notes: "Opens Skydive if needed, mutes its microphone if it's listening, types into its launcher box "
                + "and presses Return. Stop presses Skydive's own Stop button.",
            directInput: DirectInput(windowTitleContains: "Launcher", role: "AXTextArea"),
            stopButtonTitle: "Stop Skydive",
            pressBeforeTyping: ["Mute microphone"],
            launchIfNeeded: true
        ),
        TargetConfig(
            id: "skydive", name: "Skydive (ChatGPT agent)",
            bundleIDPrefixes: ["com.openai.sky.dive"],
            invokeDelayMs: 600, submitWithReturn: true,
            stopKeys: [.escape, .escape],
            notes: "Types into Skydive's launcher box (\"Instructions\") and presses Return; Skydive must be running. "
                + "Stop presses Skydive's own Stop button.",
            directInput: DirectInput(windowTitleContains: "Launcher", role: "AXTextArea"),
            stopButtonTitle: "Stop Skydive"
        ),
        TargetConfig(
            id: "skydive", name: "Skydive (ChatGPT agent)",
            bundleIDPrefixes: ["com.openai.sky.dive"],
            invokeDoubleTap: .command, invokeDelayMs: 700, submitWithReturn: true,
            stopKeys: [.escape, .escape],
            notes: "Click into Skydive's composer, or OSB opens it with a double-tap of ⌘. Esc×2 stops Skydive. "
                + "If ⌘⌘ doesn't open the composer on your Mac, set the right shortcut in targets.json."
        ),
    ]

    public static func merged(withSaved saved: [TargetConfig]) -> [TargetConfig] {
        var out = saved.map { entry in
            guard supersededPresets.contains(entry) else { return entry }
            return presets.first { $0.id == entry.id } ?? entry
        }
        for preset in presets where !out.contains(where: { $0.id == preset.id }) {
            out.append(preset)
        }
        return out
    }

    public static let presets: [TargetConfig] = [dryRunTarget, skydive, chatgptDesktop, focusedField, focusedFieldSubmit]
}

/// Where to find the target app's input field without relying on keyboard focus.
public struct DirectInput: Codable, Equatable, Sendable {
    /// Substring of the window title that holds the field (nil = any window).
    public var windowTitleContains: String?
    /// AX role of the field, e.g. AXTextArea or AXTextField.
    public var role: String
    /// Menu item that reveals the field when it's hidden (e.g. Skydive's Session › Show Composer).
    public var showMenuItem: String?
    /// Its opposite. Used to reset an app whose menu says the field is showing when it isn't.
    public var hideMenuItem: String?

    public init(windowTitleContains: String?, role: String, showMenuItem: String? = nil, hideMenuItem: String? = nil) {
        self.windowTitleContains = windowTitleContains
        self.role = role
        self.showMenuItem = showMenuItem
        self.hideMenuItem = hideMenuItem
    }
}

public enum DeliveryError: LocalizedError, Equatable {
    case accessibilityNotTrusted
    case wrongApp(expected: String, found: String?)
    case noTextField(role: String?)
    case targetNotRunning(String)
    case inputNotFound(String)
    case notSubmitted(String)
    case existingDraft
    case unconfirmed
    case muteUnverified
    case typingNotVerified(String)

    public var errorDescription: String? {
        switch self {
        case .existingDraft:
            "The composer has a draft or can’t be read. Check it before sending."
        case .unconfirmed:
            "Return was sent. Check Skydive before retrying. Submission could not be verified."
        case .muteUnverified:
            "Couldn’t verify that Skydive’s microphone is muted. Check the composer. Nothing sent."
        case .accessibilityNotTrusted:
            "Accessibility permission isn't granted, so OSB can't type. Grant it in System Settings › Privacy & Security."
        case .wrongApp(let expected, let found):
            "\(expected) isn't focused (front: \(found ?? "unknown")). Nothing was typed."
        case .targetNotRunning(let name):
            "\(name) isn't running. Open it, then try again."
        case .inputNotFound(let name):
            "Couldn't find \(name)'s text box. Nothing was typed."
        case .typingNotVerified(let name):
            "Typed into \(name), but couldn't confirm the text arrived intact, so Return wasn't pressed. Check it and press Return there."
        case .notSubmitted(let name):
            "The composer changed before submission. Check the draft in \(name)."
        case .noTextField(let role):
            "The focused element isn't a text field (\(role ?? "none")). Nothing was typed."
        }
    }
}

public enum StopOutcome: Equatable, Sendable {
    case sentKeys(String)
    case pressedButton(String)
    case skipped(String)

    /// The line the panel shows after an emergency stop.
    public func message(targetName: String) -> String {
        switch self {
        case .sentKeys(let keys): "Stop requested via \(keys) to \(targetName)."
        case .pressedButton(let title): "Stop requested via “\(title)” in \(targetName)."
        case .skipped(let why): "Local request cancelled. No stop sent. \(why)."
        }
    }
}

/// Performs delivery and stop for a `TargetConfig`. Every keystroke is gated on what's focused:
/// OSB never types blind and never toggles modes it can't read.
@MainActor
public enum TargetDriver {
    public static func deliver(_ text: String, to target: TargetConfig) async throws -> String {
        try Task.checkCancellation()
        if target.dryRun { return "dry run" }
        guard AXIsProcessTrusted() else { throw DeliveryError.accessibilityNotTrusted }
        if let direct = target.directInput {
            return try await deliverDirect(text, to: target, via: direct)
        }

        if !target.bundleIDPrefixes.isEmpty, !isFocused(target), target.invoke != nil || target.invokeDoubleTap != nil {
            // If the user confirmed with a ⌃⌥ hotkey they may still be holding it; a shortcut
            // posted on top of held modifiers would read as a different chord.
            let held: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
            let releaseBy = Date().addingTimeInterval(1.5)
            while !CGEventSource.flagsState(.hidSystemState).intersection(held).isEmpty, Date() < releaseBy {
                try await Task.sleep(for: .milliseconds(50))
            }
            if let invoke = target.invoke { KeyPoster.post(invoke) }
            if let modifier = target.invokeDoubleTap { KeyPoster.doubleTap(modifier) }
            // Wait for the target to come up, checking rather than sleeping the whole delay.
            let deadline = Date().addingTimeInterval(Double(target.invokeDelayMs) / 1000 + 1.0)
            while !isFocused(target), Date() < deadline {
                try await Task.sleep(for: .milliseconds(100))
            }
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

    /// Type into a specific field of the target app (found through its Accessibility tree):
    /// open the app if needed, press any "get ready" buttons, bring it forward, type the text as
    /// real key events (so the app's own state sees it, unlike setting the AX value), then Return.
    static func deliverDirect(_ text: String, to target: TargetConfig, via direct: DirectInput) async throws -> String {
        var app = runningApp(for: target)
        if app == nil, target.launchIfNeeded == true {
            app = try await launch(target)
        }
        guard let app else { throw DeliveryError.targetNotRunning(target.name) }
        let root = AXUIElementCreateApplication(app.processIdentifier)

        // The app may still be drawing its window right after launch, or the field may be hidden
        // behind a menu command (Skydive's composer).
        var found = findInput(in: root, direct)
        if found == nil, target.id == TargetConfig.skydive.id {
            // Skydive can leave its background process alive without an accessible launcher.
            // Activate before probing the Session menu. Never type a global shortcut.
            try Task.checkCancellation()
            NSApp?.yieldActivation(to: app)
            app.activate()
            AX.set(root, kAXFrontmostAttribute, kCFBooleanTrue)
            try await Task.sleep(for: .milliseconds(300))
            found = findInput(in: root, direct)
        }
        let findBy = Date().addingTimeInterval(8)
        var revealAttempts = 0
        while found == nil, Date() < findBy {
            try Task.checkCancellation()
            if revealAttempts < 3, try await reveal(root, direct) {
                revealAttempts += 1
                try await Task.sleep(for: .milliseconds(450))
            }
            try await Task.sleep(for: .milliseconds(250))
            found = findInput(in: root, direct)
        }
        guard let (window, field) = found else { throw DeliveryError.inputNotFound(target.name) }

        try Task.checkCancellation()
        for title in target.pressBeforeTyping ?? [] {
            if target.id == TargetConfig.skydive.id, title == "Mute microphone" {
                try await SkydiveControls.verifyMute(
                    hasButton: { findButton(in: root, titled: $0) != nil },
                    pressMute: {
                        guard let button = findButton(in: root, titled: title) else { return false }
                        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
                    },
                    wait: { try await Task.sleep(for: .milliseconds(100)) }
                )
                continue
            }
            if let button = findButton(in: root, titled: title) {
                AXUIElementPerformAction(button, kAXPressAction as CFString)
                try await Task.sleep(for: .milliseconds(250))
            }
        }

        try await waitForModifierRelease()
        // Bring it forward several ways: macOS can ignore activate() from a background app, but
        // setting AXFrontmost through Accessibility is honoured. Retry until it sticks.
        let deadline = Date().addingTimeInterval(Double(target.invokeDelayMs) / 1000 + 2.5)
        var attempt = 0
        while !isFocused(target), Date() < deadline {
            if attempt % 4 == 0 {
                NSApp?.yieldActivation(to: app)
                app.activate()
                AX.set(root, kAXFrontmostAttribute, kCFBooleanTrue)
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                AX.set(window, kAXMainAttribute, kCFBooleanTrue)
                AX.set(field, kAXFocusedAttribute, kCFBooleanTrue)
            }
            attempt += 1
            try await Task.sleep(for: .milliseconds(80))
        }
        if !isFocused(target) {
            NSLog("OSB: %@ not focused; front=%@ focused=%@", target.name,
                  NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil", focusedBundleID() ?? "nil")
        }
        guard isFocused(target) else {
            throw DeliveryError.wrongApp(expected: target.name, found: focusedBundleID())
        }

        AX.set(field, kAXFocusedAttribute, kCFBooleanTrue)
        try Task.checkCancellation()
        // SwiftUI can expose AXFocused on the field before system-wide focus resolves.
        func composerFocused() -> Bool {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                  AX.pid(field) == app.processIdentifier else { return false }
            if let focused = AX.focusedElement() { return CFEqual(focused, field) }
            return AX.copy(field, kAXFocusedAttribute) as? Bool == true
        }
        if !composerFocused() && target.id == TargetConfig.skydive.id {
            AXUIElementPerformAction(field, kAXPressAction as CFString)
        }
        for _ in 0..<12 {
            if composerFocused() { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        if target.id == TargetConfig.skydive.id {
            // Nonactivating launcher panels can lack a system-wide focused element.
            // Target only the launcher process and verify the exact field before Return.
            try Task.checkCancellation()
            func verifiedLauncher() -> Bool {
                guard target.id == TargetConfig.skydive.id, app.bundleIdentifier == "com.openai.sky.dive",
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                      AX.pid(field) == app.processIdentifier, AX.role(field) == "AXTextArea",
                      AX.string(window, kAXTitleAttribute) == "Skydive Launcher",
                      AX.string(field, kAXDescriptionAttribute) == "Instructions" || AX.string(field, kAXTitleAttribute) == "Instructions",
                      AX.focusedElement().map({ CFEqual($0, field) }) ?? true,
                      let current = findInput(in: root, direct), CFEqual(current.field, field)
                else { return false }
                return SkydiveControls.textModeAvailable { findButton(in: window, titled: $0) != nil }
            }
            guard verifiedLauncher() else { throw DeliveryError.inputNotFound(target.name) }
            guard AX.string(field, kAXValueAttribute) == "" else { throw DeliveryError.existingDraft }
            KeyPoster.type(text, to: app.processIdentifier)
            try await Task.sleep(for: .milliseconds(250))
            guard AX.string(field, kAXValueAttribute) == text else { throw DeliveryError.typingNotVerified(target.name) }
            guard target.submitWithReturn else { return "direct field" }
            try Task.checkCancellation()
            guard verifiedLauncher(), AX.string(field, kAXValueAttribute) == text else {
                throw DeliveryError.notSubmitted(target.name)
            }
            KeyPoster.post(.returnKey, to: app.processIdentifier)
            for _ in 0..<15 {
                try await Task.sleep(for: .milliseconds(100))
                if AX.string(field, kAXValueAttribute) == "" { return "composer cleared" }
            }
            throw DeliveryError.unconfirmed
        }
        guard AX.string(field, kAXValueAttribute)?.isEmpty == true else { throw DeliveryError.existingDraft }
        try await Task.sleep(for: .milliseconds(60))
        try Task.checkCancellation()
        guard composerFocused(),
              AX.string(field, kAXValueAttribute)?.isEmpty == true else { throw DeliveryError.existingDraft }
        KeyPoster.type(text)

        // Wait for the app to catch up with the typed keys (it can lag when the machine is busy).
        func norm(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        let want = norm(text)
        let verifyBy = Date().addingTimeInterval(2)
        while norm(AX.string(field, kAXValueAttribute)) != want, Date() < verifyBy {
            try await Task.sleep(for: .milliseconds(60))
        }
        let got = norm(AX.string(field, kAXValueAttribute))
        if got != want {
            try Task.checkCancellation()
            throw DeliveryError.typingNotVerified(target.name)
        }
        try Task.checkCancellation()
        guard composerFocused() else {
            throw DeliveryError.notSubmitted(target.name)
        }
        guard target.submitWithReturn else { return "typed" }

        try Task.checkCancellation()
        guard composerFocused(), norm(AX.string(field, kAXValueAttribute)) == want else {
            throw DeliveryError.notSubmitted(target.name)
        }
        KeyPoster.post(.returnKey)
        return "typed + Return"
    }

    /// Press the menu item that shows the input. If the menu claims it's already showing (the
    /// item reads "Hide …") but there's no field, hide it first so the next pass can show it.
    static func reveal(_ app: AXUIElement, _ direct: DirectInput) async throws -> Bool {
        if let show = direct.showMenuItem, let item = findMenuItem(in: app, titled: show) {
            return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
        }
        if let hide = direct.hideMenuItem, let item = findMenuItem(in: app, titled: hide) {
            let ok = AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
            try await Task.sleep(for: .milliseconds(200))
            return ok
        }
        return false
    }

    static func findMenuItem(in app: AXUIElement, titled title: String) -> AXUIElement? {
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &bar) == .success,
              let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        var stack = [(bar as! AXUIElement, 0)]
        while let (el, depth) = stack.popLast() {
            if AX.role(el) == "AXMenuItem", AX.string(el, kAXTitleAttribute) == title,
               (AX.copy(el, kAXEnabledAttribute) as? Bool) != false {
                return el
            }
            if depth < 5 { stack += children(el).map { ($0, depth + 1) } }
        }
        return nil
    }

    static func launch(_ target: TargetConfig) async throws -> NSRunningApplication {
        guard let bundleID = target.bundleIDPrefixes.first,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw DeliveryError.targetNotRunning(target.name)
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        } catch {
            NSLog("OSB: launching %@ failed: %@", url.path, String(describing: error))
        }
        let by = Date().addingTimeInterval(10)
        while Date() < by {
            if let app = runningApp(for: target), app.isFinishedLaunching { return app }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw DeliveryError.targetNotRunning(target.name)
    }

    /// If the user confirmed with a ⌃⌥ hotkey they may still be holding it; keys typed on top of
    /// held modifiers would read as shortcuts.
    static func waitForModifierRelease() async throws {
        let held: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        let by = Date().addingTimeInterval(1.5)
        while !CGEventSource.flagsState(.hidSystemState).intersection(held).isEmpty, Date() < by {
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    static func runningApp(for target: TargetConfig) -> NSRunningApplication? {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy != .prohibited }
        // Exact ID first; a prefix match only counts for regular apps, so background helpers
        // (Skydive's com.openai.sky.dive.agent) aren't mistaken for the app itself.
        return apps.first { target.bundleIDPrefixes.contains($0.bundleIdentifier ?? "") }
            ?? apps.first { app in
                app.activationPolicy == .regular
                    && target.bundleIDPrefixes.contains { (app.bundleIdentifier ?? "").hasPrefix($0) }
            }
    }

    static func children(_ el: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    static func findInput(in app: AXUIElement, _ direct: DirectInput) -> (window: AXUIElement, field: AXUIElement)? {
        var windowsRef: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &windowsRef)
        let windows = windowsRef as? [AXUIElement] ?? []
        for window in windows {
            if let want = direct.windowTitleContains, !(AX.string(window, kAXTitleAttribute) ?? "").contains(want) { continue }
            var stack = [(window, 0)]
            var visited = 0
            while let (el, depth) = stack.popLast(), visited < 400 {
                visited += 1
                if AX.role(el) == direct.role, AX.isSettable(el, kAXValueAttribute) { return (window, el) }
                if depth < 12 { stack += children(el).reversed().map { ($0, depth + 1) } }
            }
        }
        return nil
    }

    static func findButton(in app: AXUIElement, titled title: String) -> AXUIElement? {
        var stack = [(app, 0)]
        var visited = 0
        while let (el, depth) = stack.popLast(), visited < 600 {
            visited += 1
            let role = AX.role(el)
            if role == "AXMenuBar" { continue }
            if role == "AXButton", [kAXTitleAttribute, kAXDescriptionAttribute].contains(where: { AX.string(el, $0) == title }) {
                return el
            }
            if depth < 12 { stack += children(el).reversed().map { ($0, depth + 1) } }
        }
        return nil
    }

    /// Local integration check. Never submit, and never replace or delete user text.
    public static func checkSkydiveDraft() async throws -> Bool {
        var target = TargetConfig.skydive
        target.submitWithReturn = false
        guard let app = runningApp(for: target), let direct = target.directInput,
              let input = findInput(in: AXUIElementCreateApplication(app.processIdentifier), direct)
        else { throw DeliveryError.inputNotFound(target.name) }
        let field = input.field
        guard AX.string(field, kAXValueAttribute) == "" else { throw DeliveryError.existingDraft }
        let marker = "OSB check " + UUID().uuidString
        guard AX.set(field, kAXValueAttribute, marker as CFString) == .success else { return false }
        defer {
            if AX.string(field, kAXValueAttribute) == marker {
                AX.set(field, kAXValueAttribute, "" as CFString)
            }
        }
        do { _ = try await deliver("Dry run", to: target) }
        catch DeliveryError.existingDraft { return AX.string(field, kAXValueAttribute) == marker }
        return false
    }

    public static func stop(_ target: TargetConfig) -> StopOutcome {
        if target.dryRun { return .skipped("dry run") }
        // A named Stop button is pressed directly: exact, and independent of what's in front.
        if let title = target.stopButtonTitle, AXIsProcessTrusted(), let app = runningApp(for: target),
           let button = findButton(in: AXUIElementCreateApplication(app.processIdentifier), titled: title),
           AXUIElementPerformAction(button, kAXPressAction as CFString) == .success {
            return .pressedButton(title)
        }
        guard !target.stopKeys.isEmpty else { return .skipped("\(target.name) has no stop keys") }
        guard AXIsProcessTrusted() else { return .skipped("Accessibility not granted") }
        // Esc goes to whatever is in front; only send it when that's the target.
        guard isFocused(target) else {
            return .skipped("\(target.name) isn't in front (front: \(focusedBundleID() ?? "unknown")), so no keys were sent")
        }
        let focus = AX.focusedElement()
        guard SkydiveControls.allowsEscape(skydive: target.id == TargetConfig.skydive.id,
                focusKnown: focus.flatMap(AX.role) != nil, editing: focus.map(AX.isTextInput) ?? false) else {
            return .skipped("Use Stop in Skydive to protect your draft")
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

    public static func focusedRole() -> String? {
        AX.focusedElement().flatMap(AX.role)
    }

    /// Fire the target's invoke shortcut and record what has focus over the next ~2 s.
    /// For diagnosing targets whose shortcut doesn't bring them up.
    public static func probeInvoke(_ target: TargetConfig) async -> [String] {
        func snapshot(_ label: String) -> String {
            "\(label) front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "nil") "
                + "focused=\(focusedBundleID() ?? "nil") role=\(focusedRole() ?? "nil") match=\(isFocused(target))"
        }
        var lines = ["trusted=\(AXIsProcessTrusted())", snapshot("before")]
        let readOnly = ProcessInfo.processInfo.environment["OSB_PROBE_READONLY"] == "1"
        if !readOnly, let invoke = target.invoke { KeyPoster.post(invoke); lines.append("posted \(invoke)") }
        if !readOnly, let m = target.invokeDoubleTap { KeyPoster.doubleTap(m); lines.append("posted double-tap \(m.symbol)") }
        for i in 1...(readOnly ? 1 : 20) {
            try? await Task.sleep(for: .milliseconds(100))
            lines.append(snapshot("+\(i * 100)ms"))
        }
        // What's inside the target's windows: is there anything OSB could type into?
        for app in NSWorkspace.shared.runningApplications
        where target.bundleIDPrefixes.contains(where: { (app.bundleIdentifier ?? "").hasPrefix($0) }) {
            lines.append("app \(app.bundleIdentifier ?? "?") pid \(app.processIdentifier)")
            let root = AXUIElementCreateApplication(app.processIdentifier)
            var budget = 120
            func walk(_ el: AXUIElement, _ depth: Int) {
                guard depth < 9, budget > 0 else { return }
                budget -= 1
                let role = AX.role(el) ?? "?"
                let title = [kAXTitleAttribute, kAXDescriptionAttribute, kAXPlaceholderValueAttribute]
                    .compactMap { AX.string(el, $0) }.filter { !$0.isEmpty }.joined(separator: " | ")
                guard role != "AXMenuBar" else { return }
                let editable = AX.isSettable(el, kAXValueAttribute) || AX.isSettable(el, kAXSelectedTextAttribute)
                var actions: CFArray?
                AXUIElementCopyActionNames(el, &actions)
                let acts = ((actions as? [String]) ?? []).filter { !$0.hasPrefix("AXShowMenu") && !$0.hasPrefix("AXScroll") }
                var extra = ""
                if role == "AXWindow" {
                    var pos: CFTypeRef?, size: CFTypeRef?
                    AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &pos)
                    AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &size)
                    var p = CGPoint.zero, z = CGSize.zero
                    if let pos, CFGetTypeID(pos) == AXValueGetTypeID() { AXValueGetValue(pos as! AXValue, .cgPoint, &p) }
                    if let size, CFGetTypeID(size) == AXValueGetTypeID() { AXValueGetValue(size as! AXValue, .cgSize, &z) }
                    extra = " pos=\(Int(p.x)),\(Int(p.y)) size=\(Int(z.width))x\(Int(z.height))"
                }
                if role == "AXUnknown" || role == "AXGroup" { if let sub = AX.string(el, kAXSubroleAttribute) { extra += " subrole=\(sub)" } }
                if editable { extra += " focused=\(AX.copy(el, kAXFocusedAttribute) as? Bool == true) empty=\(AX.string(el, kAXValueAttribute)?.isEmpty == true)" }
                lines.append(String(repeating: "  ", count: depth) + role + (title.isEmpty ? "" : " \"\(title.prefix(60))\"")
                    + (editable ? " [editable]" : "") + (acts.isEmpty ? "" : " actions=\(acts)") + extra)
                var children: CFTypeRef?
                if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &children) == .success,
                   let kids = children as? [AXUIElement] {
                    kids.forEach { walk($0, depth + 1) }
                }
            }
            walk(root, 1)
        }
        return lines
    }

    public static func focusedBundleID() -> String? {
        AX.focusedElement().flatMap(AX.bundleID(of:)) ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }
}
