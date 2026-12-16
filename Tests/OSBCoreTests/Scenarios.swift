import CoreGraphics
import Foundation
@testable import OSBCore

/// Scripted end-to-end sessions. Each one is saved as a frozen fixture (`Fixtures/<name>.session.json`)
/// with a golden transcript (`<name>.expected.txt`), and also carries semantic checks that must hold
/// whatever the exact timings are.
struct Scenario: Sendable {
    let name: String
    let notes: String
    let settings: ReplaySettings
    let vocabulary: Vocabulary
    let build: @Sendable (inout Timeline) -> Void
    var tail: TimeInterval = 1
    /// Lines (untimed) that must appear, in this order.
    var mustContainInOrder: [String] = []
    /// Substrings that must not appear anywhere.
    var mustNotContain: [String] = []

    func session() -> ReplaySession {
        var t = Timeline()
        build(&t)
        return ReplaySession(name: name, notes: notes, settings: settings, vocabulary: vocabulary,
                             frames: t.frames, inputs: t.inputs, tailSeconds: tail)
    }
}

/// Builds a session's frame stream step by step.
struct Timeline {
    static let fps = 15.0
    var t: TimeInterval = 0
    var frames: [HandFrame] = []
    var inputs: [TimedInput] = []
    var seed: UInt64 = 1

    mutating func sign(_ duration: Double = 0.9, path: @escaping (Double) -> CGPoint,
                       open: @escaping (Double) -> Bool = { _ in true }, second: ((Double) -> CGPoint)? = nil) {
        let f = Synth.jitter(Synth.sign(start: t, duration: duration, fps: Self.fps, path: path, open: open, second: second),
                             amount: 0.003, seed: seed)
        seed += 1
        frames += f
        t = (f.last?.time ?? t) + 1 / Self.fps
    }

    /// Hands resting low (on the desk / keyboard), below the signing zone.
    mutating func rest(_ duration: Double) {
        frames += Synth.rest(start: t, duration: duration, fps: Self.fps)
        t += duration
    }

    mutating func noHands(_ duration: Double) {
        let n = Int(duration * Self.fps)
        frames += (0..<n).map { HandFrame(time: t + Double($0) / Self.fps, hands: []) }
        t += duration
    }

    mutating func press(_ input: ReplayInput, at time: TimeInterval? = nil) {
        inputs.append(TimedInput(time: time ?? t, input: input))
    }

    /// Both open hands raised high and held still: the emergency-stop pose.
    mutating func stopPose(_ duration: Double = 1.0) {
        sign(duration, path: { _ in CGPoint(x: 0.6, y: 0.75) }, second: { _ in CGPoint(x: 1.2, y: 0.75) })
    }
}

enum Paths {
    static let swipe = Synth.swipeRight
    static let raise = Synth.raise
    static let circle = Synth.circle
    /// CONFIRM in the test vocabulary: one hand dropping from high on the right.
    static func drop(_ u: Double) -> CGPoint { CGPoint(x: 1.3, y: 0.75 - 0.4 * u) }
    /// CANCEL: two fists moving apart.
    static func apartL(_ u: Double) -> CGPoint { CGPoint(x: 0.8 - 0.3 * u, y: 0.5) }
    static func apartR(_ u: Double) -> CGPoint { CGPoint(x: 1.0 + 0.3 * u, y: 0.5) }
    static let fist: (Double) -> Bool = { _ in false }
}

enum Scenarios {
    static let vocabulary: Vocabulary = {
        func samples(_ path: @escaping (Double) -> CGPoint, seed: UInt64,
                     open: @escaping (Double) -> Bool = { _ in true }, second: ((Double) -> CGPoint)? = nil) -> [SignSample] {
            [0.7, 0.85, 1.0].enumerated().map { i, d in
                SignSample(
                    id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", Int(seed) * 10 + i))!,
                    recordedAt: Date(timeIntervalSince1970: 1_800_000_000),
                    frames: Synth.jitter(Synth.sign(start: 0, duration: d, fps: Timeline.fps, path: path, open: open, second: second),
                                         amount: 0.003, seed: seed + UInt64(i))
                )
            }
        }
        func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0001-%012d", n))! }
        return Vocabulary(entries: [
            VocabularyEntry(id: id(1), label: VocabularyEntry.confirmLabel, prompt: "", samples: samples(Paths.drop, seed: 100)),
            VocabularyEntry(id: id(2), label: VocabularyEntry.cancelLabel, prompt: "",
                            samples: samples(Paths.apartL, seed: 200, open: Paths.fist, second: Paths.apartR)),
            VocabularyEntry(id: id(3), label: "SWIPE", prompt: "Next.", samples: samples(Paths.swipe, seed: 300)),
            VocabularyEntry(id: id(4), label: "RAISE", prompt: "Scroll up.", samples: samples(Paths.raise, seed: 400)),
            VocabularyEntry(id: id(5), label: "CIRCLE", prompt: "Refresh.", samples: samples(Paths.circle, seed: 500)),
        ])
    }()

