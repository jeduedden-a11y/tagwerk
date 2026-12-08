import XCTest
@testable import TagwerkCore

final class DigestTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: minute))!
    }

    func mail(_ id: String, from: String, subject: String, text: String = "", bulk: BulkKind = .direct, automated: Bool = false, hour: Int = 8) -> DigestMail {
        DigestMail(id: id, mailbox: "Schule", subject: subject, from: from, received: date(2026, 12, 7, hour), text: text, bulk: bulk, automated: automated)
    }

    func testParsesAddressesAndReadableSenders() {
        let a = MailAddress.parse("\"Weber, Anna\" <A.Weber@Schule.example>")
        XCTAssertEqual(a.name, "Weber, Anna")
        XCTAssertEqual(a.address, "a.weber@schule.example")
        XCTAssertEqual(a.display, "Weber, Anna")
        let b = MailAddress.parse("tom@example.org (Tom Berger)")
        XCTAssertEqual(b.name, "Tom Berger")
        XCTAssertEqual(b.address, "tom@example.org")
        let c = MailAddress.parse("noreply@github.com")
        XCTAssertTrue(c.isMachine)
        XCTAssertEqual(c.display, "Github")
        XCTAssertEqual(MailAddress.parse("<lena@example.org>").display, "lena")
        XCTAssertFalse(MailAddress.parse("lena@example.org").isMachine)
    }

    func testCleansSubjectsAndFindsTheFirstSentence() {
        XCTAssertEqual(HeuristicDigester.cleanSubject("AW: [Kurs 12] WG: Sitzung am Freitag"), "Sitzung am Freitag")
        XCTAssertTrue(HeuristicDigester.isReply("AW: [Kurs 12] WG: Sitzung am Freitag"))
        XCTAssertFalse(HeuristicDigester.isReply("WG: Sitzung am Freitag"))
        XCTAssertFalse(HeuristicDigester.isReply("[Newsletter] Angebote"))
        XCTAssertEqual(HeuristicDigester.cleanSubject("SV: Sitzung"), "SV: Sitzung")
        let text = "Hallo Jean,\r\n\r\ndie Sitzung am 14. Dezember wird auf 15 Uhr verschoben. Bitte gebt kurz Bescheid.\r\n\r\nViele Grüße\r\nAnna"
        XCTAssertEqual(HeuristicDigester.firstSentence(text), "Die Sitzung am 14. Dezember wird auf 15 Uhr verschoben.")
        XCTAssertNil(HeuristicDigester.firstSentence("Hallo,\n> Am Montag schrieb Tom:\n> alter Text"))
        let short = mail("s", from: "Anna <anna@example.org>", subject: "Sitzung", text: "Hallo,\ndie Sitzung wird auf Donnerstag verschoben. Danke!")
        XCTAssertEqual(HeuristicDigester.summary(short), "Die Sitzung wird auf Donnerstag verschoben.")
        let other = mail("o", from: "Anna <anna@example.org>", subject: "Bücher", text: "Kannst du mir die beiden Bände bis Freitag mitbringen?")
        XCTAssertEqual(HeuristicDigester.summary(other), "Bücher – Kannst du mir die beiden Bände bis Freitag mitbringen?")
    }

    func testHeadersMarkNewslettersListsAndAutomatedMails() {
        func parse(_ headers: String) -> ParsedMail {
            MIME.parse(Data("From: Shop <news@shop.example>\r\nSubject: Angebote\r\n\(headers)Content-Type: text/plain; charset=utf-8\r\n\r\nText\r\n".utf8))
        }
        XCTAssertEqual(parse("List-Unsubscribe: <mailto:u@shop.example>\r\nList-Unsubscribe-Post: List-Unsubscribe=One-Click\r\n").bulk, .marketing)
        XCTAssertEqual(parse("Precedence: bulk\r\n").bulk, .marketing)
        XCTAssertEqual(parse("List-Id: <kurs12.schule.example>\r\nPrecedence: list\r\nList-Unsubscribe-Post: List-Unsubscribe=One-Click\r\n").bulk, .list)
        XCTAssertEqual(parse("List-Id: <kurs12.schule.example>\r\n").bulk, .list)
        XCTAssertEqual(parse("").bulk, BulkKind.direct)
        XCTAssertTrue(parse("Auto-Submitted: auto-generated\r\n").automated)
        XCTAssertFalse(parse("Auto-Submitted: no\r\n").automated)
        XCTAssertFalse(parse("").automated)
    }

    func testRulesSortMailsWithoutAModel() async throws {
        let mails = [
            mail("1", from: "Anna Weber <a.weber@schule.example>", subject: "Sitzung verschoben", text: "Die Sitzung findet erst am 16.12. statt."),
            mail("2", from: "Shop <news@shop.example>", subject: "Nur heute: 20 Prozent", bulk: .marketing),
            mail("3", from: "Kurs 12 <kurs12@schule.example>", subject: "Fotos vom Ausflug", text: "Hier sind die Fotos.", bulk: .list),
            mail("4", from: "Kurs 12 <kurs12@schule.example>", subject: "Frist für die Facharbeit", text: "Abgabe bis Freitag.", bulk: .list),
            mail("5", from: "GitHub <noreply@github.com>", subject: "New sign-in to your account", automated: true),
            mail("6", from: "Lena <lena@example.org>", subject: "Fotos vom Ausflug", text: "Hier sind die Bilder von gestern am See."),
            mail("7", from: "Tom <tom@example.org>", subject: "Re: Referat", text: "Passt für mich so."),
        ]
        let draft = try await HeuristicDigester().digest(mails, now: date(2026, 12, 7, 9))
        XCTAssertEqual(draft.entries.map(\.index), Array(0..<7))
        XCTAssertEqual(draft.entries.map(\.priority), [.wichtig, .werbung, .spaeter, .wichtig, .spaeter, .spaeter, .wichtig])
        XCTAssertTrue(draft.entries[0].appointment)
        XCTAssertFalse(draft.entries[1].appointment)
    }

    func testNotificationTextStaysShortAndNamesTheImportantFirst() {
        let now = date(2026, 12, 7, 7)
        func item(_ id: String, _ sender: String, _ summary: String, _ p: DigestPriority) -> DigestItem {
            DigestItem(id: id, mailbox: "Schule", sender: sender, senderAddress: "", subject: summary, summary: summary, priority: p,
                       received: now, messageID: nil, task: false, appointment: false)
        }
        let d = MailDigest(id: "d", createdAt: now, since: now.addingTimeInterval(-86_400), mailboxes: ["Schule", "Gmail"],
                           headline: "Frau Weber verschiebt die Sitzung.",
                           items: [item("1", "Frau Weber", "Sitzung auf Donnerstag 14 Uhr verschoben", .wichtig),
                                   item("2", "Lena", "Fotos vom Wochenende", .spaeter),
                                   item("3", "Github", "Neue Anmeldung", .spaeter),
                                   item("4", "Lena", "Noch ein Foto", .spaeter),
                                   item("5", "Shop", "Angebote", .werbung)],
                           provider: "Ohne KI")
        let n = DigestComposer.notification(d)
        XCTAssertEqual(n.title, "Postfach-Resümee")
        XCTAssertEqual(n.subtitle, "5 neue Mails, 1 wichtig")
        XCTAssertEqual(n.body, "Frau Weber: Sitzung auf Donnerstag 14 Uhr verschoben. Außerdem 3 Mails von Lena und Github. Dazu ein Newsletter.")
        XCTAssertLessThanOrEqual(DigestComposer.notification(d, maxBody: 60).body.count, 60)
        XCTAssertEqual(d.countsByMailbox.map { $0.count }, [5])

        let onlyNews = MailDigest(id: "n", createdAt: now, since: now, mailboxes: ["Gmail"], headline: "",
                                  items: [item("a", "Shop", "Angebote", .werbung), item("b", "Verlag", "Neuerscheinungen", .werbung)], provider: "Ohne KI")
        XCTAssertEqual(DigestComposer.notification(onlyNews).body, "Nur 2 Newsletter, nichts Dringendes.")
        XCTAssertEqual(DigestComposer.senders([item("1", "A", "", .spaeter), item("2", "B", "", .spaeter), item("3", "C", "", .spaeter),
                                               item("4", "D", "", .spaeter)]), "A, B, C und weiteren")
        XCTAssertEqual(Wording.clip("Die Sitzung wird verschoben", 16), "Die Sitzung…")
    }

    func testScheduleFiresAtTheChosenTimeAndCoversTheGap() {
        let morning = date(2026, 12, 7, 6, 30)
        XCTAssertEqual(DigestSchedule.nextFire(after: morning, minutes: 7 * 60, calendar: cal), date(2026, 12, 7, 7))
        XCTAssertEqual(DigestSchedule.nextFire(after: date(2026, 12, 7, 7), minutes: 7 * 60, calendar: cal), date(2026, 12, 8, 7))
        XCTAssertEqual(DigestSchedule.periodStart(lastDelivered: nil, now: morning), morning.addingTimeInterval(-86_400))
        // Last one yesterday morning: still the full 24 hours.
        XCTAssertEqual(DigestSchedule.periodStart(lastDelivered: date(2026, 12, 6, 7), now: morning), morning.addingTimeInterval(-86_400))
        // A day without a digest in between: back to the last one.
        XCTAssertEqual(DigestSchedule.periodStart(lastDelivered: date(2026, 12, 5, 7), now: morning), date(2026, 12, 5, 7))
        XCTAssertEqual(DigestSchedule.periodStart(lastDelivered: date(2026, 12, 1), now: morning), morning.addingTimeInterval(-3 * 86_400))
    }

    struct FakeDigester: MailDigester {
        var name: String { "Fake" }
        var batchSize: Int { 2 }
        func digest(_ mails: [DigestMail], now: Date) async throws -> DigestDraft {
            if mails.contains(where: { $0.bulk == .marketing }) { throw ClaudeError.noStructuredAnswer("Werbung erreicht das Modell") }
            // Only the first mail of each batch: the builder has to fill the others by rules.
            return DigestDraft(headline: "Kopfzeile", entries: [DigestEntry(index: 0, priority: .wichtig, summary: "Vom Modell", task: true, appointment: false)])
        }
    }

    struct BrokenDigester: MailDigester {
        var name: String { "Kaputt" }
        var batchSize: Int { 10 }
        func digest(_ mails: [DigestMail], now: Date) async throws -> DigestDraft { throw ClaudeError.noKey }
    }

    func testBuilderBatchesFillsGapsAndKeepsNewslettersFromTheModel() async {
        let mails = [
            mail("a", from: "Anna <anna@example.org>", subject: "Treffen", text: "Kurze Info.", hour: 6),
            mail("b", from: "Ben <ben@example.org>", subject: "Hallo", text: "Nur so.", hour: 7),
            mail("c", from: "Shop <news@shop.example>", subject: "Rabatt", bulk: .marketing, hour: 8),
            mail("d", from: "Dana <dana@example.org>", subject: "Bücher", text: "Hast du die Bücher?", hour: 9),
        ]
        let now = date(2026, 12, 7, 10)
        let since = now.addingTimeInterval(-86_400)
        let d = await DigestBuilder.build(id: "x", mails: mails, digester: FakeDigester(), now: now, since: since, mailboxes: ["Schule"])
        XCTAssertEqual(d.provider, "Fake")
        XCTAssertEqual(d.items.map(\.id), ["d", "a", "b", "c"])
        XCTAssertEqual(d.items.first { $0.id == "c" }?.priority, .werbung)
        XCTAssertEqual(d.items.first { $0.id == "b" }?.summary, "Hallo")
        XCTAssertEqual(d.items.first { $0.id == "d" }?.summary, "Vom Modell")
        // Two batches: a model headline would only know the first one.
        XCTAssertEqual(d.headline, "Dana: Vom Modell.")

        let single = await DigestBuilder.build(id: "s", mails: Array(mails.prefix(2)), digester: FakeDigester(), now: now, since: since, mailboxes: ["Schule"])
        XCTAssertEqual(single.headline, "Kopfzeile")

        let broken = await DigestBuilder.build(id: "y", mails: mails, digester: BrokenDigester(), now: now, since: since, mailboxes: ["Schule"])
        XCTAssertEqual(broken.provider, "Ohne KI")
        XCTAssertEqual(broken.items.count, 4)

        let late = await DigestBuilder.build(id: "z", mails: mails, digester: FakeDigester(), now: now, since: since, mailboxes: ["Schule"], deadline: .distantPast)
        XCTAssertEqual(late.provider, "Ohne KI")
        XCTAssertEqual(late.items.count, 4)
    }
}
