import CoreGraphics
import Foundation

/// Detects the emergency-stop pose: **both** hands open, raised high (above the usual signing
/// space), held still for `holdDuration`.
///
/// Why not a single open palm: the flat/5 handshape is everywhere in ASL (HELLO, FINE, MOTHER, WAIT…),
/// so a one-palm stop would fire mid-sentence. Two open hands held *still* and *high* is rare in fluent
/// signing; the hold is what separates it from a passing sign. The global hotkey stays the primary stop.
public final class StopGestureDetector {
    public struct Config: Sendable, Equatable {
        public var holdDuration: TimeInterval = 0.6
        /// Both wrists at or above this height (0 = bottom of frame, 1 = top).
        public var minWristY: CGFloat = 0.55
        /// How far a wrist may drift from where the hold began (height-normalized units).
        public var maxDrift: CGFloat = 0.06
        /// A dropped frame or two shouldn't reset the hold.
        public var grace: TimeInterval = 0.2
        public init() {}
    }

    public struct Output: Equatable, Sendable {
        /// 0...1 progress of the current hold, for HUD feedback.
        public var progress: Double
        /// True on exactly one frame per hold.
        public var fired: Bool
    }

    public var config: Config
    private var anchor: (time: TimeInterval, wrists: [CGPoint])?
    private var lastMatch: TimeInterval = -.infinity
    private var lastProgress: Double = 0
    private var latched = false

    public init(config: Config = Config()) { self.config = config }

    public func matches(_ frame: HandFrame) -> Bool {
        let hands = frame.handsByX
        return hands.count == 2 && hands.allSatisfy { $0.isOpenPalm && $0.wrist!.y >= config.minWristY }
    }

    public func update(_ frame: HandFrame) -> Output {
        guard matches(frame) else {
            if frame.time - lastMatch > config.grace {
                anchor = nil
                latched = false
                lastProgress = 0
            }
            return Output(progress: lastProgress, fired: false)
        }
        lastMatch = frame.time
        if latched { return Output(progress: 1, fired: false) }

        let wrists = frame.handsByX.compactMap(\.wrist)
        if let a = anchor, zip(a.wrists, wrists).allSatisfy({ $0.distance(to: $1) <= config.maxDrift }) {
            let progress = min(1, (frame.time - a.time) / config.holdDuration)
            if progress >= 1 {
                latched = true
                anchor = nil
                lastProgress = 1
                return Output(progress: 1, fired: true)
            }
            lastProgress = progress
            return Output(progress: progress, fired: false)
        }
        anchor = (frame.time, wrists)
        lastProgress = 0
        return Output(progress: 0, fired: false)
    }

    public func reset() {
        anchor = nil
        latched = false
        lastProgress = 0
    }
}