    /// The same signs used as words in sentence mode; CIRCLE becomes DELETE-LAST.
    static let sentenceVocabulary: Vocabulary = {
        var v = vocabulary
        v.language = "ase"
        for i in v.entries.indices {
            switch v.entries[i].label {
            case "SWIPE": v.entries[i].prompt = "open"
            case "RAISE": v.entries[i].prompt = "calculator"
            case "CIRCLE": v.entries[i].label = VocabularyEntry.deleteLastLabel; v.entries[i].prompt = ""
            default: break
            }
        }
        return v
    }()

    static let all: [Scenario] = [
        Scenario(
            name: "sentence-two-signs-then-confirm",
            notes: "Sentence mode: two signs build one message; CONFIRM sends the whole sentence.",
            settings: ReplaySettings(compose: .sentence), vocabulary: sentenceVocabulary,
            build: { t in
                t.sign(path: Paths.swipe); t.rest(1.5)
                t.sign(path: Paths.raise); t.rest(1.5)
                t.sign(0.8, path: Paths.drop); t.rest(1.5)
            },
            mustContainInOrder: [
                "pending SWIPE \"Open.\"", "pending SWIPE RAISE \"Open calculator.\"",
                "recognized CONFIRM", "send \"Open calculator.\"",
            ],
            mustNotContain: ["send \"Open.\"", "emergency stop"]
        ),
        Scenario(
            name: "sentence-delete-last",
            notes: "Sentence mode: DELETE-LAST removes a wrong sign; the corrected sentence is sent.",
            settings: ReplaySettings(compose: .sentence), vocabulary: sentenceVocabulary,
            build: { t in
                t.sign(path: Paths.swipe); t.rest(1.5)
                t.sign(path: Paths.swipe); t.rest(1.5)
                t.sign(path: Paths.circle); t.rest(1.5)
                t.sign(path: Paths.raise); t.rest(1.5)
                t.press(.confirm); t.rest(0.5)
            },
            mustContainInOrder: [
                "pending SWIPE SWIPE \"Open open.\"", "recognized DELETE-LAST", "pending SWIPE \"Open.\"",
                "pending SWIPE RAISE \"Open calculator.\"", "send \"Open calculator.\"",
            ],
            mustNotContain: ["send \"Open open.\"", "emergency stop"]
        ),
        Scenario(
            name: "sign-then-confirm-sign",
            notes: "A command sign queues a message; signing CONFIRM sends it.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in t.sign(path: Paths.raise); t.rest(1.5); t.sign(0.8, path: Paths.drop); t.rest(1.5) },
            mustContainInOrder: ["recognized RAISE", "pending RAISE \"Scroll up.\"", "recognized CONFIRM", "send \"Scroll up.\""],
            mustNotContain: ["emergency stop"]
        ),
        Scenario(
            name: "sign-then-cancel-sign",
            notes: "Signing CANCEL drops the pending message; nothing is sent.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in
                t.sign(path: Paths.raise); t.rest(1.5)
                t.sign(0.8, path: Paths.apartL, open: Paths.fist, second: Paths.apartR); t.rest(1.5)
            },
            mustContainInOrder: ["pending RAISE \"Scroll up.\"", "recognized CANCEL", "cancelled \"Scroll up.\""],
            mustNotContain: ["send ", "emergency stop"]
        ),
        Scenario(
            name: "confirm-by-hotkey",
            notes: "The ⌃⌥Return hotkey sends the pending message.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in t.sign(path: Paths.swipe); t.rest(1.5); t.press(.confirm); t.rest(0.5) },
            mustContainInOrder: ["pending SWIPE \"Next.\"", "send \"Next.\""]
        ),
        Scenario(
            name: "confirm-policy-never-auto-sends",
            notes: "With the default confirm policy, a pending message waits forever.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in t.sign(path: Paths.swipe); t.rest(1.5); t.noHands(8) },
            mustContainInOrder: ["pending SWIPE \"Next.\""],
            mustNotContain: ["send "]
        ),
        Scenario(
            name: "newer-sign-replaces-pending",
            notes: "Only the latest recognized sign is pending; confirming sends that one.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in
                t.sign(path: Paths.raise); t.rest(1.5)
                t.sign(path: Paths.swipe); t.rest(1.5)
                t.press(.confirm); t.rest(0.3)
            },
            mustContainInOrder: ["pending RAISE \"Scroll up.\"", "pending SWIPE \"Next.\"", "send \"Next.\""],
            mustNotContain: ["send \"Scroll up.\""]
        ),
        Scenario(
            name: "auto-send-clamped-to-two-seconds",
            notes: "Auto-send asked for 0.5 s gets the 2 s minimum, then sends without confirmation.",
            settings: ReplaySettings(policy: .autoSend(delay: 0.5)), vocabulary: vocabulary,
            build: { t in t.sign(path: Paths.circle); t.rest(1.2) },
            tail: 3,
            mustContainInOrder: ["pending CIRCLE \"Refresh.\" [auto]", "send \"Refresh.\""]
        ),
        Scenario(
            name: "stop-gesture-cancels-auto-send",
            notes: "The two-hand stop pose during an auto-send countdown cancels it.",
            settings: ReplaySettings(policy: .autoSend(delay: 3)), vocabulary: vocabulary,
            build: { t in t.sign(path: Paths.raise); t.rest(1.1); t.stopPose(); t.rest(1.5) },
            tail: 4,
            mustContainInOrder: ["pending RAISE \"Scroll up.\" [auto]", "cancelled \"Scroll up.\"", "emergency stop"],
            mustNotContain: ["send "]
        ),
        Scenario(
            name: "stop-hotkey-mid-sign",
            notes: "⌃⌥Esc in the middle of a sign abandons it; it is never recognized.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in
                let start = t.t
                t.sign(2.0, path: Paths.circle)
                t.press(.stop, at: start + 1.0)
                t.rest(1.5)
            },
            mustContainInOrder: ["segment started", "emergency stop"],
            mustNotContain: ["recognized", "pending", "send "]
        ),
        Scenario(
            name: "typing-at-keyboard",
            notes: "Hands moving low in frame (typing) never start a segment.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in
                t.sign(4, path: { u in CGPoint(x: 0.7 + 0.05 * sin(u * 40), y: 0.1) },
                       second: { u in CGPoint(x: 1.1, y: 0.12 + 0.02 * sin(u * 30)) })
            },
            mustNotContain: ["segment", "recognized", "pending", "emergency stop"]
        ),
        Scenario(
            name: "single-open-palm-held-high",
            notes: "One open palm held still up high (as in many signs) is not the stop gesture.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in t.sign(2, path: { _ in CGPoint(x: 0.9, y: 0.75) }); t.rest(1.5) },
            mustNotContain: ["emergency stop"]
        ),
        Scenario(
            name: "two-open-hands-in-signing-space",
            notes: "Two open hands moving in the normal signing space are not the stop gesture.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in
                t.sign(2, path: { u in CGPoint(x: 0.6 + 0.1 * sin(u * 9), y: 0.4) },
                       second: { u in CGPoint(x: 1.2 - 0.1 * sin(u * 9), y: 0.42) })
                t.rest(1.5)
            },
            mustNotContain: ["emergency stop"]
        ),
        Scenario(
            name: "unknown-sign-rejected",
            notes: "Movement that matches nothing in the vocabulary is rejected and nothing is queued.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in
                t.sign(0.8, path: { u in CGPoint(x: 0.3, y: 0.3 + 0.08 * sin(u * 20)) }, open: Paths.fist,
                       second: { u in CGPoint(x: 0.45, y: 0.3 - 0.08 * sin(u * 20)) })
                t.rest(1.5)
            },
            mustContainInOrder: ["segment started"],
            mustNotContain: ["pending", "recognized"]
        ),
        Scenario(
            name: "push-to-sign",
            notes: "In push-to-sign mode the hotkey brackets the sign.",
            settings: ReplaySettings(mode: .explicit), vocabulary: vocabulary,
            build: { t in t.press(.pushToSign); t.sign(path: Paths.raise); t.press(.pushToSign); t.rest(1) },
            mustContainInOrder: ["segment started", "recognized RAISE", "pending RAISE \"Scroll up.\""]
        ),
        Scenario(
            name: "push-to-sign-ignores-raised-hands",
            notes: "In push-to-sign mode, signing without the hotkey does nothing.",
            settings: ReplaySettings(mode: .explicit), vocabulary: vocabulary,
            build: { t in t.sign(path: Paths.raise); t.rest(1.5) },
            mustNotContain: ["segment", "recognized", "pending"]
        ),
        Scenario(
            name: "record-sample",
            notes: "While recording, the next segment becomes a sample instead of being recognized.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in t.press(.record(label: "RAISE")); t.sign(path: Paths.raise); t.rest(1.5) },
            mustContainInOrder: ["segment started", "captured RAISE (ok)"],
            mustNotContain: ["recognized", "pending"]
        ),
        Scenario(
            name: "pause-mid-sign-is-one-segment",
            notes: "Hands leaving the zone briefly (under the 1 s cooldown) don't split a sign.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in
                t.sign(0.6, path: { u in Paths.raise(u * 0.6) })
                t.rest(0.5)
                t.sign(0.4, path: { u in Paths.raise(0.6 + u * 0.4) })
                t.rest(1.5)
            },
            mustContainInOrder: ["segment started"]
        ),
        Scenario(
            name: "max-duration-forces-end",
            notes: "Signing non-stop past 6 s ends the segment once; a new one needs the hands to come down first.",
            settings: ReplaySettings(), vocabulary: vocabulary,
            build: { t in t.sign(8, path: { u in Paths.circle(u * 9) }); t.rest(1.5) },
            mustNotContain: ["emergency stop"]
        ),
        Scenario(
            name: "empty-vocabulary",
            notes: "With nothing recorded, a sign is reported as 'no vocabulary', not guessed.",
            settings: ReplaySettings(), vocabulary: .starter,
            build: { t in t.sign(path: Paths.raise); t.rest(1.5) },
            mustContainInOrder: ["segment started", "rejected (no vocabulary)"],
            mustNotContain: ["pending"]
        ),
    ]
}
