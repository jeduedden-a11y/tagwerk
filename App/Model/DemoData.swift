import Foundation
import TagwerkCore

/// Sample content for simulator screenshots (launch argument -TWDemo YES). Never syncs.
enum DemoData {
    static func state(now: Date = Date()) -> AppState {
        var s = AppState()
        let today = DayKey.today(now)
        let ratings: [Double] = [6.3, 6.1, 5.3, 5.1, 7.3, 5.3, 4.3, 5.2, 5.3, 4.8, 6.9, 7.1, 7.6, 8.2, 6.4, 5.9, 7.2, 7.8, 8.7, 6.5,
                                 7.1, 6.2, 5.4, 6.7, 7.9, 8.4, 9.1, 6.9, 7.2, 6.1]
        var rng = SplitMix64(seed: 7)
        for (i, r) in ratings.enumerated() {
            let key = DayKey.adding(-(i + 1), to: today)
            var d = DayEntry(date: key)
            d.rating = RatingScale.format(r)
            d.ratingSource = .manual
            d.habits = [
                "reading": i % 3 == 0,
                "writing": i % 4 == 1,
                "gym": i % 2 == 0 || i % 7 == 3,
                "food": i % 9 != 4,
                "laufen": i % 6 == 2,
            ]
            if i % 2 == 0 { d.weight = String(format: "%.1f", 71.9 - Double(i) * 0.02 + Double(Int.random(in: -3...3, using: &rng)) / 10) }
            s.days[key] = d
        }
        var t = DayEntry(date: today)
        t.habits = ["reading": false, "writing": true, "gym": false, "food": false, "laufen": true]
        t.autoHabits = ["laufen"]
        t.journal = "Morgens 5 km am Fluss gelaufen, danach drei Aufgaben aus dem Übungspaket geschafft. Nachmittags Teamtreffen, etwas zäh, aber der Entwurf steht."
        t.rating = "7.4"
        t.ratingAI = "7.4"
        t.ratingSource = .ai
        t.ratingReason = "Du warst laufen und hast Mathe geschafft; das zähe Treffen drückt etwas, insgesamt über deinem Schnitt von 6,6."
        t.aiProvider = "Claude (claude-haiku-5-5)"
        t.weight = "71.6"
        s.days[today] = t

        func task(_ title: String, _ dateOffset: Int?, _ wichtig: Bool, _ done: Bool = false) -> TaskItem {
            var t = TaskItem(id: UUID().uuidString, taskId: nil, path: "01 Leben/Tasks/\(title).md", title: title, created: DayKey.adding(-10, to: today),
                             date: dateOffset.map { DayKey.adding($0, to: today) }, completed: done, wichtig: wichtig, notes: nil)
            if done { t.completedOn = DayKey.adding(-1, to: today) }
            return t
        }
        s.tasks = [
            task("Reise bezahlen", 2, true),
            task("Präsentation vorbereiten", 4, true),
            task("Bewerbung nachfassen", 12, true),
            task("Fahrradschloss kaufen", 1, false),
            task("Buch zurückgeben", -2, false),
            task("Leseliste sortieren", nil, false),
            task("Reisepass", -5, true, true),
        ]
        s.suggestions = [
            Suggestion(id: "demo-1", mailbox: "Schule", subject: "Einladung zur Teamsitzung", from: "Teamleitung", receivedAt: now.addingTimeInterval(-3600 * 5),
                       title: "Teamsitzung", date: DayKey.adding(11, to: today), startTime: "13:30", endTime: "15:00", allDay: false,
                       location: "Raum 204", confidence: 0.92, context: "die nächste Teamsitzung findet am Donnerstag von 13:30 bis 15:00 Uhr in Raum 204 statt."),
            Suggestion(id: "demo-2", mailbox: "Gmail", subject: "Kursprogramm: Termine im Wintersemester", from: "Volkshochschule", receivedAt: now.addingTimeInterval(-86_400),
                       title: "Frist: Prüfungsanmeldung", date: DayKey.adding(19, to: today), startTime: nil, endTime: nil, allDay: true,
                       location: nil, confidence: 0.81, context: "Die Anmeldung zu den Prüfungen ist bis zum genannten Datum im Portal möglich."),
            Suggestion(id: "demo-3", mailbox: "Gmail", subject: "Veranstaltungen im Dezember", from: "Kulturverein <info@kulturverein.example>",
                       receivedAt: now.addingTimeInterval(-3600 * 20), title: "Lesung in der Stadtbibliothek", date: DayKey.adding(5, to: today),
                       startTime: "19:00", endTime: nil, allDay: false, location: "Stadtbibliothek", confidence: 0.45,
                       context: "Am Freitag um 19 Uhr findet in der Stadtbibliothek eine Lesung statt, der Eintritt ist frei."),
            Suggestion(id: "demo-4", mailbox: "Schule", subject: "Wochenrückblick", from: "Schulleitung", receivedAt: now.addingTimeInterval(-3600 * 30),
                       title: "Elternabend", date: DayKey.adding(9, to: today), startTime: nil, endTime: nil, allDay: true,
                       location: nil, confidence: 0.38, context: "Der Termin für den nächsten Elternabend folgt, voraussichtlich in der zweiten Woche."),
        ]
        s.digests = [demoDigest(now: now)]
        s.settings.digestEnabled = true
        s.appointments = [
            Appointment(id: "demo-a1", title: "Teamfrühstück", date: DayKey.adding(6, to: today), startTime: "16:00", endTime: "19:00", allDay: false,
                        location: "Kantine", mailbox: "Schule", path: "01 Leben/Termine/Teamfrühstück.md"),
        ]
        // Fitness: synthetic runs, a body profile and today's meals
        let runPlan: [(Int, Double, Int)] = [(-270, 3.0, 1050), (-262, 4.1, 1420), (-250, 3.2, 1100), (-238, 5.0, 1710), (-221, 6.2, 2140),
                                              (-205, 4.0, 1300), (-190, 7.5, 2620), (-170, 5.1, 1690), (-150, 8.4, 2890), (-128, 3.0, 940),
                                              (-110, 10.0, 3420), (-96, 6.0, 1960), (-80, 12.1, 4160), (-65, 5.0, 1560), (-50, 15.0, 5050),
                                              (-36, 7.0, 2240), (-22, 10.5, 3400), (-12, 4.2, 1260), (-5, 8.0, 2510), (0, 5.02, 1633)]
        s.runs = runPlan.map { off, km, sec in
            let key = DayKey.adding(off, to: today)
            return RunRecord(id: "demo-run-\(off)", runId: nil, path: "01 Leben/Fittness/Laufen/Laufzeiten/\(key).md", date: key,
                             distanceKm: km, seconds: sec, source: off == 0 ? "gps" : nil, hasRoute: off == 0)
        }
        var profile = BodyProfile()
        profile.heightCm = 178
        profile.birthYear = 1996
        profile.bodyFat = 18
        profile.targetWeight = 75
        profile.activity = .moderate
        s.profile = profile
        let oats = FoodItem(id: "bls:demo-oats", name: "Hafer Flocken", source: .bls, per100: Nutrients(kcal: 348, protein: 13.5, fat: 6.7, carbs: 55.7, fiber: 10), defaultGrams: 50)
        let skyr = FoodItem(id: "off:demo-skyr", name: "Skyr Natur", brand: "Testmarke", barcode: "4000000000001", source: .barcode,
                            per100: Nutrients(kcal: 63, protein: 11, fat: 0.2, carbs: 4), servingGrams: 150)
        let banana = FoodItem(id: "bls:demo-banana", name: "Banane roh", source: .bls, per100: Nutrients(kcal: 79, protein: 1.3, fat: 0.4, carbs: 15.9, fiber: 2), pieceGrams: 120)
        let chicken = FoodItem(id: "bls:demo-chicken", name: "Hähnchen Brust, ohne Haut, gebraten", source: .bls, per100: Nutrients(kcal: 136, protein: 29.3, fat: 2.1, carbs: 0))
        let rice = FoodItem(id: "bls:demo-rice", name: "Reis gekocht", source: .bls, per100: Nutrients(kcal: 112, protein: 2.5, fat: 0.2, carbs: 24.6, fiber: 0.8))
        let peanut = FoodItem(id: "bls:demo-peanut", name: "Erdnussmus", source: .bls, per100: Nutrients(kcal: 620, protein: 25, fat: 50, carbs: 12, fiber: 7))
        var food = FoodDayState(date: today)
        food.entries = [
            oats.entry(grams: 90, meal: .breakfast, time: "07:20", id: "demo-f1"),
            skyr.entry(grams: 250, meal: .breakfast, time: "07:20", id: "demo-f2"),
            banana.entry(grams: 120, meal: .snack, time: "10:15", id: "demo-f3"),
            chicken.entry(grams: 180, meal: .lunch, time: "13:05", id: "demo-f4"),
            rice.entry(grams: 250, meal: .lunch, time: "13:05", id: "demo-f5"),
            peanut.entry(grams: 30, meal: .snack, time: "16:40", id: "demo-f6"),
        ]
        s.food[today] = food
        // The six days before today, so the week rings of Ernährung have a week to show: the same meals plus a dinner,
        // scaled to a share of each day's target (Thursday, the day with the 8 km run, stays below it).
        let plan: [(FoodItem, Double, Meal, String)] = [
            (oats, 90, .breakfast, "07:20"), (skyr, 250, .breakfast, "07:20"), (banana, 120, .snack, "10:15"),
            (chicken, 180, .lunch, "13:05"), (rice, 250, .lunch, "13:05"), (peanut, 30, .snack, "16:40"),
            (chicken, 150, .dinner, "19:10"), (rice, 300, .dinner, "19:10"),
        ]
        let planKcal = plan.reduce(0.0) { $0 + $1.0.per100.kcal * $1.1 / 100 }
        for (back, share) in [0.99, 1.06, 0.95, 1.02, 0.78, 0.97].enumerated() {
            let key = DayKey.adding(-(back + 1), to: today)
            let dayRuns = s.runs.filter { $0.date == key }.map { (km: $0.distanceKm, seconds: $0.seconds) }
            let goal = NutritionCalculator.targets(profile: profile, weightKg: 71.6, year: Int(key.prefix(4)) ?? 2026, runs: dayRuns).kcal
            let f = goal * share / planKcal
            var past = FoodDayState(date: key)
            past.entries = plan.enumerated().map { i, p in
                p.0.entry(grams: (p.1 * f / 5).rounded() * 5, meal: p.2, time: p.3, id: "demo-f\(back + 1)-\(i)")
            }
            s.food[key] = past
        }
        s.foodLibrary = [oats, skyr, banana, chicken, rice, peanut].enumerated().map { i, item in
            LibraryItem(item: item, uses: 6 - i, lastUsed: now.addingTimeInterval(Double(-i) * 3600), lastGrams: food.entries[i].grams)
        }
        s.bridgeFeatures = ["runs", "food", "profile", "planner", "wiki", "labor", "gym"]
        s.pluginVersion = "1.5.0"
        planner(&s, today: today)
        labor(&s, today: today)
        gym(&s, today: today)

        s.settings.github = GitHubConfig(owner: "demo", repo: "tagwerk-daten")
        s.settings.userName = "Alex"
        s.lastPush = now.addingTimeInterval(-240)
        s.lastPull = now.addingTimeInterval(-240)
        s.lastIngestAt = ISO8601DateFormatter().string(from: now.addingTimeInterval(-600))
        s.lastMailCheck = now.addingTimeInterval(-1800)
        return s
    }

