import Foundation
import Testing
@testable import OSBCore

@Suite struct ASLModelTests {
    static let modelURL = ASLFeatureTests.repo.appendingPathComponent("Models/OSB-ASL.mlpackage")

    static let pack = Vocabulary(entries: SignLanguagePack.asl.entries, language: SignLanguagePack.asl.id)

    final class Stub: SignRecognizer {
        let result: Recognition?
        init(_ r: Recognition?) { result = r }
        func recognize(_ frames: [HandFrame]) -> Recognition? { result }
    }

    static func rec(_ label: String, accepted: Bool) -> Recognition {
        Recognition(label: label, prompt: label.lowercased(), distance: 0, threshold: 1, marginRatio: 2, runnerUp: nil, accepted: accepted)
    }

    @Test func everyMappedGlossIsInTheASLPack() {
        let pack = Set(SignLanguagePack.asl.entries.map(\.label))
        for gloss in ASLModel.packGlosses.values { #expect(pack.contains(gloss), "\(gloss) isn't in the ASL pack") }
        #expect(ASLModel.packGlosses.count == 12)
    }

    @Test func acceptsOnlyAConfidentPackSign() {
        let entries = Dictionary(uniqueKeysWithValues: Self.pack.entries.map { ($0.label, $0) })
        let config = ASLModelRecognizer.Config()
        let open = ASLModelRecognizer.decide(ranked: [("open", 0.8), ("close", 0.1)], entries: entries, config: config)
        #expect(open?.accepted == true && open?.label == "OPEN" && open?.prompt == "open")
        #expect(open?.runnerUp == "CLOSE")
        // Not confident enough, or too close to the runner-up.
        #expect(ASLModelRecognizer.decide(ranked: [("open", 0.5), ("close", 0.1)], entries: entries, config: config)?.accepted == false)
        #expect(ASLModelRecognizer.decide(ranked: [("open", 0.62), ("close", 0.3)], entries: entries, config: config)?.accepted == false)
        // The model's top sign isn't a pack word: no pack word is guessed in its place.
        #expect(ASLModelRecognizer.decide(ranked: [("kitty", 0.9), ("open", 0.05)], entries: entries, config: config) == nil)
        // A pack word the vocabulary no longer has can't be produced.
        var without = entries; without["OPEN"] = nil
        #expect(ASLModelRecognizer.decide(ranked: [("open", 0.9), ("close", 0.01)], entries: without, config: config) == nil)
    }

    @Test func ownRecordingsComeFirst() {
        let personal = TemplateRecognizer(vocabulary: Self.pack)   // no samples: never matches
        let model = Stub(Self.rec("OPEN", accepted: true))
        #expect(CombinedRecognizer(personal: personal, pretrained: model).recognize([])?.label == "OPEN")
        #expect(CombinedRecognizer(personal: personal, pretrained: Stub(Self.rec("OPEN", accepted: false))).recognize([])?.accepted == false)
        #expect(CombinedRecognizer(personal: personal, pretrained: nil).recognize([]) == nil)
    }

    @Test func bundledModelLoadsAndTakesOurFeatures() async throws {
        let model = try await ASLModel.load(from: Self.modelURL)
        #expect(model.featuresPerFrame == ASLFeatures.perFrame)
        #expect(model.usesFace)
        let ranked = try #require(model.classify(features: [Float](repeating: 0, count: ASLFeatures.frames * ASLFeatures.perFrame)))
        #expect(ranked.count == 250)
        #expect(abs(ranked.map(\.probability).reduce(0, +) - 1) < 1e-3)
        for sign in ASLModel.packGlosses.keys { #expect(ranked.contains { $0.sign == sign }, "model has no \(sign)") }
    }

    /// Core ML in the app must give the same answers as PyTorch did on Kaggle. Uses the local-only
    /// test vectors (competition data); does nothing where they're absent.
    @Test func matchesKaggleOnRealClips() async throws {
        struct Vectors: Decodable {
            struct V: Decodable { var sign: String; var features: [[Double]]; var top5: [[Value]] }
            enum Value: Decodable {
                case s(String), d(Double)
                init(from d: Decoder) throws {
                    let c = try d.singleValueContainer()
                    if let s = try? c.decode(String.self) { self = .s(s) } else { self = .d(try c.decode(Double.self)) }
                }
            }
            var features: Int
            var vectors: [V]
        }
        let url = ASLFeatureTests.repo.appendingPathComponent("training/asl/output/testvectors.json")
        guard let data = try? Data(contentsOf: url) else { return }
        let file = try JSONDecoder().decode(Vectors.self, from: data)
        let model = try await ASLModel.load(from: Self.modelURL)
        guard file.features == model.featuresPerFrame else { return }   // vectors from another model
        for v in file.vectors {
            let ranked = try #require(model.classify(features: v.features.flatMap { $0.map(Float.init) }))
            guard case .s(let want)? = v.top5.first?.first, case .d(let p)? = v.top5.first?.last else { continue }
            #expect(ranked[0].sign == want, "\(v.sign): Core ML says \(ranked[0].sign), PyTorch said \(want)")
            #expect(abs(ranked[0].probability - p) < 0.02, "\(v.sign): probability \(ranked[0].probability) vs \(p)")
        }
    }
}
