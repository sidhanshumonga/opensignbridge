import Carbon
import Foundation

/// System-wide hotkeys via Carbon's RegisterEventHotKey: works without Accessibility and while
/// another app is in front.
final class HotKeyCenter {
    static let shared = HotKeyCenter()

    struct HotKey {
        let keyCode: UInt32
        let modifiers: UInt32
        let display: String
    }

    // ⌃⌥ + key for everything, so none collide with the target app's own shortcuts.
    static let mods = UInt32(controlKey | optionKey)
    static let stop = HotKey(keyCode: UInt32(kVK_Escape), modifiers: mods, display: "⌃⌥Esc")
    static let confirm = HotKey(keyCode: UInt32(kVK_Return), modifiers: mods, display: "⌃⌥Return")
    static let cancel = HotKey(keyCode: UInt32(kVK_Delete), modifiers: mods, display: "⌃⌥Delete")
    // Not ⌃⌥Space: macOS uses it for "Select next source in Input menu" and swallows it.
    static let pushToSign = HotKey(keyCode: UInt32(kVK_ANSI_S), modifiers: mods, display: "⌃⌥S")

    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [EventHotKeyRef] = []
    private var installed = false

    func register(_ key: HotKey, _ action: @escaping () -> Void) {
        installHandlerIfNeeded()
        let id = UInt32(handlers.count + 1)
        handlers[id] = action
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4F53_4221), id: id) // 'OSB!'
        let status = RegisterEventHotKey(key.keyCode, key.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if status == noErr, let ref { refs.append(ref) } else { NSLog("OSB: couldn't register hotkey \(key.display) (\(status))") }
    }

    fileprivate func fire(_ id: UInt32) {
        DispatchQueue.main.async { self.handlers[id]?() }
    }

    private func installHandlerIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            HotKeyCenter.shared.fire(hk.id)
            return noErr
        }, 1, &spec, nil, nil)
    }
}
