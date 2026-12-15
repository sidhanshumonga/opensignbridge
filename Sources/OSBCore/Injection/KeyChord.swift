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

/// Posts synthetic key events. Requires the Accessibility permission.
public enum KeyPoster {
    public static func post(_ chord: KeyChord) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let ev = CGEvent(keyboardEventSource: source, virtualKey: chord.keyCode, keyDown: down) else { continue }
            // Set flags explicitly so modifiers still physically held from a hotkey don't leak in.
            ev.flags = chord.flags
            ev.post(tap: .cghidEventTap)
        }
    }
}
