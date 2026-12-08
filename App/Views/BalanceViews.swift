import SwiftUI
import TagwerkCore

// MARK: - Data

extension Store {
    /// The days on which each habit was done.
    var doneSets: [String: Set<String>] {
        var sets: [String: Set<String>] = [:]
        for d in state.days.values {
            for (key, value) in d.habits where value { sets[key, default: []].insert(d.date) }
        }
        return sets
    }

    /// Ends of the weeks the Bilanz can scroll back to, oldest first, the last one today:
    /// at most half a year, and not before the first day with an entry.
    var balanceWeekEnds: [String] {
        let today = self.today
        let first = state.days.keys.min() ?? today
        let span = max(0, DayKey.distance(from: first, to: today) ?? 0)
        let count = max(1, min(26, span / 7 + 1))
        return (0..<count).reversed().map { DayKey.adding(-7 * $0, to: today) }
    }
}

enum BalanceText {
    static func window(_ days: Int) -> String {
        switch days {
        case 7: return "1 Woche"
        case 14: return "2 Wochen"
        default: return "\(days) Tage"
        }
    }

    /// "8.12." for a day key.
    static func day(_ key: String) -> String {
        guard let d = DayKey.date(key) else { return key }
        return d.formatted(.dateTime.day().month(.defaultDigits).locale(germanLocale))
    }
}

// MARK: - Shapes