    /// One running experiment (day 2 of 14) and one finished with a confirmed lever, for the screenshots.
    static func labor(_ s: inout AppState, today: String) {
        let t = ExperimentTemplate.builtIn(habits: HabitConfig.defaults)
        let run = t.first { $0.factor.key == "lauf" }!
        let protein = t.first { $0.factor.key == "protein" }!
        var running = ExperimentPlan.make(title: ExperimentPlan.title(for: [run, protein]), templates: [run, protein], start: DayKey.adding(-1, to: today),
                                          length: 14, today: DayKey.adding(-2, to: today), id: "demo-exp-0001", seed: 20261212, origin: "vorlage")
        running.factors[0].kept[DayKey.adding(-1, to: today)] = true
        var done = ExperimentPlan.make(title: "Handy ab 22 Uhr weg", templates: [t.first { $0.factor.key == "handy" }!], start: DayKey.adding(-24, to: today),
                                       length: 14, today: DayKey.adding(-25, to: today), id: "demo-exp-0002", seed: 7, origin: "vorlage")
        done.status = "ausgewertet"
        done.results = [FactorResult(key: "handy", diff: 0.74, lo: 0.21, hi: 1.27, nRule: 7, nControl: 7, verdict: "bestaetigt")]
        var gymTest = ExperimentPlan.make(title: "Gym", templates: [ExperimentTemplate.habit(HabitConfig.defaults[2], lag: 1)], start: DayKey.adding(-50, to: today),
                                          length: 14, today: DayKey.adding(-51, to: today), id: "demo-exp-0003", seed: 9, origin: "verdacht")
        gymTest.status = "ausgewertet"
        gymTest.results = [FactorResult(key: "gym", diff: 0.1, lo: -0.4, hi: 0.6, nRule: 7, nControl: 7, verdict: "keinHinweis")]
        s.experiments = [running, done, gymTest]
    }

