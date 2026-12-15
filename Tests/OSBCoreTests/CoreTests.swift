import CoreGraphics
import Foundation
import Testing
@testable import OSBCore

@Suite struct HandShapeTests {
    @Test func openAndClosedHands() {
        let open = Synth.hand(at: CGPoint(x: 0.5, y: 0.5), open: true)
        let fist = Synth.hand(at: CGPoint(x: 0.5, y: 0.5), open: false)
        #expect(open.isOpenPalm)
        #expect(!fist.isOpenPalm)
        #expect(fist.isExtended(.index) == false)
    }
}

@Suite struct SegmenterTests {
    @Test func presenceStartsAfterArmDelayAndEndsAfterCooldown() {
        let seg = SigningSegmenter(mode: .presence)
        #expect(seg.update(time: 0.0, handsInZone: true) == nil)
        #expect(seg.update(time: 0.1, handsInZone: true) == nil)
        #expect(seg.update(time: 0.2, handsInZone: true) == .started(at: 0.0))
        #expect(seg.update(time: 1.0, handsInZone: true) == nil)
        // A short pause mid-sign does not end the segment.
        #expect(seg.update(time: 1.5, handsInZone: false) == nil)
        #expect(seg.update(time: 1.6, handsInZone: true) == nil)
        #expect(seg.update(time: 2.0, handsInZone: false) == nil)
        #expect(seg.update(time: 2.7, handsInZone: false) == .ended(start: 0.0, end: 1.6))
        #expect(seg.state == .idle)
    }

    @Test func briefFlickerNeverStarts() {
        let seg = SigningSegmenter(mode: .presence)
        _ = seg.update(time: 0.0, handsInZone: true)
        #expect(seg.update(time: 0.1, handsInZone: false) == nil)
        #expect(seg.state == .idle)
    }

    @Test func tooShortIsDiscarded() {
        let seg = SigningSegmenter(mode: .presence)
        _ = seg.update(time: 0.0, handsInZone: true)
        _ = seg.update(time: 0.15, handsInZone: true)
        #expect(seg.update(time: 1.2, handsInZone: false) == .discarded)
    }

    @Test func maxDurationForcesEndAndWaitsForRelease() {
        let seg = SigningSegmenter(mode: .presence)
        _ = seg.update(time: 0, handsInZone: true)
        _ = seg.update(time: 0.2, handsInZone: true)
        #expect(seg.update(time: 6.1, handsInZone: true) == .ended(start: 0, end: 6.1))
        #expect(seg.update(time: 6.5, handsInZone: true) == nil)
        #expect(seg.state == .waitingForRelease)
        _ = seg.update(time: 7, handsInZone: false)
        #expect(seg.state == .idle)
    }

    @Test func explicitModeIgnoresPresence() {
        let seg = SigningSegmenter(mode: .explicit)
        #expect(seg.update(time: 0, handsInZone: true) == nil)
        #expect(seg.update(time: 1, handsInZone: true) == nil)
        #expect(seg.toggle(time: 1) == .started(at: 1))
        #expect(seg.toggle(time: 2) == .ended(start: 1, end: 2))
    }
}

@Suite struct StopGestureTests {
    let high = { (_: Double) in CGPoint(x: 0.6, y: 0.75) }
    let highR = { (_: Double) in CGPoint(x: 1.2, y: 0.75) }

    @Test func twoOpenHandsRaisedAndStillFiresOnce() {
        let det = StopGestureDetector()
        let frames = Synth.sign(start: 0, duration: 1.5, path: high, second: highR)
        let outs = frames.map(det.update)
        let fired = outs.enumerated().filter(\.element.fired).map { frames[$0.offset].time }
        #expect(fired.count == 1)
        #expect(fired[0] >= 0.6 && fired[0] < 0.7)
    }

    @Test func singleOpenPalmNeverFires() {
        // The flat/5 handshape is everywhere in ASL (HELLO, FINE, MOTHER…). One palm must never stop.
        let det = StopGestureDetector()
        let frames = Synth.sign(start: 0, duration: 2, path: high)
        #expect(!frames.map(det.update).contains { $0.fired })
    }

    @Test func twoOpenHandsInNormalSigningSpaceNeverFire() {
        let det = StopGestureDetector()
        let frames = Synth.sign(start: 0, duration: 2, path: { _ in CGPoint(x: 0.6, y: 0.4) },
                                second: { _ in CGPoint(x: 1.2, y: 0.4) })
        #expect(!frames.map(det.update).contains { $0.fired })
    }