/// A ring sector around the centre of its frame. Angles in radians, clockwise on screen, 0 at three o'clock.
struct RingSector: Shape {
    var start: Double
    var end: Double
    var inner: Double
    var outer: Double

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get { AnimatablePair(AnimatablePair(start, end), AnimatablePair(inner, outer)) }
        set {
            start = newValue.first.first
            end = newValue.first.second
            inner = newValue.second.first
            outer = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let i = max(0, inner)
        let o = max(outer, i + 0.01)
        var p = Path()
        p.addArc(center: c, radius: o, startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
        p.addArc(center: c, radius: i, startAngle: .radians(end), endAngle: .radians(start), clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// An arc around the centre of its frame, for strokes.
struct RingArc: Shape {
    var start: Double
    var end: Double
    var radius: Double

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
        get { AnimatablePair(AnimatablePair(start, end), radius) }
        set {
            start = newValue.first.first
            end = newValue.first.second
            radius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: max(0, radius),
                 startAngle: .radians(start), endAngle: .radians(end), clockwise: false)
        return p
    }
}

// MARK: - The rose (design B)

/// All three windows in one rose: 30 days as a shadow, 2 weeks as a line across the petal,
/// the week as the full petal in the middle. A petal beyond its shadow: the week runs better than the month.
struct BalanceRose: View {
    var week: BalanceWindow
    var twoWeeks: BalanceWindow
    var month: BalanceWindow
    var caption: String
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let cap = 1.6

    var body: some View {
        GeometryReader { geo in
            let width = Double(geo.size.width)
            let minR = width * 0.1033
            let unit = width * 0.1429 * (grown ? 1 : 0.02)
            ZStack {
                grid(minR: minR, unit: unit)
                ForEach(Array(week.entries.enumerated()), id: \.element.key) { i, e in
                    petal(i, e, minR: minR, unit: unit)
                }
                hub(minR: minR)
                ForEach(Array(week.entries.enumerated()), id: \.element.key) { i, e in
                    label(i, e, minR: minR, unit: unit, size: geo.size)
                }
            }
        }
        .aspectRatio(329.0 / 300.0, contentMode: .fit)
        .frame(maxWidth: 380)
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .onAppear {
            if reduceMotion {
                grown = true
            } else {
                withAnimation(.smooth(duration: 0.9).delay(0.1)) { grown = true }
            }
        }
    }

    private func radius(_ ratio: Double, minR: Double, unit: Double) -> Double {
        minR + min(max(ratio, 0), BalanceRose.cap) * unit
    }

    private func angles(_ i: Int) -> (Double, Double) {
        let n = Double(max(week.entries.count, 1))
        let seg = 2 * Double.pi / n
        return (Double(i) * seg - Double.pi / 2 + 0.03, Double(i + 1) * seg - Double.pi / 2 - 0.03)
    }

    private var cardColor: Color { Color(uiColor: .secondarySystemGroupedBackground) }

    private func grid(minR: Double, unit: Double) -> some View {
        ZStack {
            RingArc(start: 0, end: 2 * Double.pi, radius: radius(0.5, minR: minR, unit: unit))
                .stroke(Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
            RingArc(start: 0, end: 2 * Double.pi, radius: radius(1, minR: minR, unit: unit))
                .stroke(Color.primary.opacity(0.32), lineWidth: 1.2)
            RingArc(start: 0, end: 2 * Double.pi, radius: radius(BalanceRose.cap, minR: minR, unit: unit))
                .stroke(Color.primary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [1, 5]))
        }
    }

    private func petal(_ i: Int, _ e: BalanceEntry, minR: Double, unit: Double) -> some View {
        let range = angles(i)
        let a0 = range.0
        let a1 = range.1
        let span = a1 - a0
        let b0 = a0 + span * 0.24
        let b1 = a1 - span * 0.24
        let e14 = twoWeeks.entry(e.key) ?? e
        let e30 = month.entry(e.key) ?? e
        let r7 = radius(e.ratio, minR: minR, unit: unit)
        let r14 = radius(e14.ratio, minR: minR, unit: unit)
        let r30 = radius(e30.ratio, minR: minR, unit: unit)
        return ZStack {
            RingSector(start: a0, end: a1, inner: minR, outer: r30)
                .fill(Color.habitScore(e30.score).opacity(0.24))
            RingSector(start: b0, end: b1, inner: minR, outer: r7)
                .fill(Color.habitScore(e.score))
            RingSector(start: b0, end: b1, inner: r7 - 2.5, outer: r7)
                .fill(Color.white.opacity(e.ratio > 1 ? 0.92 : 0))
            RingArc(start: a0 + 0.02, end: a1 - 0.02, radius: r14)
                .stroke(cardColor, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            RingArc(start: a0 + 0.02, end: a1 - 0.02, radius: r14)
                .stroke(Color.habitScoreText(e14.score), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
            RingSector(start: a0, end: a1, inner: minR + 1.5, outer: minR + 6)
                .fill(Color(hex: e.color))
        }
    }

    private func hub(minR: Double) -> some View {
        let r = max(10, minR - 3)
        return ZStack {
            Circle()
                .fill(cardColor)
            Circle()
                .strokeBorder(Color.habitScore(week.score), lineWidth: 2.5)
            VStack(spacing: 0) {
                Text(Balance.format(week.score))
                    .font(.system(size: CGFloat(r * 0.58), weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.habitScoreText(week.score))
                    .contentTransition(.numericText(value: week.score))
                Text(caption)
                    .font(.system(size: CGFloat(max(8, r * 0.3))))
                    .foregroundStyle(.secondary)
            }
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .padding(4)
        }
        .frame(width: CGFloat(r * 2), height: CGFloat(r * 2))
    }

    private func label(_ i: Int, _ e: BalanceEntry, minR: Double, unit: Double, size: CGSize) -> some View {
        let range = angles(i)
        let mid = (range.0 + range.1) / 2
        let e14 = twoWeeks.entry(e.key) ?? e
        let e30 = month.entry(e.key) ?? e
        let radii: [Double] = [e.ratio, e14.ratio, e30.ratio, 1].map { radius($0, minR: minR, unit: unit) }
        let r = (radii.max() ?? minR) + 21
        let x = Double(size.width) / 2 + cos(mid) * r
        let y = Double(size.height) / 2 + sin(mid) * r
        return VStack(spacing: 0) {
            Text(e.label)
                .font(.caption.weight(.semibold))
            Text(Balance.percent(e.ratio))
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .contentTransition(.numericText(value: e.ratio))
        }
        .fixedSize()
        .position(x: CGFloat(x), y: CGFloat(y))
        .opacity(grown ? 1 : 0)
    }
}

/// A small rose of one week: the petals only, for the week strip and Heute.
struct MiniRose: View {
    var window: BalanceWindow

    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let outer = Double(min(size.width, size.height)) / 2
            let inner = outer * 0.22
            let n = max(1, window.entries.count)
            let seg = 2 * Double.pi / Double(n)
            var soll = Path()
            soll.addArc(center: c, radius: CGFloat(inner + (outer - inner) / BalanceRose.cap), startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            ctx.stroke(soll, with: .color(Color.primary.opacity(0.25)), lineWidth: 0.8)
            for (i, e) in window.entries.enumerated() {
                let a0 = Double(i) * seg - Double.pi / 2 + 0.06
                let a1 = Double(i + 1) * seg - Double.pi / 2 - 0.06
                let r = inner + (outer - inner) * min(max(e.ratio, 0), BalanceRose.cap) / BalanceRose.cap
                var p = Path()
                p.addArc(center: c, radius: CGFloat(max(r, inner + 1)), startAngle: .radians(a0), endAngle: .radians(a1), clockwise: false)
                p.addArc(center: c, radius: CGFloat(inner), startAngle: .radians(a1), endAngle: .radians(a0), clockwise: true)
                p.closeSubpath()
                ctx.fill(p, with: .color(Color.habitScore(e.score)))
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Weeks to scroll back to

/// The week strip: one small rose per week, newest on the right. Scroll back and tap a week to see the Bilanz as it was then.
struct BalanceWeekStrip: View {
    var ends: [String]
    var selected: String
    var habits: [HabitConfig]
    var done: [String: Set<String>]
    var today: String
    var select: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 6) {
                ForEach(ends, id: \.self) { end in
                    cell(end)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 2)
        }
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.trailing)
        .scrollTargetBehavior(.viewAligned)
        .frame(height: 92)
    }

    private func cell(_ end: String) -> some View {
        let w = Balance.window(days: 7, today: end, habits: habits, done: done)
        let isSelected = end == selected
        return Button {
            select(end)
        } label: {
            VStack(spacing: 4) {
                MiniRose(window: w)
                    .frame(width: 38, height: 38)
                Text(end == today ? "Heute" : "bis \(BalanceText.day(end))")
                    .font(.caption2.weight(isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .fixedSize()
                Text(Balance.format(w.score))
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.habitScoreText(w.score))
            }
            .padding(.vertical, 6)
            .frame(width: 62)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(end == today ? "Diese Woche" : "Woche bis \(BalanceText.day(end))")
        .accessibilityValue("Wertung \(Balance.format(w.score))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - The course (design C)

/// The three overall scores side by side, joined by a line over the target: where the course is heading.
struct BalanceCourse: View {
    /// Longest first: 30 days, 2 weeks, 1 week.
    var windows: [BalanceWindow]

    private func y(_ v: Double) -> Double {
        let clamped = min(4, max(-4, v))
        return 0.12 + (4 - clamped) / 8 * 0.76
    }

    var body: some View {
        let values = windows.map(\.score)
        VStack(spacing: 4) {
            GeometryReader { geo in
                let w = Double(geo.size.width)
                let h = Double(geo.size.height)
                ZStack(alignment: .topLeading) {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: CGFloat(y(0) * h)))
                        p.addLine(to: CGPoint(x: CGFloat(w), y: CGFloat(y(0) * h)))
                    }
                    .stroke(Color.primary.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                    Text("Soll")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .position(x: CGFloat(w - 14), y: CGFloat(y(0) * h + 10))
                    if values.count == 3 {
                        SlopeLine(a: y(values[0]), b: y(values[1]), c: y(values[2]))
                            .stroke(Color.primary.opacity(0.6), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    }
                    ForEach(Array(values.enumerated()), id: \.offset) { i, v in
                        Circle()
                            .fill(Color.habitScore(v))
                            .overlay(Circle().strokeBorder(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2.5))
                            .frame(width: 14, height: 14)
                            .position(x: CGFloat(w * Double(2 * i + 1) / Double(2 * max(values.count, 1))), y: CGFloat(y(v) * h))
                    }
                }
            }
            .frame(height: 58)
            .accessibilityHidden(true)

            HStack(spacing: 0) {
                ForEach(windows) { w in
                    VStack(spacing: 2) {
                        HStack(spacing: 5) {
                            LayerSwatch(days: w.days, score: w.score)
                            Text(BalanceText.window(w.days))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Text(Balance.format(w.score))
                            .font(.system(.title, design: .rounded).weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Color.habitScoreText(w.score))
                            .contentTransition(.numericText(value: w.score))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(BalanceText.window(w.days))
                    .accessibilityValue("Wertung \(Balance.format(w.score))")
                }
            }
        }
    }
}

/// The line of the course through three points at a sixth, a half and five sixths of the width.
struct SlopeLine: Shape {
    var a: Double
    var b: Double
    var c: Double

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(a, AnimatablePair(b, c)) }
        set {
            a = newValue.first
            b = newValue.second.first
            c = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width / 6, y: rect.minY + CGFloat(a) * rect.height))
        p.addLine(to: CGPoint(x: rect.minX + rect.width / 2, y: rect.minY + CGFloat(b) * rect.height))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 5 / 6, y: rect.minY + CGFloat(c) * rect.height))
        return p
    }
}

/// Legend of the rose's layers: shadow for 30 days, line for 2 weeks, petal for the week.
struct LayerSwatch: View {
    var days: Int
    var score: Double

    var body: some View {
        Group {
            if days >= 30 {
                RoundedRectangle(cornerRadius: 3).fill(Color.habitScore(score).opacity(0.35)).frame(width: 12, height: 12)
            } else if days >= 14 {
                Capsule().fill(Color.habitScoreText(score)).frame(width: 12, height: 3)
            } else {
                RoundedRectangle(cornerRadius: 2).fill(Color.habitScore(score)).frame(width: 7, height: 12)
            }
        }
        .frame(width: 12, height: 12)
        .accessibilityHidden(true)
    }
}

/// One habit on a scale from −5 to +10: small circle 30 days, ring 2 weeks, full dot the week; the bar is the target.
struct ScoreTrack: View {
    var month: Double
    var twoWeeks: Double
    var week: Double

    private static let stops: [Gradient.Stop] = [
        .init(color: Color.habitScore(-5), location: 0),
        .init(color: Color.habitScore(-2.5), location: 1.0 / 6),
        .init(color: Color.habitScore(0), location: 1.0 / 3),
        .init(color: Color.habitScore(5), location: 2.0 / 3),
        .init(color: Color.habitScore(10), location: 1),
    ]

    var body: some View {
        GeometryReader { geo in
            let w = Double(geo.size.width)
            let x: (Double) -> Double = { s in 8 + (min(10, max(-5, s)) + 5) / 15 * (w - 16) }
            let lo = min(x(month), x(twoWeeks), x(week))
            let hi = max(x(month), x(twoWeeks), x(week))
            let card = Color(uiColor: .secondarySystemGroupedBackground)
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(LinearGradient(stops: ScoreTrack.stops, startPoint: .leading, endPoint: .trailing))
                    .opacity(0.42)
                    .frame(width: CGFloat(max(0, w - 16)), height: 6)
                    .position(x: CGFloat(w / 2), y: 12)
                RoundedRectangle(cornerRadius: 1)
                    .fill(Color.primary.opacity(0.75))
                    .frame(width: 2, height: 18)
                    .position(x: CGFloat(x(0)), y: 12)
                Capsule()
                    .fill(Color.primary.opacity(0.5))
                    .frame(width: CGFloat(max(2, hi - lo)), height: 2)
                    .position(x: CGFloat((lo + hi) / 2), y: 12)
                Circle()
                    .fill(card)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.7), lineWidth: 1.6))
                    .frame(width: 9, height: 9)
                    .position(x: CGFloat(x(month)), y: 12)
                Circle()
                    .fill(card)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.9), lineWidth: 2))
                    .frame(width: 12, height: 12)
                    .position(x: CGFloat(x(twoWeeks)), y: 12)
                Circle()
                    .fill(Color.habitScore(week))
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                    .frame(width: 16, height: 16)
                    .position(x: CGFloat(x(week)), y: 12)
            }
        }
        .frame(height: 24)
        .accessibilityHidden(true)
    }
}

