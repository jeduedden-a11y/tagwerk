import Foundation

// MARK: - Muscles

/// Muscle groups as the body map draws them, front and back.
public enum Muscle: String, Codable, CaseIterable, Sendable, Identifiable {
    case brust, schulterVorne, schulterSeite, schulterHinten, bizeps, trizeps, unterarme, bauch, seitlicherBauch
    case obererRuecken, latissimus, untererRuecken, gesaess, quadrizeps, beinbeuger, adduktoren, waden

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .brust: return "Brust"
        case .schulterVorne: return "Vordere Schulter"
        case .schulterSeite: return "Seitliche Schulter"
        case .schulterHinten: return "Hintere Schulter"
        case .bizeps: return "Bizeps"
        case .trizeps: return "Trizeps"
        case .unterarme: return "Unterarme"
        case .bauch: return "Bauch"
        case .seitlicherBauch: return "Seitlicher Bauch"
        case .obererRuecken: return "Oberer Rücken"
        case .latissimus: return "Latissimus"
        case .untererRuecken: return "Unterer Rücken"
        case .gesaess: return "Gesäß"
        case .quadrizeps: return "Quadrizeps"
        case .beinbeuger: return "Beinbeuger"
        case .adduktoren: return "Adduktoren"
        case .waden: return "Waden"
        }
    }

    /// Seen from the front, from the back, or both (shoulders, calves).
    public var onFront: Bool {
        switch self {
        case .brust, .schulterVorne, .schulterSeite, .bizeps, .unterarme, .bauch, .seitlicherBauch, .quadrizeps, .adduktoren, .waden: return true
        default: return false
        }
    }

    public var onBack: Bool {
        switch self {
        case .schulterHinten, .schulterSeite, .trizeps, .obererRuecken, .latissimus, .untererRuecken, .gesaess, .beinbeuger, .waden, .unterarme: return true
        default: return false
        }
    }

    /// Weekly working sets that count as enough for growth, as a common rule of thumb (not a prescription).
    public static let weeklyRange = 10.0...20.0
}

// MARK: - Exercises

public enum Equipment: String, Codable, CaseIterable, Sendable {
    case langhantel, kurzhantel, maschine, kabel, koerpergewicht, sonstiges

    public var label: String {
        switch self {
        case .langhantel: return "Langhantel"
        case .kurzhantel: return "Kurzhantel"
        case .maschine: return "Maschine"
        case .kabel: return "Kabelzug"
        case .koerpergewicht: return "Körpergewicht"
        case .sonstiges: return "Sonstiges"
        }
    }

    /// Smallest sensible step for the next weight.
    public var increment: Double {
        switch self {
        case .langhantel: return 2.5
        case .kurzhantel: return 2
        case .maschine, .kabel: return 5
        case .koerpergewicht: return 2.5
        case .sonstiges: return 2.5
        }
    }
}

public struct Exercise: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var equipment: Equipment
    public var primary: [Muscle]
    public var secondary: [Muscle]
    /// Target repetitions for double progression.
    public var repRange: ClosedRange<Int>
    /// Counts toward the strength curve (heavy compound lifts).
    public var compound: Bool

    public init(id: String, name: String, equipment: Equipment, primary: [Muscle], secondary: [Muscle] = [], repRange: ClosedRange<Int>? = nil, compound: Bool = false) {
        self.id = id
        self.name = name
        self.equipment = equipment
        self.primary = primary
        self.secondary = secondary
        self.repRange = repRange ?? (compound ? 5...8 : 8...12)
        self.compound = compound
    }

    enum CodingKeys: String, CodingKey { case id, name, equipment, primary, secondary, repLow, repHigh, compound }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = (try? c.decode(String.self, forKey: .name)) ?? id
        equipment = (try? c.decode(Equipment.self, forKey: .equipment)) ?? .sonstiges
        primary = (try? c.decode([Muscle].self, forKey: .primary)) ?? []
        secondary = (try? c.decode([Muscle].self, forKey: .secondary)) ?? []
        let lo = (try? c.decode(Int.self, forKey: .repLow)) ?? 8
        let hi = (try? c.decode(Int.self, forKey: .repHigh)) ?? 12
        repRange = min(lo, hi)...max(lo, hi)
        compound = (try? c.decode(Bool.self, forKey: .compound)) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(equipment, forKey: .equipment)
        try c.encode(primary, forKey: .primary)
        try c.encode(secondary, forKey: .secondary)
        try c.encode(repRange.lowerBound, forKey: .repLow)
        try c.encode(repRange.upperBound, forKey: .repHigh)
        try c.encode(compound, forKey: .compound)
    }
}

