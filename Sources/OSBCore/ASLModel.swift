import CoreML
import Foundation

/// The pretrained ASL model (`OSB-ASL.mlpackage`, trained by `training/asl`): hand and face
/// landmarks in, probabilities over the dataset's 250 signs out.
public final class ASLModel: @unchecked Sendable {
    /// Dataset sign → OSB ASL pack gloss, for the signs that are in both. The dataset is everyday
    /// vocabulary from a children's ASL game, so only these 12 of its 250 signs are pack words. A
    /// prediction outside this table is never sent anywhere.
    public static let packGlosses: [String: String] = [
        "open": "OPEN", "close": "CLOSE", "up": "UP", "down": "DOWN", "find": "FIND", "finish": "FINISH",
        "yes": "YES", "no": "NO", "now": "NOW", "read": "READ", "tomorrow": "TOMORROW", "where": "WHERE",
    ]

    let model: MLModel
    let probabilitiesName: String
    /// Values per frame the model takes. Older hand-only models take the first 86 of ours.
    public let featuresPerFrame: Int
    private let lock = NSLock()

    public init(compiledModelAt url: URL) throws {
        let config = MLModelConfiguration()
        config.computeUnits = .cpuOnly   // full-precision model, so it answers exactly like training did
        model = try MLModel(contentsOf: url, configuration: config)
        let desc = model.modelDescription
        guard let input = desc.inputDescriptionsByName["features"]?.multiArrayConstraint,
              input.shape.count == 3, input.shape[1].intValue == ASLFeatures.frames,
              input.shape[2].intValue <= ASLFeatures.perFrame,
              let probs = desc.predictedProbabilitiesName
        else { throw CocoaError(.coderInvalidValue) }
        featuresPerFrame = input.shape[2].intValue
        probabilitiesName = probs
    }

    /// Compiles an `.mlpackage` (or loads an already compiled `.mlmodelc`).
    public static func load(from url: URL) async throws -> ASLModel {
        let compiled = url.pathExtension == "mlmodelc" ? url : try await MLModel.compileModel(at: url)
        return try ASLModel(compiledModelAt: compiled)
    }

    /// Whether this model uses face points (so the camera should find the face).
    public var usesFace: Bool { featuresPerFrame > ASLFeatures.handFeatures }

    /// All 250 dataset signs with their probabilities, most likely first. nil if the clip has fewer
    /// than `ASLFeatures.minFrames` frames with a hand.
    public func classify(_ frames: [HandFrame]) -> [(sign: String, probability: Double)]? {
        guard let features = ASLFeatures.sample(frames) else { return nil }
        return classify(features: features)
    }

    func classify(features: [Float]) -> [(sign: String, probability: Double)]? {
        let n = featuresPerFrame, per = ASLFeatures.perFrame, t = ASLFeatures.frames
        guard let array = try? MLMultiArray(shape: [1, NSNumber(value: t), NSNumber(value: n)], dataType: .float32) else { return nil }
        array.withUnsafeMutableBufferPointer(ofType: Float.self) { ptr, strides in
            for f in 0..<t {
                for c in 0..<n { ptr[f * strides[1] + c * strides[2]] = features[f * per + c] }
            }
        }
        lock.lock(); defer { lock.unlock() }
        guard let input = try? MLDictionaryFeatureProvider(dictionary: ["features": array]),
              let out = try? model.prediction(from: input),
              let probs = out.featureValue(for: probabilitiesName)?.dictionaryValue as? [String: NSNumber]
        else { return nil }
        return probs.map { (sign: $0.key, probability: $0.value.doubleValue) }.sorted { $0.probability > $1.probability }
    }
}

/// Recognizes the ASL pack signs the pretrained model knows, so they work without recording.
///
/// Strict on purpose: the model is right about half the time on new signers and is sometimes
/// confidently wrong, so a guess is only offered when the model's top sign (out of all 250) is a
/// pack word, is likely enough and clearly beats the runner-up. Nothing is sent without CONFIRM.
public final class ASLModelRecognizer: SignRecognizer {
    public struct Config: Sendable {
        public var useWebcamMotion = true
        public var minProbability = 0.6
        /// Top probability ÷ runner-up probability.
        public var minMarginRatio = 2.5
        public init() {}
    }

    public let model: ASLModel
    public let config: Config
    /// Pack gloss → the vocabulary entry it sends.
    let entries: [String: VocabularyEntry]

    /// Only glosses present in `vocabulary` (and in `ASLModel.packGlosses`) can be recognized.
    public init(model: ASLModel, vocabulary: Vocabulary, config: Config = Config()) {
        self.model = model
        self.config = config
        let glosses = Set(ASLModel.packGlosses.values)
        var e: [String: VocabularyEntry] = [:]
        for entry in vocabulary.entries where glosses.contains(entry.label) { e[entry.label] = entry }
        entries = e
    }

    /// Glosses this recognizer can produce for the current vocabulary.
    public var labels: [String] { entries.keys.sorted() }

    public func recognize(_ frames: [HandFrame]) -> Recognition? {
        guard !entries.isEmpty, let ranked = model.classify(frames), let top = ranked.first else { return nil }
        if config.useWebcamMotion, let cue = MacSignMotion.candidate(frames), let entry = entries[cue] {
            // Conflicting strong pack predictions need a retry, not an arbitrary winner.
            let conflict = Self.decide(ranked: ranked, entries: entries, config: config)
            return Recognition(label: cue, prompt: entry.prompt, distance: 0, threshold: 0,
                               marginRatio: 1, runnerUp: top.sign,
                               accepted: conflict?.accepted != true || conflict?.label == cue)
        }
        return Self.decide(ranked: ranked, entries: entries, config: config)
            ?? Recognition(label: top.sign, prompt: "", distance: Float(1 - top.probability),
                           threshold: Float(1 - config.minProbability), marginRatio: 1,
                           runnerUp: ranked.dropFirst().first?.sign, accepted: false)
    }

    static func decide(ranked: [(sign: String, probability: Double)], entries: [String: VocabularyEntry],
                       config: Config) -> Recognition? {
        guard let top = ranked.first, let gloss = ASLModel.packGlosses[top.sign], let entry = entries[gloss] else { return nil }
        let second = ranked.dropFirst().first
        let margin = second.map { $0.probability > 0 ? top.probability / $0.probability : .infinity } ?? .infinity
        return Recognition(
            label: entry.label,
            prompt: entry.prompt,
            distance: Float(1 - top.probability),
            threshold: Float(1 - config.minProbability),
            marginRatio: Float(min(margin, 1e6)),
            runnerUp: second.map { ASLModel.packGlosses[$0.sign] ?? $0.sign },
            accepted: top.probability >= config.minProbability && margin >= config.minMarginRatio
        )
    }
}

/// The signer's own recordings first; the pretrained model only for what they didn't match.
public final class CombinedRecognizer: SignRecognizer {
    public let personal: TemplateRecognizer
    public let pretrained: SignRecognizer?

    public init(personal: TemplateRecognizer, pretrained: SignRecognizer?) {
        self.personal = personal
        self.pretrained = pretrained
    }

    public func recognize(_ frames: [HandFrame]) -> Recognition? {
        let own = personal.isReady ? personal.recognize(frames) : nil
        if let own, own.accepted { return own }
        let model = pretrained?.recognize(frames)
        if let model, model.accepted { return model }
        return own ?? model
    }
}
