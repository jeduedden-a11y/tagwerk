import Foundation

// MARK: - Experiment model (wire format, mirrored in bridge/src/labor.ts)

/// One thing that is switched on and off by lot: "Lauf vor 17 Uhr", "Protein ab 120 g".
public struct ExperimentFactor: Codable, Hashable, Sendable, Identifiable {
    /// Slug, also the prefix of the factor's properties in the vault note: "lauf", "protein".
    public var key: String
    /// Short name: "Lauf vor 17 Uhr".
    public var label: String
    /// "Ein Lauf, der vor 17 Uhr beginnt, hebt die Note desselben Abends."
    public var hypothesis: String
    /// What a rule day asks for.
    public var rule: String
    /// What a control day asks for.
    public var control: String
    /// 0: the rating of the same day is measured, 1: the rating of the next day.
    public var lag: Int
    /// How compliance is checked: "manual", "habit:<key>", "protein:<min>:<max>".
    public var check: String
    /// The rule days; every other day of the experiment is a control day.
    public var ruleDays: [String]
    /// Compliance the user confirmed or denied by hand, by day.
    public var kept: [String: Bool]

    public var id: String { key }

    public init(key: String, label: String, hypothesis: String, rule: String, control: String, lag: Int, check: String,
                ruleDays: [String] = [], kept: [String: Bool] = [:]) {
        self.key = key
        self.label = label
        self.hypothesis = hypothesis
        self.rule = rule
        self.control = control
        self.lag = lag
        self.check = check
        self.ruleDays = ruleDays
        self.kept = kept
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        label = (try? c.decode(String.self, forKey: .label)) ?? key.capitalized
        hypothesis = (try? c.decode(String.self, forKey: .hypothesis)) ?? ""
        rule = (try? c.decode(String.self, forKey: .rule)) ?? ""
        control = (try? c.decode(String.self, forKey: .control)) ?? ""
        lag = max(0, min(1, (try? c.decode(Int.self, forKey: .lag)) ?? 0))
        check = (try? c.decode(String.self, forKey: .check)) ?? "manual"
        ruleDays = ((try? c.decode([String].self, forKey: .ruleDays)) ?? []).sorted()
        kept = (try? c.decode([String: Bool].self, forKey: .kept)) ?? [:]
    }

    public func isRuleDay(_ day: String) -> Bool { ruleDays.contains(day) }

    /// "am selben Abend" / "am Folgetag"
    public var outcomeLabel: String { lag == 0 ? "Note am selben Tag" : "Note am Folgetag" }
}

/// The result of one factor, written into the note when the experiment is evaluated.
public struct FactorResult: Codable, Hashable, Sendable {
    public var key: String
    public var diff: Double
    public var lo: Double
    public var hi: Double
    public var nRule: Int
    public var nControl: Int
    /// "bestaetigt", "widerlegt", "unklar", "keinHinweis"
    public var verdict: String

    public init(key: String, diff: Double, lo: Double, hi: Double, nRule: Int, nControl: Int, verdict: String) {
        self.key = key
        self.diff = diff
        self.lo = lo
        self.hi = hi
        self.nRule = nRule
        self.nControl = nControl
        self.verdict = verdict
    }
}

public struct Experiment: Codable, Hashable, Sendable, Identifiable {
    /// tagwerk_id of the note; nil for an experiment written by hand in the vault.
    public var experimentId: String?
    public var path: String?
    public var title: String
    public var created: String
    public var start: String
    public var end: String
    /// "geplant" and "laeuft" follow from the dates; stored are "abgebrochen" and "ausgewertet".
    public var status: String
    public var seed: UInt64?
    public var factors: [ExperimentFactor]
    public var results: [FactorResult]
    /// "vorlage", "verdacht", "vault"
    public var origin: String?
    /// Name of the note without digits (vault rule): "Experiment Lauf und Protein".
    public var name: String?

