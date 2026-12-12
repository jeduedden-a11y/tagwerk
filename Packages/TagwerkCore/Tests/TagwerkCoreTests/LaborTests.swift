import XCTest
@testable import TagwerkCore

final class LaborTests: XCTestCase {
    // MARK: Stats

    func testWelchMatchesHandComputedInterval() {
        let a = [7.2, 7.8, 6.9, 8.1, 7.4, 7.6, 6.6]
        let b = [6.4, 7.1, 6.0, 6.9, 6.6, 7.3, 5.8]
        let d = Stats.welch(a, b)!
        XCTAssertEqual(d.diff, 0.7857, accuracy: 0.001)
        // Checked against SciPy: se 0.2880, df 11.94, t 2.1801 -> 0.1579 to 1.4135.
        XCTAssertEqual(d.lo, 0.1579, accuracy: 0.002)
        XCTAssertEqual(d.hi, 1.4135, accuracy: 0.002)
        XCTAssertTrue(d.excludesZero)
        XCTAssertNil(Stats.welch([1], [2, 3]))
    }

    func testTQuantileInterpolates() {
        XCTAssertEqual(Stats.t975(12), 2.179, accuracy: 0.001)
        XCTAssertEqual(Stats.t975(21), 2.080, accuracy: 0.002)
        XCTAssertEqual(Stats.t975(1000), 1.962, accuracy: 0.005)
    }

    func testRidgeRecoversALine() {
        let rows: [[Double]] = (0..<20).map { [1, Double($0)] }
        let y = (0..<20).map { 2 + 0.5 * Double($0) }
        let w = Stats.ridge(rows: rows, y: y, lambda: 0)!
        XCTAssertEqual(w[0], 2, accuracy: 1e-6)
        XCTAssertEqual(w[1], 0.5, accuracy: 1e-6)
    }

    func testSeededRandomIsDeterministic() {
        var a = SeededRandom(seed: 42)
        var b = SeededRandom(seed: 42)
        XCTAssertEqual((0..<5).map { _ in a.next() }, (0..<5).map { _ in b.next() })
    }

    func testSignedFormat() {
        XCTAssertEqual(StatsFormat.signed(0.94), "+0,9")
        XCTAssertEqual(StatsFormat.signed(-0.44), "−0,4")
        XCTAssertEqual(StatsFormat.signed(0.01), "±0,0")
    }

    // MARK: Plan

    func testLotsAreBalancedAndIndependent() {
        let days = (0..<14).map { DayKey.adding($0, to: "2026-12-13") }
        let lots = ExperimentPlan.draw(days: days, factorCount: 2, seed: 20261212)
        XCTAssertEqual(lots.count, 2)
        XCTAssertEqual(lots[0].count, 7)
        XCTAssertEqual(lots[1].count, 7)
        XCTAssertNotEqual(lots[0], lots[1])
        XCTAssertEqual(lots, ExperimentPlan.draw(days: days, factorCount: 2, seed: 20261212))
        let odd = ExperimentPlan.draw(days: Array(days.prefix(13)), factorCount: 1, seed: 7)[0].count
        XCTAssertTrue(odd == 6 || odd == 7)
    }

    func testMakeAndExtend() {
        let t = ExperimentTemplate.builtIn(habits: HabitConfig.defaults)
        let picked = [t.first { $0.factor.key == "lauf" }!, t.first { $0.factor.key == "protein" }!]
        let e = ExperimentPlan.make(title: ExperimentPlan.title(for: picked), templates: picked, start: "2026-12-13", length: 14,
                                    today: "2026-12-12", id: "x1", seed: 5, origin: "vorlage")
        XCTAssertEqual(e.title, "Lauf vor 17 Uhr und Protein ab 120 g")
        XCTAssertEqual(e.name, "Experiment Lauf und Protein")
        XCTAssertEqual(e.end, "2026-12-26")
        XCTAssertEqual(e.days.count, 14)
        XCTAssertEqual(e.lastOutcomeDay, "2026-12-27")
        XCTAssertEqual(e.phase(today: "2026-12-12"), .planned)
        XCTAssertEqual(e.phase(today: "2026-12-20"), .running)
        XCTAssertEqual(e.phase(today: "2026-12-27"), .waiting)
        XCTAssertEqual(e.dayNumber("2026-12-14"), 2)
        let x = ExperimentPlan.extend(e, by: 14, seed: 9)
        XCTAssertEqual(x.end, "2027-01-09")
        XCTAssertEqual(x.factors[0].ruleDays.count, 14)
        XCTAssertTrue(Set(e.factors[0].ruleDays).isSubset(of: Set(x.factors[0].ruleDays)))
    }

