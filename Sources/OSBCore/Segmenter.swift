import CoreGraphics
import Foundation

/// The vertical band where signing happens. Hands below it (keyboard, mouse, lap) are ignored.
public struct SigningZone: Codable, Sendable, Equatable {
    public var minY: CGFloat
    public var maxY: CGFloat

    public init(minY: CGFloat = 0.2, maxY: CGFloat = 1.0) {
        self.minY = minY
        self.maxY = maxY
    }

    public func contains(_ frame: HandFrame) -> Bool {
        frame.hands.contains { hand in
            // Vision often finds the fingers but not the wrist (it's unsure of it, or it's at the
            // frame's edge). Then use the hand's lowest point, which is roughly where the wrist is.
            guard let y = hand.wrist?.y ?? hand.points.compactMap({ $0?.y }).min() else { return false }
            return y >= minY && y <= maxY
        }
    }
}

public enum SegmentationMode: String, Codable, CaseIterable, Sendable {
    /// Hands rise into the zone → segment starts; hands rest for `cooldown` → segment ends.
    case presence
    /// A hotkey starts and ends each segment. Most reliable; nothing is ever sent by accident.
    case explicit
}

public enum SegmentEvent: Equatable, Sendable {
    case started(at: TimeInterval)
    case ended(start: TimeInterval, end: TimeInterval)
    /// Too short to be a sign (a twitch, reaching for a mug).
    case discarded
}

/// Cuts the frame stream into one-sign segments.
public final class SigningSegmenter {
    public struct Config: Sendable, Equatable {
        public var armDelay: TimeInterval = 0.15
        /// Longer than the original 800 ms: signers pause mid-sign; a resting pause is longer.
        public var cooldown: TimeInterval = 1.0
        public var minDuration: TimeInterval = 0.25
        public var maxDuration: TimeInterval = 6.0
        public init() {}
    }

    public enum State: Equatable, Sendable {
        case idle
        case arming(since: TimeInterval)
        case signing(start: TimeInterval, lastActive: TimeInterval)
        /// After a forced end or a cancel: hands must leave the zone before a new segment can start.
        case waitingForRelease
    }

    public var mode: SegmentationMode { didSet { state = .idle } }
    public var config: Config
    public private(set) var state: State = .idle

    public init(mode: SegmentationMode = .presence, config: Config = Config()) {
        self.mode = mode
        self.config = config
    }

    public var isSigning: Bool {
        if case .signing = state { return true }
        return false
    }

    public func update(time t: TimeInterval, handsInZone active: Bool) -> SegmentEvent? {
        switch mode {
        case .explicit:
            if case .signing(let start, _) = state, t - start >= config.maxDuration {
                state = .idle
                return .ended(start: start, end: t)
            }
            return nil

        case .presence:
            switch state {
            case .idle:
                if active { state = .arming(since: t) }
                return nil
            case .arming(let since):
                if !active { state = .idle; return nil }
                if t - since >= config.armDelay {
                    state = .signing(start: since, lastActive: t)
                    return .started(at: since)
                }
                return nil
            case .signing(let start, let last):
                if active {
                    if t - start >= config.maxDuration {
                        state = .waitingForRelease
                        return .ended(start: start, end: t)
                    }
                    state = .signing(start: start, lastActive: t)
                    return nil
                }
                guard t - last >= config.cooldown else { return nil }
                state = .idle
                return last - start >= config.minDuration ? .ended(start: start, end: last) : .discarded
            case .waitingForRelease:
                if !active { state = .idle }
                return nil
            }
        }
    }

    /// Explicit mode: start or end a segment.
    public func toggle(time t: TimeInterval) -> SegmentEvent? {
        guard mode == .explicit else { return nil }
        if case .signing(let start, _) = state {
            state = .idle
            return t - start >= config.minDuration ? .ended(start: start, end: t) : .discarded
        }
        state = .signing(start: t, lastActive: t)
        return .started(at: t)
    }

    /// Abandon the current segment without producing one.
    public func cancel() {
        state = mode == .presence ? .waitingForRelease : .idle
    }
}

/// Recent frames, so a finished segment can be sliced out after the fact.
public struct FrameBuffer: Sendable {
    public var retention: TimeInterval
    public private(set) var frames: [HandFrame] = []

    public init(retention: TimeInterval = 10) { self.retention = retention }

    public mutating func append(_ frame: HandFrame) {
        frames.append(frame)
        let cutoff = frame.time - retention
        if let first = frames.firstIndex(where: { $0.time >= cutoff }), first > 0 {
            frames.removeFirst(first)
        }
    }

    public func frames(from start: TimeInterval, to end: TimeInterval) -> [HandFrame] {
        frames.filter { $0.time >= start && $0.time <= end }
    }
}
