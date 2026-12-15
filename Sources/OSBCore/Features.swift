import CoreGraphics

/// Turns hand frames into fixed-length vectors for sequence matching.
///
/// Per hand slot (two slots, filled left to right by wrist x):
/// - presence flag
/// - wrist position relative to the image centre (where the sign is made)
/// - every other joint relative to the wrist, divided by hand size (the handshape)
public enum Features {
    public static let jointCount = Joint.allCases.count
    public static let perHand = 3 + jointCount * 2
    public static let dimension = perHand * 2

    static let presenceWeight: Float = 2
    static let positionWeight: Float = 2

    public static func vector(_ frame: HandFrame) -> [Float] {
        var v = [Float](repeating: 0, count: dimension)
        for (slot, hand) in frame.handsByX.prefix(2).enumerated() {
            guard let wrist = hand.wrist else { continue }
            let base = slot * perHand
            v[base] = presenceWeight
            v[base + 1] = Float(wrist.x - frame.aspect / 2) * positionWeight
            v[base + 2] = Float(wrist.y - 0.5) * positionWeight
            let s = hand.scale ?? 0.1
            for joint in Joint.allCases where joint != .wrist {
                guard let p = hand[joint] else { continue }
                v[base + 3 + joint.rawValue * 2] = Float((p.x - wrist.x) / s)
                v[base + 4 + joint.rawValue * 2] = Float((p.y - wrist.y) / s)
            }
        }
        return v
    }

    /// Linear resampling to exactly `n` steps, so signs made at different speeds line up.
    public static func resample(_ seq: [[Float]], to n: Int) -> [[Float]] {
        guard let first = seq.first, n >= 2 else { return seq.isEmpty ? [] : [seq[0]] }
        if seq.count == 1 { return Array(repeating: first, count: n) }
        return (0..<n).map { i in
            let pos = Float(i) * Float(seq.count - 1) / Float(n - 1)
            let lo = Int(pos.rounded(.down))
            let hi = min(lo + 1, seq.count - 1)
            let t = pos - Float(lo)
            if t == 0 { return seq[lo] }
            return zip(seq[lo], seq[hi]).map { $0 + ($1 - $0) * t }
        }
    }

    public static func sequence(_ frames: [HandFrame], length: Int) -> [[Float]] {
        resample(frames.map(vector), to: length)
    }
}