    // MARK: Evaluation

    func makeExperiment() -> Experiment {
        let f = ExperimentFactor(key: "lauf", label: "Lauf", hypothesis: "", rule: "", control: "", lag: 0, check: "habit:laufen",
                                 ruleDays: ["2026-12-14", "2026-12-15", "2026-12-16", "2026-12-20", "2026-12-22", "2026-12-23", "2026-12-26"])
        let p = ExperimentFactor(key: "protein", label: "Protein", hypothesis: "", rule: "", control: "", lag: 1, check: "protein:120:90",
                                 ruleDays: ["2026-12-13", "2026-12-16", "2026-12-17", "2026-12-18", "2026-12-22", "2026-12-24", "2026-12-25"])
        return Experiment(experimentId: "e", title: "Lauf und Protein", created: "2026-12-12", start: "2026-12-13", end: "2026-12-26", factors: [f, p])
    }

    func testEvaluationUsesLagAndLots() {
        let e = makeExperiment()
        var data: [String: ExperimentDayData] = [:]
        for (i, day) in (e.days + [DayKey.adding(1, to: e.end)]).enumerated() {
            let run = e.factors[0].isRuleDay(day)
            let wobble = Double(i % 3) * 0.2
            data[day] = ExperimentDayData(rating: 6.5 + (run ? 1.5 : 0) + wobble, habits: ["laufen": run], protein: e.factors[1].isRuleDay(day) ? 130 : 85)
        }
        let ev = ExperimentEvaluation.evaluate(e) { data[$0] }
        XCTAssertEqual(ev[0].verdict, .bestaetigt)
        XCTAssertEqual(ev[0].difference!.diff, 1.5, accuracy: 0.2)
        XCTAssertEqual(ev[0].keptDays, 14)
        XCTAssertEqual(ev[1].measured, 14)
        XCTAssertEqual(ev[1].keptDays, 14)
        XCTAssertTrue(ExperimentEvaluation.isComplete(e, today: "2026-12-28") { data[$0] })
        XCTAssertFalse(ExperimentEvaluation.isComplete(e, today: "2026-12-20") { data[$0] })
        let results = ExperimentEvaluation.results(ev)
        XCTAssertEqual(results.first?.verdict, "bestaetigt")
    }

    func testVerdictRule() {
        func d(_ diff: Double, _ lo: Double, _ hi: Double) -> Stats.Difference {
            Stats.Difference(diff: diff, lo: lo, hi: hi, nA: 7, nB: 7, meanA: 0, meanB: 0)
        }
        XCTAssertEqual(ExperimentVerdict.of(d(0.9, 0.2, 1.6)), .bestaetigt)
        XCTAssertEqual(ExperimentVerdict.of(d(-0.9, -1.6, -0.2)), .widerlegt)
        XCTAssertEqual(ExperimentVerdict.of(d(0.7, -0.4, 1.8)), .unklar)
        XCTAssertEqual(ExperimentVerdict.of(d(0.2, -0.9, 1.3)), .keinHinweis)
    }

    func testDetectableEffectMatchesTheNote() {
        // The experiment note says: with a spread of about one point, 7 against 7 days find effects from about 1.6 on.
        XCTAssertEqual(ExperimentEvaluation.detectableEffect(sd: 1, perSide: 7), 1.6, accuracy: 0.1)
    }

