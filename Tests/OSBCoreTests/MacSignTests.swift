import Foundation
import Testing

@testable import OSBCore

@Suite struct MacSignTests {
  func hand(_ x: Double, _ y: Double, folded: Bool = false, size: Double = 1) -> HandPose {
    var p = [CGPoint?](repeating: nil, count: 21)
    p[0] = CGPoint(x: x, y: 0.3)
    for k in [5, 9, 13, 17] {
      let dx = Double(k - 9) * 0.004
      for j in 0...3 {
        let height = folded && j == 3 ? y * 0.55 : y + Double(j) * 0.025
        p[k + j] = CGPoint(x: x + dx * size, y: 0.3 + height * size)
      }
    }
    p[4] = CGPoint(x: x, y: 0.3 + y * 0.55 * size)
    return HandPose(points: p)
  }

  func pair(_ direction: Double) -> [HandFrame] {
    (0..<24).map { i in
      let distance = 0.26 + direction * (Double(i) / 23 - 0.5) * 0.24
      return HandFrame(
        time: Double(i) / 30, hands: [hand(0.7 + distance, 0.12), hand(0.7 - distance, 0.12)])
    }
  }

  @Test func bilateralMotion() {
    #expect(MacSignMotion.candidate(pair(1)) == "OPEN")
    #expect(MacSignMotion.candidate(pair(-1)) == "CLOSE")
    #expect(MacSignMotion.candidate(pair(0)) == nil)
    #expect(MacSignMotion.candidate(Array(pair(1).prefix(6))) == nil)
  }

  @Test func nodAndPinch() {
    let nod = (0..<24).map { i in
      HandFrame(
        time: Double(i) / 30, hands: [hand(0.5, (8..<16).contains(i) ? 0.06 : 0.14, folded: true)])
    }
    #expect(MacSignMotion.candidate(nod) == "YES")
    var pinch = nod
    for i in 0..<12 {
      var h = hand(0.5, 0.14, folded: true)
      h.points[8] = CGPoint(x: 0.49, y: 0.55)
      h.points[12] = CGPoint(x: 0.51, y: 0.55)
      pinch[i].hands = [h]
    }
    #expect(MacSignMotion.candidate(pinch) == "NO")
    #expect(MacSignMotion.candidate(Array(nod.prefix(8))) == nil)
  }

  @Test func unilateralAndUntrackedMotionAbstain() {
    var frames = pair(1)
    for i in frames.indices { frames[i].hands[0] = hand(1.1, 0.12) }
    #expect(MacSignMotion.candidate(frames) == nil)
    for i in frames.indices { frames[i].hands[1].points[0] = nil }
    #expect(MacSignMotion.candidate(frames) == nil)
  }

  @Test func unrelatedPersonalTemplatesStayOutOfTheModel() async throws {
    let model = try await ASLModel.load(from: ASLModelTests.modelURL)
    let empty = Vocabulary(entries: [])
    let recognizer = ASLModelRecognizer(model: model, vocabulary: empty)
    #expect(recognizer.recognize(pair(1)) == nil)
    #expect(
      !ASLModelRecognizer(model: model, vocabulary: ASLModelTests.pack).labels.contains("CONFIRM"))
  }

  @Test func noTrainingRequiresReview() async throws {
    let model = try await ASLModel.load(from: ASLModelTests.modelURL)
    let vocab = ASLModelTests.pack
    let recognizer = ASLModelRecognizer(model: model, vocabulary: vocab)
    var frames = pair(1)
    frames.append(HandFrame(time: 1.5, hands: []))
    var session = ReplaySession(
      name: "review", settings: ReplaySettings(policy: .autoSend(delay: 2)),
      vocabulary: vocab, frames: frames, tailSeconds: 4)
    let preview = ReplayRunner.run(session, recognizer: recognizer).untimedTranscript
    #expect(preview.contains("recognized OPEN"))
    #expect(!preview.contains(where: { $0.hasPrefix("send ") }))
    session.inputs = [TimedInput(time: 2, input: .confirm)]
    #expect(
      ReplayRunner.run(session, recognizer: recognizer).untimedTranscript.last == "send \"open\"")
  }
}
