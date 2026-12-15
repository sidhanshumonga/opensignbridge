import CoreGraphics
import Foundation
import Testing
@testable import OSBCore

/// Golden-file regression tests.
///
/// Every scenario in `Scenarios.all` is stored as a frozen session in `Fixtures/` with the exact
/// transcript it produced. A change that alters any transcript fails here; if the change is
/// intended, regenerate with
///
///     OSB_UPDATE_GOLDENS=1 swift test --filter Regression
///
/// and review the diff of `Fixtures/*.expected.txt` in your PR.
///
/// Real sessions captured in the app (menu › Capture debug session) can be dropped into `Fixtures/`
/// too, with a hand-checked `.expected.txt`. `capturedSessionsMatchGoldens` replays those.
@Suite("Regression", .serialized) struct RegressionTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures")
    static var updating: Bool { ProcessInfo.processInfo.environment["OSB_UPDATE_GOLDENS"] == "1" }

    static func sessionURL(_ name: String) -> URL { fixtures.appendingPathComponent("\(name).session.json") }
    static func goldenURL(_ name: String) -> URL { fixtures.appendingPathComponent("\(name).expected.txt") }

    static func readGolden(_ name: String) throws -> [String] {
        try String(contentsOf: goldenURL(name), encoding: .utf8)
            .split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }

    @Test("Scenario replays match their golden transcripts", arguments: Scenarios.all.map(\.name))
    func scenarioMatchesGolden(_ name: String) throws {
        let scenario = try #require(Scenarios.all.first { $0.name == name })
        if Self.updating {
            try scenario.session().roundedForFixture().save(to: Self.sessionURL(name), pretty: false)
        }
        // Always replay the frozen file, not the generator: the fixture is the regression input.
        let session = try ReplaySession.load(from: Self.sessionURL(name))
        let transcript = ReplayRunner.run(session).transcript
        if Self.updating {
            try (transcript.joined(separator: "\n") + "\n").write(to: Self.goldenURL(name), atomically: true, encoding: .utf8)
        }
        let golden = try Self.readGolden(name)
        #expect(transcript == golden, """
        Transcript for \(name) changed. If intended, run OSB_UPDATE_GOLDENS=1 swift test --filter Regression
        expected:
        \(golden.joined(separator: "\n"))
        actual:
        \(transcript.joined(separator: "\n"))
        """)
    }

    @Test("Scenario invariants hold", arguments: Scenarios.all.map(\.name))
    func scenarioInvariants(_ name: String) throws {
        let scenario = try #require(Scenarios.all.first { $0.name == name })
        let lines = ReplayRunner.run(try ReplaySession.load(from: Self.sessionURL(name))).untimedTranscript

        var cursor = lines.startIndex
        for needle in scenario.mustContainInOrder {
            guard let hit = lines[cursor...].firstIndex(where: { $0 == needle }) else {
                Issue.record("\(name): expected \"\(needle)\" (in order) in:\n\(lines.joined(separator: "\n"))")
                return
            }
            cursor = lines.index(after: hit)
        }
        for banned in scenario.mustNotContain {
            #expect(!lines.contains { $0.contains(banned) }, "\(name): must not contain \"\(banned)\":\n\(lines.joined(separator: "\n"))")
        }
    }

    @Test func fixturesRoundTripThroughJSON() throws {
        for name in Scenarios.all.map(\.name) {
            let s = try ReplaySession.load(from: Self.sessionURL(name))
            let data = try JSONEncoder().encode(s)
            #expect(try JSONDecoder().decode(ReplaySession.self, from: data) == s)
            #expect(s.format == ReplaySession.currentFormat)
        }
    }

    @Test func capturedSessionsMatchGoldens() throws {
        let scenarioNames = Set(Scenarios.all.map(\.name))
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.fixtures, includingPropertiesForKeys: nil)) ?? []
        for url in files where url.lastPathComponent.hasSuffix(".session.json") {
            let name = String(url.lastPathComponent.dropLast(".session.json".count))
            guard !scenarioNames.contains(name) else { continue }
            let golden = try Self.readGolden(name)
            let actual = ReplayRunner.run(try ReplaySession.load(from: url)).transcript
            #expect(actual == golden, "captured session \(name) no longer matches its golden")
        }
    }

    @Test func replayIsDeterministic() throws {
        let s = try ReplaySession.load(from: Self.sessionURL("sign-then-confirm-sign"))
        #expect(ReplayRunner.run(s).transcript == ReplayRunner.run(s).transcript)
    }
}

extension ReplaySession {
    /// Round coordinates and times so fixtures stay small and diff-friendly.
    func roundedForFixture() -> ReplaySession {
        func r(_ v: CGFloat) -> CGFloat { (v * 1000).rounded() / 1000 }
        func rt(_ v: TimeInterval) -> TimeInterval { (v * 10000).rounded() / 10000 }
        func frame(_ f: HandFrame) -> HandFrame {
            HandFrame(time: rt(f.time), aspect: r(f.aspect), hands: f.hands.map { h in
                HandPose(points: h.points.map { $0.map { CGPoint(x: r($0.x), y: r($0.y)) } }, confidence: h.confidence)
            })
        }
        var copy = self
        copy.frames = frames.map(frame)
        copy.inputs = inputs.map { TimedInput(time: rt($0.time), input: $0.input) }
        copy.vocabulary.entries = vocabulary.entries.map { e in
            var e = e
            e.samples = e.samples.map { s in var s = s; s.frames = s.frames.map(frame); return s }
            return e
        }
        return copy
    }
}
