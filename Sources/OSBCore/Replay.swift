import Foundation

/// Hotkey / button input that happens during a session.
public enum ReplayInput: Codable, Equatable, Sendable {
    case confirm
    case cancel
    case stop
    case pushToSign
    case record(label: String)
}

public struct TimedInput: Codable, Equatable, Sendable {
    public var time: TimeInterval
    public var input: ReplayInput

    public init(time: TimeInterval, input: ReplayInput) {
        self.time = time
        self.input = input
    }
}

public struct ReplaySettings: Codable, Equatable, Sendable {
    public var mode: SegmentationMode
    public var policy: SendPolicy
    public var zone: SigningZone
    /// nil (older sessions) = single.
    public var compose: ComposeMode?

    public init(
        mode: SegmentationMode = .presence, policy: SendPolicy = .confirm, zone: SigningZone = SigningZone(),
        compose: ComposeMode? = nil
    ) {
        self.mode = mode
        self.policy = policy
        self.zone = zone
        self.compose = compose
    }
}

/// A complete, replayable record of a session: the vocabulary, the settings, every hand frame and
/// every input. Contains hand-joint coordinates only, never images.
///
/// The app can capture one (menu › Capture debug session); `osb-replay` and the regression tests
/// play them back deterministically.
public struct ReplaySession: Codable, Equatable, Sendable {
    public static let currentFormat = 1

    public var format: Int
    public var name: String
    public var notes: String?
    public var settings: ReplaySettings
    public var vocabulary: Vocabulary
    public var frames: [HandFrame]
    public var inputs: [TimedInput]
    /// Keep the clock running this long after the last frame (e.g. to let an auto-send countdown finish).
    public var tailSeconds: TimeInterval

    public init(
        name: String, notes: String? = nil, settings: ReplaySettings = ReplaySettings(),
        vocabulary: Vocabulary, frames: [HandFrame], inputs: [TimedInput] = [], tailSeconds: TimeInterval = 0
    ) {
        self.format = Self.currentFormat
        self.name = name
        self.notes = notes
        self.settings = settings
        self.vocabulary = vocabulary
        self.frames = frames
        self.inputs = inputs
        self.tailSeconds = tailSeconds
    }

    public var startTime: TimeInterval {
        min(frames.first?.time ?? 0, inputs.map(\.time).min() ?? .infinity)
    }

    public var endTime: TimeInterval {
        max(frames.last?.time ?? 0, inputs.map(\.time).max() ?? 0) + tailSeconds
    }

    /// Shift every timestamp so the session starts at 0.
    public func normalized() -> ReplaySession {
        let t0 = startTime.isFinite ? startTime : 0
        var copy = self
        copy.frames = frames.map { var f = $0; f.time -= t0; return f }
        copy.inputs = inputs.map { TimedInput(time: $0.time - t0, input: $0.input) }
        return copy
    }

    public static func load(from url: URL) throws -> ReplaySession {
        let s = try JSONDecoder().decode(ReplaySession.self, from: Data(contentsOf: url))
        guard s.format <= currentFormat else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "Session format \(s.format) is newer than this build supports (\(currentFormat))."])
        }
        return s
    }

    /// Pretty JSON for files people read; compact for large fixtures.
    public func save(to url: URL, pretty: Bool = true) throws {
        if pretty {
            try JSONStore<ReplaySession>(url: url).save(self)
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        try enc.encode(self).write(to: url, options: .atomic)
    }
}

public struct ReplayResult: Sendable {
    public var events: [(time: TimeInterval, event: EngineEvent)]

    /// One line per meaningful event: `[t] description`. Stop-progress updates are left out.
    public var transcript: [String] {
        events.compactMap { e in
            EventSummary.describe(e.event).map { String(format: "[%5.2f] ", e.time) + $0 }
        }
    }

    /// Like `transcript` but without timestamps, for checks that shouldn't depend on timing.
    public var untimedTranscript: [String] {
        events.compactMap { EventSummary.describe($0.event) }
    }
}

public enum EventSummary {
    public static func describe(_ event: EngineEvent) -> String? {
        switch event {
        case .segmentStarted: "segment started"
        case .segmentDiscarded: "segment discarded"
        case .captured(let label, let frames): "captured \(label) (\(frames.count > 0 ? "ok" : "empty"))"
        case .recognized(let r): "recognized \(r.label)"
        case .rejected(nil): "rejected (no vocabulary)"
        case .rejected(let r?): "rejected (closest \(r.label))"
        case .pending(let p): "pending \(p.label) \"\(p.text)\"" + (p.deadline != nil ? " [auto]" : "")
        case .send(let p): "send \"\(p.text)\""
        case .cancelled(let p): "cancelled \"\(p.text)\""
        case .stopProgress: nil
        case .emergencyStop: "emergency stop"
        }
    }
}

/// Deterministic playback: frames and inputs in time order, with clock ticks in between so
/// timer-driven behaviour (auto-send) happens exactly as it would live.
public enum ReplayRunner {
    public static func makeEngine(for session: ReplaySession) -> BridgeEngine {
        let engine = BridgeEngine(
            mode: session.settings.mode,
            policy: session.settings.policy,
            zone: session.settings.zone,
            recognizer: TemplateRecognizer(vocabulary: session.vocabulary)
        )
        engine.compose = session.settings.compose ?? .single
        return engine
    }

    public static func apply(_ input: ReplayInput, to engine: BridgeEngine, at time: TimeInterval) -> [EngineEvent] {
        switch input {
        case .confirm: return engine.confirm()
        case .cancel: return engine.cancel()
        case .stop: return engine.emergencyStop()
        case .pushToSign: return engine.toggleSegment(now: time)
        case .record(let label):
            engine.startRecording(label: label)
            return []
        }
    }

    /// `recognizer` replaces the session's own (its recorded templates), e.g. to probe a model.
    public static func run(_ session: ReplaySession, tickInterval: TimeInterval = 0.1,
                           recognizer: SignRecognizer? = nil) -> ReplayResult {
        let engine = makeEngine(for: session)
        if let recognizer { engine.recognizer = recognizer }
        if let recognizer = recognizer as? ASLModelRecognizer, recognizer.config.useWebcamMotion {
            engine.segmenter.config.cooldown = 0.5
            engine.gate.policy = .confirm
        }
        enum Step { case frame(HandFrame), input(TimedInput) }
        // Inputs sort before frames at the same timestamp (a key press lands before the next frame).
        let steps: [(TimeInterval, Int, Step)] =
            session.frames.map { ($0.time, 1, .frame($0)) } + session.inputs.map { ($0.time, 0, .input($0)) }
        let ordered = steps.sorted { ($0.0, $0.1) < ($1.0, $1.1) }

        var out: [(TimeInterval, EngineEvent)] = []
        var nextTick = ordered.first?.0 ?? 0

        func tick(until t: TimeInterval) {
            while nextTick <= t {
                out += engine.tick(now: nextTick).map { (nextTick, $0) }
                nextTick += tickInterval
            }
        }

        for (time, _, step) in ordered {
            tick(until: time)
            switch step {
            case .frame(let f): out += engine.process(f).map { (time, $0) }
            case .input(let i): out += apply(i.input, to: engine, at: time).map { (time, $0) }
            }
        }
        tick(until: session.endTime)
        return ReplayResult(events: out)
    }
}
