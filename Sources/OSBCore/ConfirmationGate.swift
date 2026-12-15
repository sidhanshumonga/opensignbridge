import Foundation

public struct PendingUtterance: Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var label: String
    public var text: String
    public var createdAt: TimeInterval
    /// Auto-send time, or nil when the signer must confirm.
    public var deadline: TimeInterval?
}

public enum SendPolicy: Codable, Equatable, Sendable {
    /// Nothing is sent until the signer confirms (CONFIRM sign, hotkey, or HUD button). The default.
    case confirm
    /// Sent automatically after `delay` unless cancelled. Clamped to at least `minimumAutoDelay`:
    /// a half-second window is too short to read a sentence and react.
    case autoSend(delay: TimeInterval)

    public static let minimumAutoDelay: TimeInterval = 2.0
}

/// Holds at most one recognized message between recognition and delivery.
public final class ConfirmationGate {
    public var policy: SendPolicy
    public private(set) var pending: PendingUtterance?

    public init(policy: SendPolicy = .confirm) { self.policy = policy }

    /// A new message replaces any older pending one.
    @discardableResult
    public func propose(label: String, text: String, now: TimeInterval) -> PendingUtterance {
        var deadline: TimeInterval?
        if case .autoSend(let delay) = policy {
            deadline = now + max(delay, SendPolicy.minimumAutoDelay)
        }
        let p = PendingUtterance(label: label, text: text, createdAt: now, deadline: deadline)
        pending = p
        return p
    }

    public func confirm() -> PendingUtterance? {
        defer { pending = nil }
        return pending
    }

    public func cancel() -> PendingUtterance? {
        defer { pending = nil }
        return pending
    }

    /// Returns the message once its auto-send deadline passes.
    public func tick(now: TimeInterval) -> PendingUtterance? {
        guard let p = pending, let d = p.deadline, now >= d else { return nil }
        pending = nil
        return p
    }
}
