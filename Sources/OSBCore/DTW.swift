/// Dynamic time warping with a Sakoe–Chiba band.
public enum DTW {
    @inline(__always)
    static func frameDistance(_ a: [Float], _ b: [Float]) -> Float {
        var sum: Float = 0
        for i in 0..<min(a.count, b.count) {
            let d = a[i] - b[i]
            sum += d * d
        }
        return sum.squareRoot()
    }

    /// Path cost divided by (n + m), so sequences of different lengths compare fairly.
    public static func distance(_ a: [[Float]], _ b: [[Float]], bandFraction: Double = 0.25) -> Float {
        let n = a.count, m = b.count
        guard n > 0, m > 0 else { return .infinity }
        let band = max(Int(Double(max(n, m)) * bandFraction), abs(n - m))
        var prev = [Float](repeating: .infinity, count: m + 1)
        var cur = prev
        prev[0] = 0
        for i in 1...n {
            for j in 0...m { cur[j] = .infinity }
            let lo = max(1, i - band), hi = min(m, i + band)
            if lo <= hi {
                for j in lo...hi {
                    let cost = frameDistance(a[i - 1], b[j - 1])
                    cur[j] = cost + min(prev[j], cur[j - 1], prev[j - 1])
                }
            }
            swap(&prev, &cur)
        }
        return prev[m] / Float(n + m)
    }
}
