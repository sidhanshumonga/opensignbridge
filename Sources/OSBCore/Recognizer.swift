import Foundation

public struct Recognition: Sendable, Equatable {
    public var label: String
    public var prompt: String
    /// DTW distance to the closest sample of `label`.
    public var distance: Float
    /// Largest distance accepted for `label` (from how consistent its own samples are).
    public var threshold: Float
    /// Runner-up label's distance ÷ best distance. Near 1 means two signs were almost tied.
    public var marginRatio: Float
    public var runnerUp: String?
    public var accepted: Bool

    public var confidence: Double {
        guard threshold.isFinite, threshold > 0 else { return accepted ? 0.5 : 0 }
        return max(0, min(1, Double(1 - distance / threshold)))
    }
}

/// Anything that turns a signed segment into a recognition. The template matcher below is the
/// on-device default; a cloud provider would be another conformance.
public protocol SignRecognizer: AnyObject {
    func recognize(_ frames: [HandFrame]) -> Recognition?
}

/// Nearest-neighbour matching against the signer's own recorded samples, using DTW over hand landmarks.
///
/// No pretrained model and no training step: record 3–5 samples per sign and it works, offline.
/// It suits a command vocabulary of tens of signs; it is not continuous sign-language translation.
public final class TemplateRecognizer: SignRecognizer {
    public struct Config: Sendable {
        public var resampleLength = 24
        public var bandFraction = 0.25
        /// Reject when the runner-up is nearly as close as the best match.
        public var minMarginRatio: Float = 1.15
        /// A label accepts matches up to this multiple of its own samples' typical spread.
        public var thresholdMultiplier: Float = 2.5
        public init() {}
    }

    struct Template {
        let entry: VocabularyEntry
        let sequences: [[[Float]]]
        var threshold: Float = .infinity
    }

    public let config: Config
    let templates: [Template]

    public init(vocabulary: Vocabulary, config: Config = Config()) {
        self.config = config
        var built = vocabulary.entries.filter { !$0.samples.isEmpty }.map { entry in
            Template(entry: entry, sequences: entry.samples.map { Features.sequence($0.frames, length: config.resampleLength) })
        }

        // Spread = mean pairwise distance among a label's own samples.
        var spreads: [Int: Float] = [:]
        for (i, t) in built.enumerated() where t.sequences.count >= 2 {
            var total: Float = 0, pairs: Float = 0
            for a in 0..<t.sequences.count {
                for b in (a + 1)..<t.sequences.count {
                    total += DTW.distance(t.sequences[a], t.sequences[b], bandFraction: config.bandFraction)
                    pairs += 1
                }
            }
            spreads[i] = total / pairs
        }
        let sorted = spreads.values.sorted()
        let global: Float? = sorted.isEmpty ? nil : sorted[sorted.count / 2]
        for i in built.indices {
            // Floor at half the global spread so a label recorded identically twice isn't unmatchable.
            guard let s = spreads[i] ?? global else { continue }
            built[i].threshold = max(s, (global ?? s) * 0.5) * config.thresholdMultiplier
        }
        templates = built
    }

    public var isReady: Bool { !templates.isEmpty }
    public var readyLabels: [String] { templates.map(\.entry.label) }

    public func recognize(_ frames: [HandFrame]) -> Recognition? {
        guard !templates.isEmpty, !frames.isEmpty else { return nil }
        let query = Features.sequence(frames, length: config.resampleLength)
        let scored = templates
            .map { t in (t, t.sequences.map { DTW.distance(query, $0, bandFraction: config.bandFraction) }.min() ?? .infinity) }
            .sorted { $0.1 < $1.1 }
        let (best, d1) = scored[0]
        let second = scored.count > 1 ? scored[1] : nil
        let margin: Float = second.map { d1 > 0 ? $0.1 / d1 : .infinity } ?? .infinity
        return Recognition(
            label: best.entry.label,
            prompt: best.entry.prompt,
            distance: d1,
            threshold: best.threshold,
            marginRatio: margin,
            runnerUp: second?.0.entry.label,
            accepted: d1 <= best.threshold && margin >= config.minMarginRatio
        )
    }

    public struct Confusion: Hashable, Sendable {
        public var actual: String
        public var predicted: String
    }

    public struct Evaluation: Sendable, Equatable {
        public var total: Int
        public var correct: Int
        public var confusions: [Confusion: Int]
        public var accuracy: Double { total == 0 ? 0 : Double(correct) / Double(total) }
    }

    /// Classify each sample against all the others. Low accuracy or a frequent confusion pair means
    /// two signs are too alike for this matcher: record more samples or pick a more distinct sign.
    public func leaveOneOut() -> Evaluation {
        var eval = Evaluation(total: 0, correct: 0, confusions: [:])
        for (ti, t) in templates.enumerated() where t.sequences.count >= 2 {
            for (si, query) in t.sequences.enumerated() {
                var best: (label: String, d: Float) = ("", .infinity)
                for (tj, other) in templates.enumerated() {
                    for (sj, seq) in other.sequences.enumerated() where !(ti == tj && si == sj) {
                        let d = DTW.distance(query, seq, bandFraction: config.bandFraction)
                        if d < best.d { best = (other.entry.label, d) }
                    }
                }
                eval.total += 1
                if best.label == t.entry.label {
                    eval.correct += 1
                } else {
                    eval.confusions[Confusion(actual: t.entry.label, predicted: best.label), default: 0] += 1
                }
            }
        }
        return eval
    }
}
