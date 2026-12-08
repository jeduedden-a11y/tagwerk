import Foundation

// MARK: - The vault's Habits Overview over a window that ends today

/// One habit in one window: done ÷ (perWeek × days ÷ 7), computed like the Habits Overview.
public struct BalanceEntry: Hashable, Sendable, Identifiable {
    public var key: String
    public var label: String
    public var color: String
    public var symbol: String
    public var weight: Double
    /// Days done in the window, today included.
    public var done: Int
    /// The target for the window: perWeek × days ÷ 7.
    public var expected: Double

    public init(key: String, label: String, color: String, symbol: String, weight: Double, done: Int, expected: Double) {
        self.key = key
        self.label = label
        self.color = color
        self.symbol = symbol
        self.weight = weight
        self.done = done
        self.expected = expected
    }

    public var id: String { key }
    /// 1 is exactly on target.
    public var ratio: Double { expected > 0 ? Double(done) / expected : 0 }
    /// (ratio − 1) × 5: −5 nothing done, 0 on target, +5 twice the target.
    public var score: Double { (ratio - 1) * 5 }
}

public struct BalanceWindow: Hashable, Sendable, Identifiable {
    public var days: Int
    /// First and last day, both included.
    public var first: String
    public var last: String
    /// In the order of the vault's rose.
    public var entries: [BalanceEntry]

    public init(days: Int, first: String, last: String, entries: [BalanceEntry]) {
        self.days = days
        self.first = first
        self.last = last
        self.entries = entries
    }

    public var id: Int { days }

    /// The overall "Wertung": weighted mean of the habit scores (Gym 1.5, Ernährung 0.5, others 1).
    public var score: Double {
        let total = entries.reduce(0.0) { $0 + Swift.max(0, $1.weight) }
        guard total > 0 else { return 0 }
        return entries.reduce(0.0) { $0 + Swift.max(0, $1.weight) * $1.score } / total
    }

    /// Weighted share of the target; 1 is on target.
    public var ratio: Double { score / 5 + 1 }

    public func entry(_ key: String) -> BalanceEntry? { entries.first { $0.key == key } }
}

public enum BalanceTrend: String, Sendable {
    case steigt, haelt, faellt

    public var label: String {
        switch self {
        case .steigt: return "steigt"
        case .haelt: return "hält"
        case .faellt: return "fällt"
        }
    }

    /// SF Symbol for the direction.
    public var symbol: String {
        switch self {
        case .steigt: return "arrow.up.right"
        case .haelt: return "arrow.right"
        case .faellt: return "arrow.down.right"
        }
    }
}

public enum Balance {
    /// Order of the petals in the vault's rose, clockwise from twelve o'clock.
    public static let order = ["gym", "laufen", "writing", "reading", "food"]

    /// One week, two weeks, 30 days.
    public static let standardDays = [7, 14, 30]

    public static func ordered(_ habits: [HabitConfig]) -> [HabitConfig] {
        habits.enumerated()
            .sorted { rank($0.element.key, $0.offset) < rank($1.element.key, $1.offset) }
            .map(\.element)
    }

    static func rank(_ key: String, _ offset: Int) -> Int {
        order.firstIndex(of: key) ?? order.count + offset
    }

    /// Today and the `days − 1` days before, as in the dashboard.
    public static func window(days: Int, today: String, habits: [HabitConfig], done: [String: Set<String>]) -> BalanceWindow {
        let n = Swift.max(1, days)
        let first = DayKey.adding(-(n - 1), to: today)
        let entries = ordered(habits).map { h in
            BalanceEntry(key: h.key, label: h.label, color: h.color, symbol: h.symbol, weight: h.weight,
                         done: done[h.key, default: []].filter { $0 >= first && $0 <= today }.count,
                         expected: h.perWeek * Double(n) / 7)
        }
        return BalanceWindow(days: n, first: first, last: today, entries: entries)
    }

    /// Direction of one habit: the short window against the long one, in share of the target.
    public static func trend(_ key: String, recent: BalanceWindow, base: BalanceWindow, threshold: Double = 0.12) -> BalanceTrend {
        guard let r = recent.entry(key), let b = base.entry(key) else { return .haelt }
        let d = r.ratio - b.ratio
        return d > threshold ? .steigt : (d < -threshold ? .faellt : .haelt)
    }

    /// Direction of the overall score; half a point counts as a change.
    public static func trend(recent: BalanceWindow, base: BalanceWindow, threshold: Double = 0.5) -> BalanceTrend {
        let d = recent.score - base.score
        return d > threshold ? .steigt : (d < -threshold ? .faellt : .haelt)
    }

