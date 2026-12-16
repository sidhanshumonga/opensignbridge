import CoreGraphics
import Testing
@testable import OSBCore

@Suite struct FramingTests {
    static func hand(lowest y: CGFloat, wrist: Bool = true) -> HandPose {
        var pts = (0..<21).map { i -> CGPoint? in CGPoint(x: 0.8, y: y + CGFloat(i) * 0.01) }
        if !wrist { pts[0] = nil }
        return HandPose(points: pts)
    }

    static func run(_ make: (Int) -> HandPose, seconds: Double = 3) -> Int {
        let check = FramingCheck()
        var warnings = 0
        for i in 0..<Int(seconds * 30) where check.update(HandFrame(time: Double(i) / 30, hands: [make(i)])) { warnings += 1 }
        return warnings
    }

    @Test func handsWellInViewAreFine() {
        #expect(Self.run { _ in Self.hand(lowest: 0.3) } == 0)
    }

    @Test func handsCutOffAtTheBottomWarnOnce() {
        #expect(Self.run({ _ in Self.hand(lowest: 0.0) }, seconds: 10) == 1)
        #expect(Self.run { i in Self.hand(lowest: 0.2, wrist: i % 4 != 0) } == 0)   // a missing wrist now and then is normal
        #expect(Self.run { _ in Self.hand(lowest: 0.2, wrist: false) } == 1)
    }

    @Test func noHandsNoWarning() {
        let check = FramingCheck()
        #expect(!(0..<300).contains { check.update(HandFrame(time: Double($0) / 30, hands: [])) })
    }
}