public enum ExerciseLibrary {
    /// The built-in list; machines are named by what they train, the studio's model name goes into the exercise's machine field.
    public static let all: [Exercise] = [
        // Push
        Exercise(id: "bankdruecken", name: "Bankdrücken", equipment: .langhantel, primary: [.brust], secondary: [.schulterVorne, .trizeps], compound: true),
        Exercise(id: "schraegbank-kh", name: "Schrägbankdrücken", equipment: .kurzhantel, primary: [.brust, .schulterVorne], secondary: [.trizeps], repRange: 6...10),
        Exercise(id: "brustpresse", name: "Brustpresse", equipment: .maschine, primary: [.brust], secondary: [.schulterVorne, .trizeps], repRange: 8...12),
        Exercise(id: "butterfly", name: "Butterfly", equipment: .maschine, primary: [.brust], secondary: [.schulterVorne], repRange: 10...15),
        Exercise(id: "kabel-crossover", name: "Kabel-Crossover", equipment: .kabel, primary: [.brust], repRange: 10...15),
        Exercise(id: "dips", name: "Dips", equipment: .koerpergewicht, primary: [.brust, .trizeps], secondary: [.schulterVorne], repRange: 6...12),
        Exercise(id: "liegestuetze", name: "Liegestütze", equipment: .koerpergewicht, primary: [.brust], secondary: [.trizeps, .schulterVorne], repRange: 10...20),
        Exercise(id: "schulterdruecken-kh", name: "Schulterdrücken", equipment: .kurzhantel, primary: [.schulterVorne], secondary: [.schulterSeite, .trizeps], repRange: 6...10, compound: true),
        Exercise(id: "schulterpresse", name: "Schulterpresse", equipment: .maschine, primary: [.schulterVorne], secondary: [.schulterSeite, .trizeps], repRange: 8...12),
        Exercise(id: "seitheben", name: "Seitheben", equipment: .kurzhantel, primary: [.schulterSeite], repRange: 12...20),
        Exercise(id: "seitheben-kabel", name: "Seitheben am Kabel", equipment: .kabel, primary: [.schulterSeite], repRange: 12...20),
        Exercise(id: "trizeps-kabel", name: "Trizepsdrücken am Kabel", equipment: .kabel, primary: [.trizeps], repRange: 10...15),
        Exercise(id: "stirndruecken", name: "Stirndrücken (SZ)", equipment: .langhantel, primary: [.trizeps], repRange: 8...12),
        Exercise(id: "trizeps-ueberkopf", name: "Trizeps über Kopf", equipment: .kabel, primary: [.trizeps], repRange: 10...15),
        // Pull
        Exercise(id: "klimmzuege", name: "Klimmzüge", equipment: .koerpergewicht, primary: [.latissimus], secondary: [.bizeps, .obererRuecken], repRange: 5...10, compound: true),
        Exercise(id: "latzug", name: "Latzug", equipment: .kabel, primary: [.latissimus], secondary: [.bizeps, .obererRuecken], repRange: 8...12),
        Exercise(id: "rudern-lh", name: "Langhantelrudern", equipment: .langhantel, primary: [.obererRuecken, .latissimus], secondary: [.bizeps, .schulterHinten, .untererRuecken], compound: true),
        Exercise(id: "kabelrudern", name: "Kabelrudern sitzend", equipment: .kabel, primary: [.obererRuecken, .latissimus], secondary: [.bizeps, .schulterHinten], repRange: 8...12),
        Exercise(id: "rudermaschine", name: "Rudermaschine", equipment: .maschine, primary: [.obererRuecken, .latissimus], secondary: [.bizeps, .schulterHinten], repRange: 8...12),
        Exercise(id: "face-pulls", name: "Face Pulls", equipment: .kabel, primary: [.schulterHinten, .obererRuecken], repRange: 12...20),
        Exercise(id: "reverse-butterfly", name: "Reverse Butterfly", equipment: .maschine, primary: [.schulterHinten], secondary: [.obererRuecken], repRange: 12...20),
        Exercise(id: "kreuzheben", name: "Kreuzheben", equipment: .langhantel, primary: [.untererRuecken, .gesaess, .beinbeuger], secondary: [.obererRuecken, .unterarme, .quadrizeps], repRange: 3...6, compound: true),
        Exercise(id: "rumaenisches-kh", name: "Rumänisches Kreuzheben", equipment: .langhantel, primary: [.beinbeuger, .gesaess], secondary: [.untererRuecken], repRange: 6...10),
        Exercise(id: "hyperextensions", name: "Hyperextensions", equipment: .koerpergewicht, primary: [.untererRuecken], secondary: [.gesaess, .beinbeuger], repRange: 10...15),
        Exercise(id: "bizeps-kh", name: "Bizepscurls", equipment: .kurzhantel, primary: [.bizeps], secondary: [.unterarme], repRange: 8...12),
        Exercise(id: "hammercurls", name: "Hammercurls", equipment: .kurzhantel, primary: [.bizeps, .unterarme], repRange: 8...12),
        Exercise(id: "bizeps-kabel", name: "Bizepscurls am Kabel", equipment: .kabel, primary: [.bizeps], repRange: 10...15),
        Exercise(id: "sz-curls", name: "SZ-Curls", equipment: .langhantel, primary: [.bizeps], secondary: [.unterarme], repRange: 8...12),
        // Legs
        Exercise(id: "kniebeuge", name: "Kniebeuge", equipment: .langhantel, primary: [.quadrizeps, .gesaess], secondary: [.adduktoren, .untererRuecken], compound: true),
        Exercise(id: "beinpresse", name: "Beinpresse", equipment: .maschine, primary: [.quadrizeps, .gesaess], secondary: [.adduktoren], repRange: 8...12),
        Exercise(id: "hackenschmidt", name: "Hackenschmidt", equipment: .maschine, primary: [.quadrizeps], secondary: [.gesaess], repRange: 8...12),
        Exercise(id: "ausfallschritte", name: "Ausfallschritte", equipment: .kurzhantel, primary: [.quadrizeps, .gesaess], secondary: [.adduktoren], repRange: 8...12),
        Exercise(id: "bulgarian", name: "Bulgarische Kniebeuge", equipment: .kurzhantel, primary: [.quadrizeps, .gesaess], repRange: 8...12),
        Exercise(id: "beinstrecker", name: "Beinstrecker", equipment: .maschine, primary: [.quadrizeps], repRange: 10...15),
        Exercise(id: "beinbeuger-liegend", name: "Beinbeuger liegend", equipment: .maschine, primary: [.beinbeuger], repRange: 10...15),
        Exercise(id: "beinbeuger-sitzend", name: "Beinbeuger sitzend", equipment: .maschine, primary: [.beinbeuger], repRange: 10...15),
        Exercise(id: "hip-thrust", name: "Hip Thrust", equipment: .langhantel, primary: [.gesaess], secondary: [.beinbeuger], repRange: 8...12),
        Exercise(id: "adduktoren", name: "Adduktorenmaschine", equipment: .maschine, primary: [.adduktoren], repRange: 12...15),
        Exercise(id: "abduktoren", name: "Abduktorenmaschine", equipment: .maschine, primary: [.gesaess], repRange: 12...15),
        Exercise(id: "wadenheben-stehend", name: "Wadenheben stehend", equipment: .maschine, primary: [.waden], repRange: 10...15),
        Exercise(id: "wadenheben-sitzend", name: "Wadenheben sitzend", equipment: .maschine, primary: [.waden], repRange: 12...20),
        // Core
        Exercise(id: "kabel-crunch", name: "Kabel-Crunch", equipment: .kabel, primary: [.bauch], repRange: 10...15),
        Exercise(id: "beinheben", name: "Beinheben hängend", equipment: .koerpergewicht, primary: [.bauch], secondary: [.seitlicherBauch], repRange: 8...15),
        Exercise(id: "crunches", name: "Crunches", equipment: .koerpergewicht, primary: [.bauch], repRange: 15...25),
        Exercise(id: "russian-twist", name: "Russian Twist", equipment: .koerpergewicht, primary: [.seitlicherBauch], secondary: [.bauch], repRange: 15...25),
        Exercise(id: "bauchmaschine", name: "Bauchmaschine", equipment: .maschine, primary: [.bauch], repRange: 10...15),
    ]

