import Foundation
import TagwerkCore
#if canImport(FoundationModels)
import FoundationModels
#endif

/// On-device model via the Foundation Models framework. Needs an iPhone with Apple Intelligence
/// (15 Pro or newer) with Apple Intelligence switched on; elsewhere the router falls back to Claude.
enum AppleIntelligence {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if case .available = SystemLanguageModel.default.availability { return true }
        #endif
        return false
    }

    static var statusDescription: String {
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available:
            return "Bereit, läuft auf dem Gerät."
        case .unavailable(.deviceNotEligible):
            return "Dieses iPhone unterstützt Apple Intelligence nicht."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Apple Intelligence ist in den Einstellungen ausgeschaltet."
        case .unavailable(.modelNotReady):
            return "Das Modell wird noch geladen."
        default:
            return "Derzeit nicht verfügbar."
        }
        #else
        return "Auf diesem System nicht verfügbar."
        #endif
    }

    static func rater() -> DayRater? {
        #if canImport(FoundationModels)
        return AppleDayRater()
        #else
        return nil
        #endif
    }

    static func structurer() -> AppointmentStructurer? {
        #if canImport(FoundationModels)
        return AppleStructurer()
        #else
        return nil
        #endif
    }

    static func mealDescriber() -> (any MealDescriber)? {
        #if canImport(FoundationModels)
        return AppleMealDescriber()
        #else
        return nil
        #endif
    }

    static func digester(userName: String, timeout: TimeInterval) -> (any MailDigester)? {
        #if canImport(FoundationModels)
        return AppleDigester(userName: userName, timeout: timeout)
        #else
        return nil
        #endif
    }
}

struct AppleTimeout: LocalizedError {
    var errorDescription: String? { "Apple Intelligence hat zu lange gebraucht." }
}

#if canImport(FoundationModels)
@Generable
struct GeneratedAssessment {
    @Guide(description: "Tagesbewertung zwischen 0.0 und 10.0 mit einer Nachkommastelle")
    var rating: Double
    @Guide(description: "Ein bis zwei sachliche Sätze auf Deutsch in der zweiten Person")
    var begruendung: String
    @Guide(description: "Schlüssel der Gewohnheiten, die der Text heute eindeutig als erledigt berichtet, sonst eine leere Liste")
    var erkannteGewohnheiten: [String]
}

@Generable
struct GeneratedMealPart {
    @Guide(description: "Die Worte aus der Beschreibung")
    var text: String
    @Guide(description: "Schlichter deutscher Name wie in einer Nährwerttabelle, ohne Menge")
    var lebensmittel: String
    @Guide(description: "Geschätztes Gewicht in Gramm")
    var gramm: Double
}

@Generable
struct GeneratedMeal {
    var teile: [GeneratedMealPart]
}

struct AppleMealDescriber: MealDescriber {
    var name: String { "Apple Intelligence" }

    func describeMeal(_ text: String) async throws -> [MealPart] {
        let session = LanguageModelSession(instructions: Prompts.mealInstructions)
        let response = try await session.respond(to: String(text.prefix(2000)), generating: GeneratedMeal.self)
        return response.content.teile.compactMap { p in
            let name = p.lebensmittel.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : MealPart(raw: p.text, name: name, grams: min(max(p.gramm, 0), 3000))
        }
    }
}

struct AppleDayRater: DayRater {
    var name: String { "Apple Intelligence" }

    func assess(_ ctx: DayContext) async throws -> DayAssessment {
        let session = LanguageModelSession(instructions: Prompts.ratingInstructions(userName: ctx.userName))
        let response = try await session.respond(to: Prompts.ratingInput(ctx), generating: GeneratedAssessment.self)
        let g = response.content
        let keys = Set(ctx.habits.map(\.key))
        return DayAssessment(rating: min(10, max(0, (g.rating * 10).rounded() / 10)),
                             reason: g.begruendung.trimmingCharacters(in: .whitespacesAndNewlines),
                             detectedHabits: g.erkannteGewohnheiten.filter { keys.contains($0) },
                             weight: nil, provider: name)
    }
}

@Generable
struct GeneratedAppointment {
    @Guide(description: "Kurzer Titel auf Deutsch, höchstens sechs Wörter")
    var titel: String
    @Guide(description: "Datum im Format JJJJ-MM-TT")
    var datum: String
    @Guide(description: "Beginn im Format HH:MM, leer wenn ganztägig")
    var beginn: String
    @Guide(description: "Ende im Format HH:MM, leer wenn unbekannt")
    var ende: String
    var ganztaegig: Bool
    @Guide(description: "Ort, leer wenn unbekannt")
    var ort: String
    @Guide(description: "Sicherheit zwischen 0.0 und 1.0")
    var sicherheit: Double
}