struct HabitBalanceRow: View {
    var week: BalanceEntry
    var twoWeeks: BalanceEntry
    var month: BalanceEntry
    var trend: BalanceTrend
    var streak: Int

    /// "3 von 4 in der Woche · steigt · Serie 5"
    private var detail: String {
        var parts: [String] = ["\(week.done) von \(Balance.count(week.expected)) in der Woche", trend.label]
        if streak > 1 { parts.append("Serie \(streak)") }
        return parts.joined(separator: " · ")
    }

    /// For VoiceOver: all three windows, the direction and the streak.
    private var spokenValue: String {
        var parts: [String] = [
            "Woche \(Balance.percent(week.ratio)) des Solls, Wertung \(Balance.format(week.score))",
            "2 Wochen \(Balance.percent(twoWeeks.ratio))",
            "30 Tage \(Balance.percent(month.ratio))",
            "Tendenz \(trend.label)",
        ]
        if streak > 1 { parts.append("Serie \(streak)") }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color(hex: week.color))
                    .frame(width: 9, height: 9)
                Text(week.label)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 6)
                Image(systemName: trend.symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(Balance.percent(week.ratio))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: week.ratio))
                ScoreChip(score: week.score)
            }
            ScoreTrack(month: month.score, twoWeeks: twoWeeks.score, week: week.score)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(week.label)
        .accessibilityValue(spokenValue)
    }
}

