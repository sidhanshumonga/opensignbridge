import Foundation
import OSBCore

// osb-replay: play a captured session through the recognition pipeline and print what happened.
//
//   swift run osb-replay session.json             timed transcript
//   swift run osb-replay session.json --untimed   without timestamps
//   swift run osb-replay session.json --expect expected.txt   exit 1 if the transcript differs
//   swift run osb-replay session.json --model Models/OSB-ASL.mlpackage
//        recognize with the pretrained ASL model only, printing its top guesses for every sign

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let args = Array(CommandLine.arguments.dropFirst())
if args.isEmpty || args.contains("-h") || args.contains("--help") {
    print("usage: osb-replay <session.json> [--untimed] [--expect <expected.txt>] [--model <OSB-ASL.mlpackage> [--webcam]]")
    exit(args.isEmpty ? 2 : 0)
}

var sessionPath: String?
var expectPath: String?
var untimed = false
var webcam = false
var modelPath: String?
var i = 0
while i < args.count {
    switch args[i] {
    case "--webcam": webcam = true
    case "--untimed": untimed = true
    case "--model":
        i += 1
        guard i < args.count else { fail("--model needs a path") }
        modelPath = args[i]
    case "--expect":
        i += 1
        guard i < args.count else { fail("--expect needs a file") }
        expectPath = args[i]
    default:
        if args[i].hasPrefix("-") { fail("unknown option \(args[i])") }
        sessionPath = args[i]
    }
    i += 1
}
guard let sessionPath else { fail("no session file given") }

var session: ReplaySession
do {
    session = try ReplaySession.load(from: URL(fileURLWithPath: sessionPath))
} catch {
    fail("couldn't read \(sessionPath): \(error.localizedDescription)")
}

/// Passes each sign to the model recognizer, printing what the model saw and guessed.
final class ModelProbe: SignRecognizer {
    let inner: ASLModelRecognizer
    init(_ inner: ASLModelRecognizer) { self.inner = inner }
    func recognize(_ frames: [HandFrame]) -> Recognition? {
        let t0 = frames.first?.time ?? 0, t1 = frames.last?.time ?? 0
        let withHand = frames.filter { !$0.hands.isEmpty }.count, withFace = frames.filter { $0.face != nil }.count
        var line = String(format: "  sign %.2f–%.2fs: %d frames, %d with a hand, %d with a face", t0, t1, frames.count, withHand, withFace)
        if let ranked = inner.model.classify(frames) {
            line += "\n    top: " + ranked.prefix(5).map { String(format: "%@ %.2f", $0.sign, $0.probability) }.joined(separator: ", ")
            let pack = ranked.enumerated().filter { ASLModel.packGlosses[$0.element.sign] != nil }.prefix(3)
            line += "\n    pack words: " + pack.map { String(format: "%@ #%d %.2f", $0.element.sign, $0.offset + 1, $0.element.probability) }.joined(separator: ", ")
        } else {
            line += "\n    too few frames with a hand"
        }
        FileHandle.standardError.write(Data((line + "\n").utf8))
        return inner.recognize(frames)
    }
}

var probe: SignRecognizer?
if webcam && modelPath == nil { fail("--webcam requires --model") }
if let modelPath {
    do {
        let model = try await ASLModel.load(from: URL(fileURLWithPath: modelPath))
        var vocab = session.vocabulary
        vocab.adopt(.asl)
        var config = ASLModelRecognizer.Config()
        config.useWebcamMotion = webcam
        session.settings.policy = .confirm
        let recognizer = ASLModelRecognizer(model: model, vocabulary: vocab, config: config)
        if webcam { probe = recognizer } else { probe = ModelProbe(recognizer) }
    } catch {
        fail("couldn't load \(modelPath): \(error.localizedDescription)")
    }
}

let result = ReplayRunner.run(session, recognizer: probe)
let lines = untimed ? result.untimedTranscript : result.transcript

FileHandle.standardError.write(Data("""
# \(session.name): \(session.frames.count) frames, \(session.inputs.count) inputs, \
\(session.vocabulary.entries.filter { !$0.samples.isEmpty }.count) recorded signs

""".utf8))

guard let expectPath else {
    lines.forEach { print($0) }
    exit(0)
}

let expected = (try? String(contentsOfFile: expectPath, encoding: .utf8))?
    .split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
guard let expected else { fail("couldn't read \(expectPath)") }
if expected == lines {
    print("ok: \(lines.count) events match")
    exit(0)
}
print("MISMATCH")
print("--- expected")
expected.forEach { print("  " + $0) }
print("+++ actual")
lines.forEach { print("  " + $0) }
exit(1)
