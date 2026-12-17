import Foundation

/// Own the pending handoff, including the target selected at confirmation time.
/// Retain the slot until cancellation unwinds, so an older task cannot clear a new one.
@MainActor
public final class DeliverySession {
    private var task: Task<Void, Never>?
    private var destination: TargetConfig?
    public init() {}

    public func begin(to target: TargetConfig, operation: @escaping @MainActor () async -> Void) -> Bool {
        guard task == nil else { return false }
        destination = target
        task = Task { @MainActor in
            defer { task = nil; destination = nil }
            if !Task.isCancelled { await operation() }
        }
        return true
    }

    @discardableResult public func cancel() -> TargetConfig? {
        task?.cancel()
        return destination
    }

    func waitForCompletion() async { await task?.value }
}

enum SkydiveControls {
    // Skydive 26.1212 offers "Speak to Skydive" in text mode. Never press it.
    static func textModeAvailable(_ hasButton: (String) -> Bool) -> Bool {
        (hasButton("Unmute microphone") || hasButton("Speak to Skydive")) && !hasButton("Mute microphone")
    }

    static func verifyMute(hasButton: (String) -> Bool, pressMute: () -> Bool,
                           wait: () async throws -> Void) async throws {
        try Task.checkCancellation()
        if hasButton("Mute microphone") {
            guard pressMute() else { throw DeliveryError.muteUnverified }
        }
        for _ in 0..<8 {
            try Task.checkCancellation()
            if textModeAvailable(hasButton) { return }
            try await wait()
        }
        throw DeliveryError.muteUnverified
    }

    static func allowsEscape(skydive: Bool, focusKnown: Bool, editing: Bool) -> Bool {
        !skydive || (focusKnown && !editing)
    }
}
