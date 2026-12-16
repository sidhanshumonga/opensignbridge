import CoreGraphics

/// Input features for the pretrained ASL model: a line-for-line port of
/// `training/asl/osb_features.py`, which the model was trained on. Change both together, and
/// regenerate `Tests/OSBCoreTests/Fixtures/asl-features.synthetic.json`
/// (`python3 training/asl/make_swift_fixture.py`).
///
/// Per frame: two hand slots (left to right in the image) of 43 values each, then 17 values that
/// place each hand's wrist and thumb, index and middle fingertips relative to the face.
public enum ASLFeatures {
    /// Frames per sample after resampling.
    public static let frames = 32
    static let joints = Joint.allCases.count
    static let perHand = 1 + 2 + 2 * (joints - 1)
    public static let handFeatures = 2 * perHand
    static let faceJoints: [Joint] = [.wrist, .thumbTip, .indexTip, .middleTip]
    public static let faceFeatures = 1 + 2 * faceJoints.count * 2
    /// Values per frame.
    public static let perFrame = handFeatures + faceFeatures
    static let clip = 8.0
    static let minScale = 1e-4
    /// A clip needs at least this many frames with a hand.
    public static let minFrames = 4

    struct Slots {
        var hands: [HandPose?]   // 2 slots, leftmost first
        var face: FacePoints?
    }

    static func present(_ hand: HandPose) -> Bool {
        guard let w = hand.wrist, let m = hand[.middleMCP] else { return false }
        return Double(hypot(m.x - w.x, m.y - w.y)) > minScale
    }

    static func faceUsable(_ face: FacePoints?) -> FacePoints? {
        guard let face, Double(face.leftEye.distance(to: face.rightEye)) > minScale else { return nil }
        return face
    }

    /// Frames with at least one hand, each sorted into two slots by wrist x.
    static func slots(_ frames: [HandFrame]) -> [Slots] {
        frames.compactMap { frame in
            let hands = frame.hands.filter(present).sorted { $0.wrist!.x < $1.wrist!.x }.prefix(2)
            guard !hands.isEmpty else { return nil }
            var s: [HandPose?] = Array(hands)
            while s.count < 2 { s.append(nil) }
            return Slots(hands: s, face: frame.face)
        }
    }

    /// Nearest-frame resampling: `count` indices spread evenly over the clip.
    public static func resampleIndices(length: Int, count: Int = frames) -> [Int] {
        let b = Double(length - 1)
        return (0..<count).map { k in
            let pos = b * Double(k) / Double(count - 1)
            return min(max(Int((pos + 0.5).rounded(.down)), 0), length - 1)
        }
    }

    static func clamp(_ v: Double) -> Double { min(max(v, -clip), clip) }

    /// Features for frames that are already resampled. Returns `slots.count * perFrame` values.
    static func features(_ slots: [Slots]) -> [Float] {
        var out = [Double](repeating: 0, count: slots.count * perFrame)
        // Hands are placed relative to their average wrist position over the clip, in hand sizes.
        var wristSum = (x: 0.0, y: 0.0), scaleSum = 0.0, n = 0.0
        for f in slots {
            for case let h? in f.hands {
                let w = h.wrist!
                wristSum.x += Double(w.x); wristSum.y += Double(w.y)
                scaleSum += Double(h.scale!); n += 1
            }
        }
        guard n > 0 else { return out.map(Float.init) }
        let centre = (x: wristSum.x / n, y: wristSum.y / n)
        let meanScale = scaleSum / n

        for (t, f) in slots.enumerated() {
            let row = t * perFrame
            for (s, hand) in f.hands.enumerated() {
                guard let h = hand else { continue }
                let w = h.wrist!, scale = Double(h.scale!)
                let base = row + s * perHand
                out[base] = 1
                out[base + 1] = clamp((Double(w.x) - centre.x) / meanScale)
                out[base + 2] = clamp((Double(w.y) - centre.y) / meanScale)
                for j in 1..<joints {
                    guard let p = h.points[j] else { continue }   // a missing joint sits at the wrist
                    out[base + 3 + (j - 1) * 2] = clamp((Double(p.x) - Double(w.x)) / scale)
                    out[base + 4 + (j - 1) * 2] = clamp((Double(p.y) - Double(w.y)) / scale)
                }
            }
            guard let face = faceUsable(f.face) else { continue }
            let nose = face.nose, eyeWidth = Double(face.leftEye.distance(to: face.rightEye))
            out[row + handFeatures] = 1
            for (s, hand) in f.hands.enumerated() {
                guard let h = hand else { continue }
                for (k, joint) in faceJoints.enumerated() {
                    guard let p = h[joint] else { continue }
                    let col = row + handFeatures + 1 + (s * faceJoints.count + k) * 2
                    out[col] = clamp((Double(p.x) - Double(nose.x)) / eyeWidth)
                    out[col + 1] = clamp((Double(p.y) - Double(nose.y)) / eyeWidth)
                }
            }
        }
        return out.map(Float.init)
    }

    /// The model's input for one sign: `frames × perFrame` values, row-major, or nil if fewer than
    /// `minFrames` frames have a hand.
    public static func sample(_ frames: [HandFrame]) -> [Float]? {
        let all = slots(frames)
        guard all.count >= minFrames else { return nil }
        return features(resampleIndices(length: all.count).map { all[$0] })
    }
}
