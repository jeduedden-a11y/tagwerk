import Foundation
import SwiftUI
import TagwerkCore

/// The morning card on Heute: the expected rating, the levers that are left today and the strongest suspicions.
struct TodayOutlook {
    var prognosis: Prognosis
    /// Confirmed levers not done yet today (lag 0 first).
    var levers: [Lever]
    /// Expected value if the open same-day levers are used; nil without such levers.
    var withLevers: Double?
    /// Untested patterns that may help today, marked as Verdacht.
    var suspicions: [Suspicion]
}

enum HistoryPage: String, CaseIterable, Identifiable {
    case bilanz, labor
    var id: String { rawValue }
    var title: String { self == .bilanz ? "Bilanz" : "Labor" }
}

extension Store {
    /// Finished experiments with an unclear result wait for the decision to extend them.
    var laborBadge: Int {
        state.experiments.filter { e in
            e.status == "ausgewertet" && e.results.contains { $0.verdict == ExperimentVerdict.unklar.rawValue } && e.origin != "verlaengert"
        }.count
    }

    // MARK: Data for the analyses

    /// Days of the last year with what the suspicion search and the prognosis read. Lessons, university and exams
    /// are only known for the weeks in the WebUntis cache; older days leave them empty (nil), which the analyses skip.
    func insightDays() -> [InsightDay] {
        let key = "\(today)|\(state.lastSnapshotAt ?? "")|\(state.days.count)|\(state.runs.count)|\(state.food.count)|\(state.untis.lastFetch?.timeIntervalSince1970 ?? 0)|\(ratedDays.count)"
        if let cached = insightCache, cached.key == key { return cached.days }
        let first = DayKey.adding(-400, to: today)
        var kmByDay: [String: Double] = [:]
        for r in state.runs where r.date >= first { kmByDay[r.date, default: 0] += r.distanceKm }
        let cachedDays = Set(state.untis.periods.keys)
        var out: [InsightDay] = []
        for (date, d) in state.days where date >= first && date <= today {
            let food = state.food[date]
            let logged = (food?.entries.isEmpty == false) ? food : nil
            var school: Double?
            var uni: Bool?
            var exam: Int?
            if cachedDays.contains(date) {
                let entries = plannerEntries(on: date).filter { !$0.isAllDay }
                let lessons = entries.filter { $0.kind == .lesson && !$0.isOff }
                school = Double(lessons.reduce(0) { $0 + max(0, ($1.end ?? 0) - ($1.start ?? 0)) }) / 60
                uni = entries.contains { $0.kind == .uni && !$0.isOff }
                for k in 0...2 {
                    let day = DayKey.adding(k, to: date)
                    guard cachedDays.contains(day) || k == 0 else { continue }
                    if plannerEntries(on: day).contains(where: { $0.isExam && !$0.isOff }) {
                        exam = k
                        break
                    }
                }
            }
            out.append(InsightDay(date: date, rating: d.ratingValue, habits: d.habits, runKm: kmByDay[date] ?? 0,
                                  protein: logged?.totals.protein, kcal: logged?.totals.kcal, kcalMet: logged?.met,
                                  schoolHours: school, uni: uni, daysToExam: exam))
        }
        out.sort { $0.date < $1.date }
        insightCache = (key, out)
        return out
    }

    /// Today as the prognosis sees it in the morning.
    func insightToday() -> InsightDay {
        let entries = plannerEntries(on: today).filter { !$0.isAllDay }
        let known = state.untis.periods[today] != nil
        let lessons = entries.filter { $0.kind == .lesson && !$0.isOff }
        let hours = Double(lessons.reduce(0) { $0 + max(0, ($1.end ?? 0) - ($1.start ?? 0)) }) / 60
        var exam: Int?
        for k in 0...2 where plannerEntries(on: DayKey.adding(k, to: today)).contains(where: { $0.isExam && !$0.isOff }) {
            exam = k
            break
        }
        return InsightDay(date: today, rating: nil, habits: day(today).habits,
                          schoolHours: known ? hours : nil, uni: entries.contains { $0.kind == .uni && !$0.isOff }, daysToExam: exam)
    }

    var enabledInsightGroups: Set<String> { Set(state.settings.insightGroups) }

    func suspicions(limit: Int = 8) -> [Suspicion] {
        Insights.suspicions(days: insightDays(), habits: habits, groups: enabledInsightGroups, limit: limit)
    }

