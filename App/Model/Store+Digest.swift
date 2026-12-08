import BackgroundTasks
import Foundation
import SwiftUI
import TagwerkCore

/// Background refresh that prepares the morning digest; listed in Info.plist under BGTaskSchedulerPermittedIdentifiers.
enum AppRefresh {
    static let digest = "io.github.jeduedden-a11y.tagwerk.digest"
}

extension Store {
    /// Chosen accounts that can be read. Independent of "Nach Terminen durchsuchen", which only concerns suggestions.
    var digestAccounts: [IMAPAccount] {
        let chosen = Set(state.settings.digestAccounts)
        return state.settings.mailAccounts.filter { chosen.contains($0.id) && !$0.username.isEmpty && mailPassword($0) != nil }
    }

    var latestDigest: MailDigest? { state.digests.first }

    /// What Heute shows: the latest digest of the last 30 hours.
    var currentDigest: MailDigest? {
        guard state.settings.digestEnabled || isDemo, let d = latestDigest, Date().timeIntervalSince(d.createdAt) < 30 * 3600 else { return nil }
        return d
    }

    /// Before noon a fresh digest is the morning's news and goes to the top of Heute.
    var digestIsMorningNews: Bool {
        guard let d = currentDigest else { return false }
        let cal = Calendar.current
        return cal.isDateInToday(d.createdAt) && cal.component(.hour, from: Date()) < 12
    }

    var nextDigestFire: Date { DigestSchedule.nextFire(after: Date(), minutes: state.settings.digestMinutes) }

    /// Worth reading the mailboxes on opening the app: switched on and the last digest is more than three hours old.
    var digestDue: Bool {
        guard state.settings.digestEnabled, !digestInFlight, !isDemo, !digestAccounts.isEmpty else { return false }
        guard let last = latestDigest?.createdAt else { return true }
        return Date().timeIntervalSince(last) > 3 * 3600
    }

    /// Reads the chosen mailboxes (read-only), summarizes and plans the morning notification.
    /// In the background iOS grants about 30 seconds: shorter timeouts, fewer mails, and rules once time runs short.
    @discardableResult
    func prepareDigest(background: Bool = false) async -> MailDigest? {
        guard state.settings.digestEnabled, !digestInFlight, !isDemo else { return nil }
        let accounts = digestAccounts
        let jobs: [(IMAPAccount, String)] = accounts.compactMap { a in mailPassword(a).map { (a, $0) } }
        guard !jobs.isEmpty else {
            digestStatus = "Wähle in den Einstellungen mindestens ein eingerichtetes Postfach für das Resümee."
            return nil
        }
        digestInFlight = true
        defer { digestInFlight = false }
        let started = Date()
        noteDeliveredDigest(now: started)
        let since = DigestSchedule.periodStart(lastDelivered: state.digestDeliveredAt, now: started)
        digestStatus = "Lese \(Wording.list(accounts.map(\.name))) …"

        let limit = background ? 40 : 80
        let timeout: Double = background ? 14 : 45
        // All mailboxes at once; parsing happens off the main thread as well.
        let fetched = await withTaskGroup(of: (String, Result<[DigestMail], Error>).self) { group in
            for (account, password) in jobs {
                group.addTask {
                    do {
                        let r = try await IMAPClient.fetchRecent(account: account, password: password, since: since, excludingUIDs: [],
                                                                 knownUIDValidity: nil, limit: limit, maxBytes: 16_384, timeout: timeout)
                        let mails: [DigestMail] = r.messages.compactMap { m in
                            let parsed = MIME.parse(m.raw)
                            let received = m.internalDate ?? parsed.date ?? started
                            guard received >= since else { return nil }
                            return DigestMail(id: "\(account.id.uuidString)-\(r.uidValidity)-\(m.uid)", mailbox: account.name,
                                              subject: parsed.subject, from: parsed.from, received: received, text: parsed.text,
                                              bulk: parsed.bulk, automated: parsed.automated, messageID: parsed.messageID)
                        }
                        return (account.name, .success(mails))
                    } catch {
                        return (account.name, .failure(error))
                    }
                }
            }
            var all: [(String, Result<[DigestMail], Error>)] = []
            for await r in group { all.append(r) }
            return all
        }
        var mails: [DigestMail] = []
        var problems: [String] = []
        for (name, result) in fetched {
            switch result {
            case .success(let list): mails += list
            case .failure(let error): problems.append("\(name): \(error.localizedDescription)")
            }
        }
        // Nothing could be read: keep the last digest instead of claiming an empty inbox.
        guard problems.count < jobs.count else {
            digestStatus = problems.joined(separator: "\n")
            await scheduleDigestNotification()
            return nil
        }
        digestStatus = mails.isEmpty ? nil : "Fasse \(DigestComposer.mails(mails.count)) zusammen …"
        let digest = await DigestBuilder.build(id: UUID().uuidString, mails: mails, digester: ai.digester(timeout: background ? 12 : 40),
                                               now: Date(), since: since, mailboxes: accounts.map(\.name),
                                               deadline: started.addingTimeInterval(background ? 22 : 150))
        withAnimation(.smooth) {
            state.digests.insert(digest, at: 0)
            if state.digests.count > 7 { state.digests.removeLast(state.digests.count - 7) }
        }
        digestStatus = problems.isEmpty ? nil : problems.joined(separator: "\n")
        await replaceGenericDigest(with: digest, background: background)
        await scheduleDigestNotification()
        saveNow()
        return digest
    }