    /// Three weeks of trainings with a rising bench press, for the body map and the strength curve.
    static func gym(_ s: inout AppState, today: String) {
        func ex(_ id: String, _ sets: [(Double, Int)], machine: String? = nil, setting: String? = nil) -> WorkoutExercise {
            WorkoutExercise(exercise: ExerciseLibrary.find(id)!, machine: machine, setting: setting,
                            sets: [WorkoutSet(kg: (sets.first?.0 ?? 20) * 0.6, reps: 10, warmup: true)] + sets.map { WorkoutSet(kg: $0.0, reps: $0.1) })
        }
        var list: [Workout] = []
        for week in 0..<4 {
            let base = Double(week) * 1.25
            let mon = DayKey.adding(-(26 - week * 7), to: today)
            list.append(Workout(workoutId: "demo-gym-a\(week)", date: mon, start: "17:30", minutes: 65, exercises: [
                ex("bankdruecken", [(57.5 + base, 8), (57.5 + base, 7), (57.5 + base, 6)]),
                ex("schulterdruecken-kh", [(18, 9), (18, 8)]),
                ex("butterfly", [(45, 12), (45, 11)], machine: "Gym80", setting: "Sitz 4"),
                ex("trizeps-kabel", [(25, 12), (25, 11)]),
            ], lead: "bankdruecken"))
            list.append(Workout(workoutId: "demo-gym-b\(week)", date: DayKey.adding(2, to: mon), start: "17:00", minutes: 70, exercises: [
                ex("kniebeuge", [(70 + base * 2, 6), (70 + base * 2, 6), (70 + base * 2, 5)]),
                ex("beinpresse", [(140, 10), (140, 10)], machine: "Technogym", setting: "Rücken 3"),
                ex("beinbeuger-sitzend", [(40, 12), (40, 11)]),
                ex("wadenheben-stehend", [(60, 12), (60, 12)]),
            ], lead: "kniebeuge"))
            list.append(Workout(workoutId: "demo-gym-c\(week)", date: DayKey.adding(4, to: mon), start: "16:30", minutes: 60, exercises: [
                ex("rudern-lh", [(50 + base, 8), (50 + base, 8)]),
                ex("latzug", [(55, 10), (55, 9)], machine: "Gym80", setting: "Knie 2"),
                ex("face-pulls", [(20, 15), (20, 14)]),
                ex("bizeps-kh", [(12, 10), (12, 9)]),
            ], lead: "rudern-lh"))
        }
        s.workouts = list.filter { $0.date < today }
    }

