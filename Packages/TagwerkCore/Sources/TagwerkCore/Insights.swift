import Foundation

/// Everything the suspicion search and the prognosis know about one day, collected by the app.
public struct InsightDay: Sendable {
    public var date: String
    public var rating: Double?
    public var habits: [String: Bool]
    /// Kilometres run that day, 0 without a run.
    public var runKm: Double
    /// Logged protein and calories; nil on days without a food log.
    public var protein: Double?
    public var kcal: Double?
    /// Calories within the day's target, as the food habit judges it.
    public var kcalMet: Bool?
    /// Hours of lessons that take place (WebUntis); nil when the timetable of that day is unknown.
    public var schoolHours: Double?
    /// A university appointment that day.
    public var uni: Bool?
    /// Days until the next exam (0 = today), nil when none is known within a week.
    public var daysToExam: Int?

    public init(date: String, rating: Double?, habits: [String: Bool], runKm: Double = 0, protein: Double? = nil, kcal: Double? = nil,
                kcalMet: Bool? = nil, schoolHours: Double? = nil, uni: Bool? = nil, daysToExam: Int? = nil) {
        self.date = date
        self.rating = rating
        self.habits = habits
        self.runKm = runKm
        self.protein = protein
        self.kcal = kcal
        self.kcalMet = kcalMet
        self.schoolHours = schoolHours
        self.uni = uni
        self.daysToExam = daysToExam
    }
}

/// A pattern found in the user's own data, not yet tested: "Gym → bessere Note am Folgetag".
public struct Suspicion: Hashable, Sendable, Identifiable {
    public enum Outcome: Hashable, Sendable {
        case rating(lag: Int)
        case habit(key: String, label: String)
    }

    public var id: String
    /// "Gym → Note am Folgetag"
    public var title: String
    /// One sentence with the numbers.
    public var detail: String
    public var outcome: Outcome
    public var difference: Stats.Difference
    /// Group of the condition, for the filter in the settings: "gewohnheiten", "laeufe", "ernaehrung", "schule".
    public var group: String
    /// A template to test it by lot; nil for things that cannot be switched (lessons, exams).
    public var template: ExperimentTemplate?
    /// Strength for the ranking: |diff| / standard error.
    public var strength: Double
}

public enum Insights {
    public static let groups = ["gewohnheiten", "laeufe", "ernaehrung", "schule"]

