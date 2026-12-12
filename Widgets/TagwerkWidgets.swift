import ActivityKit
import SwiftUI
import WidgetKit

@main
struct TagwerkWidgets: WidgetBundle {
    var body: some Widget {
        RunLiveActivityWidget()
        SprintLiveActivityWidget()
    }
}

/// The run while it is recorded: time, distance and pace on the Lock Screen, compact in the Dynamic Island.
struct RunLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RunActivityAttributes.self) { context in
            RunLockScreenView(state: context.state)
                .activitySystemActionForegroundColor(RunStyle.tint)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text("\(RunActivityText.km(state.km)) km")
                            .monospacedDigit()
                    } icon: {
                        Image(systemName: RunStyle.symbol(state.phase))
                            .foregroundStyle(RunStyle.tint)
                    }
                    .font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    RunClockText(state: state)
                        .font(.headline)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(RunStyle.paceLine(state))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: RunStyle.symbol(state.phase))
                    .foregroundStyle(RunStyle.tint)
            } compactTrailing: {
                Text(RunActivityText.km(state.km))
                    .monospacedDigit()
            } minimal: {
                Image(systemName: RunStyle.symbol(state.phase))
                    .foregroundStyle(RunStyle.tint)
            }
        }
    }
}

struct RunLockScreenView: View {
    let state: RunActivityAttributes.ContentState

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: RunStyle.symbol(state.phase))
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(RunStyle.tint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(RunStyle.title(state.phase))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                RunClockText(state: state)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(RunActivityText.km(state.km)) km")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                Text(state.pace.map { "\(RunActivityText.pace($0)) /km" } ?? "– /km")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

/// Counts on its own while running; paused and finished show the time that was reached.
struct RunClockText: View {
    let state: RunActivityAttributes.ContentState

    var body: some View {
        if state.phase == .running {
            Text(timerInterval: state.clockStart...Date.distantFuture, countsDown: false)
        } else {
            Text(RunActivityText.clock(state.elapsed))
        }
    }
}

enum RunStyle {
    /// The app's run colour (Color.run).
    static let tint = Color(red: 0x37 / 255, green: 0x8A / 255, blue: 0xDD / 255)

    static func symbol(_ phase: RunActivityAttributes.ContentState.Phase) -> String {
        switch phase {
        case .running: return "figure.run"
        case .paused: return "pause.fill"
        case .finished: return "flag.checkered"
        }
    }

    static func title(_ phase: RunActivityAttributes.ContentState.Phase) -> String {
        switch phase {
        case .running: return "Lauf"
        case .paused: return "Pausiert"
        case .finished: return "Lauf beendet"
        }
    }

    static func paceLine(_ state: RunActivityAttributes.ContentState) -> String {
        guard let pace = state.pace else { return "Die Pace folgt ab 50 Metern." }
        return "Schnitt \(RunActivityText.pace(pace)) pro Kilometer"
    }
}
