import Foundation

/// A sign language OSB knows something about: its name, a starter vocabulary of glosses with
/// English meanings, and where to look signs up.
///
/// A pack does not contain sign data. Signs are recorded by the signer (ideally a fluent signer of
/// that language); the pack supplies the vocabulary and the language identity so sentences can be
/// rewritten into English. For ASL, a pretrained model (`ASLModel`) also covers the pack signs it
/// knows, so those work before they're recorded.
public struct SignLanguagePack: Sendable, Identifiable, Equatable {
    /// ISO 639-3 code: "ase" is American Sign Language.
    public let id: String
    public let name: String
    public let summary: String
    public let entries: [VocabularyEntry]
    /// Dictionary URL for a gloss, so the signer can check the citation form.
    public let lookup: @Sendable (String) -> URL?

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }

    public static let all: [SignLanguagePack] = [asl]

    public static func pack(id: String?) -> SignLanguagePack? { all.first { $0.id == id } }

    /// Glosses follow common ASL glossing (uppercase English words, hyphens for multi-word glosses).
    /// Meanings are what each sign contributes to the English sentence.
    public static let asl = SignLanguagePack(
        id: "ase",
        name: "American Sign Language (ASL)",
        summary: "A starter set of ASL signs for directing a computer. Build sentences by signing several "
            + "in a row, then CONFIRM. Try the built-in previews first. Record 3–5 examples for other signs.",
        entries: [
            .init(label: VocabularyEntry.confirmLabel, prompt: ""),
            .init(label: VocabularyEntry.cancelLabel, prompt: ""),
            .init(label: VocabularyEntry.deleteLastLabel, prompt: ""),
            // Actions
            .init(label: "OPEN", prompt: "open"),
            .init(label: "CLOSE", prompt: "close"),
            .init(label: "SEARCH", prompt: "search for"),
            .init(label: "FIND", prompt: "find"),
            .init(label: "WRITE", prompt: "write"),
            .init(label: "READ", prompt: "read"),
            .init(label: "SEND", prompt: "send"),
            .init(label: "SAVE", prompt: "save"),
            .init(label: "DELETE", prompt: "delete"),
            .init(label: "PLAY", prompt: "play"),
            .init(label: "SHOW", prompt: "show me"),
            .init(label: "HELP", prompt: "help me"),
            .init(label: "FINISH", prompt: "done"),
            .init(label: "AGAIN", prompt: "again"),
            .init(label: "NEXT", prompt: "next"),
            .init(label: "BACK", prompt: "go back"),
            .init(label: "SCROLL", prompt: "scroll"),
            .init(label: "UP", prompt: "up"),
            .init(label: "DOWN", prompt: "down"),
            // Things
            .init(label: "CALCULATOR", prompt: "calculator"),
            .init(label: "EMAIL", prompt: "email"),
            .init(label: "MESSAGE", prompt: "message"),
            .init(label: "INTERNET", prompt: "the web"),
            .init(label: "MUSIC", prompt: "music"),
            .init(label: "PICTURE", prompt: "photo"),
            .init(label: "DOCUMENT", prompt: "document"),
            .init(label: "CALENDAR", prompt: "calendar"),
            .init(label: "WEATHER", prompt: "weather"),
            .init(label: "NEWS", prompt: "news"),
            // Time and people
            .init(label: "TODAY", prompt: "today"),
            .init(label: "TOMORROW", prompt: "tomorrow"),
            .init(label: "NOW", prompt: "now"),
            .init(label: "ME", prompt: "me"),
            .init(label: "MY", prompt: "my"),
            .init(label: "MOTHER", prompt: "mom"),
            .init(label: "FATHER", prompt: "dad"),
            .init(label: "FRIEND", prompt: "friend"),
            // Questions and answers
            .init(label: "WHAT", prompt: "what"),
            .init(label: "WHERE", prompt: "where"),
            .init(label: "WHEN", prompt: "when"),
            .init(label: "HOW", prompt: "how"),
            .init(label: "YES", prompt: "yes"),
            .init(label: "NO", prompt: "no"),
        ],
        lookup: { gloss in
            let word = gloss.lowercased().replacingOccurrences(of: "-", with: " ")
            guard let q = word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
            return URL(string: "https://www.signingsavvy.com/search/\(q)")
        }
    )
}