    func testRegisterKeepsConfirmedLeversForTwelveWeeks() {
        var e = makeExperiment()
        e.status = "ausgewertet"
        e.results = [FactorResult(key: "lauf", diff: 0.9, lo: 0.4, hi: 1.4, nRule: 7, nControl: 7, verdict: "bestaetigt"),
                     FactorResult(key: "protein", diff: 0.1, lo: -0.8, hi: 1.0, nRule: 7, nControl: 7, verdict: "keinHinweis")]
        let r = LeverRegister.levers([e], today: "2027-01-10")
        XCTAssertEqual(r.active.map(\.label), ["Lauf"])
        XCTAssertEqual(r.active.first?.validUntil, "2027-03-21")
        XCTAssertEqual(r.refuted.count, 1)
        XCTAssertTrue(LeverRegister.levers([e], today: "2027-04-01").active.isEmpty)
    }

    func testExperimentDecodesFromPluginJSON() throws {
        let json = """
        {"experimentId":null,"path":"01 Leben/Experimente/Experiment Lauf und Protein.md","title":"Experiment Lauf und Protein","created":"2026-12-12",
         "start":"2026-12-13","end":"2026-12-26","status":"geplant","seed":"20261212",
         "factors":[{"key":"lauf","label":"Lauf vor 17 Uhr","hypothesis":"h","rule":"r","control":"c","lag":0,"check":"manual",
                     "ruleDays":["2026-12-15","2026-12-14"],"kept":{"2026-12-13":true}}]}
        """
        let e = try JSONDecoder().decode(Experiment.self, from: Data(json.utf8))
        XCTAssertEqual(e.seed, 20261212)
        XCTAssertEqual(e.factors[0].ruleDays, ["2026-12-14", "2026-12-15"])
        XCTAssertEqual(e.factors[0].kept["2026-12-13"], true)
        XCTAssertEqual(e.id, "vault:01 Leben/Experimente/Experiment Lauf und Protein.md")
        let event = EventFactory.experimentSet(e, now: Date(timeIntervalSince1970: 0), id: "ev")
        XCTAssertEqual(event.requiredFeature, "labor")
        let obj = try JSONSerialization.jsonObject(with: event.json) as! [String: Any]
        XCTAssertEqual(obj["type"] as? String, "experiment.set")
        XCTAssertEqual(obj["path"] as? String, e.path)
    }

    // MARK: Insights

    func syntheticDays(today: String, n: Int = 90) -> [InsightDay] {
        (0..<n).map { i in
            let date = DayKey.adding(-(n - i), to: today)
            let gym = i % 2 == 0
            let gymYesterday = (i - 1) % 2 == 0 && i > 0
            let school = DayKey.isoWeekday(date) <= 5 ? (i % 3 == 0 ? 8.0 : 5.0) : 0
            let reading = school < 7 ? i % 4 != 0 : i % 5 == 0
            let rating = 6 + (gymYesterday ? 1.2 : 0) + Double(i % 5) * 0.1 - (school >= 7 ? 0.3 : 0)
            return InsightDay(date: date, rating: rating, habits: ["gym": gym, "reading": reading], runKm: i % 4 == 0 ? 5 : 0,
                              protein: 100 + Double(i % 6) * 10, schoolHours: school, uni: i % 7 == 1, daysToExam: nil)
        }
    }

    func testSuspicionFindsTheNextDayEffectOfGym() {
        let habits = HabitConfig.defaults.filter { ["gym", "reading"].contains($0.key) }
        let s = Insights.suspicions(days: syntheticDays(today: "2026-12-12"), habits: habits)
        let gym = s.first { $0.id == "habit.gym.r1" }
        XCTAssertNotNil(gym)
        XCTAssertEqual(gym!.difference.diff, 1.2, accuracy: 0.15)
        XCTAssertNotNil(gym!.template)
        XCTAssertEqual(gym!.template?.factor.lag, 1)
        // Long school days and reading, as a habit outcome.
        XCTAssertTrue(s.contains { if case .habit(let key, _) = $0.outcome { return key == "reading" } else { return false } })
    }

    func testPrognosisFitsAndExplains() {
        let days = syntheticDays(today: "2026-12-12")
        let model = PrognosisModel.fit(days: days)!
        XCTAssertGreaterThan(model.sampleCount, 80)
        let today = InsightDay(date: "2026-12-14", rating: nil, habits: [:], schoolHours: 8, uni: true)
        let p = model.predict(today, yesterday: 6.2)
        XCTAssertTrue((4...9).contains(p.value))
        XCTAssertFalse(PrognosisModel.sentence(p).isEmpty)
        XCTAssertNil(PrognosisModel.fit(days: Array(days.prefix(10))))
    }