    // MARK: Numbers in German

    /// "+1,5", "−0,8", "0,0"
    public static func format(_ score: Double) -> String {
        let r = (score * 10).rounded() / 10
        if r == 0 { return "0,0" }
        return (r > 0 ? "+" : "\u{2212}") + String(format: "%.1f", abs(r)).replacingOccurrences(of: ".", with: ",")
    }

    /// "78 %" with a narrow no-break space.
    public static func percent(_ ratio: Double) -> String {
        "\(Int((ratio * 100).rounded()))\u{202F}%"
    }

    /// "10", "12,9"
    public static func count(_ x: Double) -> String {
        let r = (x * 10).rounded() / 10
        if r == r.rounded() { return String(Int(r)) }
        return String(format: "%.1f", r).replacingOccurrences(of: ".", with: ",")
    }

    // MARK: Sentences

    /// The main message of one window: "Gym und Laufen liegen über Soll, Lesen fehlt am meisten."
    public static func summary(_ w: BalanceWindow) -> String {
        guard !w.entries.isEmpty else { return "Noch keine Gewohnheiten eingerichtet." }
        let over = w.entries.filter { $0.ratio >= 1 }
        let under = w.entries.filter { $0.ratio < 1 }
        guard let lowest = under.min(by: { a, b in a.ratio != b.ratio ? a.ratio < b.ratio : a.weight > b.weight }) else {
            return w.entries.count == 1 ? "\(w.entries[0].label) liegt im Soll." : "Alle Gewohnheiten liegen im Soll."
        }
        if over.isEmpty {
            if w.entries.count == 1 { return "\(lowest.label) liegt unter Soll." }
            return "Alle Gewohnheiten liegen unter Soll, am meisten fehlt \(lowest.label)."
        }
        let level = over.allSatisfy { $0.ratio > 1 } ? "über" : "im"
        let verb = over.count == 1 ? "liegt" : "liegen"
        let tail = under.count == 1 ? "\(lowest.label) liegt darunter." : "\(lowest.label) fehlt am meisten."
        return "\(Wording.list(over.map(\.label))) \(verb) \(level) Soll, \(tail)"
    }

    /// The shortest window against the longest, plus what holds in all of them:
    /// "Die letzten 7 Tage liegen mit +1,5 über deiner 30-Tage-Wertung von +0,5. Lesen und Ernährung bleiben in allen drei Zeiträumen unter Soll."
    public static func comparison(_ windows: [BalanceWindow]) -> String {
        guard let recent = windows.min(by: { $0.days < $1.days }), let base = windows.max(by: { $0.days < $1.days }),
              recent.days < base.days else { return windows.first.map(summary) ?? "" }
        var text: String
        switch trend(recent: recent, base: base) {
        case .steigt:
            text = "Die letzten \(recent.days) Tage liegen mit \(format(recent.score)) über deiner \(base.days)-Tage-Wertung von \(format(base.score))."
        case .faellt:
            text = "Die letzten \(recent.days) Tage liegen mit \(format(recent.score)) unter deiner \(base.days)-Tage-Wertung von \(format(base.score))."
        case .haelt:
            text = "Die letzten \(recent.days) Tage liegen mit \(format(recent.score)) auf Höhe deiner \(base.days)-Tage-Wertung."
        }
        let all = windows.count == 3 ? "allen drei Zeiträumen" : "allen Zeiträumen"
        let keys = recent.entries.map(\.key)
        let label: (String) -> String = { k in recent.entry(k)?.label ?? k }
        let lagging = keys.filter { k in windows.allSatisfy { ($0.entry(k)?.ratio ?? 1) < 1 } }
        let leading = keys.filter { k in windows.allSatisfy { ($0.entry(k)?.ratio ?? 0) >= 1 } }
        if !lagging.isEmpty {
            text += " \(Wording.list(lagging.map(label))) \(lagging.count == 1 ? "bleibt" : "bleiben") in \(all) unter Soll."
        } else if !leading.isEmpty {
            text += " \(Wording.list(leading.map(label))) \(leading.count == 1 ? "hält" : "halten") in \(all) das Soll."
        }
        return text
    }

    /// For VoiceOver: "Lesen: 10 von 12,9, 78 Prozent des Solls"
    public static func spoken(_ e: BalanceEntry) -> String {
        "\(e.label): \(e.done) von \(count(e.expected)), \(Int((e.ratio * 100).rounded())) Prozent des Solls"
    }
}
