import Foundation
import Testing
@testable import OSBCore

/// `ASLFeatures` must compute exactly what `training/asl/osb_features.py` computes, or the
/// pretrained model sees different numbers in the app than it was trained on.
@Suite struct ASLFeatureTests {
    struct Fixture: Decodable {
        struct Frame: Decodable {
            var hands: [[[Double]?]]
            var face: [[Double]?]?
        }
        struct Case: Decodable {
            var name: String
            var frames: [Frame]
            var features: [Double]?
        }
        var T: Int
        var features: Int
        var cases: [Case]
    }

    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func point(_ p: [Double]?) -> CGPoint? { p.map { CGPoint(x: $0[0], y: $0[1]) } }

    static func frames(_ fs: [Fixture.Frame]) -> [HandFrame] {
        fs.enumerated().map { i, f in
            let face = f.face.flatMap { pts -> FacePoints? in
                guard let n = point(pts[0]), let a = point(pts[1]), let b = point(pts[2]) else { return nil }
                return FacePoints(nose: n, leftEye: a, rightEye: b)
            }
            return HandFrame(time: Double(i) / 30, hands: f.hands.map { HandPose(points: $0.map(point)) }, face: face)
        }
    }

    static func maxDifference(_ a: [Float], _ b: [Double], width: Int, of total: Int) -> Double {
        var worst = 0.0
        for row in 0..<(a.count / total) {
            for c in 0..<width {
                worst = max(worst, abs(Double(a[row * total + c]) - b[row * width + c]))
            }
        }
        return worst
    }

    @Test func shapeMatchesTheModel() {
        #expect(ASLFeatures.handFeatures == 86)
        #expect(ASLFeatures.faceFeatures == 17)
        #expect(ASLFeatures.perFrame == 103)
    }

    @Test func matchesThePythonReference() throws {
        let url = RegressionTests.fixtures.appendingPathComponent("asl-features.synthetic.json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        #expect(fixture.T == ASLFeatures.frames && fixture.features == ASLFeatures.perFrame)
        #expect(fixture.cases.count >= 6)
        for c in fixture.cases {
            let got = ASLFeatures.sample(Self.frames(c.frames))
            guard let want = c.features else {
                #expect(got == nil, "\(c.name): too few frames should give no sample")
                continue
            }
            let g = try #require(got, "\(c.name): expected features")
            #expect(g.count == want.count)
            let worst = Self.maxDifference(g, want, width: ASLFeatures.perFrame, of: ASLFeatures.perFrame)
            #expect(worst < 1e-4, "\(c.name): differs from osb_features.py by \(worst)")
        }
    }

    @Test func faceFeaturesNeedAFace() throws {
        let url = RegressionTests.fixtures.appendingPathComponent("asl-features.synthetic.json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        var frames = Self.frames(fixture.cases.first { $0.name == "typical" }!.frames)
        let withFace = try #require(ASLFeatures.sample(frames))
        for i in frames.indices { frames[i].face = nil }
        let without = try #require(ASLFeatures.sample(frames))
        let perFrame = ASLFeatures.perFrame, hands = ASLFeatures.handFeatures
        for row in 0..<ASLFeatures.frames {
            #expect(Array(withFace[row * perFrame..<row * perFrame + hands]) == Array(without[row * perFrame..<row * perFrame + hands]))
            #expect(without[row * perFrame + hands..<(row + 1) * perFrame].allSatisfy { $0 == 0 })
        }
        #expect(withFace.enumerated().contains { $0.offset % perFrame >= hands && $0.element != 0 })
    }

    /// Kaggle's own outputs for real validation clips. The file holds competition data, which may not
    /// be redistributed, so it only exists on a machine that downloaded the model; elsewhere this
    /// test does nothing.
    @Test func matchesKaggleTestVectors() throws {
        struct Vectors: Decodable {
            struct V: Decodable {
                var sign: String
                var frames: [[[[Double?]]]]
                var faces: [[[Double?]]?]?
                var features: [[Double]]
            }
            var T: Int
            var features: Int
            var vectors: [V]
        }
        let url = Self.repo.appendingPathComponent("training/asl/output/testvectors.json")
        guard let data = try? Data(contentsOf: url) else { return }
        let file = try JSONDecoder().decode(Vectors.self, from: data)
        func pt(_ p: [Double?]) -> CGPoint? {
            guard p.count == 2, let x = p[0], let y = p[1] else { return nil }
            return CGPoint(x: x, y: y)
        }
        for v in file.vectors {
            let frames = v.frames.enumerated().map { i, hands in
                let face = v.faces?[i].flatMap { f -> FacePoints? in
                    guard let n = pt(f[0]), let a = pt(f[1]), let b = pt(f[2]) else { return nil }
                    return FacePoints(nose: n, leftEye: a, rightEye: b)
                }
                return HandFrame(time: Double(i) / 30, hands: hands.map { HandPose(points: $0.map(pt)) }, face: face)
            }
            let got = try #require(ASLFeatures.sample(frames))
            // Older models were trained on the first, hand-only columns. Files from before the
            // notebook rounded its inputs first stored features of the unrounded frames; on a very
            // small hand that 6th-decimal rounding grows to ~5e-4, hence the looser bound here.
            let worst = Self.maxDifference(got, v.features.flatMap { $0 }, width: file.features, of: ASLFeatures.perFrame)
            #expect(worst < 1e-3, "\(v.sign): differs from Kaggle by \(worst)")
        }
    }
}
