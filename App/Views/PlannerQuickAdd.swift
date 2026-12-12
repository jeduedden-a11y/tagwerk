import SwiftUI
import TagwerkCore

extension Store {
    /// Earlier entries worth repeating: same title, kind, place and time of day; most recent first.
    var plannerTemplates: [PlannerTemplate] {
        let items = state.appointments.compactMap { a -> PlannerTemplate? in
            guard a.category != nil || a.mailbox == nil else { return nil }
            return PlannerTemplate(title: a.title, kind: a.category ?? "termin", location: a.location,
                                   start: Planner.minutes(a.startTime), end: Planner.minutes(a.endTime),
                                   subject: a.schoolSubject, lastUsed: a.recur?.until ?? a.date, uses: 1)
        }
        return PlannerTemplate.collect(items)
    }

    func draft(from t: PlannerTemplate, on key: String) -> PlannerDraft {
        var d = PlannerDraft()
        d.kind = PlannerDraft.Kind(rawValue: t.kind) ?? .termin
        d.title = t.kind == "klausur" ? "" : t.title
        d.subject = t.subject ?? ""
        d.location = t.location ?? ""
        let day = DayKey.date(key) ?? Date()
        let cal = Calendar.current
        d.date = day
        if let s = t.start {
            d.start = cal.date(bySettingHour: s / 60, minute: s % 60, second: 0, of: day) ?? day
            let e = t.end ?? s + 90
            d.end = cal.date(bySettingHour: min(23, e / 60), minute: e % 60, second: 0, of: day) ?? d.start.addingTimeInterval(5400)
        } else {
            d.allDay = true
        }
        d.until = day.addingTimeInterval(15 * 7 * 86_400)
        d.weekdays = [Planner.weekday(key)]
        return d
    }

    func draft(from q: QuickEntry) -> PlannerDraft {
        var d = PlannerDraft()
        d.kind = PlannerDraft.Kind(rawValue: q.kind.rawValue) ?? .termin
        d.title = q.title
        d.subject = q.subject ?? ""
        d.location = q.location ?? ""
        let day = DayKey.date(q.date) ?? Date()
        let cal = Calendar.current
        d.date = day
        if let s = q.start {
            d.start = cal.date(bySettingHour: s / 60, minute: s % 60, second: 0, of: day) ?? day
            let e = q.end ?? s + 60
            d.end = cal.date(bySettingHour: min(23, e / 60), minute: e % 60, second: 0, of: day) ?? d.start.addingTimeInterval(3600)
        } else {
            d.allDay = true
        }
        d.weekly = q.weekly
        d.weekdays = Set(q.weekdays.isEmpty ? [Planner.weekday(q.date)] : q.weekdays)
        d.until = q.until.flatMap { DayKey.date($0) } ?? day.addingTimeInterval(15 * 7 * 86_400)
        return d
    }
}

/// One sentence instead of a form: what was understood is shown at once, the editor opens with it to check.
struct QuickAddSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let day: String
    var onDraft: (PlannerDraft) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let q = QuickAdd.parse(text, today: store.today, reference: day)
        NavigationStack {
            Form {
                Section {
                    TextField("Analysis I Mo 10:15–11:45 Hörsaal 1 wöchentlich", text: $text, axis: .vertical)
                        .focused($focused)
                        .submitLabel(.done)
                } footer: {
                    Text("Zum Beispiel „Klausur Chemie Do 9:40“, „Zahnarzt morgen 15 Uhr“ oder „SV-Sitzung 14.1. 13:30–15:00 Raum A112“.")
                }
                if let q, !text.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section("Erkannt") {
                        LabeledContent("Art", value: q.kind == .uni ? "Uni" : q.kind == .klausur ? "Klausur" : "Termin")
                        if let subject = q.subject { LabeledContent("Fach", value: subject) }
                        if !q.title.isEmpty { LabeledContent("Titel", value: q.title) }
                        LabeledContent("Tag", value: DayKey.longGerman(q.date))
                        LabeledContent("Zeit", value: q.start.map { s in "\(Planner.clock(s))–\(Planner.clock(q.end ?? s + 60))" } ?? "ganztägig")
                        if let loc = q.location { LabeledContent("Ort", value: loc) }
                        if q.weekly {
                            LabeledContent("Wiederholung", value: repetition(q))
                        }
                    }
                }
            }
            .navigationTitle("Schnell eingeben")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Weiter") {
                        if let q { onDraft(store.draft(from: q)) }
                    }
                    .disabled(q == nil || text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }

    /// "jede Woche Mi, Fr bis 13.2."
    private func repetition(_ q: QuickEntry) -> String {
        let names = q.weekdays.map { wd -> String in
            let day = Planner.adding(wd - Planner.weekday(q.date), to: q.date)
            return DayKey.weekdayShortName(day)
        }
        var text = "jede Woche " + names.joined(separator: ", ")
        if let until = q.until { text += " bis " + DayKey.shortGerman(until) }
        return text
    }
}

enum PlannerTemplateText {
    /// "Analysis I · 10:15"
    static func title(_ t: PlannerTemplate) -> String {
        guard let s = t.start else { return t.title }
        return "\(t.title) · \(Planner.clock(s))"
    }

    static func symbol(_ t: PlannerTemplate) -> String {
        switch t.kind {
        case "uni": return "graduationcap"
        case "klausur": return "pencil.and.list.clipboard"
        default: return "calendar"
        }
    }
}