    public static func find(_ id: String, custom: [Exercise] = []) -> Exercise? {
        custom.first { $0.id == id } ?? all.first { $0.id == id }
    }

    /// The default lead lifts: they rotate, one per training, and draw the strength curve.
    public static let defaultLeads = ["bankdruecken", "kniebeuge", "kreuzheben", "rudern-lh"]

    public static func search(_ query: String, custom: [Exercise] = []) -> [Exercise] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let list = custom + all
        guard !q.isEmpty else { return list }
        return list.filter { e in
            e.name.lowercased().contains(q) || e.equipment.label.lowercased().contains(q)
                || e.primary.contains { $0.label.lowercased().contains(q) }
        }
    }
}

// MARK: - Workouts (wire format, mirrored in bridge/src/gym.ts)

public struct WorkoutSet: Codable, Hashable, Sendable {
    public var kg: Double
    public var reps: Int
    /// Repetitions in reserve, if the user notes it.
    public var rir: Int?
    public var warmup: Bool

    public init(kg: Double, reps: Int, rir: Int? = nil, warmup: Bool = false) {
        self.kg = kg
        self.reps = reps
        self.rir = rir
        self.warmup = warmup
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kg = (try? c.decode(Double.self, forKey: .kg)) ?? 0
        reps = (try? c.decode(Int.self, forKey: .reps)) ?? 0
        rir = try? c.decodeIfPresent(Int.self, forKey: .rir)
        warmup = (try? c.decode(Bool.self, forKey: .warmup)) ?? false
    }