    // MARK: Levers and the morning prognosis

    var leverRegister: (active: [Lever], expired: [Lever], refuted: [(Experiment, FactorResult)]) {
        LeverRegister.levers(state.experiments, today: today)
    }

    /// Done today already? Habits and protein can be told; a manual lever counts as open.
    func leverDone(_ l: Lever, on key: String) -> Bool {
        if l.check.hasPrefix("habit:") { return day(key).habits[String(l.check.dropFirst(6))] == true }
        if l.check.hasPrefix("protein:") {
            let p = l.check.split(separator: ":").compactMap { Double($0) }
            guard let min = p.first else { return false }
            return foodDay(key).totals.protein >= min
        }
        return false
    }

    func todayOutlook() -> TodayOutlook? {
        let days = insightDays()
        guard let model = PrognosisModel.fit(days: days) else { return nil }
        let yesterday = day(DayKey.adding(-1, to: today)).ratingValue
        let p = model.predict(insightToday(), yesterday: yesterday)
        let open = leverRegister.active.filter { !leverDone($0, on: today) }
        let sameDay = open.filter { $0.lag == 0 }
        let with = sameDay.isEmpty ? nil : min(10, p.value + sameDay.reduce(0) { $0 + $1.effect })
        let leverKeys = Set(open.map(\.factorKey))
        let sus = Insights.suspicions(days: days, habits: habits, groups: enabledInsightGroups, limit: 12).filter { s in
            guard s.difference.diff > 0, s.template != nil, case .rating = s.outcome else { return false }
            return !leverKeys.contains(s.template?.factor.key ?? "")
        }
        return TodayOutlook(prognosis: p, levers: open.sorted { ($0.lag, -$0.effect) < ($1.lag, -$1.effect) }, withLevers: with,
                            suspicions: Array(sus.prefix(2)))
    }

    // MARK: Experiments

    func experimentData(_ key: String) -> ExperimentDayData? {
        let d = state.days[key]
        let food = state.food[key]
        let protein = (food?.entries.isEmpty == false) ? food?.totals.protein : nil
        guard d != nil || protein != nil else { return nil }
        return ExperimentDayData(rating: d?.ratingValue, habits: d?.habits ?? [:], protein: protein)
    }

    var sortedExperiments: [Experiment] { state.experiments.sorted { $0.start > $1.start } }

    /// Experiments whose plan covers the day and that are not cancelled.
    func experiments(on key: String) -> [Experiment] {
        state.experiments.filter { $0.contains(key) && $0.status != "abgebrochen" }.sorted { $0.start < $1.start }
    }

    /// The lots of a day: "Lauf vor 17 Uhr: Regel".
    func lots(on key: String) -> [(experiment: Experiment, factor: ExperimentFactor, rule: Bool)] {
        experiments(on: key).flatMap { e in e.factors.map { (experiment: e, factor: $0, rule: $0.isRuleDay(key)) } }
    }

    func saveExperiment(_ e: Experiment) {
        let ev = EventFactory.experimentSet(e)
        withAnimation(.smooth) {
            if let i = state.experiments.firstIndex(where: { $0.id == e.id }) {
                state.experiments[i] = e
            } else {
                state.experiments.append(e)
            }
        }
        state.experimentPending[e.id] = mark(ev)
        enqueue(ev)
    }

    @discardableResult
    func createExperiment(_ templates: [ExperimentTemplate], start: String, length: Int, origin: String) -> Experiment {
        let id = UUID().uuidString.lowercased()
        // A seed below 2^31 survives the trip through JavaScript unchanged.
        let seed = UInt64(UInt32.random(in: 1...UInt32(Int32.max)))
        let e = ExperimentPlan.make(title: ExperimentPlan.title(for: templates), templates: templates, start: start, length: length,
                                    today: today, id: id, seed: seed, origin: origin)
        saveExperiment(e)
        flash("Experiment angelegt: \(e.length) Tage ab \(DayKey.shortGerman(start))")
        scheduleNotifications()
        return e
    }

    func setKept(_ e: Experiment, factor key: String, day: String, value: Bool?) {
        var x = e
        guard let i = x.factors.firstIndex(where: { $0.key == key }) else { return }
        x.factors[i].kept[day] = value
        saveExperiment(x)
    }

