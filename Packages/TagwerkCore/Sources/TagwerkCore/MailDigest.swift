import Foundation

/// Small German text helpers shared by the digest and the balance.
public enum Wording {
    /// ["A"] -> "A", ["A", "B"] -> "A und B", ["A", "B", "C"] -> "A, B und C"
    public static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        default: return items.dropLast().joined(separator: ", ") + " und " + items[items.count - 1]
        }
    }

    /// Shortens at a word boundary and ends with an ellipsis.
    public static func clip(_ s: String, _ max: Int) -> String {
        guard s.count > max, max > 1 else { return s }
        let cut = s.prefix(max - 1)
        let base = cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)
        return base.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:–-")) + "…"
    }
}

// MARK: - Addresses

/// "Max Muster <max@example.org>" split into name and address.
public struct MailAddress: Hashable, Sendable {
    public var name: String
    public var address: String

    public init(name: String, address: String) {
        self.name = name
        self.address = address
    }

    public static func parse(_ raw: String) -> MailAddress {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        func unquote(_ v: String) -> String {
            var t = v.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("\""), t.hasSuffix("\""), t.count >= 2 { t = String(t.dropFirst().dropLast()) }
            return t.replacingOccurrences(of: "\\\"", with: "\"").trimmingCharacters(in: .whitespaces)
        }
        if let open = s.lastIndex(of: "<"), let close = s.lastIndex(of: ">"), open < close {
            let address = String(s[s.index(after: open)..<close]).trimmingCharacters(in: .whitespaces)
            return MailAddress(name: unquote(String(s[..<open])), address: address.lowercased())
        }
        if let open = s.firstIndex(of: "("), let close = s.lastIndex(of: ")"), open < close {
            let address = String(s[..<open]).trimmingCharacters(in: .whitespaces)
            return MailAddress(name: unquote(String(s[s.index(after: open)..<close])), address: address.lowercased())
        }
        return MailAddress(name: "", address: s.lowercased())
    }

    static let genericLocalParts: Set<String> = [
        "noreply", "no-reply", "no_reply", "donotreply", "do-not-reply", "info", "news", "newsletter", "mailer", "mail",
        "service", "support", "kontakt", "contact", "hello", "hallo", "team", "notification", "notifications", "benachrichtigung",
        "updates", "update", "marketing", "office", "post", "admin", "system", "bounce", "reply",
    ]

    /// A machine sender rather than a person: noreply, notifications, mailer daemons.
    public var isMachine: Bool {
        let local = address.split(separator: "@").first.map { String($0) } ?? address
        let l = local.lowercased()
        return l.contains("noreply") || l.contains("no-reply") || l.contains("donotreply") || l.contains("mailer-daemon")
            || l.hasPrefix("notification") || l.hasPrefix("newsletter") || l == "bounce" || l.hasPrefix("bounces")
    }

    /// What the digest shows: the display name, else something readable from the address.
    public var display: String {
        if !name.isEmpty { return name }
        let parts = address.split(separator: "@")
        guard parts.count == 2 else { return address }
        let local = String(parts[0])
        if !MailAddress.genericLocalParts.contains(local.lowercased()) { return local }
        let labels = parts[1].split(separator: ".").map(String.init)
        let main = labels.count >= 2 ? labels[labels.count - 2] : (labels.first ?? local)
        return main.prefix(1).uppercased() + main.dropFirst()
    }
}

// MARK: - Input and output

/// Newsletter signals in a mail's headers.
public enum BulkKind: String, Codable, Sendable {
    /// Written to the recipient (or nothing points to a mass mail).
    case direct
    /// Mailing list (List-Id, List-Unsubscribe): a school or club list can still matter.
    case list
    /// Mass mail from a sending service: Precedence bulk, one-click unsubscribe, campaign headers.
    case marketing
}

/// One mail as the digest sees it: headers plus the start of the text.
public struct DigestMail: Hashable, Sendable {
    public var id: String
    public var mailbox: String
    public var subject: String
    public var from: String
    public var received: Date
    public var text: String
    public var bulk: BulkKind
    public var automated: Bool
    public var messageID: String?

