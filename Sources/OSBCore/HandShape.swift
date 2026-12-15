import CoreGraphics

public enum Finger: CaseIterable, Sendable {
    case thumb, index, middle, ring, little

    var middleJoint: Joint {
        switch self {
        case .thumb: .thumbMP
        case .index: .indexPIP
        case .middle: .middlePIP
        case .ring: .ringPIP
        case .little: .littlePIP
        }
    }

    var tipJoint: Joint {
        switch self {
        case .thumb: .thumbTip
        case .index: .indexTip
        case .middle: .middleTip
        case .ring: .ringTip
        case .little: .littleTip
        }
    }
}

extension HandPose {
    /// A finger counts as extended when its tip is clearly farther from the wrist than its middle joint.
    /// Rotation- and scale-invariant; `nil` when the joints weren't detected.
    public func isExtended(_ finger: Finger) -> Bool? {
        guard let w = wrist, let mid = self[finger.middleJoint], let tip = self[finger.tipJoint] else { return nil }
        let ratio: CGFloat = finger == .thumb ? 1.05 : 1.15
        return w.distance(to: tip) > w.distance(to: mid) * ratio
    }

    /// All four fingers extended. The thumb is ignored: Vision tracks it least reliably.
    public var isOpenPalm: Bool {
        [Finger.index, .middle, .ring, .little].allSatisfy { isExtended($0) == true }
    }
}
