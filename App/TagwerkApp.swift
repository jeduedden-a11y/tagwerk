import SwiftUI
import UserNotifications

@main
struct TagwerkApp: App {
    @State private var store: Store
    private let initialTab: AppTab
    private let openSettings: Bool
    private let openSheet: String

    init() {
        // Launch arguments become UserDefaults: -TWDemo YES -TWTab termine -TWSheet resuemee
        let defaults = UserDefaults.standard
        let tabArg = defaults.string(forKey: "TWTab") ?? ""
        let store = Store(demo: defaults.bool(forKey: "TWDemo"))
        _store = State(initialValue: store)
        // Siri and Kurzbefehle (AppShortcuts.swift) read the planner and route through this store.
        Store.current = store
        initialTab = AppTab(rawValue: tabArg) ?? (tabArg == "termine" ? .planer : .heute)
        openSettings = tabArg == "einstellungen"
        openSheet = defaults.string(forKey: "TWSheet") ?? ""
        // Before the first scene: a tap on the digest that launches the app must find its delegate.
        UNUserNotificationCenter.current().delegate = NotificationRouter.shared
        Notifier.registerCategories()
    }

    var body: some Scene {
        let refresher = store
        WindowGroup {
            RootView(initialTab: initialTab, openSettings: openSettings, openSheet: openSheet)
                .environment(store)
                .environment(\.locale, germanLocale)
        }
        // iOS wakes the app shortly before the digest time to read the mailboxes (identifier in Info.plist).
        .backgroundTask(.appRefresh(AppRefresh.digest)) {
            await refresher.runDigestRefresh()
        }
    }
}
