import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The free window on the Lock Screen: countdown to the next lesson, the turning point, one task, one button.
struct SprintLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SprintActivityAttributes.self) { context in
            SprintLockScreenView(attributes: context.attributes, state: context.state)
                .activitySystemActionForegroundColor(SprintStyle.tint)
        } dynamicIsland: { context in
            let a = context.attributes
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(a.reason).lineLimit(1)
                    } icon: {
                        Image(systemName: SprintStyle.symbol(state.phase)).foregroundStyle(SprintStyle.tint)
                    }
                    .font(.subheadline.weight(.semibold))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    SprintClock(attributes: a, state: state)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(SprintStyle.tint)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 90, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.task).font(.headline).lineLimit(1)
                            Text(SprintStyle.detail(a, state)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 6)
                        if state.phase == .ready {
                            Button(intent: StartSprintIntent(windowId: a.windowId)) {
                                Label("Starten", systemImage: "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(SprintStyle.tint)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: SprintStyle.symbol(state.phase)).foregroundStyle(SprintStyle.tint)
            } compactTrailing: {
                SprintClock(attributes: a, state: state)
                    .monospacedDigit()
                    .foregroundStyle(SprintStyle.tint)
                    .frame(maxWidth: 52)
            } minimal: {
                SprintClock(attributes: a, state: state)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(SprintStyle.tint)
                    .frame(maxWidth: 36)
            }
        }
    }
}

struct SprintLockScreenView: View {
    let attributes: SprintActivityAttributes
    let state: SprintActivityAttributes.ContentState

    var body: some View {
        let a = attributes
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Label(a.reason, systemImage: SprintStyle.symbol(state.phase))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SprintStyle.tint)
                    Text(a.next.map { "Bis \($0)" } ?? "Bis \(SprintText.clock(a.end))")
                        .font(.headline)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    SprintClock(attributes: a, state: state)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(SprintStyle.tint)
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                    Text(SprintStyle.detail(a, state))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            SprintProgress(attributes: a)
            HStack(alignment: .center, spacing: 12) {
                Text(a.task)
                    .font(.headline)
                    .lineLimit(2)
                Spacer(minLength: 8)
                if state.phase == .ready {
                    Button(intent: StartSprintIntent(windowId: a.windowId)) {
                        Label("Starten", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(SprintStyle.tint)
                    .accessibilityHint("Beginnt die Aufgabe jetzt.")
                }
            }
        }
        .padding(16)
        .accessibilityElement(children: .contain)
    }
}

/// Counts down to the end of the window; after "Starten" it counts the work time up.
struct SprintClock: View {
    let attributes: SprintActivityAttributes
    let state: SprintActivityAttributes.ContentState

    var body: some View {
        switch state.phase {
        case .ready:
            Text(timerInterval: Date()...max(Date(), attributes.end), countsDown: true)
        case .running:
            Text(timerInterval: (state.startedAt ?? attributes.start)...Date.distantFuture, countsDown: false)
        case .done:
            Text(SprintStyle.minutes(from: state.startedAt ?? attributes.start, to: attributes.end))
        }
    }
}

/// The window as a bar that fills on its own, with a mark at the turning point.
struct SprintProgress: View {
    let attributes: SprintActivityAttributes

    var body: some View {
        let total = attributes.end.timeIntervalSince(attributes.start)
        let turn = total > 0 ? attributes.turn.timeIntervalSince(attributes.start) / total : 0.33
        ProgressView(timerInterval: attributes.start...attributes.end, countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear)
        .tint(SprintStyle.tint)
        .overlay(alignment: .leading) {
            GeometryReader { geo in
                Capsule()
                    .fill(.primary)
                    .frame(width: 2, height: 12)
                    .offset(x: geo.size.width * turn - 1, y: geo.size.height / 2 - 6)
            }
        }
        .accessibilityLabel("Umkehrpunkt \(SprintText.clock(attributes.turn))")
    }
}

enum SprintStyle {
    /// Teal, distinct from the run's blue.
    static let tint = Color(red: 0x64 / 255, green: 0xD2 / 255, blue: 0xFF / 255)

    static func symbol(_ phase: SprintActivityAttributes.ContentState.Phase) -> String {
        switch phase {
        case .ready: return "clock"
        case .running: return "bolt.fill"
        case .done: return "checkmark.circle.fill"
        }
    }

    static func detail(_ a: SprintActivityAttributes, _ s: SprintActivityAttributes.ContentState) -> String {
        switch s.phase {
        case .ready: return "Umkehrpunkt \(SprintText.clock(a.turn))"
        case .running: return "Lücke bis \(SprintText.clock(a.end))"
        case .done: return "Lücke genutzt"
        }
    }

    static func minutes(from: Date, to: Date) -> String {
        "\(max(0, Int(to.timeIntervalSince(from) / 60))) min"
    }
}