    public var id: String { experimentId ?? "vault:\(path ?? title)" }

    public init(experimentId: String?, path: String? = nil, title: String, created: String, start: String, end: String, status: String = "geplant",
                seed: UInt64? = nil, factors: [ExperimentFactor], results: [FactorResult] = [], origin: String? = nil, name: String? = nil) {
        self.experimentId = experimentId
        self.path = path
        self.title = title
        self.created = created
        self.start = start
        self.end = end
        self.status = status
        self.seed = seed
        self.factors = factors
        self.results = results
        self.origin = origin
        self.name = name
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        experimentId = try? c.decodeIfPresent(String.self, forKey: .experimentId)
        path = try? c.decodeIfPresent(String.self, forKey: .path)
        title = (try? c.decode(String.self, forKey: .title)) ?? "Experiment"
        created = (try? c.decode(String.self, forKey: .created)) ?? ""
        start = try c.decode(String.self, forKey: .start)
        end = try c.decode(String.self, forKey: .end)
        status = (try? c.decode(String.self, forKey: .status)) ?? "geplant"
        if let s = try? c.decode(UInt64.self, forKey: .seed) {
            seed = s
        } else if let s = try? c.decode(String.self, forKey: .seed) {
            seed = UInt64(s)
        } else {
            seed = nil
        }
        factors = (try? c.decode([ExperimentFactor].self, forKey: .factors)) ?? []
        results = (try? c.decode([FactorResult].self, forKey: .results)) ?? []
        origin = try? c.decodeIfPresent(String.self, forKey: .origin)
        name = try? c.decodeIfPresent(String.self, forKey: .name)
    }

    /// All days of the experiment, start to end.
    public var days: [String] {
        guard let n = DayKey.distance(from: start, to: end), n >= 0 else { return [] }
        return (0...n).map { DayKey.adding($0, to: start) }
    }

    public var length: Int { days.count }

    public func contains(_ day: String) -> Bool { day >= start && day <= end }

    /// The last day whose rating counts (end, or the day after for factors measured on the next day).
    public var lastOutcomeDay: String { DayKey.adding(factors.map(\.lag).max() ?? 0, to: end) }

    public enum Phase: String, Sendable {
        case planned, running, waiting, done, cancelled
    }

    /// Planned before the start, running until the end, then waiting for the last ratings.
    public func phase(today: String) -> Phase {
        if status == "abgebrochen" { return .cancelled }
        if status == "ausgewertet" { return .done }
        if today < start { return .planned }
        if today <= end { return .running }
        return .waiting
    }

    /// Day n of the experiment (1-based) for a day inside it.
    public func dayNumber(_ day: String) -> Int? {
        guard contains(day), let d = DayKey.distance(from: start, to: day) else { return nil }
        return d + 1
    }
}

// MARK: - Lots

public enum ExperimentPlan {
    /// Rule days for each factor, drawn independently: half of the days each, the odd day by coin.
    public static func draw(days: [String], factorCount: Int, seed: UInt64) -> [[String]] {
        var rng = SeededRandom(seed: seed)
        return (0..<factorCount).map { _ in
            let n = days.count
            var flags = [Bool](repeating: false, count: n)
            let half = n / 2
            for i in 0..<half { flags[i] = true }
            if n % 2 == 1, Bool.random(using: &rng) { flags[half] = true }
            flags.shuffle(using: &rng)
            return zip(days, flags).filter(\.1).map(\.0)
        }
    }

    /// A new experiment from templates, starting on `start`, lots drawn now.
    public static func make(title: String, templates: [ExperimentTemplate], start: String, length: Int, today: String,
                            id: String, seed: UInt64, origin: String) -> Experiment {
        let end = DayKey.adding(max(1, length) - 1, to: start)
        var e = Experiment(experimentId: id, title: title, created: today, start: start, end: end, seed: seed,
                           factors: templates.map(\.factor), origin: origin, name: noteName(for: templates.map(\.factor)))
        let lots = draw(days: e.days, factorCount: e.factors.count, seed: seed)
        for i in e.factors.indices { e.factors[i].ruleDays = lots[i] }
        return e
    }

