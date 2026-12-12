import ActivityKit
import AppIntents
import Foundation
import UserNotifications

/// A free window on the Lock Screen and in the Dynamic Island: countdown to the next lesson, one task, one button.
/// Compiled into the app, which starts it (SprintLiveActivity.swift), and into the widget extension, which draws it.
struct SprintActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable, Hashable {
            case ready, running, done
        }

        var phase: Phase
        /// When "Starten" was tapped.
        var startedAt: Date?
    }

    var windowId: String
    /// "Entfall Mathematik", "Freistunde"
    var reason: String
    /// "Geschichte, A112"
    var next: String?
    var task: String
    var start: Date
    var end: Date
    /// After the first third: not started by then means the window is let go.
    var turn: Date
}

/// Shared between the intent (which may run while the app is in the background) and the app.
enum SprintSignal {
    static func startedKey(_ windowId: String) -> String { "TWSprintStarted.\(windowId)" }
    static func turnNotificationID(_ windowId: String) -> String { "tw.sprint.turn.\(windowId)" }

    static func started(_ windowId: String) -> Date? {
        UserDefaults.standard.object(forKey: startedKey(windowId)) as? Date
    }
}

/// The one button of the Live Activity. Runs in the app's process: marks the start, switches the activity to the
/// running clock and removes the turning-point reminder.
struct StartSprintIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Sprint starten"
    static let description = IntentDescription("Beginnt die Aufgabe der Freistunde.")

    @Parameter(title: "Fenster")
    var windowId: String

    init() {}

    init(windowId: String) {
        self.windowId = windowId
    }

    func perform() async throws -> some IntentResult {
        let now = Date()
        UserDefaults.standard.set(now, forKey: SprintSignal.startedKey(windowId))
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [SprintSignal.turnNotificationID(windowId)])
        for activity in Activity<SprintActivityAttributes>.activities where activity.attributes.windowId == windowId {
            let state = SprintActivityAttributes.ContentState(phase: .running, startedAt: now)
            await activity.update(ActivityContent(state: state, staleDate: activity.attributes.end))
        }
        return .result()
    }
}

/// German wording shared by app and widget.
enum SprintText {
    /// "10:40"
    static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