    /// Epley, only for 1 to 12 repetitions where it is reasonably close.
    public var e1rm: Double? {
        guard kg > 0, (1...12).contains(reps) else { return nil }
        return reps == 1 ? kg : kg * (1 + Double(reps) / 30)
    }
}

public struct WorkoutExercise: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var exerciseId: String
    public var name: String
    public var equipment: Equipment
    /// The studio's machine or variant: "Gym80 Brustpresse".
    public var machine: String?
    /// Seat, pin or cable height: "Sitz 4, Polster 2".
    public var setting: String?
    public var primary: [Muscle]
    public var secondary: [Muscle]
    public var sets: [WorkoutSet]
    public var note: String?

    public init(id: String = UUID().uuidString.lowercased(), exercise: Exercise, machine: String? = nil, setting: String? = nil, sets: [WorkoutSet] = [], note: String? = nil) {
        self.id = id
        exerciseId = exercise.id
        name = exercise.name
        equipment = exercise.equipment
        self.machine = machine
        self.setting = setting
        primary = exercise.primary
        secondary = exercise.secondary
        self.sets = sets
        self.note = note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString.lowercased()
        exerciseId = (try? c.decode(String.self, forKey: .exerciseId)) ?? "eigene"
        name = (try? c.decode(String.self, forKey: .name)) ?? "Übung"
        equipment = (try? c.decode(Equipment.self, forKey: .equipment)) ?? .sonstiges
        machine = try? c.decodeIfPresent(String.self, forKey: .machine)
        setting = try? c.decodeIfPresent(String.self, forKey: .setting)
        primary = (try? c.decode([Muscle].self, forKey: .primary)) ?? []
        secondary = (try? c.decode([Muscle].self, forKey: .secondary)) ?? []
        sets = (try? c.decode([WorkoutSet].self, forKey: .sets)) ?? []
        note = try? c.decodeIfPresent(String.self, forKey: .note)
    }

    public var workingSets: [WorkoutSet] { sets.filter { !$0.warmup && $0.reps > 0 } }
    /// The heaviest working set by estimated one-repetition maximum.
    public var topSet: WorkoutSet? { workingSets.max { ($0.e1rm ?? 0) < ($1.e1rm ?? 0) } }
    public var volume: Double { workingSets.reduce(0) { $0 + $1.kg * Double($1.reps) } }
}

public struct Workout: Codable, Hashable, Sendable, Identifiable {
    public var workoutId: String
    public var path: String?
    public var date: String
    /// "17:30"
    public var start: String?
    public var minutes: Int?
    public var exercises: [WorkoutExercise]
    public var notes: String?
    /// The lead lift of this training (exerciseId).
    public var lead: String?

    public var id: String { workoutId }

    public init(workoutId: String, path: String? = nil, date: String, start: String? = nil, minutes: Int? = nil,
                exercises: [WorkoutExercise] = [], notes: String? = nil, lead: String? = nil) {
        self.workoutId = workoutId
        self.path = path
        self.date = date
        self.start = start
        self.minutes = minutes
        self.exercises = exercises
        self.notes = notes
        self.lead = lead
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        workoutId = (try? c.decode(String.self, forKey: .workoutId)) ?? UUID().uuidString.lowercased()
        path = try? c.decodeIfPresent(String.self, forKey: .path)
        date = try c.decode(String.self, forKey: .date)
        start = try? c.decodeIfPresent(String.self, forKey: .start)
        minutes = try? c.decodeIfPresent(Int.self, forKey: .minutes)
        exercises = (try? c.decode([WorkoutExercise].self, forKey: .exercises)) ?? []
        notes = try? c.decodeIfPresent(String.self, forKey: .notes)
        lead = try? c.decodeIfPresent(String.self, forKey: .lead)
    }

