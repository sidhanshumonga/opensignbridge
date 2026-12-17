import Foundation

/// Conservative motion cues for isolated signs on webcam landmarks. These are
/// candidates for a human-reviewed preview, never authorization to act.
public enum MacSignMotion {
  private static func median(_ values: [Double]) -> Double {
    values.sorted()[values.count / 2]
  }

  public static func candidate(_ frames: [HandFrame]) -> String? {
    let visible = frames.filter { !$0.hands.isEmpty }
    guard visible.count >= 8, let first = visible.first, let last = visible.last,
      last.time - first.time >= 0.25
    else { return nil }
    let pairs = visible.compactMap { frame -> (Double, Double, Double)? in
      let hands = frame.handsByX
      guard hands.count == 2, let a = hands[0].wrist, let b = hands[1].wrist,
        let l = hands[0].scale, let r = hands[1].scale,
        min(l, r) > 0.025, abs(a.y - b.y) < max(l, r) * 1.6,
        hands.allSatisfy({ $0.isExtended(.middle) == true || $0.isExtended(.index) == true })
      else { return nil }
      return (Double(a.x), Double(b.x), Double((l + r) / 2))
    }
    if pairs.count >= 6 && pairs.count * 5 >= visible.count {
      let scale = median(pairs.map { $0.2 })
      let n = max(2, pairs.count / 4)
      let start = pairs.prefix(n)
      let end = pairs.suffix(n)
      let left = median(end.map { $0.0 }) - median(start.map { $0.0 })
      let right = median(end.map { $0.1 }) - median(start.map { $0.1 })
      let delta = right - left
      guard left * right < 0, min(abs(left), abs(right)) > 0.3 * scale,
        abs(delta) > max(0.14, 1.3 * scale)
      else { return nil }
      return delta > 0 ? "OPEN" : "CLOSE"
    }
    guard visible.filter({ $0.hands.count == 1 }).count * 5 >= visible.count * 4 else { return nil }
    var pinches = 0
    var separated = 0
    var folded = 0
    var nod: [Double] = []
    for frame in visible where frame.hands.count == 1 {
      let h = frame.hands[0]
      guard let w = h.wrist, let s = h.scale, s > 0.025,
        let i = h[.indexTip], let m = h[.middleTip], let t = h[.thumbTip],
        let k = h[.middleMCP]
      else { continue }
      let gap = max(i.distance(to: t), m.distance(to: t)) / s
      if h.isExtended(.little) == false && i.distance(to: m) < 0.65 * s {
        if gap > 0.85 && i.distance(to: w) > 1.2 * s && m.distance(to: w) > 1.2 * s {
          separated += 1
        }
        if gap < 0.62 && separated >= 2 { pinches += 1 }
      }
      if [Finger.index, .middle, .ring, .little].allSatisfy({ h.isExtended($0) == false }) {
        folded += 1
        nod.append(Double(k.y - w.y))
      }
    }
    if separated >= 3 && pinches >= 3 && separated + pinches >= visible.count / 4 { return "NO" }
    if folded >= 9 && folded * 3 >= visible.count * 2 {
      let n = folded / 3
      let a = median(Array(nod.prefix(n)))
      let b = median(Array(nod[n..<(2 * n)]))
      let c = median(Array(nod.suffix(n)))
      if min(a, c) - b > 0.035 { return "YES" }
    }
    return nil
  }
}