    /// The decision rule for an unclear result: 14 more days with a fresh lot, the old days stay.
    public static func extend(_ e: Experiment, by days: Int, seed: UInt64) -> Experiment {
        var x = e
        let newDays = (1...max(1, days)).map { DayKey.adding($0, to: e.end) }
        x.end = newDays.last ?? e.end
        x.status = "laeuft"
        x.results = []
        let lots = draw(days: newDays, factorCount: e.factors.count, seed: seed)
        for i in x.factors.indices { x.factors[i].ruleDays = (x.factors[i].ruleDays + lots[i]).sorted() }
        return x
    }

    /// The note's name: the factors' first words, no digits (vault rule). "Experiment Lauf und Protein".
    public static func noteName(for factors: [ExperimentFactor]) -> String {
        let words = factors.map { f -> String in
            let first = f.label.split(separator: " ").first.map(String.init) ?? f.key
            let clean = first.filter { !$0.isNumber }.trimmingCharacters(in: CharacterSet(charactersIn: "- "))
            return clean.isEmpty ? f.key.filter { !$0.isNumber }.capitalized : clean
        }
        return "Experiment " + (words.count <= 1 ? (words.first ?? "") : words.dropLast().joined(separator: ", ") + " und " + words.last!)
    }

    /// Title from the factor labels: "Lauf vor 17 Uhr und Protein ab 120 g".
    public static func title(for templates: [ExperimentTemplate]) -> String {
        let labels = templates.map(\.factor.label)
        switch labels.count {
        case 0: return "Experiment"
        case 1: return labels[0]
        default: return labels.dropLast().joined(separator: ", ") + " und " + labels.last!
        }
    }
}

// MARK: - Compliance and evaluation

/// What the evaluation needs to know about one day, collected by the app from its state.
public struct ExperimentDayData: Sendable {
    public var rating: Double?
    public var habits: [String: Bool]
    public var protein: Double?

    public init(rating: Double?, habits: [String: Bool], protein: Double?) {
        self.rating = rating
        self.habits = habits
        self.protein = protein
    }
}

public enum ExperimentVerdict: String, Sendable {
    case bestaetigt, widerlegt, unklar, keinHinweis

    public var title: String {
        switch self {
        case .bestaetigt: return "Bestätigt"
        case .widerlegt: return "Widerlegt"
        case .unklar: return "Unklar"
        case .keinHinweis: return "Kein Hinweis"
        }
    }

    /// The decision rule, as written in every experiment note.
    public static func of(_ d: Stats.Difference) -> ExperimentVerdict {
        if d.lo > 0 { return .bestaetigt }
        if d.hi < 0 { return .widerlegt }
        return d.diff >= 0.5 ? .unklar : .keinHinweis
    }
}

public struct FactorEvaluation: Sendable {
    public var factor: ExperimentFactor
    /// Nil until both sides have two ratings.
    public var difference: Stats.Difference?
    public var verdict: ExperimentVerdict?
    /// Days whose rating is already there.
    public var measured: Int
    /// Days with compliance known and kept.
    public var keptDays: Int
    public var knownDays: Int
}

public enum ExperimentEvaluation {
    /// Was the day's rule (or control) kept? Nil when it cannot be told yet.
    public static func kept(_ f: ExperimentFactor, day: String, data: ExperimentDayData?) -> Bool? {
        if let manual = f.kept[day] { return manual }
        guard let data else { return nil }
        let rule = f.isRuleDay(day)
        if f.check.hasPrefix("habit:") {
            let key = String(f.check.dropFirst(6))
            guard let done = data.habits[key] else { return nil }
            return rule ? done : !done
        }
        if f.check.hasPrefix("protein:") {
            let p = f.check.split(separator: ":").compactMap { Double($0) }
            guard p.count == 2, let g = data.protein else { return nil }
            return rule ? g >= p[0] : g <= p[1]
        }
        return nil
    }

