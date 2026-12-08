import AppIntents
import Foundation
import TagwerkCore

extension Store {
    /// The running app's store, for Siri and Kurzbefehle; set once at launch.
    static weak var current: Store?
}

// MARK: - Intents

/// "Gewicht eintragen": opens Fitness > Gewicht with the sheet for today.
struct LogWeightIntent: AppIntent {
    static let title: LocalizedStringResource = "Gewicht eintragen"
    static let description = IntentDescription("Öffnet Tagwerk mit dem Blatt für das heutige Gewicht.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationRouter.shared.open(.weight)
        return .result()
    }
}

/// "Lauf starten": opens the recorder and starts at once when Tagwerk may already use the location.
struct StartRunIntent: AppIntent {
    static let title: LocalizedStringResource = "Lauf starten"
    static let description = IntentDescription("Öffnet die Laufaufzeichnung und startet sie, wenn Tagwerk den Standort schon nutzen darf.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationRouter.shared.open(.run)
        return .result()
    }
}

/// "Was kommt als Nächstes?": answers from the planner without opening the app.
struct NextUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Was kommt als Nächstes?"
    static let description = IntentDescription("Sagt, was im Planer gerade ist, was danach kommt und wann die nächste Klausur ist.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let store = Store.current else {
            return .result(dialog: "Öffne Tagwerk einmal, dann kann ich im Planer nachsehen.")
        }
        let answer = NextUp.answer(store)
        return .result(dialog: "\(answer)")
    }
}

/// The phrases Siri knows without any setup; the same three appear in the Kurzbefehle app and in Spotlight.
struct TagwerkShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogWeightIntent(),
                    phrases: ["\(.applicationName) Gewicht eintragen", "Gewicht in \(.applicationName) eintragen", "Trag mein Gewicht in \(.applicationName) ein"],
                    shortTitle: "Gewicht eintragen", systemImageName: "scalemass.fill")
        AppShortcut(intent: StartRunIntent(),
                    phrases: ["\(.applicationName) Lauf starten", "Lauf in \(.applicationName) starten", "Starte einen Lauf mit \(.applicationName)"],
                    shortTitle: "Lauf starten", systemImageName: "figure.run")
        AppShortcut(intent: NextUpIntent(),
                    phrases: ["\(.applicationName) was kommt als Nächstes", "Was kommt als Nächstes in \(.applicationName)", "Was steht als Nächstes in \(.applicationName) an"],
                    shortTitle: "Als Nächstes", systemImageName: "calendar.badge.clock")
    }
}

// MARK: - Spoken answer

/// The planner in two or three spoken sentences, built like the Jetzt card on the Planer tab.
@MainActor
enum NextUp {
    /// "Gerade frei bis 09:40, dann Deutsch in A105. Physik entfällt. Nächste Klausur: Chemie am Donnerstag."
    static func answer(_ store: Store, at date: Date = Date()) -> String {
        let today = store.today
        let now = PlannerNowCard.minutes(date)
        let moment = PlannerMoment.make(store.plannerEntries(on: today), now: now)
        var parts: [String] = []
        switch moment.phase {
        case .current:
            if let c = moment.current {
                let end = PlannerMoment.end(c)
                parts.append("Gerade \(c.title)\(PlannerNowCard.whereText(c)) bis \(Planner.clock(end)), noch \(PlannerNowCard.duration(end - now)).")
                if let next = moment.upcoming.first, let s = next.start {
                    parts.append("Danach um \(Planner.clock(s)) \(next.title)\(PlannerNowCard.whereText(next)).")
                } else {
                    parts.append("Danach ist für heute Schluss.")
                }
            }
        case .free:
            if let next = moment.upcoming.first, let s = next.start {
                parts.append("Gerade frei bis \(Planner.clock(s)), dann \(next.title)\(PlannerNowCard.whereText(next)).")
            }
            if let cause = moment.cause {
                parts.append(PlannerNowCard.offText(cause) + ".")
            }
        case .done, .empty:
            parts.append(moment.phase == .done ? "Für heute ist nichts mehr im Plan." : "Heute steht nichts im Plan.")
            if let later = nextDay(store), let s = later.entry.start {
                parts.append("\(dayWord(later.day, today: today)) ab \(Planner.clock(s)): \(later.entry.title)\(PlannerNowCard.whereText(later.entry)).")
            }
        }
        var mentioned = Set<String>()
        if let c = moment.current { mentioned.insert(c.id) }
        if let n = moment.upcoming.first { mentioned.insert(n.id) }
        let exam = store.upcomingExams(days: 7).first { e in
            !mentioned.contains(e.id) && (e.date > today || (e.start ?? 0) > now)
        }
        if let exam {
            let away = DayKey.distance(from: today, to: exam.date) ?? 0
            let when: String
            if away == 0 {
                when = "heute"
            } else if away == 1 {
                when = "morgen"
            } else {
                when = "am \(DayKey.weekdayName(exam.date))"
            }
            parts.append("Nächste Klausur: \(ExamNotes.subject(exam) ?? exam.title) \(when).")
        }
        return parts.joined(separator: " ")
    }

    /// The first entry of the next day with something on, within a week.
    private static func nextDay(_ store: Store) -> (day: String, entry: PlannerEntry)? {
        for i in 1...7 {
            let day = DayKey.adding(i, to: store.today)
            let first = store.plannerEntries(on: day).first { e in
                e.start != nil && !e.isOff && e.kind != .suggestion && e.kind != .holiday
            }
            if let first { return (day, first) }
        }
        return nil
    }

    /// "Morgen", "Übermorgen", "Am Montag".
    private static func dayWord(_ day: String, today: String) -> String {
        switch DayKey.distance(from: today, to: day) ?? 0 {
        case 1: return "Morgen"
        case 2: return "Übermorgen"
        default: return "Am \(DayKey.weekdayName(day))"
        }
    }
}