    func extendExperiment(_ e: Experiment) {
        let x = ExperimentPlan.extend(e, by: 14, seed: UInt64(UInt32.random(in: 1...UInt32(Int32.max))))
        saveExperiment(x)
        flash("Um 14 Tage verlängert, bis \(DayKey.shortGerman(x.end))")
        scheduleNotifications()
    }

    func cancelExperiment(_ e: Experiment) {
        var x = e
        x.status = "abgebrochen"
        saveExperiment(x)
        scheduleNotifications()
    }

    /// Writes the result of every experiment whose ratings are complete; the decision rule does the rest.
    func finishCompletedExperiments() {
        for e in state.experiments where e.status != "ausgewertet" && e.status != "abgebrochen" {
            guard ExperimentEvaluation.isComplete(e, today: today, data: experimentData) else { continue }
            var x = e
            x.results = ExperimentEvaluation.results(ExperimentEvaluation.evaluate(e, data: experimentData))
            x.status = "ausgewertet"
            saveExperiment(x)
        }
    }

    /// Spread of the user's own ratings, for the "what 14 days can find" sentence.
    var ratingSpread: Double {
        let r = ratedDays.suffix(120).compactMap(\.ratingValue)
        return Stats.variance(r).map { $0.squareRoot() } ?? 1
    }

    /// The morning notifications of the next week: every lot of the day in one message.
    func lotNotes() -> [Notifier.LotNote] {
        (0..<7).compactMap { offset -> Notifier.LotNote? in
            let key = DayKey.adding(offset, to: today)
            let lots = self.lots(on: key)
            guard let first = lots.first, let n = first.experiment.dayNumber(key) else { return nil }
            let lines = lots.map { l in "\(l.factor.label): \(l.rule ? "Regeltag" : "Kontrolltag"), \(l.rule ? l.factor.rule : l.factor.control)." }
            return Notifier.LotNote(day: key, title: "Los des Tages · Tag \(n) von \(first.experiment.length)", body: lines.joined(separator: " "))
        }
    }

    // MARK: Snapshot merge

    func mergeLabor(_ snap: Snapshot, isPending: (PendingMark?) -> Bool) {
        if snap.features.contains("labor") {
            var merged: [Experiment] = []
            var seen = Set<String>()
            for e in snap.experiments {
                seen.insert(e.id)
                if let local = state.experiments.first(where: { $0.id == e.id }), isPending(state.experimentPending[e.id]) {
                    merged.append(local)
                } else {
                    merged.append(e)
                    state.experimentPending[e.id] = nil
                }
            }
            for e in state.experiments where !seen.contains(e.id) && isPending(state.experimentPending[e.id]) { merged.append(e) }
            for (id, m) in state.experimentPending where !isPending(m) { state.experimentPending[id] = nil }
            state.experiments = merged
        }
        if snap.features.contains("gym") {
            var merged: [Workout] = []
            var seen = Set<String>()
            for w in snap.workouts {
                seen.insert(w.id)
                if let m = state.deletedWorkouts[w.id] {
                    if isPending(m) { continue }
                    state.deletedWorkouts[w.id] = nil
                }
                if let local = state.workouts.first(where: { $0.id == w.id }), isPending(state.workoutPending[w.id]) {
                    merged.append(local)
                } else {
                    merged.append(w)
                    state.workoutPending[w.id] = nil
                }
            }
            for w in state.workouts where !seen.contains(w.id) && isPending(state.workoutPending[w.id]) { merged.append(w) }
            for (id, m) in state.deletedWorkouts where !isPending(m) { state.deletedWorkouts[id] = nil }
            for (id, m) in state.workoutPending where !isPending(m) && !seen.contains(id) { state.workoutPending[id] = nil }
            // Older trainings the vault no longer sends (half a year) stay on the phone for the curves.
            let cutoff = snap.workouts.map(\.date).min() ?? today
            for w in state.workouts where !seen.contains(w.id) && w.date < cutoff && state.deletedWorkouts[w.id] == nil
                && !merged.contains(where: { $0.id == w.id }) {
                merged.append(w)
            }
            state.workouts = merged.sorted { ($0.date, $0.start ?? "") < ($1.date, $1.start ?? "") }
        }
        finishCompletedExperiments()
    }

    var laborAwaiting: Set<String> {
        var ids = Set<String>()
        for m in state.experimentPending.values { ids.insert(m.eventId) }
        for m in state.workoutPending.values { ids.insert(m.eventId) }
        for m in state.deletedWorkouts.values { ids.insert(m.eventId) }
        return ids
    }
}
