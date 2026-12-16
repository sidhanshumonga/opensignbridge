import Foundation

/// One recorded example of a sign.
public struct SignSample: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var recordedAt: Date
    public var frames: [HandFrame]

    public init(id: UUID = UUID(), recordedAt: Date = Date(), frames: [HandFrame]) {
        self.id = id
        self.recordedAt = recordedAt
        self.frames = frames
    }
}

/// A sign the user has taught OSB, and the English text it sends.
///
/// `label` is the user's own gloss (e.g. `SCROLL-DOWN`). OSB never ships "the" sign for a word:
/// every signer records their own, in their own language and dialect.
public struct VocabularyEntry: Codable, Sendable, Identifiable, Equatable {
    public static let confirmLabel = "CONFIRM"
    public static let cancelLabel = "CANCEL"
    /// Sentence mode: remove the last sign from the sentence being built.
    public static let deleteLastLabel = "DELETE-LAST"
    public static let controlLabels: Set<String> = [confirmLabel, cancelLabel, deleteLastLabel]

    public var id: UUID
    public var label: String
    public var prompt: String
    public var samples: [SignSample]

    public init(id: UUID = UUID(), label: String, prompt: String, samples: [SignSample] = []) {
        self.id = id
        self.label = label
        self.prompt = prompt
        self.samples = samples
    }

    /// CONFIRM, CANCEL and DELETE-LAST act on the pending message instead of sending text.
    public var isControl: Bool { Self.controlLabels.contains(label) }
}

public struct Vocabulary: Codable, Sendable, Equatable {
    public var version: Int
    public var entries: [VocabularyEntry]
    /// The sign language this vocabulary is in, as a `SignLanguagePack` id (e.g. "ase" for ASL).
    /// nil = the signer's own signs, no particular language.
    public var language: String?

    public init(version: Int = 1, entries: [VocabularyEntry], language: String? = nil) {
        self.version = version
        self.entries = entries
        self.language = language
    }

    /// Add a pack's entries that aren't here yet (matched by label). Existing entries and their
    /// samples are kept. Returns how many were added.
    @discardableResult
    public mutating func adopt(_ pack: SignLanguagePack) -> Int {
        language = pack.id
        var added = 0
        for entry in pack.entries where !entries.contains(where: { $0.label == entry.label }) {
            entries.append(VocabularyEntry(label: entry.label, prompt: entry.prompt))
            added += 1
        }
        return added
    }

    /// Labels and prompts only — no samples. The signer records every sign themselves.
    public static let starter = Vocabulary(entries: [
        VocabularyEntry(label: VocabularyEntry.confirmLabel, prompt: ""),
        VocabularyEntry(label: VocabularyEntry.cancelLabel, prompt: ""),
        VocabularyEntry(label: "SCROLL-DOWN", prompt: "Scroll down."),
        VocabularyEntry(label: "SCROLL-UP", prompt: "Scroll up."),
        VocabularyEntry(label: "UNDO", prompt: "Undo that last action."),
        VocabularyEntry(label: "YES", prompt: "Yes, go ahead."),
        VocabularyEntry(label: "NO", prompt: "No, don't do that."),
        VocabularyEntry(label: "SUMMARIZE", prompt: "Summarize what's on my screen."),
    ])

    public var sampleCount: Int { entries.reduce(0) { $0 + $1.samples.count } }

    @discardableResult
    public mutating func addSample(_ frames: [HandFrame], to label: String) -> Int? {
        guard let i = entries.firstIndex(where: { $0.label == label }) else { return nil }
        entries[i].samples.append(SignSample(frames: frames))
        return entries[i].samples.count
    }
}

/// JSON file persistence. Missing file → starter vocabulary.
public struct JSONStore<Value: Codable> {
    public let url: URL
    public init(url: URL) { self.url = url }

    public func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
    }

    public func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(value).write(to: url, options: .atomic)
    }
}

public enum OSBPaths {
    /// `~/Library/Application Support/OpenSignBridge`, or `$OSB_SUPPORT_DIR` when set (tests, E2E runs).
    public static var supportDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["OSB_SUPPORT_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenSignBridge", isDirectory: true)
    }
    public static var sessions: URL { supportDirectory.appendingPathComponent("sessions", isDirectory: true) }
    public static var vocabulary: URL { supportDirectory.appendingPathComponent("vocabulary.json") }
    public static var targets: URL { supportDirectory.appendingPathComponent("targets.json") }
}