@Generable
struct GeneratedAppointments {
    @Guide(description: "Gefundene Termine, leer wenn die Mail keinen enthält")
    var termine: [GeneratedAppointment]
}

struct AppleStructurer: AppointmentStructurer {
    var name: String { "Apple Intelligence" }

    func structure(_ mail: MailForExtraction) async throws -> [ExtractedAppointment] {
        let session = LanguageModelSession(instructions: Prompts.extractionInstructions)
        var trimmed = mail
        trimmed.text = String(mail.text.prefix(3000))
        let response = try await session.respond(to: Prompts.extractionInput(trimmed), generating: GeneratedAppointments.self)
        func time(_ s: String) -> String? {
            let t = s.trimmingCharacters(in: .whitespaces)
            let p = t.split(separator: ":").compactMap { Int($0) }
            guard p.count == 2, (0...23).contains(p[0]), (0...59).contains(p[1]) else { return nil }
            return String(format: "%02d:%02d", p[0], p[1])
        }
        return response.content.termine.compactMap { g in
            guard DayKey.ordinal(g.datum) != nil, !g.titel.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let start = time(g.beginn)
            return ExtractedAppointment(title: g.titel, date: g.datum, startTime: start, endTime: time(g.ende),
                                        allDay: g.ganztaegig || start == nil, location: g.ort.isEmpty ? nil : g.ort,
                                        confidence: min(1, max(0, g.sicherheit)))
        }
    }
}

@Generable
struct GeneratedDigestEntry {
    @Guide(description: "Nummer der Mail aus den eckigen Klammern")
    var nr: Int
    @Guide(description: "Genau eines von: wichtig, spaeter, werbung")
    var prioritaet: String
    @Guide(description: "Ein Satz auf Deutsch, höchstens 14 Wörter: worum es geht und was zu tun ist")
    var zusammenfassung: String
    @Guide(description: "Wahr, wenn die Mail um eine Handlung oder Antwort bittet")
    var aufgabe: Bool
    @Guide(description: "Wahr, wenn die Mail einen konkreten Termin oder eine Frist nennt")
    var termin: Bool
}

@Generable
struct GeneratedDigest {
    @Guide(description: "Ein Satz auf Deutsch, höchstens 18 Wörter, das Wichtigste zuerst")
    var ueberschrift: String
    @Guide(description: "Ein Eintrag je Mail")
    var eintraege: [GeneratedDigestEntry]
}

/// The digest on the device. Small batches with short texts: the on-device model has a small context window.
struct AppleDigester: MailDigester {
    var userName: String
    var timeout: TimeInterval
    var name: String { "Apple Intelligence" }
    var batchSize: Int { 4 }

    func digest(_ mails: [DigestMail], now: Date) async throws -> DigestDraft {
        guard !mails.isEmpty else { return DigestDraft(headline: nil, entries: []) }
        let seconds = timeout
        // Whichever finishes first: the model or the clock. A cancelled model call ends early.
        return try await withThrowingTaskGroup(of: DigestDraft.self) { group in
            group.addTask { try await self.run(mails, now: now) }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(max(1, seconds) * 1_000_000_000))
                throw AppleTimeout()
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw AppleTimeout() }
            return first
        }
    }

    private func run(_ mails: [DigestMail], now: Date) async throws -> DigestDraft {
        let session = LanguageModelSession(instructions: Prompts.digestInstructions(userName: userName))
        let response = try await session.respond(to: Prompts.digestInput(mails, now: now, textLimit: 500), generating: GeneratedDigest.self)
        let g = response.content
        var seen = Set<Int>()
        let entries: [DigestEntry] = g.eintraege.compactMap { e in
            guard mails.indices.contains(e.nr), seen.insert(e.nr).inserted else { return nil }
            return DigestEntry(index: e.nr, priority: AppleDigester.priority(e.prioritaet),
                               summary: e.zusammenfassung.trimmingCharacters(in: .whitespacesAndNewlines),
                               task: e.aufgabe, appointment: e.termin)
        }
        let headline = g.ueberschrift.trimmingCharacters(in: .whitespacesAndNewlines)
        return DigestDraft(headline: headline.isEmpty ? nil : headline, entries: entries)
    }

    /// The small model writes "später", "Wichtig" or "Werbung/Newsletter" now and then.
    static func priority(_ raw: String) -> DigestPriority {
        let p = raw.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "de_DE"))
        if p.contains("wichtig") { return .wichtig }
        if p.contains("werb") || p.contains("newsletter") { return .werbung }
        return .spaeter
    }
}
#endif