// MARK: - Verlauf

/// The Bilanz in Verlauf: the rose of three windows over a strip of past weeks, the course of the overall score,
/// and every habit on its scale.
struct BalanceSection: View {
    @Environment(Store.self) private var store
    @State private var end: String?
    @State private var showInfo = false

    var body: some View {
        let today = store.today
        let stichtag = min(end ?? today, today)
        let done = store.doneSets
        let habits = store.habits
        let week = Balance.window(days: 7, today: stichtag, habits: habits, done: done)
        let twoWeeks = Balance.window(days: 14, today: stichtag, habits: habits, done: done)
        let month = Balance.window(days: 30, today: stichtag, habits: habits, done: done)
        let past = stichtag != today
        let comparison: String = Balance.comparison([week, twoWeeks, month])
        let insight: String = past ? "Stand \(BalanceText.day(stichtag)): \(comparison)" : comparison
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Bilanz", systemImage: "chart.pie.fill", insight: insight) {
                    Button {
                        showInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.body)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("So rechnet die Bilanz")
                }
                BalanceWeekStrip(ends: store.balanceWeekEnds, selected: stichtag, habits: habits, done: done, today: today) { key in
                    withAnimation(.smooth(duration: 0.5)) { end = key == today ? nil : key }
                }
                BalanceRose(week: week, twoWeeks: twoWeeks, month: month, caption: past ? "bis \(BalanceText.day(stichtag))" : "Woche")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Bilanz-Rose")
                    .accessibilityValue(week.entries.map { "\($0.label) \(Balance.percent($0.ratio))" }.joined(separator: ", "))
                    .accessibilityAdjustableAction { direction in
                        step(direction == .increment ? 1 : -1, from: stichtag)
                    }
                    .accessibilityHint("Wische nach oben oder unten, um eine Woche weiter oder zurück zu gehen.")
                BalanceCourse(windows: [month, twoWeeks, week])
            }
            .card()

            VStack(alignment: .leading, spacing: 8) {
                CardHeader("Gewohnheiten", systemImage: "circle.grid.2x2.fill", insight: Balance.summary(week))
                ForEach(week.entries) { e in
                    if e.key != week.entries.first?.key { Divider() }
                    HabitBalanceRow(week: e, twoWeeks: twoWeeks.entry(e.key) ?? e, month: month.entry(e.key) ?? e,
                                    trend: Balance.trend(e.key, recent: week, base: month),
                                    streak: streak(e.key, upTo: stichtag))
                }
                Text("Kleiner Kreis 30 Tage, Ring 2 Wochen, voller Punkt die Woche; der Strich ist das Soll.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
            .card()
        }
        .sheet(isPresented: $showInfo) {
            BalanceExplanation(habits: habits)
                .presentationDetents([.medium, .large])
        }
    }

    private func streak(_ key: String, upTo day: String) -> Int {
        guard let h = store.habits.first(where: { $0.key == key }) else { return 0 }
        return store.streak(h, upTo: day).current
    }

    private func step(_ weeks: Int, from day: String) {
        let ends = store.balanceWeekEnds
        guard let i = ends.firstIndex(of: day) ?? ends.lastIndex(where: { $0 <= day }) else { return }
        let j = min(ends.count - 1, max(0, i + weeks))
        withAnimation(.smooth(duration: 0.5)) { end = ends[j] == store.today ? nil : ends[j] }
    }
}