    func testPrognosisSentenceGrammar() {
        let p = Prognosis(value: 6, spread: 1, sampleCount: 30, reasons: [(label: "8 Stunden Schule", effect: -0.4)])
        XCTAssertEqual(PrognosisModel.sentence(p), "8 Stunden Schule drücken den Tag.")
        let q = Prognosis(value: 6, spread: 1, sampleCount: 30, reasons: [(label: "der Uni-Termin", effect: -0.4), (label: "der gute Vortag", effect: 0.3)])
        XCTAssertEqual(PrognosisModel.sentence(q), "Der Uni-Termin drückt den Tag, der gute Vortag hebt ihn.")
    }

    // MARK: Free time

    func testFreeWindowsFromCancelledLesson() {
        let slots = [
            BusySlot(start: 470, end: 560, title: "Englisch", location: "A101", active: true),
            BusySlot(start: 580, end: 670, title: "Mathematik", location: "B204", active: false),
            BusySlot(start: 690, end: 780, title: "Geschichte", location: "A112", active: true),
            BusySlot(start: 825, end: 915, title: "Ethik", location: "C003", active: true),
        ]
        let w = FreeTime.windows(date: "2026-12-14", slots: slots, minMinutes: 30, afterSchoolUntil: 18 * 60)
        XCTAssertEqual(w.map(\.start), [560, 780, 915])
        XCTAssertEqual(w[0].reason, "Entfall Mathematik")
        XCTAssertEqual(w[0].next, "Geschichte, A112")
        XCTAssertEqual(w[0].turnPoint, 560 + 130 / 3)
        XCTAssertEqual(w[1].reason, "Freistunde")
        XCTAssertEqual(w[2].reason, "Nach Schulschluss")
        XCTAssertTrue(FreeTime.windows(date: "x", slots: [], minMinutes: 30).isEmpty)
    }

    func testSprintTrialSwitchesOffAfterTenWithFewerThanThree() {
        let few: [SprintOutcome] = [.genutzt, .verstrichen, .abgelehnt, .verstrichen, .genutzt, .verstrichen, .verstrichen, .verstrichen, .abgelehnt, .verstrichen]
        XCTAssertTrue(SprintTrial.shouldSwitchOff(few))
        XCTAssertFalse(SprintTrial.shouldSwitchOff(Array(few.prefix(9))))
        XCTAssertTrue(SprintTrial.isPassed([.genutzt, .genutzt, .verstrichen, .genutzt]))
    }

    func testSprintSuggestionsPutImportantNotUrgentFirst() {
        let tasks = [
            SprintSuggestions.Candidate(id: "a", title: "Reise bezahlen", due: "2026-12-14", wichtig: true),
            SprintSuggestions.Candidate(id: "b", title: "TMUA Paper 1", due: "2027-01-20", wichtig: true),
            SprintSuggestions.Candidate(id: "c", title: "Leseliste sortieren", due: nil, wichtig: false),
            SprintSuggestions.Candidate(id: "d", title: "Bewerbung nachfassen", due: "2026-12-30", wichtig: true),
        ]
        XCTAssertEqual(SprintSuggestions.pick(tasks, today: "2026-12-12").map(\.id), ["d", "b", "a"])
    }

    // MARK: Quick add

    func testQuickAddLecture() {
        let q = QuickAdd.parse("Analysis I Mo 10:15–11:45 Hörsaal 1 wöchentlich bis 13.2.", today: "2026-12-12")!
        XCTAssertEqual(q.kind, .uni)
        XCTAssertEqual(q.title, "Analysis I")
        XCTAssertEqual(q.date, "2026-12-14")
        XCTAssertEqual(q.start, 615)
        XCTAssertEqual(q.end, 705)
        XCTAssertEqual(q.location, "Hörsaal 1")
        XCTAssertTrue(q.weekly)
        XCTAssertEqual(q.weekdays, [1])
        XCTAssertEqual(q.until, "2027-02-13")
    }

