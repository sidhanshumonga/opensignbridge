import CoreGraphics
import Foundation
@testable import OSBCore

/// Plausible synthetic hands: fingers point up from the wrist; closed fingers curl back toward it.
enum Synth {
    static func hand(at w: CGPoint, open: Bool = true, s: CGFloat = 0.08, spread: CGFloat = 1) -> HandPose {
        var j: [Joint: CGPoint] = [.wrist: w]
        func at(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: w.x + dx * s, y: w.y + dy * s) }
        j[.thumbCMC] = at(-0.3, 0.2)
        j[.thumbMP] = at(-0.5, 0.45)
        j[.thumbIP] = open ? at(-0.65, 0.65) : at(-0.35, 0.6)
        j[.thumbTip] = open ? at(-0.8, 0.85) : at(-0.15, 0.65)
        let fingers: [(Joint, Joint, Joint, Joint, CGFloat)] = [
            (.indexMCP, .indexPIP, .indexDIP, .indexTip, -0.3),
            (.middleMCP, .middlePIP, .middleDIP, .middleTip, -0.1),
            (.ringMCP, .ringPIP, .ringDIP, .ringTip, 0.1),
            (.littleMCP, .littlePIP, .littleDIP, .littleTip, 0.3),
        ]
        for (mcp, pip, dip, tip, dx) in fingers {
            let x = dx * spread
            j[mcp] = at(x, 0.8)
            if open {
                j[pip] = at(x * 1.2, 1.2)
                j[dip] = at(x * 1.3, 1.45)
                j[tip] = at(x * 1.4, 1.7)
            } else {
                j[pip] = at(x, 1.0)
                j[dip] = at(x, 0.85)
                j[tip] = at(x, 0.7)
            }
        }
        return HandPose(j)
    }

    /// A sign as a path of wrist positions over `duration`, sampled at `fps`.
    static func sign(
        start t0: TimeInterval, duration: TimeInterval = 0.8, fps: Double = 30,
        path: (Double) -> CGPoint, open: (Double) -> Bool = { _ in true }, second: ((Double) -> CGPoint)? = nil
    ) -> [HandFrame] {
        let n = Int(duration * fps)
        return (0...n).map { i in
            let u = Double(i) / Double(n)
            var hands = [hand(at: path(u), open: open(u))]
            if let second { hands.append(hand(at: second(u), open: open(u))) }
            return HandFrame(time: t0 + Double(i) / fps, hands: hands)
        }
    }

    static func rest(start t0: TimeInterval, duration: TimeInterval, fps: Double = 30) -> [HandFrame] {
        let n = Int(duration * fps)
        return (0..<n).map { i in HandFrame(time: t0 + Double(i) / fps, hands: [hand(at: CGPoint(x: 0.9, y: 0.05))]) }
    }

    /// Deterministic jitter so repeated samples differ like real recordings do.
    struct RNG: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    static func jitter(_ frames: [HandFrame], amount: CGFloat, seed: UInt64) -> [HandFrame] {
        var rng = RNG(state: seed)
        return frames.map { f in
            var f = f
            f.hands = f.hands.map { h in
                HandPose(points: h.points.map { p in
                    p.map { CGPoint(x: $0.x + .random(in: -amount...amount, using: &rng),
                                    y: $0.y + .random(in: -amount...amount, using: &rng)) }
                })
            }
            return f
        }
    }

    // Three distinct synthetic "signs" for recognizer tests.
    static func swipeRight(_ u: Double) -> CGPoint { CGPoint(x: 0.6 + 0.5 * u, y: 0.5) }
    static func raise(_ u: Double) -> CGPoint { CGPoint(x: 0.9, y: 0.3 + 0.4 * u) }
    static func circle(_ u: Double) -> CGPoint {
        CGPoint(x: 0.9 + 0.15 * cos(u * 2 * .pi), y: 0.5 + 0.15 * sin(u * 2 * .pi))
    }
}
