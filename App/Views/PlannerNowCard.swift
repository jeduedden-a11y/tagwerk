import SwiftUI
import TagwerkCore

/// What the day looks like at one moment: the entry that is on, or the free time until the next one.
struct PlannerMoment {
    enum Phase { case current, free, done, empty }

    var phase: Phase
    /// The lesson or appointment that is on right now.
    var current: PlannerEntry?
    /// A lesson that would be on now but is off (cancelled, absent, replaced): the reason for free time.
    var cause: PlannerEntry?
    /// What still comes today, in order.
    var upcoming: [PlannerEntry]
    /// Minutes since midnight where the current or free stretch began and ends.
    var from: Int?
    var until: Int?

    static func end(_ e: PlannerEntry) -> Int { e.end ?? ((e.start ?? 0) + 60) }

    static func make(_ entries: [PlannerEntry], now: Int) -> PlannerMoment {
        let timed = entries.filter { $0.start != nil && $0.kind != .suggestion && $0.kind != .holiday }
        let active = timed.filter { !$0.isOff }
        let upcoming = active.filter { ($0.start ?? 0) > now }
        let cause = timed.first { $0.isOff && ($0.start ?? 0) <= now && now < end($0) }
        if let current = active.last(where: { ($0.start ?? 0) <= now && now < end($0) }) {
            return PlannerMoment(phase: .current, current: current, cause: nil, upcoming: upcoming,
                                 from: current.start, until: end(current))
        }
        guard !active.isEmpty else {
            return PlannerMoment(phase: .empty, current: nil, cause: cause, upcoming: [], from: nil, until: nil)
        }
        guard let next = upcoming.first, let nextStart = next.start else {
            return PlannerMoment(phase: .done, current: nil, cause: nil, upcoming: [], from: nil, until: nil)
        }
        let previousEnd = active.map(end).filter { $0 <= now }.max()
        return PlannerMoment(phase: .free, current: nil, cause: cause, upcoming: upcoming,
                             from: previousEnd ?? cause?.start, until: nextStart)
    }

    /// Share of the current or free stretch that has passed.
    func passed(now: Int) -> Double? {
        guard let from, let until, until > from else { return nil }
        return min(1, max(0, Double(now - from) / Double(until - from)))
    }
}

