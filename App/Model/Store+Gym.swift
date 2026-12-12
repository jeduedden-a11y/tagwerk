import Foundation
import SwiftUI
import TagwerkCore

/// A lead lift with its strength curve.
struct LeadCurve: Identifiable {
    var exercise: Exercise
    var points: [(date: String, e1rm: Double)]
    /// Percent per week over the last eight weeks.
    var trend: Double?
    var id: String { exercise.id }
}

extension Store {
    // MARK: Library

    var allExercises: [Exercise] { state.customExercises + ExerciseLibrary.all }

    func exercise(_ id: String) -> Exercise? { ExerciseLibrary.find(id, custom: state.customExercises) }

    func addCustomExercise(name: String, equipment: Equipment, primary: [Muscle], secondary: [Muscle]) -> Exercise {
        let slug = name.lowercased().folding(options: .diacriticInsensitive, locale: germanLocale)
            .map { $0.isLetter || $0.isNumber ? $0 : "-" }.reduce("") { $0 + String($1) }
        let e = Exercise(id: "eigene-\(slug.prefix(40))-\(UUID().uuidString.prefix(4).lowercased())", name: name, equipment: equipment,
                         primary: primary, secondary: secondary)
        state.customExercises.append(e)
        scheduleSave()
        return e
    }

    // MARK: Trainings

    var sortedWorkouts: [Workout] { state.workouts.sorted { ($0.date, $0.start ?? "") > ($1.date, $1.start ?? "") } }

    func workouts(on key: String) -> [Workout] { state.workouts.filter { $0.date == key } }

    /// The lead lift for the next training: the one from the rotation trained longest ago.
    var nextLead: String? { StrengthStats.nextLead(state.workouts, leads: state.settings.gymLeads) }

    func newWorkout(on key: String) -> Workout {
        let now = Date()
        let start = key == today ? Format.clock(now) : nil
        return Workout(workoutId: UUID().uuidString.lowercased(), date: key, start: start, lead: nextLead)
    }

    func saveWorkout(_ w: Workout) {
        var x = w
        x.exercises = x.exercises.filter { !$0.sets.isEmpty }
        let e = EventFactory.workoutSet(x)
        withAnimation(.smooth) {
            if let i = state.workouts.firstIndex(where: { $0.id == x.id }) {
                state.workouts[i] = x
            } else {
                state.workouts.append(x)
            }
            state.workouts.sort { ($0.date, $0.start ?? "") < ($1.date, $1.start ?? "") }
        }
        state.workoutPending[x.id] = mark(e)
        enqueue(e)
        if x.workingSets > 0 { setAutoHabit("gym", true, on: x.date) }
        flash(x.workingSets == 1 ? "Training gespeichert: 1 Satz" : "Training gespeichert: \(x.workingSets) Sätze")
    }

    func deleteWorkout(_ w: Workout) {
        let e = EventFactory.workoutSet(w, deleted: true)
        withAnimation(.smooth) { state.workouts.removeAll { $0.id == w.id } }
        state.workoutPending[w.id] = nil
        state.deletedWorkouts[w.id] = mark(e)
        enqueue(e)
        if workouts(on: w.date).isEmpty, day(w.date).autoHabits.contains("gym") { setAutoHabit("gym", false, on: w.date) }
        flash("Training gelöscht")
    }

    // MARK: Analysis

    func leadCurves() -> [LeadCurve] {
        state.settings.gymLeads.compactMap { id in
            guard let ex = exercise(id) else { return nil }
            let pts = StrengthStats.curve(state.workouts, exerciseId: id)
            return LeadCurve(exercise: ex, points: pts, trend: StrengthStats.trend(pts, today: today))
        }
    }

    var weeklyMuscleSets: [Muscle: Double] { StrengthStats.weeklySets(state.workouts, today: today) }

    /// Kilograms per week from the smoothed weight over the last three weeks.
    var weightTrendRate: Double? {
        let w = WeightStats.entries(state).map { (date: $0.date, kg: $0.kg) }
        let tr = Energy.trend(w)
        let end = DayKey.adding(-1, to: today)
        let start = DayKey.adding(-22, to: today)
        guard let a = tr[start], let b = tr[end] else { return nil }
        return (b - a) / 21 * 7
    }

    /// Planned kg per week: negative when the target weight is below the current one.
    var goalWeightRate: Double {
        guard let p = state.profile, let target = p.targetWeight, let current = weight(on: today) else { return 0 }
        if abs(target - current) < 0.3 { return 0 }
        return target < current ? -p.weeklyRate : p.weeklyRate
    }

    func measuredExpenditure() -> MeasuredExpenditure? {
        let w = WeightStats.entries(state).map { (date: $0.date, kg: $0.kg) }
        var intake: [String: Double] = [:]
        for (k, d) in state.food where !d.entries.isEmpty { intake[k] = d.totals.kcal }
        return Energy.measured(weights: w, intake: intake, today: today)
    }

    /// Sunday's suggestion; nil on other days and once answered for the week.
    func regulatorAdvice() -> RegulatorAdvice? {
        guard DayKey.isoWeekday(today) == 7 || DayKey.isoWeekday(today) == 1 else { return nil }
        let week = DayKey.weekStart(DayKey.isoWeekday(today) == 1 ? DayKey.adding(-1, to: today) : today)
        guard state.regulatorHandledWeek != week, let profile = state.profile else { return nil }
        var strength: [String: Double] = [:]
        for c in leadCurves() { if let t = c.trend { strength[c.exercise.id] = t } }
        return Regulator.advice(weightRate: weightTrendRate, goalRate: goalWeightRate, strength: strength, proteinPerKg: profile.proteinPerKg)
    }

    func answerRegulator(_ advice: RegulatorAdvice, accept: Bool) {
        let week = DayKey.weekStart(DayKey.isoWeekday(today) == 1 ? DayKey.adding(-1, to: today) : today)
        state.regulatorHandledWeek = week
        if accept {
            if abs(advice.kcal) >= 1 { acceptKcalAdjust(advice.kcal) }
            if let protein = advice.proteinPerKg, var p = state.profile {
                p.proteinPerKg = protein
                saveProfile(p, weight: nil)
            }
        }
        scheduleSave()
    }
}