    @Test func movingOpenHandsNeverFire() {
        let det = StopGestureDetector()
        let frames = Synth.sign(start: 0, duration: 2,
                                path: { u in CGPoint(x: 0.5 + 0.4 * sin(u * 12), y: 0.75) },
                                second: { u in CGPoint(x: 1.2 - 0.4 * sin(u * 12), y: 0.75) })
        #expect(!frames.map(det.update).contains { $0.fired })
    }

    @Test func closedFistsRaisedNeverFire() {
        let det = StopGestureDetector()
        let frames = Synth.sign(start: 0, duration: 2, path: high, open: { _ in false }, second: highR)
        #expect(!frames.map(det.update).contains { $0.fired })
    }
}

@Suite struct DTWTests {
    @Test func identicalIsZeroAndWarpedBeatsDifferent() {
        let a = Features.sequence(Synth.sign(start: 0, path: Synth.swipeRight), length: 24)
        let slow = Features.sequence(Synth.sign(start: 0, duration: 1.6, path: { Synth.swipeRight(pow($0, 1.6)) }), length: 24)
        let other = Features.sequence(Synth.sign(start: 0, path: Synth.raise), length: 24)
        #expect(DTW.distance(a, a) == 0)
        #expect(DTW.distance(a, slow) < DTW.distance(a, other))
    }
}

@Suite struct RecognizerTests {
    static func vocab(samples: Int = 4) -> Vocabulary {
        func samplesFor(_ path: @escaping (Double) -> CGPoint, seed: UInt64) -> [SignSample] {
            (0..<samples).map { i in
                let dur = 0.7 + 0.1 * Double(i)
                return SignSample(frames: Synth.jitter(Synth.sign(start: 0, duration: dur, path: path), amount: 0.004, seed: seed + UInt64(i)))
            }
        }
        return Vocabulary(entries: [
            VocabularyEntry(label: "SWIPE", prompt: "Next.", samples: samplesFor(Synth.swipeRight, seed: 10)),
            VocabularyEntry(label: "RAISE", prompt: "Scroll up.", samples: samplesFor(Synth.raise, seed: 20)),
            VocabularyEntry(label: "CIRCLE", prompt: "Refresh.", samples: samplesFor(Synth.circle, seed: 30)),
        ])
    }

    @Test func recognizesEachSign() throws {
        let r = TemplateRecognizer(vocabulary: Self.vocab())
        for (label, path) in [("SWIPE", Synth.swipeRight), ("RAISE", Synth.raise), ("CIRCLE", Synth.circle)] as [(String, (Double) -> CGPoint)] {
            let query = Synth.jitter(Synth.sign(start: 5, duration: 0.9, path: path), amount: 0.004, seed: 99)
            let out = try #require(r.recognize(query))
            #expect(out.label == label)
            #expect(out.accepted, "\(label) distance \(out.distance) threshold \(out.threshold) margin \(out.marginRatio)")
        }
    }

    @Test func rejectsSomethingUnlike() throws {
        let r = TemplateRecognizer(vocabulary: Self.vocab())
        // Two fists jabbing in the lower-left: no relation to any recorded sign.
        let query = Synth.sign(start: 0, duration: 0.8,
                               path: { u in CGPoint(x: 0.2, y: 0.25 + 0.1 * sin(u * 20)) },
                               open: { _ in false },
                               second: { u in CGPoint(x: 0.4, y: 0.25 - 0.1 * sin(u * 20)) })
        let out = try #require(r.recognize(query))
        #expect(!out.accepted, "closest \(out.label) d=\(out.distance) thr=\(out.threshold)")
    }

    @Test func leaveOneOutIsPerfectOnDistinctSigns() {
        let e = TemplateRecognizer(vocabulary: Self.vocab()).leaveOneOut()
        #expect(e.total == 12)
        #expect(e.accuracy == 1)
    }

    @Test func emptyVocabularyRecognizesNothing() {
        #expect(TemplateRecognizer(vocabulary: .starter).recognize(Synth.sign(start: 0, path: Synth.raise)) == nil)
    }
}

@Suite struct GateTests {
    @Test func confirmPolicyNeverAutoSends() {
        let g = ConfirmationGate(policy: .confirm)
        g.propose(label: "A", text: "a", now: 0)
        #expect(g.tick(now: 1000) == nil)
        #expect(g.confirm()?.text == "a")
        #expect(g.pending == nil)
    }