/// How the Bilanz computes, in the words of the vault's dashboard.
struct BalanceExplanation: View {
    var habits: [HabitConfig]
    @Environment(\.dismiss) private var dismiss

    private var weights: String {
        let special = habits.filter { $0.weight != 1 }
        guard !special.isEmpty else { return "Alle Gewohnheiten zählen gleich." }
        let parts = special.map { "\($0.label) \(Balance.count($0.weight))-fach" }
        return "In der Gesamtwertung zählt \(Wording.list(parts)), die übrigen einfach."
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row("Blatt", "Die Woche: die sieben Tage bis zum gewählten Tag.") {
                        RoundedRectangle(cornerRadius: 3).fill(Color.habitScore(1.5)).frame(width: 9, height: 18)
                    }
                    row("Strich", "Zwei Wochen, quer über das Blatt.") {
                        Capsule().fill(Color.habitScoreText(0.8)).frame(width: 18, height: 3)
                    }
                    row("Schatten", "30 Tage. Ragt das Blatt darüber hinaus, läuft die Woche besser als der Monat.") {
                        RoundedRectangle(cornerRadius: 3).fill(Color.habitScore(0.5).opacity(0.35)).frame(width: 18, height: 18)
                    }
                    row("Kreis", "Das Soll. Innen liegt eine Gewohnheit darunter, außen darüber.") {
                        Circle().strokeBorder(Color.primary.opacity(0.4), lineWidth: 1.2).frame(width: 18, height: 18)
                    }
                } header: {
                    Text("Die Rose")
                }
                Section {
                    Text("Quote = erledigt ÷ (Soll pro Woche × Tage ÷ 7)")
                    Text("Wertung = (Quote − 1) × 5: −5 heißt nichts erledigt, 0 genau im Soll, +5 doppelt so oft.")
                    Text(weights)
                } header: {
                    Text("Die Rechnung")
                } footer: {
                    Text("Dieselbe Rechnung wie im Habits Overview deines Vaults, die Farben wie dort: rot unter Soll, grün im Soll, blau darüber.")
                }
                Section {
                    Text("Wische die Wochenleiste nach rechts, um frühere Wochen zu sehen, und tippe eine an. Rose, Kurs und Gewohnheiten zeigen dann den Stand von damals.")
                } header: {
                    Text("Zurückblättern")
                }
            }
            .navigationTitle("So rechnet die Bilanz")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }

    private func row<Icon: View>(_ title: String, _ text: String, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            icon()
                .frame(width: 22)
                .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] + 5 }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Heute

/// The week's Bilanz in one line on Heute; opens Verlauf.
struct BalanceTeaserCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let done = store.doneSets
        let week = Balance.window(days: 7, today: store.today, habits: store.habits, done: done)
        let month = Balance.window(days: 30, today: store.today, habits: store.habits, done: done)
        let trend = Balance.trend(recent: week, base: month)
        Button {
            store.requestedTab = .verlauf
        } label: {
            HStack(spacing: 14) {
                MiniRose(window: week)
                    .frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Bilanz der Woche")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        ScoreChip(score: week.score)
                        Image(systemName: trend.symbol)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    Text(Balance.summary(week))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .card()
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Bilanz der Woche, Wertung \(Balance.format(week.score)), Tendenz \(trend.label)")
        .accessibilityValue(Balance.summary(week))
        .accessibilityHint("Öffnet den Verlauf")
    }
}