    /// A planned digest notification whose time has passed has gone out.
    func noteDeliveredDigest(now: Date = Date()) {
        guard let fire = state.digestScheduledFor, fire <= now else { return }
        state.digestDeliveredAt = fire
        state.digestDeliveredGeneric = state.digestScheduledGeneric
        state.digestScheduledFor = nil
        state.digestScheduledGeneric = false
    }

    /// The generic notification went out because nothing was ready in time. In the background the real
    /// digest takes its place quietly; in the app it is on screen anyway, so the old one just goes.
    private func replaceGenericDigest(with digest: MailDigest, background: Bool) async {
        guard state.digestDeliveredGeneric, let at = state.digestDeliveredAt, Date().timeIntervalSince(at) < 4 * 3600 else { return }
        state.digestDeliveredGeneric = false
        if background, !digest.isEmpty {
            await Notifier.deliverDigestNow(digest, suggestions: openSuggestions.count)
        } else {
            Notifier.clearDeliveredDigest()
        }
    }

    /// Plans the next digest notification with the newest content, or an honest pointer when there is none.
    func scheduleDigestNotification() async {
        guard !isDemo else { return }
        noteDeliveredDigest()
        guard state.settings.digestEnabled, !digestAccounts.isEmpty else {
            Notifier.removeDigest()
            state.digestScheduledFor = nil
            state.digestScheduledGeneric = false
            scheduleDigestRefresh()
            return
        }
        let fire = nextDigestFire
        // Content from up to 18 hours before the delivery still counts; the subtitle then says how old it is.
        let fresh = latestDigest.flatMap { fire.timeIntervalSince($0.createdAt) < 18 * 3600 ? $0 : nil }
        let scheduled = await Notifier.scheduleDigest(fresh, at: fire, mailboxes: digestAccounts.map(\.name), suggestions: openSuggestions.count)
        state.digestScheduledFor = scheduled ? fire : nil
        state.digestScheduledGeneric = scheduled && fresh == nil
        saveNow()
        scheduleDigestRefresh()
    }

    /// Asks iOS for a background run shortly before the delivery; when it really happens is up to iOS.
    func scheduleDigestRefresh() {
        guard !isDemo else { return }
        guard state.settings.digestEnabled, !digestAccounts.isEmpty else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: AppRefresh.digest)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: AppRefresh.digest)
        request.earliestBeginDate = max(Date().addingTimeInterval(15 * 60), nextDigestFire.addingTimeInterval(-75 * 60))
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Entry point of the background refresh.
    func runDigestRefresh() async {
        await prepareDigest(background: true)
        scheduleDigestRefresh()
    }

    /// After the settings changed: ask for permission in context, then fetch or just re-plan.
    func digestSettingsChanged() async {
        if state.settings.digestEnabled, !(await Notifier.isAuthorized()) { _ = await Notifier.requestAuthorization() }
        if digestDue {
            await prepareDigest()
        } else {
            await scheduleDigestNotification()
        }
    }

    /// A mail that asks for something becomes a task in the vault.
    func addTask(from item: DigestItem) {
        var title = Wording.clip(item.summary, 80).trimmingCharacters(in: .whitespacesAndNewlines)
        if title.hasSuffix(".") { title.removeLast() }
        addTask(title: title.isEmpty ? item.subject : title, date: nil, wichtig: item.priority == .wichtig,
                notes: "Aus der Mail von \(item.sender) (\(item.mailbox)): \(item.subject)")
        flash("Als Aufgabe übernommen")
    }
}

extension DigestItem {
    /// Opens the message in Apple Mail, if the account is set up there.
    var mailURL: URL? {
        guard var id = messageID?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else { return nil }
        if !id.hasPrefix("<") { id = "<\(id)>" }
        guard let encoded = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: ".-_@"))) else { return nil }
        return URL(string: "message://\(encoded)")
    }
}
