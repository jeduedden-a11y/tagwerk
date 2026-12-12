import EventKit
import Foundation
import TagwerkCore
import UserNotifications

/// Local notifications: the push channel that a Markdown note cannot be.
enum Notifier {
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func isAuthorized() async -> Bool {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        return s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    private static func components(day: String, minutes: Int) -> DateComponents? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var c = DateComponents()
        c.year = p[0]
        c.month = p[1]
        c.day = p[2]
        c.hour = minutes / 60
        c.minute = minutes % 60
        return c
    }

    static let weeklyID = "tw.weekly"

    /// `weekly`: the Bilanz so far, when the app plans on the Sunday itself; other Sundays get a general line.
    /// One morning notification of the Labor: the lots of that day.
    struct LotNote {
        var day: String
        var title: String
        var body: String
    }

    static func reschedule(state: AppState, overdue: Int, weekly: String? = nil, sprints: [FreeWindow] = [], lots: [LotNote] = []) async {
        let center = UNUserNotificationCenter.current()
        guard await isAuthorized() else { return }
        let pending = await center.pendingNotificationRequests()
        // The digest has its own schedule (scheduleDigest) and stays.
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("tw.") && !$0.hasPrefix(digestID) })

        let now = Date()
        let today = DayKey.today(now)
        var requests: [UNNotificationRequest] = []

        if state.settings.dailyReminder {
            for offset in 0..<7 {
                let key = DayKey.adding(offset, to: today)
                if offset == 0, state.days[key]?.hasContent == true { continue }
                guard let comps = components(day: key, minutes: state.settings.dailyReminderMinutes),
                      let fire = Calendar.current.date(from: comps), fire > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = "Wie war dein Tag?"
                content.body = "Gewohnheiten abhaken und zwei Sätze schreiben. Die Bewertung übernimmt die KI, du kannst sie ändern."
                content.sound = .default
                content.threadIdentifier = "tagwerk.daily"
                requests.append(UNNotificationRequest(identifier: "tw.daily.\(key)", content: content,
                                                      trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }

        if state.settings.weeklyBalance {
            for offset in 0..<28 {
                let key = DayKey.adding(offset, to: today)
                guard Planner.weekday(key) == 7,
                      let comps = components(day: key, minutes: state.settings.weeklyBalanceMinutes),
                      let fire = Calendar.current.date(from: comps), fire > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = "Wochenbilanz"
                if offset == 0, let weekly {
                    content.body = weekly
                } else {
                    content.body = "Wie lief die Woche? Die Bilanz zeigt, welche Gewohnheiten getragen haben und wo es gehakt hat."
                }
                content.threadIdentifier = "tagwerk.weekly"
                requests.append(UNNotificationRequest(identifier: "\(weeklyID).\(key)", content: content,
                                                      trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }

        // Labor: the lot of the day in the morning, a week ahead.
        if state.settings.lotReminder {
            for lot in lots {
                guard let comps = components(day: lot.day, minutes: state.settings.lotMinutes),
                      let fire = Calendar.current.date(from: comps), fire > now else { continue }
                let content = UNMutableNotificationContent()
                content.title = lot.title
                content.body = lot.body
                content.sound = .default
                content.threadIdentifier = "tagwerk.labor"
                requests.append(UNNotificationRequest(identifier: "\(lotID).\(lot.day)", content: content,
                                                      trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }

        // Freistunden-Sprint: at the start of each free window of today and tomorrow.
        for w in sprints.prefix(8) {
            guard let comps = components(day: w.date, minutes: w.start),
                  let fire = Calendar.current.date(from: comps), fire > now else { continue }
            let content = UNMutableNotificationContent()
            content.title = "\(w.reason): \(w.minutes) Minuten frei"
            content.body = w.next.map { "Bis \($0). Tippen, um eine Aufgabe für die Lücke zu wählen." } ?? "Tippen, um eine Aufgabe für die Lücke zu wählen."
            content.sound = .default
            content.threadIdentifier = "tagwerk.sprint"
            content.categoryIdentifier = sprintCategory
            content.userInfo = ["date": w.date, "start": w.start, "end": w.end, "reason": w.reason, "next": w.next ?? ""]
            requests.append(UNNotificationRequest(identifier: "\(sprintID).\(w.id)", content: content,
                                                  trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
        // The turning point of the running sprint, if it has not been started.
        if let s = state.activeSprint, s.startedAt == nil, !s.declined,
           let comps = components(day: s.date, minutes: s.window.turnPoint), let fire = Calendar.current.date(from: comps), fire > now {
            let content = UNMutableNotificationContent()
            content.title = "Umkehrpunkt"
            content.body = "\(s.taskTitle) ist noch nicht begonnen. Jetzt starten oder die Lücke bewusst lassen?"
            content.sound = .default
            content.threadIdentifier = "tagwerk.sprint"
            content.categoryIdentifier = sprintTurnCategory
            requests.append(UNNotificationRequest(identifier: SprintSignal.turnNotificationID(s.windowId), content: content,
                                                  trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }

        let horizon = DayKey.adding(45, to: today)
        for t in state.tasks where !t.completed {
            guard let due = t.date, due >= today, due <= horizon else { continue }
            if let comps = components(day: due, minutes: state.settings.taskReminderMinutes), let fire = Calendar.current.date(from: comps), fire > now {
                let content = UNMutableNotificationContent()
                content.title = t.wichtig ? "Heute fällig, wichtig" : "Heute fällig"
                content.body = t.title
                content.sound = .default
                content.threadIdentifier = "tagwerk.tasks"
                requests.append(UNNotificationRequest(identifier: "tw.task.\(t.id)", content: content,
                                                      trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
            if t.wichtig, let comps = components(day: DayKey.adding(-1, to: due), minutes: 18 * 60), let fire = Calendar.current.date(from: comps), fire > now {
                let content = UNMutableNotificationContent()
                content.title = "Morgen fällig"
                content.body = t.title
                content.threadIdentifier = "tagwerk.tasks"
                requests.append(UNNotificationRequest(identifier: "tw.task.eve.\(t.id)", content: content,
                                                      trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
            }
        }

        for r in requests.prefix(60) { try? await center.add(r) }
        try? await center.setBadgeCount(overdue)
    }
}

// MARK: - Postfach-Resümee

extension Notifier {
    static let digestID = "tw.digest"
    /// A late digest that replaces the generic pointer which went out earlier.
    static let digestNowID = "tw.digest.now"
    static let digestCategory = "tw.digest"
    static let digestCategoryWithSuggestions = "tw.digest.vorschlaege"
    static let openDigestAction = "tw.digest.open"
    static let openSuggestionsAction = "tw.digest.suggestions"

    static let lotID = "tw.los"
    static let sprintID = "tw.sprint"
    static let sprintCategory = "tw.sprint"
    static let sprintTurnCategory = "tw.sprint.turn"
    static let sprintStartAction = "tw.sprint.start"
    static let sprintDeclineAction = "tw.sprint.decline"

    /// The buttons under a long-pressed digest; registered once at launch.
    static func registerCategories() {
        let open = UNNotificationAction(identifier: openDigestAction, title: "Resümee öffnen", options: [.foreground],
                                        icon: UNNotificationActionIcon(systemImageName: "text.append"))
        let suggestions = UNNotificationAction(identifier: openSuggestionsAction, title: "Terminvorschläge prüfen", options: [.foreground],
                                               icon: UNNotificationActionIcon(systemImageName: "calendar.badge.plus"))
        let plain = UNNotificationCategory(identifier: digestCategory, actions: [open], intentIdentifiers: [],
                                           hiddenPreviewsBodyPlaceholder: "Postfach-Resümee", options: [])
        let withSuggestions = UNNotificationCategory(identifier: digestCategoryWithSuggestions, actions: [open, suggestions], intentIdentifiers: [],
                                                     hiddenPreviewsBodyPlaceholder: "Postfach-Resümee", options: [])
        let start = UNNotificationAction(identifier: sprintStartAction, title: "Jetzt starten", options: [.foreground],
                                         icon: UNNotificationActionIcon(systemImageName: "play.fill"))
        let decline = UNNotificationAction(identifier: sprintDeclineAction, title: "Bewusst nicht", options: [],
                                           icon: UNNotificationActionIcon(systemImageName: "hand.raised"))
        let sprint = UNNotificationCategory(identifier: sprintCategory, actions: [], intentIdentifiers: [], options: [])
        let turn = UNNotificationCategory(identifier: sprintTurnCategory, actions: [start, decline], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([plain, withSuggestions, sprint, turn])
    }

    /// Sound and a normal interruption only when something important came in; otherwise the digest arrives quietly.
    static func digestContent(_ digest: MailDigest?, mailboxes: [String], suggestions: Int, fire: Date) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.threadIdentifier = "tagwerk.digest"
        content.categoryIdentifier = suggestions > 0 ? digestCategoryWithSuggestions : digestCategory
        if let digest {
            let text = DigestComposer.notification(digest)
            content.title = text.title
            var subtitle = text.subtitle
            if fire.timeIntervalSince(digest.createdAt) > 2 * 3600 {
                subtitle += " · Stand \(Format.moment(digest.createdAt, relativeTo: fire))"
            }
            content.subtitle = subtitle
            content.body = text.body
            let important = !digest.important.isEmpty
            content.sound = important ? .default : nil
            content.interruptionLevel = important ? .active : .passive
            content.relevanceScore = important ? 0.8 : 0.3
        } else {
            content.title = "Postfach-Resümee"
            content.body = mailboxes.isEmpty
                ? "Tippe, um deine neuen Mails zusammenzufassen."
                : "Tippe, um die neuen Mails aus \(Wording.list(mailboxes)) zusammenzufassen."
            content.interruptionLevel = .passive
            content.relevanceScore = 0.2
        }
        return content
    }

    /// Plans the digest for `fire`, replacing the previous plan. No notification for an empty digest.
    static func scheduleDigest(_ digest: MailDigest?, at fire: Date, mailboxes: [String], suggestions: Int) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [digestID])
        guard await isAuthorized() else { return false }
        if let digest, digest.isEmpty { return false }
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        let content = digestContent(digest, mailboxes: mailboxes, suggestions: suggestions, fire: fire)
        let request = UNNotificationRequest(identifier: digestID, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
        do {
            try await center.add(request)
            return true
        } catch {
            return false
        }
    }

    /// The real digest after the generic pointer: delivered at once, without sound.
    static func deliverDigestNow(_ digest: MailDigest, suggestions: Int) async {
        let center = UNUserNotificationCenter.current()
        guard await isAuthorized() else { return }
        center.removeDeliveredNotifications(withIdentifiers: [digestID, digestNowID])
        let content = digestContent(digest, mailboxes: digest.mailboxes, suggestions: suggestions, fire: Date())
        content.sound = nil
        content.interruptionLevel = .passive
        try? await center.add(UNNotificationRequest(identifier: digestNowID, content: content, trigger: nil))
    }

    static func removeDigest() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [digestID])
    }

    /// Once the digest is on screen, its notification has done its job.
    static func clearDeliveredDigest() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [digestID, digestNowID])
    }
}

/// Ways into the app from outside: taps on notifications (the digest opens its sheet, its second button the suggestions,
/// the Wochenbilanz the Verlauf) and Siri or Kurzbefehle (AppShortcuts.swift).
/// Set as the delegate in the app's init, so a tap that launches the app is not lost; the route waits until the UI attaches.
@MainActor
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()

    enum Route {
        case digest, suggestions, balance, weight, run, labor
        /// A free window starts: choose the task.
        case sprint(FreeWindow)
        case sprintBegin, sprintDecline
    }

    private var pending: Route?
    private var handler: ((Route) -> Void)?

    func attach(_ handler: @escaping (Route) -> Void) {
        self.handler = handler
        if let p = pending {
            pending = nil
            handler(p)
        }
    }

    private func route(_ r: Route) {
        if let handler { handler(r) } else { pending = r }
    }

    /// Siri and Kurzbefehle take the same way in as a tap on a notification.
    func open(_ r: Route) {
        route(r)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        let action = response.actionIdentifier
        let r: Route?
        let info = response.notification.request.content.userInfo
        if action == Notifier.sprintStartAction {
            r = .sprintBegin
        } else if action == Notifier.sprintDeclineAction {
            r = .sprintDecline
        } else if id.hasPrefix(Notifier.sprintID + ".turn") && action != UNNotificationDismissActionIdentifier {
            r = .sprintBegin
        } else if id.hasPrefix(Notifier.sprintID + "."), action != UNNotificationDismissActionIdentifier,
                  let date = info["date"] as? String, let start = info["start"] as? Int, let end = info["end"] as? Int {
            let next = (info["next"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            r = .sprint(FreeWindow(date: date, start: start, end: end, reason: info["reason"] as? String ?? "Freistunde", next: next))
        } else if id.hasPrefix(Notifier.lotID) && action != UNNotificationDismissActionIdentifier {
            r = .labor
        } else if action == Notifier.openSuggestionsAction {
            r = .suggestions
        } else if id.hasPrefix(Notifier.digestID) && action != UNNotificationDismissActionIdentifier {
            r = .digest
        } else if id.hasPrefix(Notifier.weeklyID) && action != UNNotificationDismissActionIdentifier {
            r = .balance
        } else {
            r = nil
        }
        Task { @MainActor in
            if let r { self.route(r) }
            completionHandler()
        }
    }

    /// In the app the digest still shows as a banner, quietly.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler(notification.request.identifier.hasPrefix(Notifier.digestID) ? [.banner, .list] : [.banner, .list, .sound])
    }
}

/// Writes accepted appointments into a calendar of the user's choice (e.g. the iCloud calendar "Termine").
@MainActor
final class CalendarService {
    static let shared = CalendarService()
    let store = EKEventStore()

    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func requestAccess() async -> Bool {
        if hasAccess { return true }
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    func calendars() -> [EKCalendar] {
        guard hasAccess else { return [] }
        return store.calendars(for: .event).filter { $0.allowsContentModifications }.sorted { $0.title < $1.title }
    }

    func add(_ a: Appointment, calendarIdentifier: String?) async -> String? {
        guard await requestAccess() else { return nil }
        let event = EKEvent(eventStore: store)
        event.title = a.title
        event.location = a.location
        var notes: [String] = []
        if let subject = a.subject { notes.append("Aus E-Mail: \(subject)") }
        if let from = a.from, !from.isEmpty { notes.append("Von: \(from)") }
        event.notes = notes.isEmpty ? nil : notes.joined(separator: "\n")
        event.calendar = calendarIdentifier.flatMap { store.calendar(withIdentifier: $0) } ?? store.defaultCalendarForNewEvents
        guard let dayStart = DayKey.date(a.date) else { return nil }
        if a.allDay || a.startTime == nil {
            event.isAllDay = true
            event.startDate = dayStart
            event.endDate = dayStart.addingTimeInterval(86_400)
        } else {
            func at(_ hhmm: String) -> Date? {
                let p = hhmm.split(separator: ":").compactMap { Int($0) }
                guard p.count == 2 else { return nil }
                return Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: dayStart)
            }
            let start = a.startTime.flatMap(at) ?? dayStart
            event.startDate = start
            event.endDate = a.endTime.flatMap(at).flatMap { $0 > start ? $0 : nil } ?? start.addingTimeInterval(3600)
        }
        do {
            try store.save(event, span: .thisEvent, commit: true)
            return event.eventIdentifier
        } catch {
            return nil
        }
    }
}
