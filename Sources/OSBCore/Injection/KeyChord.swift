import CoreGraphics
import Foundation

/// A key plus modifiers, stored as a macOS virtual key code so targets.json stays editable.
public struct KeyChord: Codable, Equatable, Hashable, Sendable, CustomStringConvertible {
    public var keyCode: UInt16
    public var command: Bool
    public var option: Bool
    public var control: Bool
    public var shift: Bool

    public init(keyCode: UInt16, command: Bool = false, option: Bool = false, control: Bool = false, shift: Bool = false) {
        self.keyCode = keyCode
        self.command = command
        self.option = option
        self.control = control
        self.shift = shift
    }

    public static let escape = KeyChord(keyCode: 53)
    public static let returnKey = KeyChord(keyCode: 36)
    public static let paste = KeyChord(keyCode: 9, command: true)
    public static let controlSpace = KeyChord(keyCode: 49, control: true)

    public var flags: CGEventFlags {
        var f: CGEventFlags = []
        if command { f.insert(.maskCommand) }
        if option { f.insert(.maskAlternate) }
        if control { f.insert(.maskControl) }
        if shift { f.insert(.maskShift) }
        return f
    }

    public var description: String {
        var s = ""
        if control { s += "⌃" }
        if option { s += "⌥" }
        if shift { s += "⇧" }
        if command { s += "⌘" }
        return s + (Self.keyNames[keyCode] ?? "key\(keyCode)")
    }

    static let keyNames: [UInt16: String] = [
        53: "Esc", 36: "Return", 49: "Space", 48: "Tab", 51: "Delete",
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 31: "O", 32: "U",
        34: "I", 35: "P", 37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
    ]
}

/// A modifier key on its own, for "double-tap ⌘"-style shortcuts.
public enum ModifierKey: String, Codable, Sendable, CaseIterable {
    case command, option, control, shift

    var keyCode: UInt16 {
        switch self {
        case .command: 55
        case .option: 58
        case .control: 59
        case .shift: 56
        }
    }

    var flag: CGEventFlags {
        switch self {
        case .command: .maskCommand
        case .option: .maskAlternate
        case .control: .maskControl
        case .shift: .maskShift
        }
    }

    public var symbol: String {
        switch self {
        case .command: "⌘"
        case .option: "⌥"
        case .control: "⌃"
        case .shift: "⇧"
        }
    }
}

/// Posts synthetic key events. Requires the Accessibility permission.
public enum KeyPoster {
    /// Press and release a modifier on its own twice, like a person double-tapping ⌘.
    public static func doubleTap(_ modifier: ModifierKey, gapMs: UInt32 = 90) {
        let source = CGEventSource(stateID: .hidSystemState)
        for tap in 0..<2 {
            if tap > 0 { usleep(gapMs * 1000) }
            for down in [true, false] {
                guard let ev = CGEvent(keyboardEventSource: source, virtualKey: modifier.keyCode, keyDown: down) else { continue }
                ev.type = .flagsChanged
                ev.flags = down ? modifier.flag : []
                ev.post(tap: .cghidEventTap)
                usleep(25_000)
            }
        }
    }

    /// Type text as Unicode key events, independent of keyboard layout.
    public static func type(_ text: String, to pid: pid_t? = nil) {
        let source = CGEventSource(stateID: .hidSystemState)
        for chunk in Array(text.utf16).chunked(16) {
            for down in [true, false] {
                guard let ev = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
                ev.flags = []
                chunk.withUnsafeBufferPointer { ev.keyboardSetUnicodeString(stringLength: $0.count, unicodeString: $0.baseAddress) }
                if let pid { ev.postToPid(pid) } else { ev.post(tap: .cghidEventTap) }
            }
            usleep(8_000)
        }
    }

    public static func post(_ chord: KeyChord, to pid: pid_t? = nil) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let ev = CGEvent(keyboardEventSource: source, virtualKey: chord.keyCode, keyDown: down) else { continue }
            // Set flags explicitly so modifiers still physically held from a hotkey don't leak in.
            ev.flags = chord.flags
            if let pid { ev.postToPid(pid) } else { ev.post(tap: .cghidEventTap) }
        }
    }
}

private extension Array {
    func chunked(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