    /// Searches conditions × outcomes for differences whose 95 % interval excludes zero.
    /// Many comparisons are made, so some hits are chance; that is why they are called Verdacht and can be tested.
    public static func suspicions(days: [InsightDay], habits: [HabitConfig], groups enabled: Set<String> = Set(groups),
                                  minPerSide: Int = 6, limit: Int = 8) -> [Suspicion] {
        let byDate = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        func rating(_ d: String, lag: Int) -> Double? { byDate[DayKey.adding(lag, to: d)]?.rating }

        struct Condition {
            var id: String
            var label: String
            var group: String
            /// true / false / nil (not applicable that day)
            var test: (InsightDay) -> Bool?
            var template: (Int) -> ExperimentTemplate?
        }

        var conditions: [Condition] = []
        if enabled.contains("gewohnheiten") {
            for h in habits {
                conditions.append(Condition(id: "habit.\(h.key)", label: h.label, group: "gewohnheiten",
                                            test: { $0.habits[h.key] },
                                            template: { lag in h.key == "food" ? nil : ExperimentTemplate.habit(h, lag: lag) }))
            }
        }
        if enabled.contains("laeufe") {
            let kms = days.map(\.runKm).filter { $0 > 0 }
            if let med = Stats.median(kms), kms.count >= 6 {
                let threshold = (med * 2).rounded() / 2
                conditions.append(Condition(id: "run.long", label: "Lauf ab \(StatsFormat.decimal(threshold)) km", group: "laeufe",
                                            test: { $0.runKm >= threshold }, template: { _ in nil }))
            }
        }
        if enabled.contains("ernaehrung") {
            conditions.append(Condition(id: "food.protein120", label: "Protein ab 120 g", group: "ernaehrung",
                                        test: { d in d.protein.map { $0 >= 120 } },
                                        template: { lag in
                                            var t = ExperimentTemplate.builtIn(habits: []).first { $0.factor.key == "protein" }
                                            t?.factor.lag = lag
                                            if lag == 0 { t?.factor.hypothesis = "Mindestens 120 g Protein heben die Note desselben Tages." }
                                            return t
                                        }))
            conditions.append(Condition(id: "food.kcalmet", label: "Kalorien im Ziel", group: "ernaehrung",
                                        test: { $0.kcalMet }, template: { _ in nil }))
        }
        if enabled.contains("schule") {
            conditions.append(Condition(id: "school.long", label: "Ab 7 Stunden Schule", group: "schule",
                                        test: { d in d.schoolHours.map { $0 >= 7 } }, template: { _ in nil }))
            conditions.append(Condition(id: "school.uni", label: "Uni-Termin", group: "schule",
                                        test: { $0.uni }, template: { _ in nil }))
            conditions.append(Condition(id: "school.exam", label: "Klausur in den nächsten zwei Tagen", group: "schule",
                                        test: { d in d.daysToExam.map { $0 <= 2 } }, template: { _ in nil }))
        }

        var found: [Suspicion] = []
        for c in conditions {
            // The rating of the same day and of the next day.
            for lag in [0, 1] {
                var yes: [Double] = []
                var no: [Double] = []
                for d in days {
                    guard let flag = c.test(d), let y = rating(d.date, lag: lag) else { continue }
                    if flag { yes.append(y) } else { no.append(y) }
                }
                guard yes.count >= minPerSide, no.count >= minPerSide, let diff = Stats.welch(yes, no), diff.excludesZero else { continue }
                let se = max(1e-6, diff.margin / 1.96)
                let outcomeText = lag == 0 ? "Note am selben Tag" : "Note am Folgetag"
                let direction = diff.diff > 0 ? "höher" : "niedriger"
                found.append(Suspicion(
                    id: "\(c.id).r\(lag)",
                    title: "\(c.label) → \(outcomeText)",
                    detail: "\(StatsFormat.signed(diff.diff)) im Mittel (\(StatsFormat.interval(diff))), \(diff.nA) gegen \(diff.nB) Tage; die Note war \(direction).",
                    outcome: .rating(lag: lag), difference: diff, group: c.group, template: c.template(lag),
                    strength: abs(diff.diff) / se))
            }
            // Lessons and exams against the habits: "Ab 7 Stunden Schule → kein Lesen".
            guard c.group == "schule" else { continue }
            for h in habits {
                var yesDone = 0, yesTotal = 0, noDone = 0, noTotal = 0
                for d in days {
                    guard let flag = c.test(d), let done = d.habits[h.key] else { continue }
                    if flag {
                        yesTotal += 1
                        if done { yesDone += 1 }
                    } else {
                        noTotal += 1
                        if done { noDone += 1 }
                    }
                }
                guard yesTotal >= 8, noTotal >= 8,
                      let diff = Stats.proportions(successA: yesDone, totalA: yesTotal, successB: noDone, totalB: noTotal), diff.excludesZero else { continue }
                let se = max(1e-6, diff.margin / 1.96)
                found.append(Suspicion(
                    id: "\(c.id).h.\(h.key)",
                    title: "\(c.label) → \(diff.diff < 0 ? "seltener" : "öfter") \(h.label)",
                    detail: "\(h.label) an \(StatsFormat.percent(diff.meanA)) dieser Tage, sonst an \(StatsFormat.percent(diff.meanB)) (\(diff.nA) gegen \(diff.nB) Tage).",
                    outcome: .habit(key: h.key, label: h.label), difference: diff, group: c.group, template: nil,
                    strength: abs(diff.diff) / se))
            }
        }
        // Strongest first; the same day and the next day are separate findings, both can be tested.
        return found.sorted { $0.strength > $1.strength }.prefix(limit).map { $0 }
    }
}

// MARK: - Morning prognosis

/// The expected rating of a day from what is known in the morning: weekday, yesterday, lessons, university, exams.
public struct Prognosis: Sendable {
    public var value: Double
    /// Typical error of the model on the user's past days.
    public var spread: Double
    public var sampleCount: Int
    /// Named effects of today's conditions against an average day, largest first.
    public var reasons: [(label: String, effect: Double)]
}

public struct PrognosisModel: Sendable {
    public var featureNames: [String]
    public var weights: [Double]
    public var means: [String: Double]
    public var residualSD: Double
    public var sampleCount: Int

    static let weekdayNames = ["", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]

    /// Morning features of a day; missing values fall back to the mean of the training days.
    static func features(_ d: InsightDay, yesterday: Double?, means: [String: Double]) -> [String: Double] {
        var f: [String: Double] = [:]
        let wd = DayKey.isoWeekday(d.date)
        for i in 2...7 { f["wd\(i)"] = wd == i ? 1 : 0 }
        f["gestern"] = yesterday ?? means["gestern"] ?? 6
        f["schule"] = d.schoolHours ?? means["schule"] ?? 0
        f["uni"] = d.uni.map { $0 ? 1 : 0 } ?? means["uni"] ?? 0
        f["klausur"] = d.daysToExam.map { $0 <= 2 ? 1 : 0 } ?? means["klausur"] ?? 0
        return f
    }

    static let names = ["wd2", "wd3", "wd4", "wd5", "wd6", "wd7", "gestern", "schule", "uni", "klausur"]

