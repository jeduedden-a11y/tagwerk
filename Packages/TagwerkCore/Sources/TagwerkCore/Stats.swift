import Foundation

/// Small statistics for the Labor, the suspicion search and the morning prognosis.
/// Everything runs on the phone; nothing here needs a network or a model.
public enum Stats {
    public static func mean(_ a: [Double]) -> Double? {
        a.isEmpty ? nil : a.reduce(0, +) / Double(a.count)
    }

    /// Sample variance (n − 1).
    public static func variance(_ a: [Double]) -> Double? {
        guard a.count >= 2, let m = mean(a) else { return nil }
        return a.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(a.count - 1)
    }

    public static func median(_ a: [Double]) -> Double? {
        guard !a.isEmpty else { return nil }
        let s = a.sorted()
        let n = s.count
        return n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2
    }

    /// 97.5 % quantile of Student's t distribution (two-sided 95 % interval).
    public static func t975(_ df: Double) -> Double {
        let table: [(Double, Double)] = [
            (1, 12.706), (2, 4.303), (3, 3.182), (4, 2.776), (5, 2.571), (6, 2.447), (7, 2.365), (8, 2.306), (9, 2.262), (10, 2.228),
            (11, 2.201), (12, 2.179), (13, 2.160), (14, 2.145), (15, 2.131), (16, 2.120), (17, 2.110), (18, 2.101), (19, 2.093), (20, 2.086),
            (22, 2.074), (24, 2.064), (26, 2.056), (28, 2.048), (30, 2.042), (40, 2.021), (60, 2.000), (120, 1.980),
        ]
        guard df.isFinite, df >= 1 else { return 12.706 }
        if df >= 120 { return 1.96 + (1.980 - 1.96) * 120 / df }
        // Linear interpolation between table rows; conservative enough for the display.
        for i in 1..<table.count where df <= table[i].0 {
            let (d0, t0) = table[i - 1]
            let (d1, t1) = table[i]
            return t0 + (t1 - t0) * (df - d0) / (d1 - d0)
        }
        return 1.98
    }

    /// Difference of two means with a Welch 95 % interval.
    public struct Difference: Hashable, Sendable {
        public var diff: Double
        public var lo: Double
        public var hi: Double
        public var nA: Int
        public var nB: Int
        public var meanA: Double
        public var meanB: Double

        public var excludesZero: Bool { lo > 0 || hi < 0 }
        /// Half width of the interval.
        public var margin: Double { (hi - lo) / 2 }
    }

    /// A minus B. Nil with fewer than two values on a side.
    public static func welch(_ a: [Double], _ b: [Double]) -> Difference? {
        guard a.count >= 2, b.count >= 2, let ma = mean(a), let mb = mean(b), let va = variance(a), let vb = variance(b) else { return nil }
        let sa = va / Double(a.count)
        let sb = vb / Double(b.count)
        let se = (sa + sb).squareRoot()
        let diff = ma - mb
        guard se > 1e-12 else { return Difference(diff: diff, lo: diff, hi: diff, nA: a.count, nB: b.count, meanA: ma, meanB: mb) }
        let df = (sa + sb) * (sa + sb) / (sa * sa / Double(a.count - 1) + sb * sb / Double(b.count - 1))
        let h = t975(df) * se
        return Difference(diff: diff, lo: diff - h, hi: diff + h, nA: a.count, nB: b.count, meanA: ma, meanB: mb)
    }

    /// Difference of two proportions (A − B) with a Wald interval after Agresti-Caffo (one success and one failure added per group).
    public static func proportions(successA: Int, totalA: Int, successB: Int, totalB: Int) -> Difference? {
        guard totalA >= 1, totalB >= 1 else { return nil }
        let pa = Double(successA) / Double(totalA)
        let pb = Double(successB) / Double(totalB)
        let ta = Double(successA + 1) / Double(totalA + 2)
        let tb = Double(successB + 1) / Double(totalB + 2)
        let se = (ta * (1 - ta) / Double(totalA + 2) + tb * (1 - tb) / Double(totalB + 2)).squareRoot()
        let center = ta - tb
        return Difference(diff: pa - pb, lo: center - 1.96 * se, hi: center + 1.96 * se, nA: totalA, nB: totalB, meanA: pa, meanB: pb)
    }

    /// Ordinary least squares slope and intercept of y over x; nil with fewer than two distinct x.
    public static func linearFit(_ points: [(x: Double, y: Double)]) -> (slope: Double, intercept: Double)? {
        guard points.count >= 2 else { return nil }
        let n = Double(points.count)
        let mx = points.reduce(0) { $0 + $1.x } / n
        let my = points.reduce(0) { $0 + $1.y } / n
        var sxx = 0.0
        var sxy = 0.0
        for p in points {
            sxx += (p.x - mx) * (p.x - mx)
            sxy += (p.x - mx) * (p.y - my)
        }
        guard sxx > 1e-12 else { return nil }
        let slope = sxy / sxx
        return (slope, my - slope * mx)
    }

    /// Solves (XᵀX + λI)w = Xᵀy by Gauss-Jordan. The first column is the intercept and is not penalised.
    public static func ridge(rows: [[Double]], y: [Double], lambda: Double) -> [Double]? {
        guard let k = rows.first?.count, k > 0, rows.count == y.count, rows.count > 0 else { return nil }
        var a = [[Double]](repeating: [Double](repeating: 0, count: k), count: k)
        var b = [Double](repeating: 0, count: k)
        for (x, t) in zip(rows, y) {
            guard x.count == k else { return nil }
            for i in 0..<k {
                b[i] += x[i] * t
                for j in 0..<k { a[i][j] += x[i] * x[j] }
            }
        }
        for i in 1..<k { a[i][i] += lambda }
        var m = a
        var v = b
        for c in 0..<k {
            var p = c
            for r in c..<k where abs(m[r][c]) > abs(m[p][c]) { p = r }
            guard abs(m[p][c]) > 1e-9 else { return nil }
            m.swapAt(c, p)
            v.swapAt(c, p)
            for r in 0..<k where r != c {
                let f = m[r][c] / m[c][c]
                if f == 0 { continue }
                for cc in c..<k { m[r][cc] -= f * m[c][cc] }
                v[r] -= f * v[c]
            }
        }
        return (0..<k).map { v[$0] / m[$0][$0] }
    }
}

/// Deterministic random numbers for the lots of an experiment: the same seed always draws the same plan.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    /// SplitMix64.
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// German number formatting shared by the new cards: "+0,9", "−0,4", "7,6".
public enum StatsFormat {
    public static func decimal(_ v: Double, digits: Int = 1) -> String {
        String(format: "%.\(digits)f", v).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: "-", with: "−")
    }

    public static func signed(_ v: Double, digits: Int = 1) -> String {
        let rounded = (v * pow(10, Double(digits))).rounded() / pow(10, Double(digits))
        if rounded == 0 { return "±" + decimal(0, digits: digits) }
        return (rounded > 0 ? "+" : "−") + decimal(abs(rounded), digits: digits)
    }

    /// "+0,4 bis +1,4"
    public static func interval(_ d: Stats.Difference, digits: Int = 1) -> String {
        "\(signed(d.lo, digits: digits)) bis \(signed(d.hi, digits: digits))"
    }

    /// "71 %"
    public static func percent(_ p: Double) -> String {
        "\(Int((p * 100).rounded())) %"
    }
}