    func testQuickAddExam() {
        let q = QuickAdd.parse("Klausur Chemie Do 9:40", today: "2026-12-12")!
        XCTAssertEqual(q.kind, .klausur)
        XCTAssertEqual(q.subject, "Chemie")
        XCTAssertEqual(q.date, "2026-12-17")
        XCTAssertEqual(q.start, 580)
        XCTAssertEqual(q.end, 670)
        XCTAssertFalse(q.weekly)
    }

    func testQuickAddAppointment() {
        let q = QuickAdd.parse("Zahnarzt morgen 15 Uhr", today: "2026-12-12")!
        XCTAssertEqual(q.kind, .termin)
        XCTAssertEqual(q.title, "Zahnarzt")
        XCTAssertEqual(q.date, "2026-12-13")
        XCTAssertEqual(q.start, 900)
        XCTAssertEqual(q.end, 960)

        let s = QuickAdd.parse("SV-Sitzung 14.1. 13:30-15:00 Raum A112", today: "2026-12-12")!
        XCTAssertEqual(s.title, "SV-Sitzung")
        XCTAssertEqual(s.date, "2027-01-14")
        XCTAssertEqual(s.start, 810)
        XCTAssertEqual(s.end, 900)
        XCTAssertEqual(s.location, "Raum A112")
    }

    func testQuickAddTwoWeekdays() {
        let q = QuickAdd.parse("Lineare Algebra Übung jeden Mi und Fr 8:30 bis 10", today: "2026-12-12")!
        XCTAssertEqual(q.kind, .uni)
        XCTAssertEqual(q.title, "Lineare Algebra Übung")
        XCTAssertEqual(q.weekdays, [3, 5])
        XCTAssertTrue(q.weekly)
        XCTAssertEqual(q.date, "2026-12-16")
        XCTAssertEqual(q.start, 510)
        XCTAssertEqual(q.end, 600)
    }

    func testQuickAddJuneIsNotUniversity() {
        let q = QuickAdd.parse("Geburtstag Oma 14. Juni", today: "2026-12-12")!
        XCTAssertEqual(q.kind, .termin)
        XCTAssertEqual(q.date, "2027-06-14")
        XCTAssertNil(q.start)
        XCTAssertEqual(q.title, "Geburtstag Oma")
    }

    // MARK: Strength

    func makeWorkout(_ date: String, bench: Double, reps: Int, lead: String? = "bankdruecken") -> Workout {
        let bank = ExerciseLibrary.find("bankdruecken")!
        let fly = ExerciseLibrary.find("butterfly")!
        return Workout(workoutId: date, date: date, exercises: [
            WorkoutExercise(exercise: bank, sets: [WorkoutSet(kg: 40, reps: 10, warmup: true), WorkoutSet(kg: bench, reps: reps), WorkoutSet(kg: bench, reps: reps)]),
            WorkoutExercise(exercise: fly, machine: "Gym80", setting: "Sitz 4", sets: [WorkoutSet(kg: 45, reps: 12), WorkoutSet(kg: 45, reps: 11)]),
        ], lead: lead)
    }

    func testWorkoutCountsSetsPerMuscle() {
        let w = makeWorkout("2026-12-10", bench: 62.5, reps: 7)
        XCTAssertEqual(w.workingSets, 4)
        XCTAssertEqual(w.setsPerMuscle[.brust], 4)
        XCTAssertEqual(w.setsPerMuscle[.trizeps], 1)
        XCTAssertEqual(w.setsPerMuscle[.schulterVorne], 2)
        XCTAssertEqual(w.leadSet?.set.kg, 62.5)
        XCTAssertEqual(WorkoutSet(kg: 62.5, reps: 7).e1rm!, 77.08, accuracy: 0.01)
        XCTAssertNil(WorkoutSet(kg: 40, reps: 20).e1rm)
        XCTAssertEqual(StrengthFormat.set(WorkoutSet(kg: 62.5, reps: 7)), "62,5 × 7")
        XCTAssertEqual(StrengthFormat.set(WorkoutSet(kg: 61.25, reps: 8)), "61,25 × 8")
        XCTAssertEqual(StrengthFormat.kg(60), "60")
        XCTAssertEqual(StrengthFormat.kg(4.5), "4,5")
    }

