import Foundation
import SwiftUI
import TagwerkCore

extension Store {
    // MARK: Windows

    /// Free windows of a day from WebUntis and the planner; empty while the day's timetable is unknown.
    func freeWindows(on key: String) -> [FreeWindow] {
        guard state.untis.periods[key] != nil else { return [] }
        let slots: [BusySlot] = plannerEntries(on: key).compactMap { e in
            guard let s = e.start, e.kind != .suggestion, e.kind != .holiday else { return nil }
            let end = max(e.end ?? s + 45, s + 5)
            let place = e.period?.room ?? e.appointment?.location
            return BusySlot(start: s, end: end, title: e.period?.subjectLong ?? e.title, location: place, active: !e.isOff)
        }
        return FreeTime.windows(date: key, slots: slots, minMinutes: state.settings.sprintMinMinutes,
                                afterSchoolUntil: state.settings.sprintAfterSchool ? 18 * 60 : nil)
    }

    private var nowMinutes: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// The window we are in right now, if any.
    var currentWindow: FreeWindow? {
        let m = nowMinutes
        return freeWindows(on: today).first { $0.start <= m && m < $0.end }
    }

    /// Windows of today and tomorrow that have not started yet, for the notifications.
    var upcomingWindows: [FreeWindow] {
        guard state.settings.sprintEnabled else { return [] }
        let m = nowMinutes
        let todays = freeWindows(on: today).filter { $0.start > m }
        return todays + freeWindows(on: DayKey.adding(1, to: today))
    }

    /// Three tasks for the window: important and not urgent first.
    func sprintCandidates() -> [SprintSuggestions.Candidate] {
        let open = openTasks.map { SprintSuggestions.Candidate(id: $0.id, title: $0.title, due: $0.date, wichtig: $0.wichtig) }
        return SprintSuggestions.pick(open, today: today)
    }

    // MARK: Running a sprint

    func startSprint(_ window: FreeWindow, taskId: String?, title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        state.activeSprint = ActiveSprint(window: window, taskId: taskId, taskTitle: t)
        sprintActivity.start(window: window, task: t)
        scheduleSave()
        scheduleNotifications()
    }

    /// "Jetzt starten" from the app or the turning-point notification.
    func beginSprintWork() {
        guard var s = state.activeSprint, s.startedAt == nil else { return }
        let now = Date()
        s.startedAt = now
        state.activeSprint = s
        UserDefaults.standard.set(now, forKey: SprintSignal.startedKey(s.windowId))
        Task { await StartSprintIntent(windowId: s.windowId).performUpdate() }
        scheduleSave()
        scheduleNotifications()
    }

    func declineSprint() {
        guard var s = state.activeSprint else { return }
        s.declined = true
        state.activeSprint = s
        record(s, outcome: .abgelehnt)
        sprintActivity.end(windowId: s.windowId)
        state.activeSprint = nil
        scheduleSave()
        scheduleNotifications()
    }

    /// "Diese Lücke auslassen" in the sheet, before a task was chosen.
    func skipWindow(_ w: FreeWindow) {
        guard !state.sprintLog.contains(where: { $0.id == w.id }) else { return }
        state.sprintLog.append(SprintRecord(id: w.id, date: w.date, start: w.start, end: w.end, reason: w.reason, taskTitle: nil, outcome: .abgelehnt))
        scheduleSave()
    }

    /// When the app comes forward: take over a start from the Lock Screen, close finished windows, count missed ones.
    func refreshSprint() {
        let now = Date()
        if var s = state.activeSprint {
            if s.startedAt == nil, let started = SprintSignal.started(s.windowId) { s.startedAt = started }
            state.activeSprint = s
            if let day = DayKey.date(s.date), day.addingTimeInterval(Double(s.end * 60)) <= now {
                record(s, outcome: s.startedAt != nil ? .genutzt : s.declined ? .abgelehnt : .verstrichen)
                sprintActivity.end(windowId: s.windowId, startedAt: s.startedAt)
                UserDefaults.standard.removeObject(forKey: SprintSignal.startedKey(s.windowId))
                state.activeSprint = nil
            }
        }
        sprintActivity.endFinished(now: now)
        // Windows that came and went without being opened count as let pass.
        if state.settings.sprintEnabled {
            let m = nowMinutes
            for key in [DayKey.adding(-1, to: today), today] {
                for w in freeWindows(on: key) where (key < today || w.end <= m) && w.date >= (state.settings.sprintSince ?? "") {
                    guard !state.sprintLog.contains(where: { $0.id == w.id }), state.activeSprint?.windowId != w.id else { continue }
                    state.sprintLog.append(SprintRecord(id: w.id, date: w.date, start: w.start, end: w.end, reason: w.reason, taskTitle: nil, outcome: .verstrichen))
                }
            }
        }
        if state.settings.sprintEnabled, SprintTrial.shouldSwitchOff(state.sprintLog.map(\.outcome)) {
            state.settings.sprintEnabled = false
            flash("Freistunden-Sprint aus: weniger als 3 von 10 Lücken genutzt")
        }
        scheduleSave()
    }

    private func record(_ s: ActiveSprint, outcome: SprintOutcome) {
        guard !state.sprintLog.contains(where: { $0.id == s.windowId }) else { return }
        state.sprintLog.append(SprintRecord(id: s.windowId, date: s.date, start: s.start, end: s.end, reason: s.reason, taskTitle: s.taskTitle, outcome: outcome))
    }

    var sprintTrial: [SprintOutcome] { Array(state.sprintLog.map(\.outcome).prefix(SprintTrial.length)) }
}

extension StartSprintIntent {
    /// The same update as the Lock Screen button, from inside the app.
    func performUpdate() async {
        _ = try? await perform()
    }
}
