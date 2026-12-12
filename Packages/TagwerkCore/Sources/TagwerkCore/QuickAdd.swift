import Foundation

/// A planner entry typed as one sentence: "Analysis I Mo 10:15–11:45 Hörsaal 1 wöchentlich bis 13.2.".
public struct QuickEntry: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case termin, uni, klausur
    }

    public var kind: Kind
    public var title: String
    /// School subject of an exam: "Chemie".
    public var subject: String?
    /// The (first) day.
    public var date: String
    /// Minutes since midnight; nil for all-day entries.
    public var start: Int?
    public var end: Int?
    public var location: String?
    public var weekly: Bool
    /// ISO weekdays (1 = Monday) of a weekly entry.
    public var weekdays: [Int]
    public var until: String?
}

public enum QuickAdd {
    static let weekdayWords: [(pattern: String, day: Int)] = [
        ("montags?|mo", 1), ("dienstags?|di", 2), ("mittwochs?|mi", 3), ("donnerstags?|do", 4),
        ("freitags?|fr", 5), ("samstags?|sa", 6), ("sonntags?|so", 7),
    ]
    static let months = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]
    static let fillers: Set<String> = ["am", "um", "von", "uhr", "im", "in", "ab", "und", "jeden", "jede", "immer", "nächsten", "nächste", "den", "der", "die", "das", "zur", "zum", ",", "-"]

    private static func regex(_ p: String) -> NSRegularExpression {
        // The patterns are constants; a typo would show in the tests.
        try! NSRegularExpression(pattern: p, options: [.caseInsensitive])
    }

    /// Finds the first match, returns its groups and removes it from the text.
    private static func take(_ pattern: String, from text: inout String) -> [String?]? {
        let r = regex(pattern)
        let ns = text as NSString
        guard let m = r.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var groups: [String?] = []
        for i in 0..<m.numberOfRanges {
            let range = m.range(at: i)
            groups.append(range.location == NSNotFound ? nil : ns.substring(with: range))
        }
        text = ns.replacingCharacters(in: m.range, with: " ")
        return groups
    }

    /// Day and month without year: the next such day from `today` on.
    static func dayKey(day: Int, month: Int, year: Int?, today: String) -> String? {
        guard (1...31).contains(day), (1...12).contains(month) else { return nil }
        let todayYear = Int(today.prefix(4)) ?? 2026
        if let year {
            let y = year < 100 ? 2000 + year : year
            return String(format: "%04d-%02d-%02d", y, month, day)
        }
        let thisYear = String(format: "%04d-%02d-%02d", todayYear, month, day)
        return thisYear >= today ? thisYear : String(format: "%04d-%02d-%02d", todayYear + 1, month, day)
    }

    static func minutes(_ h: String?, _ m: String?) -> Int? {
        guard let h, let hour = Int(h), (0...23).contains(hour) else { return nil }
        let minute = m.flatMap { Int($0) } ?? 0
        guard (0...59).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    public static func parse(_ input: String, today: String, reference: String? = nil) -> QuickEntry? {
        let base = reference ?? today
        var text = " " + input.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-") + " "
        let lower = text.lowercased()
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        // Kind
        var kind: QuickEntry.Kind = .termin
        if lower.contains("klausur") || lower.contains("prüfung") {
            kind = .klausur
        } else if lower.range(of: #"\b(?:uni\b|vorlesung|übung|tutorium|seminar|hörsaal|praktikum|campus)|\bhs\s*\w"#, options: .regularExpression) != nil {
            kind = .uni
        }

        // "bis 13.2." ends a weekly series (before times, so "bis" of a time span is not taken for it).
        var until: String?
        if let g = take(#"\bbis\s+(?:zum\s+)?(\d{1,2})\.(\d{1,2})\.(\d{2,4})?"#, from: &text) {
            until = dayKey(day: Int(g[1] ?? "") ?? 0, month: Int(g[2] ?? "") ?? 0, year: g[3].flatMap { Int($0) }, today: today)
        }

        // Explicit dates: "14.1.", "14.01.2027", "14. Januar"
        var date: String?
        if let g = take(#"(?<![\d:])(\d{1,2})\.(\d{1,2})\.(\d{2,4})?"#, from: &text) {
            date = dayKey(day: Int(g[1] ?? "") ?? 0, month: Int(g[2] ?? "") ?? 0, year: g[3].flatMap { Int($0) }, today: today)
        } else if let g = take(#"\b(\d{1,2})\.\s*(januar|februar|märz|april|mai|juni|juli|august|september|oktober|november|dezember)\b"#, from: &text) {
            let month = (months.firstIndex(of: (g[2] ?? "").lowercased()) ?? -1) + 1
            date = dayKey(day: Int(g[1] ?? "") ?? 0, month: month, year: nil, today: today)
        }

        // Times: "10:15-11:45", "8:30 bis 10", "15 Uhr", "um 9"
        var start: Int?
        var end: Int?
        if let g = take(#"\b(\d{1,2})(?:[:.](\d{2}))?\s*(?:uhr\s*)?(?:-|bis)\s*(\d{1,2})(?:[:.](\d{2}))?\s*(?:uhr)?\b"#, from: &text) {
            start = minutes(g[1], g[2])
            end = minutes(g[3], g[4])
        } else if let g = take(#"\b(\d{1,2})[:.](\d{2})\s*(?:uhr)?\b"#, from: &text) {
            start = minutes(g[1], g[2])
        } else if let g = take(#"\b(?:um\s+)?(\d{1,2})\s*uhr\b"#, from: &text) {
            start = minutes(g[1], nil)
        } else if let g = take(#"\bum\s+(\d{1,2})\b"#, from: &text) {
            start = minutes(g[1], nil)
        }
        if let s = start, end == nil || (end ?? 0) <= s {
            end = s + (kind == .termin ? 60 : 90)
        }

        // Weekly
        var weekly = false
        if take(#"\b(wöchentlich|jede\s+woche|immer)\b"#, from: &text) != nil { weekly = true }

        // Weekdays: "Mo", "Montag", "montags", "jeden Mi und Fr"
        var weekdays: [Int] = []
        var nextWeek = false
        if take(#"\bnächste[nr]?\s+woche\b"#, from: &text) != nil { nextWeek = true }
        for (pattern, day) in weekdayWords {
            while let g = take(#"(?<![\w-])(jeden\s+|nächsten\s+)?("# + pattern + #")(?![\w-])"#, from: &text) {
                if !weekdays.contains(day) { weekdays.append(day) }
                if let prefix = g[1]?.lowercased() {
                    if prefix.hasPrefix("jeden") { weekly = true }
                    if prefix.hasPrefix("nächsten") { nextWeek = true }
                }
                if (g[2] ?? "").lowercased().hasSuffix("s"), (g[2] ?? "").count > 3 { weekly = true }
            }
        }

        // Relative days
        if date == nil {
            if take(#"\bübermorgen\b"#, from: &text) != nil {
                date = DayKey.adding(2, to: today)
            } else if take(#"\bmorgen\b"#, from: &text) != nil {
                date = DayKey.adding(1, to: today)
            } else if take(#"\bheute\b"#, from: &text) != nil {
                date = today
            }
        }
        if date == nil, let first = weekdays.first {
            let from = nextWeek ? DayKey.adding(7 - DayKey.isoWeekday(base) + 1, to: base) : base
            let delta = (first - DayKey.isoWeekday(from) + 7) % 7
            date = DayKey.adding(delta, to: from)
        }
        let day = date ?? base
        if weekly && weekdays.isEmpty { weekdays = [DayKey.isoWeekday(day)] }

        // Place: "Hörsaal 1", "HS 3", "Raum A112", "in der Aula"
        var location: String?
        if let g = take(#"\b(?:im\s+|in\s+)?((?:hörsaal|hs|raum)\s*[\wäöüß.\-/]+)"#, from: &text) {
            location = g[1].map(cleanLocation)
        } else if let g = take(#"\bin\s+(?:der\s+|dem\s+)?([A-ZÄÖÜ][\wäöüß.\-/]*(?:\s+\d+)?)\s*$"#, from: &text) {
            location = g[1]
        }

        // Exam subject: "Klausur Chemie" -> subject Chemie.
        var subject: String?
        if kind == .klausur, let g = take(#"\b(?:klausur|prüfung)\s+(?:in\s+)?([\wäöüßÄÖÜ\-]+)"#, from: &text) {
            subject = g[1]
        }

        let words = text.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
            .filter { !fillers.contains($0.lowercased()) }
        var title = words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        for prefix in ["uni:", "termin:", "klausur:"] where title.lowercased().hasPrefix(prefix) {
            title = String(title.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        }
        if kind == .klausur {
            title = title.replacingOccurrences(of: "Klausur", with: "", options: .caseInsensitive).trimmingCharacters(in: .whitespaces)
        }
        if title.isEmpty && kind != .klausur { title = kind == .uni ? "Uni" : "Termin" }

        return QuickEntry(kind: kind, title: title, subject: subject, date: day, start: start, end: end, location: location,
                          weekly: weekly, weekdays: weekdays.sorted(), until: weekly ? until : nil)
    }

    static func cleanLocation(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.lowercased().hasPrefix("hs") && !t.lowercased().hasPrefix("hs ") { t = "HS " + t.dropFirst(2) }
        if t.lowercased().hasPrefix("hörsaal") { t = "Hörsaal" + t.dropFirst(7) }
        if t.lowercased().hasPrefix("raum") { t = "Raum" + t.dropFirst(4) }
        return t.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    }
}

// MARK: - Templates from earlier entries

/// An earlier appointment worth repeating with one tap: same title, kind, place and time of day.
public struct PlannerTemplate: Hashable, Sendable, Identifiable {
    public var title: String
    public var kind: String
    public var location: String?
    public var start: Int?
    public var end: Int?
    public var subject: String?
    public var lastUsed: String
    public var uses: Int

    public var id: String { "\(kind)|\(title)|\(location ?? "")|\(start ?? -1)" }

    public init(title: String, kind: String, location: String?, start: Int?, end: Int?, subject: String?, lastUsed: String, uses: Int) {
        self.title = title
        self.kind = kind
        self.location = location
        self.start = start
        self.end = end
        self.subject = subject
        self.lastUsed = lastUsed
        self.uses = uses
    }

    /// Groups equal entries and keeps the most used and most recent ones.
    public static func collect(_ entries: [PlannerTemplate], limit: Int = 8) -> [PlannerTemplate] {
        var by: [String: PlannerTemplate] = [:]
        for e in entries {
            if var t = by[e.id] {
                t.uses += e.uses
                t.lastUsed = max(t.lastUsed, e.lastUsed)
                by[e.id] = t
            } else {
                by[e.id] = e
            }
        }
        return by.values.sorted { ($0.lastUsed, $0.uses) > ($1.lastUsed, $1.uses) }.prefix(limit).map { $0 }
    }
}
