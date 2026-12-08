import ActivityKit
import Foundation

/// A recorded run on the Lock Screen and in the Dynamic Island. Compiled into the app, which starts and updates it
/// (RunLiveActivity.swift), and into the widget extension, which draws it (Widgets/TagwerkWidgets.swift).
struct RunActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable, Hashable {
            case running, paused, finished
        }

        var phase: Phase
        /// Kilometres so far.
        var km: Double
        /// While running: the moment the clock would have shown 0:00 without the pauses, so the Lock Screen counts on its own.
        var clockStart: Date
        /// Paused and finished: the time to show.
        var elapsed: TimeInterval
        /// Average minutes per kilometre, from 50 metres on.
        var pace: Double?
    }
}

/// German numbers for the run, shared by app and widget.
enum RunActivityText {
    /// "3,42"
    static func km(_ v: Double) -> String {
        String(format: "%.2f", v).replacingOccurrences(of: ".", with: ",")
    }

    /// "5:21"
    static func pace(_ minutesPerKm: Double) -> String {
        let total = Int((minutesPerKm * 60).rounded())
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    /// "27:13", "1:04:09"
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded()))
        let h = s / 3600
        let m = (s % 3600) / 60
        let rest = s % 60
        return h > 0 ? "\(h):" + String(format: "%02d:%02d", m, rest) : "\(m):" + String(format: "%02d", rest)
    }
}