    public init(id: String, mailbox: String, subject: String, from: String, received: Date, text: String,
                bulk: BulkKind = .direct, automated: Bool = false, messageID: String? = nil) {
        self.id = id
        self.mailbox = mailbox
        self.subject = subject
        self.from = from
        self.received = received
        self.text = text
        self.bulk = bulk
        self.automated = automated
        self.messageID = messageID
    }

    public var sender: MailAddress { MailAddress.parse(from) }
}

public enum DigestPriority: String, Codable, Sendable, CaseIterable {
    case wichtig, spaeter, werbung
}

public struct DigestItem: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var mailbox: String
    public var sender: String
    public var senderAddress: String
    public var subject: String
    public var summary: String
    public var priority: DigestPriority
    public var received: Date
    public var messageID: String?
    /// The mail asks for something to do.
    public var task: Bool
    /// The mail names a concrete appointment or deadline.
    public var appointment: Bool

    public init(id: String, mailbox: String, sender: String, senderAddress: String, subject: String, summary: String, priority: DigestPriority,
                received: Date, messageID: String?, task: Bool, appointment: Bool) {
        self.id = id
        self.mailbox = mailbox
        self.sender = sender
        self.senderAddress = senderAddress
        self.subject = subject
        self.summary = summary
        self.priority = priority
        self.received = received
        self.messageID = messageID
        self.task = task
        self.appointment = appointment
    }
}

public struct MailDigest: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var createdAt: Date
    /// Mails received from this moment on are covered.
    public var since: Date
    public var mailboxes: [String]
    public var headline: String
    public var items: [DigestItem]
    public var provider: String

    public init(id: String, createdAt: Date, since: Date, mailboxes: [String], headline: String, items: [DigestItem], provider: String) {
        self.id = id
        self.createdAt = createdAt
        self.since = since
        self.mailboxes = mailboxes
        self.headline = headline
        self.items = items
        self.provider = provider
    }

    public var important: [DigestItem] { items.filter { $0.priority == .wichtig } }
    public var later: [DigestItem] { items.filter { $0.priority == .spaeter } }
    public var bulk: [DigestItem] { items.filter { $0.priority == .werbung } }
    public var isEmpty: Bool { items.isEmpty }

    /// Mails per mailbox, in the order of `mailboxes`.
    public var countsByMailbox: [MailboxCount] {
        mailboxes.map { name in MailboxCount(mailbox: name, count: items.filter { $0.mailbox == name }.count) }.filter { $0.count > 0 }
    }
}

public struct MailboxCount: Hashable, Sendable, Identifiable {
    public var mailbox: String
    public var count: Int
    public var id: String { mailbox }
}

/// What a model returns for one batch; `index` points into the batch.
public struct DigestEntry: Hashable, Sendable {
    public var index: Int
    public var priority: DigestPriority
    public var summary: String
    public var task: Bool
    public var appointment: Bool

    public init(index: Int, priority: DigestPriority, summary: String, task: Bool, appointment: Bool) {
        self.index = index
        self.priority = priority
        self.summary = summary
        self.task = task
        self.appointment = appointment
    }
}

public struct DigestDraft: Hashable, Sendable {
    public var headline: String?
    public var entries: [DigestEntry]

    public init(headline: String?, entries: [DigestEntry]) {
        self.headline = headline
        self.entries = entries
    }
}

public protocol MailDigester: Sendable {
    var name: String { get }
    /// Mails per call; larger sets are split.
    var batchSize: Int { get }
    func digest(_ mails: [DigestMail], now: Date) async throws -> DigestDraft
}

// MARK: - Without a model

/// Rules instead of a model: headers, sender and a few words decide the priority, the subject becomes the summary.
public struct HeuristicDigester: MailDigester {
    public init() {}
    public var name: String { "Ohne KI" }
    public var batchSize: Int { 1000 }

    static let urgentWords = [
        "frist", "dringend", "wichtig", "bis spätestens", "bis zum", "bis morgen", "erinnerung", "mahnung", "verschoben", "verlegt",
        "abgesagt", "absage", "fällt aus", "entfällt", "änderung", "einladung", "termin", "klausur", "prüfung", "anmeldung",
        "rückmeldung", "bitte antworte", "antwort erbeten", "bitte um", "rechnung", "zahlung", "kündigung", "sitzung",
        "deadline", "urgent", "reminder", "action required", "invitation",
    ]

