import ActivityKit
import Foundation
import TagwerkCore

/// Starts and ends the Freistunden-Sprint on the Lock Screen. The clock runs there on its own; the only update is
/// "Starten", which the intent does (SprintActivityAttributes.swift). The activity is stale at the end of the window
/// and ended the next time the app is active.
@MainActor
final class SprintLiveActivity {
    func start(window: FreeWindow, task: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard let day = DayKey.date(window.date) else { return }
        let startDate = day.addingTimeInterval(Double(window.start * 60))
        let endDate = day.addingTimeInterval(Double(window.end * 60))
        let turnDate = day.addingTimeInterval(Double(window.turnPoint * 60))
        self.end(windowId: nil)
        let attributes = SprintActivityAttributes(windowId: window.id, reason: window.reason, next: window.next, task: task,
                                                  start: startDate, end: endDate, turn: turnDate)
        _ = try? Activity.request(attributes: attributes,
                                  content: ActivityContent(state: .init(phase: .ready, startedAt: nil), staleDate: endDate),
                                  pushType: nil)
    }

    /// Ends one window's activity (or all with nil); a finished one stays fifteen minutes with its result.
    func end(windowId: String?, startedAt: Date? = nil) {
        for a in Activity<SprintActivityAttributes>.activities where windowId == nil || a.attributes.windowId == windowId {
            if let startedAt {
                let content = ActivityContent(state: SprintActivityAttributes.ContentState(phase: .done, startedAt: startedAt), staleDate: nil)
                Task { await a.end(content, dismissalPolicy: .after(Date().addingTimeInterval(15 * 60))) }
            } else {
                Task { await a.end(nil, dismissalPolicy: .immediate) }
            }
        }
    }

    /// Activities whose window is over.
    func endFinished(now: Date = Date()) {
        for a in Activity<SprintActivityAttributes>.activities where a.attributes.end <= now {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