    @Test func autoSendClampsToMinimumDelay() {
        let g = ConfirmationGate(policy: .autoSend(delay: 0.5))
        let p = g.propose(label: "A", text: "a", now: 10)
        #expect(p.deadline == 12)
        #expect(g.tick(now: 11.9) == nil)
        #expect(g.tick(now: 12.0)?.text == "a")
    }

    @Test func newProposalReplacesOld() {
        let g = ConfirmationGate()
        g.propose(label: "A", text: "a", now: 0)
        g.propose(label: "B", text: "b", now: 1)
        #expect(g.confirm()?.text == "b")
    }
}

@Suite struct EngineTests {
    func run(_ engine: BridgeEngine, _ frames: [HandFrame]) -> [EngineEvent] {
        frames.flatMap(engine.process)
    }

    func vocabWithControls() -> Vocabulary {
        var v = RecognizerTests.vocab()
        // CONFIRM = circle in the other direction is too close to CIRCLE; use a vertical drop instead.
        let drop = { (u: Double) in CGPoint(x: 1.3, y: 0.75 - 0.4 * u) }
        v.entries.append(VocabularyEntry(label: VocabularyEntry.confirmLabel, prompt: "", samples: (0..<4).map { i in
            SignSample(frames: Synth.jitter(Synth.sign(start: 0, duration: 0.7 + 0.1 * Double(i), path: drop), amount: 0.004, seed: 40 + UInt64(i)))
        }))
        return v
    }

    @Test func signThenConfirmSignSends() {
        let engine = BridgeEngine(recognizer: TemplateRecognizer(vocabulary: vocabWithControls()))
        var t = 0.0
        var events = run(engine, Synth.sign(start: t, duration: 0.9, path: Synth.raise)); t += 1
        events += run(engine, Synth.rest(start: t, duration: 1.5)); t += 1.5
        #expect(events.contains { if case .pending(let p) = $0 { p.text == "Scroll up." } else { false } })
        #expect(engine.gate.pending != nil)

        events = run(engine, Synth.sign(start: t, duration: 0.8, path: { CGPoint(x: 1.3, y: 0.75 - 0.4 * $0) })); t += 0.9
        events += run(engine, Synth.rest(start: t, duration: 1.5))
        #expect(events.contains { if case .send(let p) = $0 { p.text == "Scroll up." } else { false } })
        #expect(engine.gate.pending == nil)
    }

    @Test func handsOnKeyboardNeverStartASegment() {
        let engine = BridgeEngine(recognizer: TemplateRecognizer(vocabulary: vocabWithControls()))
        let typing = Synth.sign(start: 0, duration: 3, path: { u in CGPoint(x: 0.7 + 0.05 * sin(u * 40), y: 0.1) },
                                second: { u in CGPoint(x: 1.1, y: 0.12 + 0.02 * sin(u * 30)) })
        #expect(run(engine, typing).isEmpty)
    }

    @Test func stopGestureCancelsPendingAndSegment() {
        let engine = BridgeEngine(recognizer: TemplateRecognizer(vocabulary: vocabWithControls()))
        _ = run(engine, Synth.sign(start: 0, duration: 0.9, path: Synth.raise))
        _ = run(engine, Synth.rest(start: 1, duration: 1.5))
        #expect(engine.gate.pending != nil)

        let stop = Synth.sign(start: 3, duration: 1.0, path: { _ in CGPoint(x: 0.6, y: 0.75) },
                              second: { _ in CGPoint(x: 1.2, y: 0.75) })
        let events = run(engine, stop)
        #expect(events.contains(.emergencyStop))
        #expect(events.contains { if case .cancelled = $0 { true } else { false } })
        #expect(engine.gate.pending == nil)
        // The stop pose itself must not come out the other side as a recognized sign.
        let after = run(engine, Synth.rest(start: 4, duration: 1.5))
        #expect(!after.contains { if case .pending = $0 { true } else { false } })
    }

    @Test func recordingCapturesInsteadOfRecognizing() {
        let engine = BridgeEngine(recognizer: TemplateRecognizer(vocabulary: vocabWithControls()))
        engine.startRecording(label: "RAISE")
        var events = run(engine, Synth.sign(start: 0, duration: 0.9, path: Synth.raise))
        events += run(engine, Synth.rest(start: 1, duration: 1.5))
        let captured = events.compactMap { if case .captured(let l, let f) = $0 { (l, f.count) } else { nil } }
        #expect(captured.count == 1)
        #expect(captured.first?.0 == "RAISE")
        #expect((captured.first?.1 ?? 0) > 20)
        #expect(engine.gate.pending == nil)
    }
}