    /// This morning's Postfach-Resümee with invented senders: two important mails, three that can wait, three newsletters.
    static func demoDigest(now: Date) -> MailDigest {
        let morning = Calendar.current.date(bySettingHour: 6, minute: 58, second: 0, of: now) ?? now
        let created = min(morning, now.addingTimeInterval(-300))
        func item(_ id: String, _ mailbox: String, _ sender: String, _ address: String, _ subject: String, _ summary: String,
                  _ priority: DigestPriority, hoursBefore: Double, task: Bool = false, appointment: Bool = false) -> DigestItem {
            DigestItem(id: "demo-mail-\(id)", mailbox: mailbox, sender: sender, senderAddress: address, subject: subject, summary: summary,
                       priority: priority, received: created.addingTimeInterval(-hoursBefore * 3600), messageID: nil, task: task, appointment: appointment)
        }
        let items = [
            item("1", "Schule", "Teamleitung", "teamleitung@schule.example", "Einladung zur Teamsitzung",
                 "Bestätigt die nächste Teamsitzung in Raum 204 und bittet, die Folien vorher hochzuladen.", .wichtig,
                 hoursBefore: 9, task: true, appointment: true),
            item("2", "Gmail", "Volkshochschule", "kurse@vhs.example", "Kursprogramm: Termine im Wintersemester",
                 "Erinnert an die Prüfungsanmeldung im Portal; ohne Anmeldung keine Zulassung.", .wichtig, hoursBefore: 20, appointment: true),
            item("3", "Gmail", "Kim", "kim@example.org", "Fotos vom Wochenende",
                 "Schickt die Fotos vom Ausflug und fragt, ob du nächsten Monat wieder mitkommst.", .spaeter, hoursBefore: 14),
            item("4", "Schule", "Bibliothek", "bibliothek@schule.example", "Leihfrist",
                 "Zwei Bücher sind bis Freitag ausgeliehen; verlängern geht online.", .spaeter, hoursBefore: 18, task: true),
            item("5", "Gmail", "Paketdienst", "noreply@paket.example", "Ihre Sendung kommt heute",
                 "Die Lieferung kommt heute zwischen 10 und 13 Uhr.", .spaeter, hoursBefore: 3),
            item("6", "Gmail", "Sportshop", "news@sportshop.example", "Winterschlussverkauf", "Winterschlussverkauf", .werbung, hoursBefore: 11),
            item("7", "Gmail", "Streamingdienst", "newsletter@stream.example", "Neu in diesem Monat", "Neu in diesem Monat", .werbung, hoursBefore: 22),
            item("8", "Gmail", "Reiseportal", "angebote@reise.example", "Angebote für den Winter", "Angebote für den Winter", .werbung, hoursBefore: 6),
        ]
        return MailDigest(id: "demo-digest", createdAt: created, since: created.addingTimeInterval(-86_400), mailboxes: ["Schule", "Gmail"],
                          headline: "Die Teamsitzung ist bestätigt, und die Volkshochschule erinnert an die Prüfungsanmeldung.",
                          items: items, provider: "Apple Intelligence")
    }
}