/// Today, above the timetable: what is on now, what comes next and where, and the next exam.
/// Rows open the entry like a tap in the timeline.
struct PlannerNowCard: View {
    @Environment(Store.self) private var store
    let entries: [PlannerEntry]
    let onSelect: (PlannerEntry) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = 46

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = Self.minutes(context.date)
            let moment = PlannerMoment.make(entries, now: now)
            let exam = nextExam(now: now, excluding: shownIDs(moment))
            let later: (day: String, entry: PlannerEntry)? = moment.phase == .done || moment.phase == .empty ? nextSchoolDay() : nil
            if moment.phase != .empty || exam != nil || later != nil {
                VStack(alignment: .leading, spacing: 10) {
                    CardHeader(title(moment), systemImage: moment.phase == .current ? "clock.fill" : "clock",
                               insight: sentence(moment, now: now, later: later)) {
                        if let cause = moment.cause {
                            Text(Self.offText(cause))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.offTrack)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.offTrack.opacity(0.15), in: .capsule)
                        }
                    }
                    if let passed = moment.passed(now: now) {
                        ProgressView(value: passed)
                            .tint(Color.accentColor)
                            .accessibilityLabel(progressLabel(moment))
                            .accessibilityValue("\(Int((passed * 100).rounded())) Prozent")
                    }
                    let rows = Array(moment.upcoming.prefix(2))
                    if !rows.isEmpty || exam != nil {
                        VStack(spacing: 0) {
                            ForEach(rows) { e in
                                if e.id != rows.first?.id { Divider().opacity(0.4) }
                                row(e, time: e.start.map(Planner.clock) ?? "",
                                    detail: Self.detail(e),
                                    trailing: e.id == rows.first?.id ? Self.countdown(from: now, to: e.start) : nil,
                                    trailingTint: Color.accentColor)
                            }
                            if let exam {
                                if !rows.isEmpty { Divider().opacity(0.4) }
                                row(exam, time: PlannerStyle.weekdayShort[Planner.weekday(exam.date) - 1] + ".",
                                    detail: Self.examDetail(exam),
                                    trailing: PlannerStyle.countdown(to: exam.date, today: store.today),
                                    trailingTint: PlannerStyle.color(exam))
                            }
                        }
                    }
                }
                .card()
            }
        }
    }

    // MARK: Text

    private func progressLabel(_ m: PlannerMoment) -> String {
        m.phase == .current ? "Verstrichen" : "Freie Zeit verstrichen"
    }

    private func title(_ m: PlannerMoment) -> String {
        switch m.phase {
        case .current: return "Jetzt: \(m.current?.title ?? "")"
        case .free: return "Jetzt frei"
        case .done: return "Für heute fertig"
        case .empty: return "Heute frei"
        }
    }

    private func sentence(_ m: PlannerMoment, now: Int, later: (day: String, entry: PlannerEntry)?) -> String {
        var parts: [String] = []
        switch m.phase {
        case .current:
            if let c = m.current {
                let left = PlannerMoment.end(c) - now
                parts.append("Bis \(Planner.clock(PlannerMoment.end(c)))\(Self.whereText(c)), noch \(Self.duration(left)).")
                if let next = m.upcoming.first, let s = next.start {
                    parts.append(s - PlannerMoment.end(c) > 0
                                 ? "Danach Pause, um \(Planner.clock(s)) \(next.title)\(Self.whereText(next))."
                                 : "Danach \(next.title)\(Self.whereText(next)).")
                } else {
                    parts.append("Danach ist für heute Schluss.")
                }
            }
        case .free:
            if let next = m.upcoming.first, let s = next.start {
                parts.append("Bis \(Planner.clock(s)), dann \(next.title)\(Self.whereText(next)).")
            }
            if let info = m.cause?.info, !info.isEmpty {
                parts.append(info.hasSuffix(".") ? info : info + ".")
            }
        case .done, .empty:
            if let later, let s = later.entry.start {
                parts.append("\(dayWord(later.day)) ab \(Planner.clock(s)): \(later.entry.title)\(Self.whereText(later.entry)).")
            } else if m.phase == .empty {
                parts.append("Heute steht nichts im Stundenplan.")
            }
        }
        return parts.joined(separator: " ")
    }

    /// "Morgen", "Übermorgen", "Am Montag".
    private func dayWord(_ day: String) -> String {
        switch DayKey.distance(from: store.today, to: day) ?? 0 {
        case 1: return "Morgen"
        case 2: return "Übermorgen"
        default: return "Am \(DayKey.weekdayName(day))"
        }
    }

    static func offText(_ e: PlannerEntry) -> String {
        switch e.mark {
        case .cancelledBySchool, .cancelledByMe: return "\(e.title) entfällt"
        case .absent(let reason): return "\(e.title): \(reason)"
        case .uni(let name): return "Statt \(e.title): \(name)"
        default: return e.title
        }
    }

    static func place(_ e: PlannerEntry) -> String? {
        if let room = e.period?.room, !room.isEmpty { return room }
        if let location = e.appointment?.location, !location.isEmpty { return location }
        return nil
    }

    static func whereText(_ e: PlannerEntry) -> String {
        guard let place = place(e) else { return "" }
        return " in \(place)"
    }

    /// "bis 11:10 · Wei · A105"
    static func detail(_ e: PlannerEntry) -> String {
        var parts: [String] = []
        if let start = e.start, PlannerMoment.end(e) > start { parts.append("bis \(Planner.clock(PlannerMoment.end(e)))") }
        if let d = e.detail, !d.isEmpty { parts.append(d) }
        return parts.joined(separator: " · ")
    }

    /// "Do., 10. Dezember · 13:45 · N104"
    static func examDetail(_ e: PlannerEntry) -> String {
        var parts: [String] = [Format.dayTitle(e.date)]
        if let start = e.start { parts.append(Planner.clock(start)) }
        if let place = place(e) { parts.append(place) }
        return parts.joined(separator: " · ")
    }

    /// "28 Minuten", "1 Stunde 5 Minuten".
    static func duration(_ minutes: Int) -> String {
        let m = max(0, minutes)
        if m < 60 { return m == 1 ? "1 Minute" : "\(m) Minuten" }
        let h = m / 60
        let rest = m % 60
        let hours = h == 1 ? "1 Stunde" : "\(h) Stunden"
        return rest == 0 ? hours : "\(hours) \(rest) Min."
    }

    /// "in 28 Min." for what starts within the next one and a half hours.
    static func countdown(from now: Int, to start: Int?) -> String? {
        guard let start, start > now, start - now <= 90 else { return nil }
        return "in \(start - now) Min."
    }

    static func minutes(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    // MARK: Data

    private func shownIDs(_ m: PlannerMoment) -> Set<String> {
        var ids = Set(m.upcoming.prefix(2).map(\.id))
        if let c = m.current { ids.insert(c.id) }
        return ids
    }

    private func nextExam(now: Int, excluding ids: Set<String>) -> PlannerEntry? {
        store.upcomingExams(days: 28).first { e in
            guard !ids.contains(e.id) else { return false }
            return e.date > store.today || (e.start ?? 0) > now
        }
    }

    /// The next day with something on, for the evening and free days.
    private func nextSchoolDay() -> (day: String, entry: PlannerEntry)? {
        for i in 1...7 {
            let day = DayKey.adding(i, to: store.today)
            let first = store.plannerEntries(on: day).first { e in
                e.start != nil && !e.isOff && e.kind != .suggestion && e.kind != .holiday
            }
            if let first { return (day, first) }
        }
        return nil
    }

    // MARK: Row

    private func row(_ e: PlannerEntry, time: String, detail: String, trailing: String?, trailingTint: Color) -> some View {
        Button {
            onSelect(e)
        } label: {
            HStack(spacing: 10) {
                Text(time)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: timeWidth, alignment: .leading)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(PlannerStyle.color(e))
                    .frame(width: 4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(e.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
                if let trailing {
                    Text(trailing)
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(trailingTint)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet den Eintrag.")
    }
}

/// Lernzeit vor Klausuren: on the days before an exam the first free hour after school, to put into the planner
/// as a study block, with the notes from the vault that fit the exam.
struct PlannerStudyCard: View {
    @Environment(Store.self) private var store
    let day: String
    let entries: [PlannerEntry]
    @State private var note: WikiNote?

    struct Plan {
        let exam: PlannerEntry
        let subject: String
        let slot: ClosedRange<Int>
        let notes: [WikiNote]
    }

    var body: some View {
        if let plan = plan() {
            VStack(alignment: .leading, spacing: 10) {
                CardHeader("Lernzeit", systemImage: "book.fill", insight: sentence(plan)) {
                    Button("Eintragen") { add(plan) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .accessibilityHint("Trägt den Lernblock in den Planer ein.")
                }
                if !plan.notes.isEmpty {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(plan.notes) { n in
                            Button {
                                note = n
                            } label: {
                                Label(n.title, systemImage: "doc.text")
                                    .font(.footnote.weight(.semibold))
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.accentColor.opacity(0.14), in: .capsule)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityHint("Öffnet die Notiz.")
                        }
                    }
                }
            }
            .card()
            .task { store.wiki.loadIfNeeded() }
            .sheet(item: $note) { n in
                NoteSheet(path: n.path)
                    .environment(store)
            }
        }
    }

    /// "Klausur Chemie am Donnerstag. Von 14:00 bis 15:00 ist Zeit für eine Stunde Lernen, dazu passen diese Notizen:"
    private func sentence(_ plan: Plan) -> String {
        let away = DayKey.distance(from: day, to: plan.exam.date) ?? 0
        let when = away <= 6 ? DayKey.weekdayName(plan.exam.date) : Format.dayTitle(plan.exam.date)
        let time = "Von \(Planner.clock(plan.slot.lowerBound)) bis \(Planner.clock(plan.slot.upperBound))"
        return "\(plan.exam.title) am \(when). \(time) ist Zeit für eine Stunde Lernen" + (plan.notes.isEmpty ? "." : ", dazu passen diese Notizen:")
    }

    private func plan() -> Plan? {
        guard day >= store.today else { return nil }
        let exam = store.upcomingExams(days: 14).first { e in
            guard let d = DayKey.distance(from: day, to: e.date) else { return false }
            return d >= 1 && d <= 7
        }
        guard let exam, let subject = ExamNotes.subject(exam) else { return nil }
        let key = WikiText.fold(subject)
        let planned = entries.contains { e in
            let title = WikiText.fold(e.title)
            return e.kind == .appointment && title.contains("lernen") && title.contains(key)
        }
        guard !planned else { return nil }
        let notBefore: Int? = day == store.today ? PlannerNowCard.minutes(Date()) : nil
        guard let slot = StudySlots.free(on: day, entries: entries, notBefore: notBefore) else { return nil }
        let notes = ExamNotes.upcoming([exam], wiki: store.wiki, limit: 1).first?.notes ?? []
        return Plan(exam: exam, subject: subject, slot: slot, notes: notes)
    }

    private func add(_ plan: Plan) {
        guard let date = DayKey.date(day) else { return }
        let cal = Calendar.current
        var d = PlannerDraft()
        d.kind = .termin
        d.title = "Lernen: \(plan.subject)"
        d.subject = plan.subject
        d.date = date
        d.start = cal.date(bySettingHour: plan.slot.lowerBound / 60, minute: plan.slot.lowerBound % 60, second: 0, of: date) ?? date
        d.end = cal.date(bySettingHour: plan.slot.upperBound / 60, minute: plan.slot.upperBound % 60, second: 0, of: date) ?? date
        var text = "Für \(plan.exam.title) am \(Format.dayTitle(plan.exam.date))."
        if !plan.notes.isEmpty { text += "\nNotizen: " + plan.notes.map { "[[\($0.title)]]" }.joined(separator: ", ") }
        d.notes = text
        Task { await store.addPlannerEntry(d) }
    }
}