    public var workingSets: Int { exercises.reduce(0) { $0 + $1.workingSets.count } }
    public var volume: Double { exercises.reduce(0) { $0 + $1.volume } }

    /// Working sets per muscle: primary muscles count a full set, secondary ones half.
    public var setsPerMuscle: [Muscle: Double] {
        var out: [Muscle: Double] = [:]
        for e in exercises {
            let n = Double(e.workingSets.count)
            guard n > 0 else { continue }
            for m in e.primary { out[m, default: 0] += n }
            for m in e.secondary where !e.primary.contains(m) { out[m, default: 0] += n / 2 }
        }
        return out
    }

    /// The lead lift's heaviest set: "Bankdrücken 62,5 × 7".
    public var leadSet: (exercise: WorkoutExercise, set: WorkoutSet)? {
        guard let lead, let e = exercises.first(where: { $0.exerciseId == lead }), let s = e.topSet else { return nil }
        return (e, s)
    }
}

// MARK: - Analysis

public enum StrengthStats {
    /// Sets per muscle in the seven days up to `today`.
    public static func weeklySets(_ workouts: [Workout], today: String, days: Int = 7) -> [Muscle: Double] {
        let from = DayKey.adding(-(days - 1), to: today)
        var out: [Muscle: Double] = [:]
        for w in workouts where w.date >= from && w.date <= today {
            for (m, n) in w.setsPerMuscle { out[m, default: 0] += n }
        }
        return out
    }

    /// Day a muscle was last trained as primary or secondary.
    public static func lastTrained(_ workouts: [Workout], muscle: Muscle) -> String? {
        workouts.filter { w in w.exercises.contains { !$0.workingSets.isEmpty && ($0.primary.contains(muscle) || $0.secondary.contains(muscle)) } }
            .map(\.date).max()
    }

    /// Recovery after the rule of thumb of 48 hours per hard session (72 after ten sets or more for the muscle).
    public static func isRecovered(_ workouts: [Workout], muscle: Muscle, today: String) -> Bool {
        guard let last = lastTrained(workouts, muscle: muscle), let gap = DayKey.distance(from: last, to: today) else { return true }
        let sets = workouts.filter { $0.date == last }.reduce(0.0) { $0 + ($1.setsPerMuscle[muscle] ?? 0) }
        return gap >= (sets >= 10 ? 3 : 2)
    }

    /// The previous time an exercise was done, before `day`: the "ghost" to beat.
    public static func previous(_ workouts: [Workout], exerciseId: String, before day: String) -> (date: String, exercise: WorkoutExercise)? {
        let earlier = workouts.filter { $0.date < day }.sorted { $0.date > $1.date }
        for w in earlier {
            if let e = w.exercises.first(where: { $0.exerciseId == exerciseId && !$0.workingSets.isEmpty }) { return (w.date, e) }
        }
        return nil
    }

    /// Double progression: when every working set reached the top of the range, add the smallest step; else aim for one more repetition.
    public static func suggestion(last: WorkoutExercise, exercise: Exercise) -> (kg: Double, reps: Int, text: String)? {
        let sets = last.workingSets
        guard let top = sets.map(\.kg).max(), top > 0 else { return nil }
        let atTop = sets.filter { $0.kg == top }
        let reachedTop = !atTop.isEmpty && atTop.allSatisfy { $0.reps >= exercise.repRange.upperBound }
        if reachedTop {
            let next = top + exercise.equipment.increment
            return (next, exercise.repRange.lowerBound, "Alle Sätze am oberen Ende: \(StrengthFormat.kg(next)) kg × \(exercise.repRange.lowerBound) versuchen.")
        }
        let best = atTop.map(\.reps).max() ?? exercise.repRange.lowerBound
        let target = min(exercise.repRange.upperBound, best + 1)
        return (top, target, "Gleiches Gewicht, \(target) Wiederholungen anpeilen.")
    }

    /// Next lead lift: the one trained longest ago from the user's rotation.
    public static func nextLead(_ workouts: [Workout], leads: [String]) -> String? {
        guard !leads.isEmpty else { return nil }
        var last: [String: String] = [:]
        for w in workouts {
            guard let l = w.lead else { continue }
            if (last[l] ?? "") < w.date { last[l] = w.date }
        }
        return leads.min { (last[$0] ?? "") < (last[$1] ?? "") }
    }