    /// Intention to treat: every day counts by its lot, kept or not.
    public static func evaluate(_ e: Experiment, data: (String) -> ExperimentDayData?) -> [FactorEvaluation] {
        e.factors.map { f in
            var rule: [Double] = []
            var control: [Double] = []
            var keptDays = 0
            var knownDays = 0
            for day in e.days {
                if let k = kept(f, day: day, data: data(day)) {
                    knownDays += 1
                    if k { keptDays += 1 }
                }
                guard let y = data(DayKey.adding(f.lag, to: day))?.rating else { continue }
                if f.isRuleDay(day) { rule.append(y) } else { control.append(y) }
            }
            let d = Stats.welch(rule, control)
            return FactorEvaluation(factor: f, difference: d, verdict: d.map(ExperimentVerdict.of), measured: rule.count + control.count,
                                    keptDays: keptDays, knownDays: knownDays)
        }
    }

    /// Complete when every outcome day up to the last one has a rating, or three days after it with at least 80 % rated.
    public static func isComplete(_ e: Experiment, today: String, data: (String) -> ExperimentDayData?) -> Bool {
        if e.status == "ausgewertet" { return true }
        guard today > e.end else { return false }
        var total = 0
        var rated = 0
        for f in e.factors {
            for day in e.days {
                total += 1
                if data(DayKey.adding(f.lag, to: day))?.rating != nil { rated += 1 }
            }
        }
        guard total > 0 else { return false }
        if rated == total { return true }
        let grace = DayKey.adding(3, to: e.lastOutcomeDay)
        return today > grace && Double(rated) >= 0.8 * Double(total)
    }

    public static func results(_ evals: [FactorEvaluation]) -> [FactorResult] {
        evals.compactMap { ev in
            guard let d = ev.difference, let v = ev.verdict else { return nil }
            return FactorResult(key: ev.factor.key, diff: d.diff, lo: d.lo, hi: d.hi, nRule: d.nA, nControl: d.nB, verdict: v.rawValue)
        }
    }

    /// Minimum effect that 80 % power would find, for a given spread of the rating and days per side (normal approximation).
    public static func detectableEffect(sd: Double, perSide: Int) -> Double {
        guard perSide >= 2 else { return .infinity }
        let se = sd * (2.0 / Double(perSide)).squareRoot()
        return (Stats.t975(Double(2 * perSide - 2)) + 0.84) * se
    }
}

// MARK: - Levers

/// A confirmed effect from a finished experiment, valid for twelve weeks.
public struct Lever: Hashable, Sendable, Identifiable {
    public var id: String
    public var label: String
    public var factorKey: String
    public var check: String
    public var lag: Int
    public var effect: Double
    public var lo: Double
    public var hi: Double
    public var experimentTitle: String
    public var experimentId: String
    public var tested: String
    public var validUntil: String
    public var keptDays: Int?
    public var totalDays: Int?
}

public enum LeverRegister {
    public static let validityDays = 84