    /// Ridge regression over the rated days; needs 20 of them.
    public static func fit(days: [InsightDay], lambda: Double = 2.0) -> PrognosisModel? {
        let byDate = Dictionary(days.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        let rated = days.filter { $0.rating != nil }
        guard rated.count >= 20 else { return nil }
        var means: [String: Double] = [:]
        means["gestern"] = Stats.mean(rated.compactMap(\.rating))
        means["schule"] = Stats.mean(days.compactMap(\.schoolHours))
        means["uni"] = Stats.mean(days.compactMap { $0.uni.map { $0 ? 1.0 : 0.0 } })
        means["klausur"] = Stats.mean(days.compactMap { $0.daysToExam.map { $0 <= 2 ? 1.0 : 0.0 } })
        var rows: [[Double]] = []
        var y: [Double] = []
        for d in rated {
            let f = features(d, yesterday: byDate[DayKey.adding(-1, to: d.date)]?.rating, means: means)
            let row: [Double] = [1] + names.map { f[$0] ?? 0 }
            rows.append(row)
            y.append(d.rating ?? 0)
        }
        guard let w = Stats.ridge(rows: rows, y: y, lambda: lambda) else { return nil }
        var sse = 0.0
        for (x, t) in zip(rows, y) {
            let p = zip(x, w).reduce(0.0) { $0 + $1.0 * $1.1 }
            sse += (t - p) * (t - p)
        }
        let sd = (sse / Double(max(1, rows.count - names.count - 1))).squareRoot()
        return PrognosisModel(featureNames: names, weights: w, means: means, residualSD: sd, sampleCount: rows.count)
    }

    public func predict(_ d: InsightDay, yesterday: Double?) -> Prognosis {
        let f = Self.features(d, yesterday: yesterday, means: means)
        let x: [Double] = [1] + featureNames.map { f[$0] ?? 0 }
        let raw = zip(x, weights).reduce(0.0) { $0 + $1.0 * $1.1 }
        let value = min(10, max(0, raw))
        // Effects against an average day of the training set.
        var reasons: [(String, Double)] = []
        func w(_ name: String) -> Double { weights[(featureNames.firstIndex(of: name) ?? 0) + 1] }
        let wd = DayKey.isoWeekday(d.date)
        let weekdayEffect = wd == 1 ? 0 : w("wd\(wd)")
        let meanWeekday = (2...7).map { w("wd\($0)") }.reduce(0, +) / 7
        let wdDelta = weekdayEffect - meanWeekday
        if abs(wdDelta) >= 0.15 { reasons.append(("der \(Self.weekdayNames[wd])", wdDelta)) }
        if let h = d.schoolHours, let m = means["schule"] {
            let e = w("schule") * (h - m)
            if abs(e) >= 0.15 { reasons.append(("\(StatsFormat.decimal(h, digits: 0)) Stunden Schule", e)) }
        }
        if d.uni == true, let m = means["uni"] {
            let e = w("uni") * (1 - m)
            if abs(e) >= 0.15 { reasons.append(("der Uni-Termin", e)) }
        }
        if let k = d.daysToExam, k <= 2, let m = means["klausur"] {
            let e = w("klausur") * (1 - m)
            if abs(e) >= 0.15 { reasons.append((k == 0 ? "die Klausur heute" : k == 1 ? "die Klausur morgen" : "die Klausur übermorgen", e)) }
        }
        if let y = yesterday, let m = means["gestern"] {
            let e = w("gestern") * (y - m)
            if abs(e) >= 0.15 { reasons.append((y > m ? "der gute Vortag" : "der schwache Vortag", e)) }
        }
        return Prognosis(value: value, spread: residualSD, sampleCount: sampleCount,
                         reasons: reasons.sorted { abs($0.1) > abs($1.1) }.map { (label: $0.0, effect: $0.1) })
    }

    /// One sentence for the card: "Sieben Stunden Schule und der Uni-Termin drücken den Tag."
    public static func sentence(_ p: Prognosis) -> String {
        let down = p.reasons.filter { $0.effect < 0 }.map(\.label)
        let up = p.reasons.filter { $0.effect > 0 }.map(\.label)
        func join(_ a: [String]) -> String {
            a.count <= 1 ? (a.first ?? "") : a.dropLast().joined(separator: ", ") + " und " + a.last!
        }
        if down.isEmpty && up.isEmpty { return "Ein gewöhnlicher Tag nach deinen bisherigen Noten." }
        var parts: [String] = []
        // "7 Stunden Schule" is plural on its own.
        func plural(_ a: [String]) -> Bool { a.count > 1 || (a.first?.contains("Stunden") ?? false) }
        let d2 = Array(down.prefix(2))
        let u2 = Array(up.prefix(2))
        if !d2.isEmpty { parts.append("\(join(d2)) \(plural(d2) ? "drücken" : "drückt") den Tag") }
        if !u2.isEmpty { parts.append("\(join(u2)) \(plural(u2) ? "heben" : "hebt") \(d2.isEmpty ? "den Tag" : "ihn")") }
        let text = parts.joined(separator: ", ") + "."
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