    public func digest(_ mails: [DigestMail], now: Date) async throws -> DigestDraft {
        DigestDraft(headline: nil, entries: mails.enumerated().map { i, m in
            let probe = (m.subject + "\n" + String(m.text.prefix(1500)))
            let hasDate = !DateExtractor.candidates(in: probe, reference: m.received, now: now).isEmpty
            let priority = HeuristicDigester.priority(m, hasDate: hasDate)
            return DigestEntry(index: i, priority: priority, summary: HeuristicDigester.summary(m), task: priority == .wichtig && !hasDate,
                               appointment: hasDate && priority != .werbung)
        })
    }

    public static func priority(_ m: DigestMail, hasDate: Bool) -> DigestPriority {
        let probe = (m.subject + " " + String(m.text.prefix(600))).lowercased()
        let urgent = urgentWords.contains { probe.contains($0) }
        switch m.bulk {
        case .marketing: return .werbung
        // A school or club list can matter; plain newsletters without marketing headers wait.
        case .list: return urgent ? .wichtig : .spaeter
        case .direct: break
        }
        if m.automated || m.sender.isMachine { return urgent ? .wichtig : .spaeter }
        // Written by a person to the recipient.
        return urgent || hasDate || isReply(m.subject) || probe.contains("?") ? .wichtig : .spaeter
    }

    static let replyPrefixes = ["re:", "aw:", "antw:"]
    static let forwardPrefixes = ["wg:", "fw:", "fwd:", "weiterleitung:"]

    static func strip(_ subject: String) -> (text: String, reply: Bool) {
        let original = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        var s = original
        var reply = false
        var changed = true
        while changed {
            changed = false
            if s.hasPrefix("["), let close = s.firstIndex(of: "]"), s.distance(from: s.startIndex, to: close) < 40 {
                s = String(s[s.index(after: close)...]).trimmingCharacters(in: .whitespaces)
                changed = true
            }
            let lower = s.lowercased()
            if let p = (replyPrefixes + forwardPrefixes).first(where: { lower.hasPrefix($0) }) {
                if replyPrefixes.contains(p) { reply = true }
                s = String(s.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
                changed = true
            }
        }
        return (s.isEmpty ? original : s, reply)
    }

    /// "AW: [Kurs] WG: Sitzung" -> "Sitzung"
    public static func cleanSubject(_ subject: String) -> String { strip(subject).text }

    /// A reply (Re:, AW:) somewhere in front of the subject; forwards do not count.
    public static func isReply(_ subject: String) -> Bool { strip(subject).reply }

    static let greetings = ["hallo", "hi ", "hi,", "hey", "liebe", "lieber", "sehr geehrte", "guten tag", "guten morgen", "moin", "servus", "dear", "hello"]
    static let abbreviations: Set<String> = [
        "bzw", "usw", "ggf", "inkl", "evtl", "vgl", "str", "tel", "nr", "ca", "dr", "fr", "hr", "mo", "di", "mi", "do", "sa", "so",
        "jan", "feb", "mär", "apr", "jun", "jul", "aug", "sep", "sept", "okt", "nov", "dez", "abs", "bspw", "zzgl", "max", "min",
    ]

    /// End of the first sentence: after ! or ?, or after a dot that follows a word (not "14." or "z. B.").
    static func sentenceEnd(_ line: String) -> String.Index? {
        var i = line.startIndex
        while i < line.endIndex {
            let next = line.index(after: i)
            let c = line[i]
            if ".!?".contains(c), next < line.endIndex, line[next] == " " {
                if c != "." { return next }
                let word = String(line[..<i].reversed().prefix(while: { $0.isLetter || $0.isNumber }).reversed()).lowercased()
                if word.count >= 2, word.allSatisfy(\.isLetter), !abbreviations.contains(word) { return next }
            }
            i = next
        }
        return nil
    }

    /// The first real sentence of the text, without greeting, quotes or signature.
    public static func firstSentence(_ text: String, max: Int = 100) -> String? {
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let l = line.lowercased()
            if l.hasPrefix("am ") && l.contains("schrieb") { break }
            if l.hasPrefix("on ") && l.contains("wrote") { break }
            if line.count < 18 || line.hasPrefix(">") || line.hasPrefix("--") { continue }
            if greetings.contains(where: { l.hasPrefix($0) }) && line.count < 60 { continue }
            var sentence = sentenceEnd(line).map { String(line[..<$0]) } ?? line
            sentence = Wording.clip(sentence, max)
            return sentence.prefix(1).uppercased() + sentence.dropFirst()
        }
        return nil
    }

