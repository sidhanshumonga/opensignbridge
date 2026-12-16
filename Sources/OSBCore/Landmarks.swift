import CoreGraphics
import Foundation

/// The 21 hand joints Apple Vision reports, in a stable order.
public enum Joint: Int, CaseIterable, Codable, Sendable {
    case wrist
    case thumbCMC, thumbMP, thumbIP, thumbTip
    case indexMCP, indexPIP, indexDIP, indexTip
    case middleMCP, middlePIP, middleDIP, middleTip
    case ringMCP, ringPIP, ringDIP, ringTip
    case littleMCP, littlePIP, littleDIP, littleTip
}

/// One detected hand.
///
/// Coordinates are *height-normalized* with the origin at the bottom-left of the camera image:
/// `y` runs 0...1 bottom to top and `x` runs 0...aspect left to right, so a distance means the
/// same thing on both axes. A `nil` point was not detected confidently.
public struct HandPose: Codable, Sendable, Equatable {
    public var points: [CGPoint?]
    public var confidence: Float

    public init(points: [CGPoint?], confidence: Float = 1) {
        precondition(points.count == Joint.allCases.count, "HandPose needs one slot per joint")
        self.points = points
        self.confidence = confidence
    }

    public init(_ joints: [Joint: CGPoint], confidence: Float = 1) {
        var pts = [CGPoint?](repeating: nil, count: Joint.allCases.count)
        for (joint, point) in joints { pts[joint.rawValue] = point }
        self.init(points: pts, confidence: confidence)
    }

    public subscript(_ joint: Joint) -> CGPoint? { points[joint.rawValue] }

    public var wrist: CGPoint? { self[.wrist] }

    /// Wrist → middle-finger knuckle distance: a size reference that barely changes with handshape.
    public var scale: CGFloat? {
        guard let w = wrist, let m = self[.middleMCP] else { return nil }
        let d = w.distance(to: m)
        return d > 1e-4 ? d : nil
    }
}

/// Where the signer's face is: the reference for *where* a sign is made (chin, forehead, cheek).
///
/// Same coordinates as `HandPose`. `nose` is the centre of the lower nose and each eye the centre
/// of its outline; which eye is which doesn't matter to anything that reads these.
public struct FacePoints: Codable, Sendable, Equatable {
    public var nose: CGPoint
    public var leftEye: CGPoint
    public var rightEye: CGPoint

    public init(nose: CGPoint, leftEye: CGPoint, rightEye: CGPoint) {
        self.nose = nose
        self.leftEye = leftEye
        self.rightEye = rightEye
    }

    /// Distance between the eye centres: the face's size reference. nil if the eyes coincide.
    public var eyeWidth: CGFloat? {
        let d = leftEye.distance(to: rightEye)
        return d > 1e-4 ? d : nil
    }
}

/// Every hand seen in one camera frame.
public struct HandFrame: Codable, Sendable, Equatable {
    /// Seconds on a monotonic clock (`ProcessInfo.systemUptime` in the app).
    public var time: TimeInterval
    /// Image width / height. Hand x-coordinates run 0...aspect.
    public var aspect: CGFloat
    public var hands: [HandPose]
    /// The signer's face, when face tracking is on and a face was found. Older recordings have none.
    public var face: FacePoints?

    public init(time: TimeInterval, aspect: CGFloat = 16.0 / 9.0, hands: [HandPose], face: FacePoints? = nil) {
        self.time = time
        self.aspect = aspect
        self.hands = hands
        self.face = face
    }

    /// Hands with a detected wrist, left to right in the image.
    public var handsByX: [HandPose] {
        hands.filter { $0.wrist != nil }.sorted { $0.wrist!.x < $1.wrist!.x }
    }
}

extension CGPoint {
    public func distance(to other: CGPoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }
}