    public static func levers(_ experiments: [Experiment], today: String) -> (active: [Lever], expired: [Lever], refuted: [(Experiment, FactorResult)]) {
        var active: [Lever] = []
        var expired: [Lever] = []
        var refuted: [(Experiment, FactorResult)] = []
        for e in experiments where e.status == "ausgewertet" {
            for r in e.results {
                guard let f = e.factors.first(where: { $0.key == r.key }) else { continue }
                if r.verdict == ExperimentVerdict.bestaetigt.rawValue {
                    let until = DayKey.adding(validityDays, to: e.lastOutcomeDay)
                    let lever = Lever(id: "\(e.id).\(f.key)", label: f.label, factorKey: f.key, check: f.check, lag: f.lag, effect: r.diff,
                                      lo: r.lo, hi: r.hi, experimentTitle: e.title, experimentId: e.id,
                                      tested: "\(DayKey.shortGerman(e.start))–\(DayKey.shortGerman(e.end))", validUntil: until,
                                      keptDays: nil, totalDays: e.length)
                    if until >= today { active.append(lever) } else { expired.append(lever) }
                } else if r.verdict == ExperimentVerdict.widerlegt.rawValue || r.verdict == ExperimentVerdict.keinHinweis.rawValue {
                    refuted.append((e, r))
                }
            }
        }
        // Newest test of the same factor wins.
        var seen = Set<String>()
        active = active.sorted { $0.validUntil > $1.validUntil }.filter { seen.insert($0.factorKey).inserted }
        return (active.sorted { $0.effect > $1.effect }, expired, refuted)
    }
}

// MARK: - Templates

public struct ExperimentTemplate: Hashable, Sendable, Identifiable {
    public var factor: ExperimentFactor
    public var summary: String
    public var id: String { factor.key }

    public init(factor: ExperimentFactor, summary: String) {
        self.factor = factor
        self.summary = summary
    }

    public static func habit(_ h: HabitConfig, lag: Int) -> ExperimentTemplate {
        let outcome = lag == 0 ? "die Note desselben Tages" : "die Note am Folgetag"
        let f = ExperimentFactor(key: h.key, label: h.label, hypothesis: "\(h.label) hebt \(outcome).",
                                 rule: "\(h.label) erledigen", control: "Kein \(h.label) an diesem Tag", lag: lag, check: "habit:\(h.key)")
        return ExperimentTemplate(factor: f, summary: "Wird über das Häkchen geprüft.")
    }

    /// Built-in starting points; habits come from the user's own list.
    public static func builtIn(habits: [HabitConfig]) -> [ExperimentTemplate] {
        var out: [ExperimentTemplate] = [
            ExperimentTemplate(factor: ExperimentFactor(key: "lauf", label: "Lauf vor 17 Uhr",
                                                        hypothesis: "Ein Lauf, der vor 17 Uhr beginnt, hebt die Note desselben Abends.",
                                                        rule: "Lauf vor 17 Uhr starten, Strecke frei", control: "Kein Lauf an diesem Tag",
                                                        lag: 0, check: "manual"),
                               summary: "Du bestätigst abends, ob es geklappt hat."),
            ExperimentTemplate(factor: ExperimentFactor(key: "protein", label: "Protein ab 120 g",
                                                        hypothesis: "Mindestens 120 g Protein heben die Note am Folgetag.",
                                                        rule: "Mindestens 120 g Protein", control: "Höchstens 90 g Protein, sonst normal essen",
                                                        lag: 1, check: "protein:120:90"),
                               summary: "Wird aus der Ernährung gelesen."),
            ExperimentTemplate(factor: ExperimentFactor(key: "handy", label: "Handy ab 22 Uhr weg",
                                                        hypothesis: "Liegt das Handy ab 22 Uhr außer Reichweite, ist die Note am Folgetag höher.",
                                                        rule: "Ab 22 Uhr Handy außer Reichweite", control: "Wie immer", lag: 1, check: "manual"),
                               summary: "Du bestätigst am Morgen danach."),
            ExperimentTemplate(factor: ExperimentFactor(key: "morgenaufgabe", label: "Aufgabe vor der Schule",
                                                        hypothesis: "Eine dringende und wichtige Aufgabe vor Schulbeginn hebt die Abendnote.",
                                                        rule: "Vor der ersten Stunde eine Q1-Aufgabe erledigen", control: "Keine Aufgabe vor der Schule",
                                                        lag: 0, check: "manual"),
                               summary: "Du bestätigst abends."),
        ]
        for h in habits where h.key != "food" {
            out.append(habit(h, lag: h.key == "gym" || h.key == "laufen" ? 1 : 0))
        }
        return out
    }
}
