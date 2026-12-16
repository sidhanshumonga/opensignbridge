import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Turns a run of signs (glosses in signing order) into one natural English instruction.
/// The result is only ever shown for the signer to confirm; it is never sent unseen.
public protocol GlossRewriter: Sendable {
    /// nil when the rewriter can't run (model not available) or its answer fails the checks.
    func rewrite(_ signs: [SignedWord], language: String) async -> String?
}

public enum GlossRewriteCheck {
    /// Reject answers that look like chatter instead of one instruction: multiple lines, far longer
    /// than the signed words, or a refusal/explanation.
    public static func accept(_ raw: String, for signs: [SignedWord]) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'"))
        guard !text.isEmpty, !text.contains("\n") else { return nil }
        let literal = GlossText.literal(signs)
        guard text.count <= max(40, literal.count * 3) else { return nil }
        let lowered = text.lowercased()
        for tell in ["i'm sorry", "i cannot", "i can't", "as an ai", "gloss", "asl"] where lowered.contains(tell) {
            return nil
        }
        if let last = text.last, !".!?".contains(last) { text += "." }
        return text
    }
}

/// Apple's on-device language model (Apple Intelligence). Private: nothing leaves the Mac.
public struct OnDeviceGlossRewriter: GlossRewriter {
    public init() {}

    public static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    /// Why it isn't available, in words a user can act on.
    public static var unavailableReason: String? {
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.appleIntelligenceNotEnabled): return "Turn on Apple Intelligence in System Settings."
        case .unavailable(.modelNotReady): return "Apple Intelligence is still downloading its model."
        case .unavailable(.deviceNotEligible): return "This Mac can't run Apple Intelligence."
        case .unavailable: return "Apple Intelligence isn't available."
        }
        #else
        return "This macOS version has no on-device language model."
        #endif
    }

    public func rewrite(_ signs: [SignedWord], language: String) async -> String? {
        #if canImport(FoundationModels)
        guard Self.isAvailable, !signs.isEmpty else { return nil }
        let instructions = """
        You turn a sequence of \(language) signs into one short English instruction that a person \
        gives to a computer assistant. The signs come as glosses in signing order, each with its \
        English meaning. Sign language grammar differs from English: time words often come first, \
        topics before comments, and small words are left out. Write the natural English sentence the \
        signer meant. Use only what the signs say: never add apps, people, places, times or details \
        that weren't signed. Output only the instruction, nothing else.
        """
        let list = signs.map { "\($0.gloss) (\($0.meaning.isEmpty ? $0.gloss.lowercased() : $0.meaning))" }
            .joined(separator: ", ")
        do {
            let session = LanguageModelSession(instructions: instructions)
            let answer = try await session.respond(
                to: "Signs: \(list)",
                options: GenerationOptions(sampling: .greedy, temperature: 0)
            )
            return GlossRewriteCheck.accept(answer.content, for: signs)
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }
}