    func testProgressionAndGhost() {
        let ws = [makeWorkout("2026-12-03", bench: 60, reps: 8), makeWorkout("2026-12-10", bench: 62.5, reps: 7)]
        let prev = StrengthStats.previous(ws, exerciseId: "bankdruecken", before: "2026-12-12")!
        XCTAssertEqual(prev.date, "2026-12-10")
        let bank = ExerciseLibrary.find("bankdruecken")!
        let s = StrengthStats.suggestion(last: prev.exercise, exercise: bank)!
        XCTAssertEqual(s.kg, 62.5)
        XCTAssertEqual(s.reps, 8)
        let top = StrengthStats.suggestion(last: ws[0].exercises[0], exercise: bank)!
        XCTAssertEqual(top.kg, 62.5)
    }

    func testLeadRotationAndTrend() {
        var ws = [makeWorkout("2026-12-03", bench: 60, reps: 8)]
        XCTAssertEqual(StrengthStats.nextLead(ws, leads: ExerciseLibrary.defaultLeads), "kniebeuge")
        ws = (0..<6).map { makeWorkout(DayKey.adding($0 * 7, to: "2026-10-31"), bench: 60 + Double($0) * 1.25, reps: 6) }
        let curve = StrengthStats.curve(ws, exerciseId: "bankdruecken")
        XCTAssertEqual(curve.count, 6)
        let t = StrengthStats.trend(curve, today: "2026-12-12")!
        XCTAssertGreaterThan(t, 1.0)
        XCTAssertEqual(StrengthStats.weeklySets(ws, today: "2026-12-06")[.brust], 4)
        XCTAssertFalse(StrengthStats.isRecovered(ws, muscle: .brust, today: "2026-12-06"))
        XCTAssertTrue(StrengthStats.isRecovered(ws, muscle: .brust, today: "2026-12-08"))
    }

    func testRegulator() {
        let loseStrength = Regulator.advice(weightRate: -0.5, goalRate: -0.5, strength: ["bankdruecken": -1.5], proteinPerKg: 1.8)!
        XCTAssertEqual(loseStrength.kcal, 150)
        XCTAssertEqual(loseStrength.proteinPerKg!, 2.0, accuracy: 1e-9)
        let tooFast = Regulator.advice(weightRate: -0.8, goalRate: -0.4, strength: [:], proteinPerKg: 1.8)!
        XCTAssertEqual(tooFast.kcal, 300)
        let onPlan = Regulator.advice(weightRate: -0.45, goalRate: -0.5, strength: ["kniebeuge": 0.5], proteinPerKg: 1.8)!
        XCTAssertEqual(onPlan.kcal, 0)
        XCTAssertNil(Regulator.advice(weightRate: nil, goalRate: 0, strength: [:], proteinPerKg: 1.8))
    }

    func testWorkoutEventAndDecode() throws {
        let w = makeWorkout("2026-12-10", bench: 62.5, reps: 7)
        let e = EventFactory.workoutSet(w, now: Date(timeIntervalSince1970: 0), id: "w")
        XCTAssertEqual(e.requiredFeature, "gym")
        let obj = try JSONSerialization.jsonObject(with: e.json) as! [String: Any]
        let inner = try JSONSerialization.data(withJSONObject: obj["workout"]!)
        let back = try JSONDecoder().decode(Workout.self, from: inner)
        XCTAssertEqual(back, w)
    }

    // MARK: Energy

    func testMeasuredExpenditure() {
        var weights: [(date: String, kg: Double)] = []
        var intake: [String: Double] = [:]
        // Losing 0.5 kg per week on 2500 kcal: the body used about 2500 + 550 = 3050.
        for i in 0..<60 {
            let d = DayKey.adding(i - 60, to: "2026-12-12")
            weights.append((d, 75 - 0.5 / 7 * Double(i)))
            intake[d] = 2500
        }
        let m = Energy.measured(weights: weights, intake: intake, today: "2026-12-12")!
        XCTAssertEqual(m.kcal, 3050, accuracy: 60)
        XCTAssertEqual(m.weeklyRate, -0.5, accuracy: 0.06)
        XCTAssertNil(Energy.measured(weights: weights, intake: [:], today: "2026-12-12"))
    }
}