    /// Estimated one-repetition maximum of each training of an exercise, oldest first.
    public static func curve(_ workouts: [Workout], exerciseId: String) -> [(date: String, e1rm: Double)] {
        workouts.sorted { $0.date < $1.date }.compactMap { w in
            guard let e = w.exercises.first(where: { $0.exerciseId == exerciseId }), let v = e.topSet?.e1rm else { return nil }
            return (w.date, v)
        }
    }

    /// Change of the curve in percent per week over the last `days`; nil with fewer than three points.
    public static func trend(_ points: [(date: String, e1rm: Double)], today: String, days: Int = 56) -> Double? {
        let from = DayKey.adding(-days, to: today)
        let recent = points.filter { $0.date >= from }
        guard recent.count >= 3, let mean = Stats.mean(recent.map(\.e1rm)), mean > 0 else { return nil }
        let pts = recent.compactMap { p in DayKey.distance(from: from, to: p.date).map { (x: Double($0), y: p.e1rm) } }
        guard let fit = Stats.linearFit(pts) else { return nil }
        return fit.slope * 7 / mean * 100
    }
}

public enum StrengthFormat {
    /// Up to two decimals, so 1,25-kg plates stay exact: "61,25", "62,5", "60".
    public static func kg(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        if r == r.rounded() { return String(Int(r)) }
        return (r * 10 == (r * 10).rounded()) ? StatsFormat.decimal(r, digits: 1) : StatsFormat.decimal(r, digits: 2)
    }

    /// "62,5 × 7"
    public static func set(_ s: WorkoutSet) -> String {
        s.kg > 0 ? "\(kg(s.kg)) × \(s.reps)" : "\(s.reps) Wdh."
    }
}

// MARK: - The weekly regulator

/// Sunday's suggestion for the calorie target: the scale says how fast the weight moves, the lead lifts say
/// whether the deficit costs strength. The user confirms; nothing changes on its own.
public struct RegulatorAdvice: Hashable, Sendable {
    public var kcal: Double
    public var proteinPerKg: Double?
    public var text: String
}

public enum Regulator {
    /// `weightRate`: kg per week from the trend (negative = losing); `goalRate`: planned kg per week; `strength`: trend of each lead lift in % per week.
    public static func advice(weightRate: Double?, goalRate: Double, strength: [String: Double], proteinPerKg: Double) -> RegulatorAdvice? {
        guard let rate = weightRate else { return nil }
        let falling = strength.filter { $0.value <= -1.0 }
        let losing = rate < -0.05
        if losing && !falling.isEmpty {
            let names = falling.keys.sorted().compactMap { ExerciseLibrary.find($0)?.name }.joined(separator: ", ")
            let protein = min(2.4, proteinPerKg + 0.2)
            return RegulatorAdvice(kcal: 150, proteinPerKg: protein,
                                   text: "Das Gewicht fällt (\(StatsFormat.signed(rate)) kg pro Woche), aber \(names) \(falling.count == 1 ? "wird" : "werden") schwächer. Defizit um 150 kcal verkleinern und Protein auf \(StatsFormat.decimal(protein)) g je kg anheben.")
        }
        // Compare with the plan: 0.15 kg per week of tolerance.
        let gap = rate - goalRate
        guard abs(gap) >= 0.15 else {
            if losing, !strength.isEmpty {
                return RegulatorAdvice(kcal: 0, proteinPerKg: nil, text: "Gewicht fällt wie geplant und die Leitübungen halten ihre Kraft. Ziel so lassen.")
            }
            return nil
        }
        let kcal = (-gap * NutritionCalculatorConstants.kcalPerKg / 7 / 50).rounded() * 50
        let clamped = max(-300, min(300, kcal))
        guard abs(clamped) >= 50 else { return nil }
        let dir = clamped > 0 ? "erhöhen" : "senken"
        return RegulatorAdvice(kcal: clamped, proteinPerKg: nil,
                               text: "Trend \(StatsFormat.signed(rate)) kg pro Woche, geplant \(StatsFormat.signed(goalRate)) kg. Kalorienziel um \(Int(abs(clamped))) kcal \(dir).")
    }
}

/// 7.700 kcal per kilogram, as in the nutrition calculator (kept here so the core files stay independent).
public enum NutritionCalculatorConstants {
    public static let kcalPerKg = 7700.0
}
