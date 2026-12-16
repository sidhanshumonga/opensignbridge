import Foundation

public struct PendingUtterance: Equatable, Sendable, Identifiable {
    public var id = UUID()
    public var label: String
    public var text: String
    public var createdAt: TimeInterval
    /// Auto-send time, or nil when the signer must confirm.
    public var deadline: TimeInterval?
    /// Sentence mode: the signs so far, in order, with what each means in English.
    public var signs: [SignedWord] = []
    /// True once `text` is an AI rewrite of `signs` rather than the literal word-by-word reading.
    public var rewritten = false

    public var glosses: [String] { signs.map(\.gloss) }
}

/// One sign in a sentence: its gloss (the sign's label) and its English meaning.
public struct SignedWord: Equatable, Sendable, Codable {
    public var gloss: String
    public var meaning: String

    public init(gloss: String, meaning: String) {
        self.gloss = gloss
        self.meaning = meaning
    }
}

/// How recognized signs become a message.
public enum ComposeMode: String, Codable, Sendable, CaseIterable {
    /// Each sign is a whole message: its entry's text is what gets sent.
    case single
    /// Signs build up a sentence until CONFIRM. Each sign adds a word; DELETE-LAST removes one.
    case sentence
}

/// Word-by-word English for a run of signs, used until (or instead of) an AI rewrite.
public enum GlossText {
    public static func literal(_ signs: [SignedWord]) -> String {
        let words = signs.map { s -> String in
            let m = s.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
            return m.isEmpty ? s.gloss.replacingOccurrences(of: "-", with: " ").lowercased() : m
        }
        var text = words.joined(separator: " ")
        guard let first = text.first else { return "" }
        text = first.uppercased() + text.dropFirst()
        if let last = text.last, !".!?".contains(last) { text += "." }
        return text
    }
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

    /// Sentence mode: add a sign to the pending sentence (starting one if needed).
    /// The text resets to the literal reading; any AI rewrite is redone for the new words.
    @discardableResult
    public func append(_ word: SignedWord, now: TimeInterval) -> PendingUtterance {
        var p = pending ?? PendingUtterance(label: "", text: "", createdAt: now)
        p.signs.append(word)
        refresh(&p, now: now)
        pending = p
        return p
    }

    /// Sentence mode: remove the last sign. Returns nil when that empties the sentence.
    public func deleteLast(now: TimeInterval) -> PendingUtterance? {
        guard var p = pending, !p.signs.isEmpty else { return nil }
        p.signs.removeLast()
        guard !p.signs.isEmpty else { pending = nil; return nil }
        refresh(&p, now: now)
        pending = p
        return p
    }

    /// Replace the text with a rewrite, but only if it's still for exactly these signs:
    /// a rewrite that arrives after the sentence changed is dropped.
    public func revise(id: UUID, signs: [SignedWord], text: String) -> PendingUtterance? {
        guard var p = pending, p.id == id, p.signs == signs, !text.isEmpty else { return nil }
        p.text = text
        p.rewritten = true
        pending = p
        return p
    }

    private func refresh(_ p: inout PendingUtterance, now: TimeInterval) {
        p.label = p.glosses.joined(separator: " ")
        p.text = GlossText.literal(p.signs)
        p.rewritten = false
        if case .autoSend(let delay) = policy {
            p.deadline = now + max(delay, SendPolicy.minimumAutoDelay)
        }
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