/// Fixed seed so that every screenshot launch shows the same demo weights.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Planner and notes (synthetic)

extension DemoData {
    /// Two weeks of an invented timetable, a weekly lecture, an exam, own marks and messages.
    static func planner(_ s: inout AppState, today: String) {
        let monday = Planner.monday(of: today)
        // (weekday, start, end, short, long, teacher, room)
        let plan: [(Int, String, String, String, String, String, String)] = [
            (1, "07:50", "09:20", "E", "Englisch", "Mül", "A101"), (1, "09:40", "11:10", "M", "Mathematik", "Sch", "B204"),
            (1, "11:30", "13:00", "G", "Geschichte", "Ber", "A112"), (1, "13:45", "15:15", "ETH", "Ethik", "Kra", "C003"),
            (2, "07:50", "09:20", "PH", "Physik", "Lan", "N201"), (2, "09:40", "11:10", "D", "Deutsch", "Wei", "A105"),
            (2, "11:30", "13:00", "M", "Mathematik", "Sch", "B204"),
            (3, "07:50", "09:20", "CH", "Chemie", "Ott", "N104"), (3, "09:40", "11:10", "G", "Geschichte", "Ber", "A112"),
            (3, "11:30", "13:00", "E", "Englisch", "Mül", "A101"), (3, "13:45", "15:15", "SP", "Sport", "Hof", "Halle 2"),
            (4, "07:50", "09:20", "M", "Mathematik", "Sch", "B204"), (4, "09:40", "11:10", "PH", "Physik", "Lan", "N201"),
            (4, "13:45", "15:15", "CH", "Chemie", "Ott", "N104"),
            (5, "07:50", "09:20", "D", "Deutsch", "Wei", "A105"), (5, "09:40", "11:10", "G", "Geschichte", "Ber", "A112"),
        ]
        for week in 0..<2 {
            let base = Planner.adding(7 * week, to: monday)
            var list: [UntisPeriod] = []
            for p in plan {
                let day = Planner.adding(p.0 - 1, to: base)
                var period = UntisPeriod(date: day, start: p.1, end: p.2, subject: p.3, subjectLong: p.4, teacher: p.5, room: p.6)
                if week == 0 && p.0 == 2 && p.3 == "PH" {
                    period.status = .cancelled
                    period.info = "Entfall wegen Exkursion"
                }
                if week == 0 && p.0 == 5 && p.3 == "G" {
                    period.roomOld = "A112"
                    period.room = "A008"
                    period.status = .changed
                }
                if week == 0 && p.0 == 4 && p.3 == "CH" {
                    period.kind = .exam
                    period.info = "Klausur: Elektrochemie"
                }
                list.append(period)
            }
            s.untis.setWeek(base, list, today: today)
        }
        s.untis.school = UntisSchoolData(holidays: [UntisHoliday(name: "Weihnachtsferien", start: "2026-12-21", end: "2027-01-09")],
                                         units: [UntisTimeUnit(number: 1, start: "07:50", end: "08:35"), UntisTimeUnit(number: 2, start: "08:35", end: "09:20"),
                                                 UntisTimeUnit(number: 3, start: "09:40", end: "10:25"), UntisTimeUnit(number: 4, start: "10:25", end: "11:10"),
                                                 UntisTimeUnit(number: 5, start: "11:30", end: "12:15"), UntisTimeUnit(number: 6, start: "12:15", end: "13:00"),
                                                 UntisTimeUnit(number: 7, start: "13:45", end: "14:30"), UntisTimeUnit(number: 8, start: "14:30", end: "15:15")],
                                         userName: "Alex")
        s.untis.lastFetch = Date().addingTimeInterval(-300)
        s.untis.messages = [
            UntisMessage(id: 3, subject: "Exkursion Physik", preview: "Am Dienstag entfällt Physik, wir treffen uns um 8 Uhr am Bahnhof.", sender: "Lan",
                         sent: UntisDates.formatter.string(from: Date().addingTimeInterval(-7200)), read: false, attachments: false),
            UntisMessage(id: 2, subject: "Projektwoche", preview: "Die Anmeldung für die Projektwoche läuft bis Freitag.", sender: "Sekretariat",
                         sent: UntisDates.formatter.string(from: Date().addingTimeInterval(-86_400 * 2)), read: true, attachments: true),
        ]
        var lecture = Appointment(id: "demo-uni", title: "Analysis I", date: monday, startTime: "10:15", endTime: "11:45", allDay: false, location: "Hörsaal 1",
                                  path: "01 Leben/Termine/Analysis I.md")
        lecture.category = "uni"
        lecture.recur = Recurrence(days: [1, 3], until: Planner.adding(100, to: monday))
        var tutorial = Appointment(id: "demo-tut", title: "Übung Analysis", date: Planner.adding(3, to: monday), startTime: "16:00", endTime: "17:30",
                                   allDay: false, location: "Seminarraum 3", path: "01 Leben/Termine/Übung Analysis.md")
        tutorial.category = "uni"
        tutorial.recur = Recurrence(days: [4], until: Planner.adding(100, to: monday))
        var exam = Appointment(id: "demo-kl", title: "Klausur", date: Planner.adding(9, to: monday), startTime: "09:40", endTime: "11:10", allDay: false,
                               location: "B204", path: "01 Leben/Termine/Klausur Mathematik.md")
        exam.category = "klausur"
        exam.schoolSubject = "Mathematik"
        exam.notes = "Integralrechnung, Kurvenscharen"
        s.appointments += [lecture, tutorial, exam]
        let englishKey = "u:\(Planner.adding(2, to: monday)):11:30:E"
        s.schoolOverrides[englishKey] = SchoolOverride(key: englishKey, date: Planner.adding(2, to: monday), start: "11:30", end: "13:00", subject: "Englisch",
                                                       title: "Englisch", state: "abwesend", reason: "Arzt")
    }