    public static func summary(_ m: DigestMail) -> String {
        let subject = Wording.clip(cleanSubject(m.subject), 70)
        if m.bulk == .marketing { return subject }
        guard subject.count < 28, let first = firstSentence(m.text, max: 90) else { return subject }
        // The sentence usually repeats a short subject ("Sitzung" / "Die Sitzung wird verschoben.").
        if first.lowercased().contains(subject.lowercased()) { return first }
        return "\(subject) – \(first)"
    }
}

// MARK: - Building one digest from any digester

public enum DigestBuilder {
    /// Marketing mails never reach a model: the subject is enough and they would only cost time and tokens.
    /// After `deadline` no further batch goes to the model; rules cover the rest (background runs get about 30 seconds).
    public static func build(id: String, mails: [DigestMail], digester: any MailDigester, now: Date, since: Date, mailboxes: [String],
                             fallback: any MailDigester = HeuristicDigester(), maxMails: Int = 120, deadline: Date? = nil) async -> MailDigest {
        let sorted = Array(mails.sorted { $0.received > $1.received }.prefix(maxMails))
        var items: [String: DigestItem] = [:]
        var headline: String?
        var usedModel = false
        var failedModel = false

        func add(_ entries: [DigestEntry], from batch: [DigestMail]) {
            for e in entries where batch.indices.contains(e.index) {
                let m = batch[e.index]
                guard items[m.id] == nil else { continue }
                let summary = e.summary.trimmingCharacters(in: .whitespacesAndNewlines)
                items[m.id] = DigestItem(id: m.id, mailbox: m.mailbox, sender: m.sender.display, senderAddress: m.sender.address,
                                         subject: HeuristicDigester.cleanSubject(m.subject),
                                         summary: summary.isEmpty ? HeuristicDigester.summary(m) : summary,
                                         priority: m.bulk == .marketing ? .werbung : e.priority, received: m.received,
                                         messageID: m.messageID, task: e.task, appointment: e.appointment)
            }
        }

        let forModel = sorted.filter { $0.bulk != .marketing }
        let marketing = sorted.filter { $0.bulk == .marketing }
        if let rules = try? await fallback.digest(marketing, now: now) { add(rules.entries, from: marketing) }

        let size = max(1, digester.batchSize)
        var start = 0
        while start < forModel.count {
            let batch = Array(forModel[start..<min(start + size, forModel.count)])
            start += size
            if let deadline, Date() >= deadline {
                failedModel = true
            } else {
                do {
                    let draft = try await digester.digest(batch, now: now)
                    usedModel = true
                    if headline == nil, let h = draft.headline?.trimmingCharacters(in: .whitespacesAndNewlines), !h.isEmpty { headline = h }
                    add(draft.entries, from: batch)
                } catch {
                    failedModel = true
                }
            }
            // Mails the model skipped or a failed batch: rules fill the gaps.
            let missing = batch.filter { items[$0.id] == nil }
            if !missing.isEmpty, let rules = try? await fallback.digest(missing, now: now) { add(rules.entries, from: missing) }
        }

        let order: [DigestPriority: Int] = [.wichtig: 0, .spaeter: 1, .werbung: 2]
        let list = items.values.sorted { a, b in
            if a.priority != b.priority { return order[a.priority, default: 3] < order[b.priority, default: 3] }
            return a.received > b.received
        }
        var provider = digester.name
        if !usedModel { provider = fallback.name } else if failedModel { provider += " und Regeln" }
        var digest = MailDigest(id: id, createdAt: now, since: since, mailboxes: mailboxes, headline: "", items: list, provider: provider)
        // A model headline over several batches only saw the first one.
        let size1 = forModel.count <= size
        digest.headline = (size1 ? headline : nil) ?? DigestComposer.headline(digest)
        return digest
    }
}

