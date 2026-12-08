import ActivityKit
import Foundation

/// The run on the Lock Screen while it is recorded (drawn by the widget extension). The clock counts there on its own;
/// distance and pace go out at most every 10 seconds or 50 metres, pause and resume at once.
@MainActor
final class RunLiveActivity {
    private var activity: Activity<RunActivityAttributes>?
    private var lastUpdate = Date.distantPast
    private var lastKm = 0.0

    func start(_ state: RunActivityAttributes.ContentState) {
        guard activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: RunActivityAttributes(),
                                         content: ActivityContent(state: state, staleDate: nil),
                                         pushType: nil)
        lastUpdate = Date()
        lastKm = state.km
    }

    func update(_ state: RunActivityAttributes.ContentState, force: Bool = false) {
        guard let activity else { return }
        guard force || Date().timeIntervalSince(lastUpdate) >= 10 || abs(state.km - lastKm) >= 0.05 else { return }
        lastUpdate = Date()
        lastKm = state.km
        let content = ActivityContent(state: state, staleDate: nil)
        Task { await activity.update(content) }
    }

    /// With a final state the result stays on the Lock Screen for ten minutes; without one (discarded) it goes at once.
    func end(_ result: RunActivityAttributes.ContentState?) {
        guard let activity else { return }
        self.activity = nil
        if let result {
            let content = ActivityContent(state: result, staleDate: nil)
            Task { await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(10 * 60))) }
        } else {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// After the app was closed during a run its activity would linger; at launch every one but our own ends.
    func endLeftovers() {
        let own = activity?.id
        for old in Activity<RunActivityAttributes>.activities where old.id != own {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
