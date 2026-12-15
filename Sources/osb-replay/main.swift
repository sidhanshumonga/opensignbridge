import Foundation
import OSBCore

// osb-replay: play a captured session through the recognition pipeline and print what happened.
//
//   swift run osb-replay session.json             timed transcript
//   swift run osb-replay session.json --untimed   without timestamps
//   swift run osb-replay session.json --expect expected.txt   exit 1 if the transcript differs

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

let args = Array(CommandLine.arguments.dropFirst())
if args.isEmpty || args.contains("-h") || args.contains("--help") {
    print("usage: osb-replay <session.json> [--untimed] [--expect <expected.txt>]")
    exit(args.isEmpty ? 2 : 0)
}

var sessionPath: String?
var expectPath: String?
var untimed = false
var i = 0
while i < args.count {
    switch args[i] {
    case "--untimed": untimed = true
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

let session: ReplaySession
do {
    session = try ReplaySession.load(from: URL(fileURLWithPath: sessionPath))
} catch {
    fail("couldn't read \(sessionPath): \(error.localizedDescription)")
}

let result = ReplayRunner.run(session)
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