// MARK: - Text for the notification

public enum DigestComposer {
    public static func mails(_ n: Int) -> String { n == 1 ? "1 neue Mail" : "\(n) neue Mails" }

    /// "12 neue Mails, 2 wichtig"
    public static func counts(_ d: MailDigest) -> String {
        let important = d.important.count
        return important > 0 ? "\(mails(d.items.count)), \(important) wichtig" : mails(d.items.count)
    }

    static func sentence(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = t.last else { return t }
        return ".!?…".contains(last) ? t : t + "."
    }

    /// One sentence when no model wrote one.
    public static func headline(_ d: MailDigest) -> String {
        if let first = d.important.first { return sentence("\(first.sender): \(first.summary)") }
        if d.later.isEmpty && !d.bulk.isEmpty { return d.bulk.count == 1 ? "Nur ein Newsletter, nichts Dringendes." : "Nur Newsletter und Werbung, nichts Dringendes." }
        if d.isEmpty { return "Keine neuen Mails." }
        return "Nichts Dringendes in deinen Postfächern."
    }

    /// "Lena, Tom und weiteren": up to three distinct senders in the given order.
    public static func senders(_ items: [DigestItem], max: Int = 3) -> String {
        var names: [String] = []
        for s in items.map(\.sender) where !names.contains(s) { names.append(s) }
        guard names.count > max else { return Wording.list(names) }
        return Wording.list(Array(names.prefix(max)) + ["weiteren"])
    }

    /// Title, subtitle and body for the morning notification; the body stays short enough for the lock screen.
    public static func notification(_ d: MailDigest, maxBody: Int = 178) -> (title: String, subtitle: String, body: String) {
        var parts: [String] = []
        var length = 0
        func take(_ s: String) -> Bool {
            let extra = s.count + (parts.isEmpty ? 0 : 1)
            guard length + extra <= maxBody else { return false }
            parts.append(s)
            length += extra
            return true
        }
        var shownAll = true
        for item in d.important where !take(sentence("\(item.sender): \(item.summary)")) {
            // The first one always shows, shortened if need be.
            if parts.isEmpty { _ = take(Wording.clip(sentence("\(item.sender): \(item.summary)"), maxBody)) }
            shownAll = false
            break
        }
        var rest = d.later
        if d.important.isEmpty, let first = d.later.first {
            let line = sentence("\(first.sender): \(first.summary)")
            if take(line) || take(Wording.clip(line, maxBody)) { rest.removeFirst() } else { shownAll = false }
        }
        if shownAll, !rest.isEmpty {
            _ = take("Außerdem \(rest.count == 1 ? "eine Mail" : "\(rest.count) Mails") von \(senders(rest)).")
        }
        if !d.bulk.isEmpty {
            if parts.isEmpty {
                _ = take(d.bulk.count == 1 ? "Nur ein Newsletter, nichts Dringendes." : "Nur \(d.bulk.count) Newsletter, nichts Dringendes.")
            } else {
                _ = take(d.bulk.count == 1 ? "Dazu ein Newsletter." : "Dazu \(d.bulk.count) Newsletter.")
            }
        }
        if parts.isEmpty { parts = [Wording.clip(d.headline, maxBody)] }
        return (title: "Postfach-Resümee", subtitle: counts(d), body: parts.joined(separator: " "))
    }
}

// MARK: - When

public enum DigestSchedule {
    /// The next delivery at `minutes` after midnight, strictly after `now`.
    public static func nextFire(after now: Date, minutes: Int, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let h = max(0, min(23, minutes / 60)), m = max(0, min(59, minutes % 60))
        let candidate = calendar.date(bySettingHour: h, minute: m, second: 0, of: today) ?? now
        if candidate > now { return candidate }
        return calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate.addingTimeInterval(86_400)
    }

    /// At least the last 24 hours; back to the last delivered digest if that is longer ago, at most three days.
    public static func periodStart(lastDelivered: Date?, now: Date) -> Date {
        let day = now.addingTimeInterval(-86_400)
        guard let last = lastDelivered else { return day }
        return max(now.addingTimeInterval(-3 * 86_400), min(day, last))
    }
}