    /// A few invented notes for screenshots of the notes tab.
    static let wiki: [String: String] = [
        "Mathematik/Analysis/Ableitung.md": """
        ---
        tags:
          - mathematik
          - analysis
        ---
        # Ableitung

        > [!important] Definition
        > Die Ableitung von $f$ an der Stelle $x_0$ ist der Grenzwert des Differenzenquotienten:
        > $$f'(x_0) = \\lim_{h \\to 0} \\frac{f(x_0+h)-f(x_0)}{h}$$

        Geometrisch ist $f'(x_0)$ die Steigung der [[Tangente]] im Punkt $(x_0, f(x_0))$.

        ![[Sekante und Tangente.svg|420]]

        > [!tip] Merksatz
        > Erst ableiten, dann einsetzen. Für Potenzen gilt $\\left(x^n\\right)' = n\\,x^{n-1}$.

        ## Regeln

        | Regel | Formel |
        | --- | --- |
        | Produktregel | $(uv)' = u'v + uv'$ |
        | Kettenregel | $(u \\circ v)' = (u' \\circ v)\\cdot v'$ |

        > [!question]- Typische Fehlerquelle
        > Bei der Kettenregel die innere Ableitung vergessen.

        Siehe auch [[Integral|Integralrechnung]].
        """,
        // Drawn for a light page (dark ink, no background): the note view puts it on a light panel in both modes.
        "Mathematik/Analysis/_assets/Sekante und Tangente.svg": """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 420 240" font-family="sans-serif">
          <text x="210" y="16" text-anchor="middle" font-size="13" font-weight="bold" fill="#333">Die Sekante wird für h → 0 zur Tangente</text>
          <line x1="40" y1="210" x2="405" y2="210" stroke="#333"/>
          <line x1="40" y1="24" x2="40" y2="210" stroke="#333"/>
          <path d="M40,210 Q220,210 400,20" fill="none" stroke="#4e79a7" stroke-width="2.5"/>
          <line x1="184" y1="188.6" x2="382" y2="45" stroke="#f28e2b" stroke-width="2" stroke-dasharray="6 4"/>
          <line x1="130" y1="210" x2="364" y2="86.5" stroke="#e15759" stroke-width="2"/>
          <line x1="220" y1="162.5" x2="220" y2="210" stroke="#999" stroke-dasharray="3 3"/>
          <line x1="355" y1="64.5" x2="355" y2="210" stroke="#999" stroke-dasharray="3 3"/>
          <circle cx="220" cy="162.5" r="4" fill="#333"/>
          <circle cx="355" cy="64.5" r="4" fill="#333"/>
          <text x="227" y="182" font-size="12" fill="#333">P</text>
          <text x="340" y="60" font-size="12" fill="#333">Q</text>
          <text x="220" y="226" text-anchor="middle" font-size="12" fill="#333">x₀</text>
          <text x="355" y="226" text-anchor="middle" font-size="12" fill="#333">x₀ + h</text>
          <text x="392" y="40" font-size="13" fill="#4e79a7">f</text>
          <text x="300" y="150" font-size="12" fill="#e15759">Tangente</text>
          <text x="250" y="96" font-size="12" fill="#f28e2b">Sekante</text>
        </svg>
        """,
        "Mathematik/Analysis/Integral.md": "# Integral\n\nDas bestimmte Integral misst die orientierte Fläche: $\\int_a^b f(x)\\,dx = F(b) - F(a)$.\n",
        "Mathematik/Analysis/Tangente.md": "# Tangente\n\nGerade durch $(x_0, f(x_0))$ mit Steigung $f'(x_0)$.\n",
        "Physik/Quantenphysik/Photoeffekt.md": "# Photoeffekt\n\n> [!info] Einsteins Gleichung\n> $E_{kin} = h f - W_A$\n",
        "Chemie/Elektrochemie/Redoxreaktionen.md": "# Redoxreaktionen\n\nOxidation ist Elektronenabgabe, Reduktion ist Elektronenaufnahme.\n",
        "Geschichte/Weimarer Republik.md": "# Weimarer Republik\n\n> [!example] Quelle\n> Verfassung vom 11. August 1919.\n",
        "TMUA/Logik und Beweise.md": "# Logik und Beweise\n\n- [x] Kontraposition\n- [ ] Widerspruchsbeweis\n",
    ]
}

