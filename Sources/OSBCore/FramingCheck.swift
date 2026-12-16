import Foundation

/// Notices when the camera cuts the signer's hands off at the bottom of the image: the most common
/// reason nothing gets recognized on a laptop, where the camera frames the face and the signing
/// space at chest height is half out of view.
public final class FramingCheck {
    public struct Config: Sendable {
        /// A hand whose lowest point is this close to the bottom edge is (partly) out of view.
        public var edge: CGFloat = 0.03
        /// Look back this far.
        public var window: TimeInterval = 4
        /// Warn when at least this share of the hands seen in the window are cut off…
        public var cutShare = 0.5
        /// …and at least this many hands were seen.
        public var minHands = 40
        /// Don't repeat the warning sooner than this.
        public var quiet: TimeInterval = 60
        public init() {}
    }

    public var config: Config
    private var seen: [(time: TimeInterval, cut: Bool)] = []
    private var lastWarning: TimeInterval = -.infinity

    public init(config: Config = Config()) { self.config = config }

    /// A hand is cut off if Vision couldn't find its wrist or it touches the bottom edge.
    static func isCut(_ hand: HandPose, edge: CGFloat) -> Bool {
        let ys = hand.points.compactMap { $0?.y }
        guard let low = ys.min() else { return true }
        return hand.wrist == nil || low < edge
    }

    /// Feed every frame; returns true when it's time to tell the signer to adjust the camera.
    public func update(_ frame: HandFrame) -> Bool {
        let t = frame.time
        for hand in frame.hands { seen.append((t, Self.isCut(hand, edge: config.edge))) }
        seen.removeAll { t - $0.time > config.window }
        guard seen.count >= config.minHands, t - lastWarning >= config.quiet else { return false }
        let share = Double(seen.filter(\.cut).count) / Double(seen.count)
        guard share >= config.cutShare else { return false }
        lastWarning = t
        seen.removeAll()
        return true
    }

    public static let advice = "Your hands are at the bottom edge of the camera, so signs get cut off. "
        + "Sit back a little or tilt the screen back until your whole hands show in the skeleton view."
}
