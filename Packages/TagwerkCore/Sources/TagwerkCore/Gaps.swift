import Foundation

/// A stretch of free time inside the school day: a free period, a cancelled lesson, the afternoon.
public struct FreeWindow: Hashable, Sendable, Identifiable {
    public var date: String
    /// Minutes since midnight.
    public var start: Int
    public var end: Int
    /// "Entfall Mathematik", "Freistunde", "Nach Schulschluss"
    public var reason: String
    /// What comes after the window: "Geschichte, A112".
    public var next: String?

    public init(date: String, start: Int, end: Int, reason: String, next: String?) {
        self.date = date
        self.start = start
        self.end = end
        self.reason = reason
        self.next = next
    }

    public var id: String { "\(date).\(start)" }
    public var minutes: Int { end - start }

    /// The turning point after the first third: whoever has not started by then lets the window go.
    public var turnPoint: Int { start + max(5, minutes / 3) }
}

/// One planner entry reduced to what the search needs.
public struct BusySlot: Hashable, Sendable {
    public var start: Int
    public var end: Int
    public var title: String
    public var location: String?
    /// Takes place for the user; false for cancelled or skipped lessons.
    public var active: Bool

    public init(start: Int, end: Int, title: String, location: String?, active: Bool) {
        self.start = start
        self.end = end
        self.title = title
        self.location = location
        self.active = active
    }
}

public enum FreeTime {
    /// Windows of at least `minMinutes` between the first and the last thing that takes place;
    /// with `afterSchoolUntil` also the time from the last lesson to that minute of the day.
    public static func windows(date: String, slots: [BusySlot], minMinutes: Int, afterSchoolUntil: Int? = nil) -> [FreeWindow] {
        let active = slots.filter { $0.active && $0.end > $0.start }.sorted { ($0.start, $0.end) < ($1.start, $1.end) }
        guard !active.isEmpty else { return [] }
        // Merge overlapping busy time.
        var merged: [(start: Int, end: Int, slot: BusySlot)] = []
        for s in active {
            if let last = merged.last, s.start <= last.end {
                merged[merged.count - 1].end = max(last.end, s.end)
            } else {
                merged.append((s.start, s.end, s))
            }
        }
        var out: [FreeWindow] = []
        for i in merged.indices.dropFirst() {
            let gapStart = merged[i - 1].end
            let gapEnd = merged[i].start
            guard gapEnd - gapStart >= minMinutes else { continue }
            let cancelled = slots.filter { !$0.active && $0.start < gapEnd && $0.end > gapStart }.map(\.title)
            let reason = cancelled.first.map { "Entfall \($0)" } ?? "Freistunde"
            out.append(FreeWindow(date: date, start: gapStart, end: gapEnd, reason: reason, next: describe(merged[i].slot)))
        }
        if let until = afterSchoolUntil, let last = merged.last, until - last.end >= minMinutes {
            out.append(FreeWindow(date: date, start: last.end, end: until, reason: "Nach Schulschluss", next: nil))
        }
        return out
    }

    static func describe(_ s: BusySlot) -> String {
        if let loc = s.location, !loc.isEmpty { return "\(s.title), \(loc)" }
        return s.title
    }
}

/// How a window ended, for the trial run: used, deliberately skipped, or let pass.
public enum SprintOutcome: String, Codable, Sendable, CaseIterable {
    case genutzt, abgelehnt, verstrichen

    public var symbol: String {
        switch self {
        case .genutzt: return "✓"
        case .abgelehnt: return "–"
        case .verstrichen: return "×"
        }
    }
}

public enum SprintTrial {
    public static let length = 10
    public static let minimumUsed = 3

    /// After ten windows with fewer than three used, the sprint switches itself off.
    public static func shouldSwitchOff(_ outcomes: [SprintOutcome]) -> Bool {
        let first = outcomes.prefix(length)
        return first.count >= length && first.filter { $0 == .genutzt }.count < minimumUsed
    }

    /// Once three are used, the trial is passed whatever comes.
    public static func isPassed(_ outcomes: [SprintOutcome]) -> Bool {
        outcomes.prefix(length).filter { $0 == .genutzt }.count >= minimumUsed
    }
}

/// Picks three tasks that fit a window: important and not urgent first (the work that never gets a slot), then the rest.
public enum SprintSuggestions {
    public struct Candidate: Hashable, Sendable {
        public var id: String
        public var title: String
        public var due: String?
        public var wichtig: Bool

        public init(id: String, title: String, due: String?, wichtig: Bool) {
            self.id = id
            self.title = title
            self.due = due
            self.wichtig = wichtig
        }
    }

    public static func pick(_ tasks: [Candidate], today: String, count: Int = 3) -> [Candidate] {
        func rank(_ t: Candidate) -> Int {
            switch Quadrant.of(date: t.due, wichtig: t.wichtig, completed: false, today: today) {
            case .important: return 0
            case .urgentImportant: return 1
            case .backlog: return t.wichtig ? 0 : 3
            case .urgent: return 2
            case .neither: return 4
            case .done: return 9
            }
        }
        return tasks.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            if ra != rb { return ra < rb }
            return (a.due ?? "9999") < (b.due ?? "9999")
        }.prefix(count).map { $0 }
    }
}
