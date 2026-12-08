import Accessibility
import Charts
import CoreLocation
import MapKit
import SwiftUI
import TagwerkCore

extension Color {
    static let run = Color(hex: "#378ADD")
    static let trend = Color(hex: "#7F77DD")
}

enum RunFormat {
    static func km(_ v: Double) -> String { Format.decimal(RunTime.distance(v)) }
    static func sigma(_ v: Double) -> String { Format.decimal(String(format: "%.2f", v)) }
    /// "+0,44", "−0,17" with a real minus sign.
    static func signed(_ v: Double) -> String { (v > 0 ? "+" : v < 0 ? "−" : "") + sigma(abs(v)) }
    /// "21,7"
    static func one(_ v: Double) -> String { Format.decimal(String(format: "%.1f", v)) }
    /// "1" or "1,5", for the presets of the colour scale.
    static func short(_ v: Double) -> String { v == v.rounded() ? String(Int(v)) : one(v) }
}

/// Totals and sentences for the Laufen page.
enum RunSummary {
    static let monthNames = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
    static let monthInitials = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
    static let monthShortNames = ["Jan.", "Feb.", "März", "Apr.", "Mai", "Juni", "Juli", "Aug.", "Sept.", "Okt.", "Nov.", "Dez."]

    struct Month: Identifiable {
        let key: String
        let km: Double
        var id: String { key }
        var index: Int { min(12, max(1, Int(key.suffix(2)) ?? 1)) }
        var name: String { RunSummary.monthNames[index - 1] }
        var initial: String { RunSummary.monthInitials[index - 1] }
    }

    static func km(_ runs: [RunRecord], from: String, to: String) -> Double {
        runs.filter { $0.date >= from && $0.date <= to }.reduce(0) { $0 + $1.distanceKm }
    }

    /// The last `count` months up to the current one, oldest first, months without a run included.
    static func months(_ runs: [RunRecord], today: String, count: Int) -> [Month] {
        guard let y = Int(today.prefix(4)), let m = Int(today.dropFirst(5).prefix(2)) else { return [] }
        var totals: [String: Double] = [:]
        for r in runs { totals[String(r.date.prefix(7)), default: 0] += r.distanceKm }
        let current = y * 12 + m - 1
        return (0..<count).reversed().map { back in
            let i = current - back
            let key = String(format: "%04d-%02d", i / 12, i % 12 + 1)
            return Month(key: key, km: totals[key] ?? 0)
        }
    }

    /// Months from the first run up to the current one, both included; at most ten years.
    static func monthsSinceFirst(_ runs: [RunRecord], today: String) -> Int {
        guard let first = runs.map(\.date).min(),
              let fy = Int(first.prefix(4)), let fm = Int(first.dropFirst(5).prefix(2)),
              let y = Int(today.prefix(4)), let m = Int(today.dropFirst(5).prefix(2)) else { return 1 }
        return min(120, max(1, (y * 12 + m) - (fy * 12 + fm) + 1))
    }

    /// "19. Oktober"
    static func dayMonth(_ key: String) -> String {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return key }
        return "\(p[2]). \(monthNames[p[1] - 1])"
    }

    /// "Okt." for the first day of a month.
    static func monthShort(_ key: String) -> String {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return key }
        return monthShortNames[p[1] - 1]
    }

    /// "Dienstag, 8. Dezember 2026": spelled out for VoiceOver, never "8.12.".
    static func spokenDate(_ key: String) -> String { "\(DayKey.longGerman(key)) \(key.prefix(4))" }

    /// The page's one sentence: a record month first, then the current month against the last one,
    /// otherwise this week against the four before.
    static func insight(_ runs: [RunRecord], today: String) -> String {
        let all = months(runs, today: today, count: monthsSinceFirst(runs, today: today))
        let weekStart = DayKey.weekStart(today)
        let week = km(runs, from: weekStart, to: today)
        let day = Int(today.suffix(2)) ?? 1
        if all.count >= 3 {
            let current = all[all.count - 1]
            let previous = all[all.count - 2]
            let earlier = all.dropLast(2)
            if day <= 14, previous.km > 0, earlier.contains(where: { $0.km > 0 }), earlier.allSatisfy({ $0.km < previous.km }) {
                return "Im \(previous.name) bist du \(RunFormat.one(previous.km)) km gelaufen, so viel wie in keinem Monat davor."
            }
            if previous.km > 0, current.km > previous.km {
                return "Im \(current.name) schon \(RunFormat.one(current.km)) km, mehr als im ganzen \(previous.name)."
            }
        }
        let before = km(runs, from: DayKey.adding(-28, to: weekStart), to: DayKey.adding(-1, to: weekStart))
        if before > 0 {
            return "Diese Woche \(RunFormat.km(week)) km, in den vier Wochen davor im Schnitt \(RunFormat.km(before / 4)) km."
        }
        return week > 0 ? "Diese Woche \(RunFormat.km(week)) km." : "Diese Woche bist du noch nicht gelaufen."
    }
}

/// Ticks on familiar steps (HIG, Charts: 0, 5, 10 rather than 1, 6, 11).
enum NiceTicks {
    static let distanceSteps: [Double] = [0.5, 1, 2, 2.5, 5, 10, 20, 25, 50, 100]
    /// Pace steps in seconds: 5:00, 5:15, 5:30 …
    static let paceSteps: [Double] = [5, 10, 15, 20, 30, 60, 120, 300, 600]

    /// Values inside lo...hi on the smallest step that gives at most `maxCount` ticks.
    static func values(_ lo: Double, _ hi: Double, steps: [Double], maxCount: Int = 5) -> [Double] {
        guard hi > lo, lo.isFinite, hi.isFinite else { return [] }
        let step = steps.first { (hi - lo) / $0 <= Double(maxCount) } ?? (hi - lo)
        let first = (lo / step).rounded(.up)
        var out: [Double] = []
        var i = 0.0
        while out.count < 40 {
            let v = (first + i) * step
            if v > hi + 1e-9 { break }
            out.append(v)
            i += 1
        }
        return out
    }

    /// Pace ticks in minutes per km.
    static func pace(_ lo: Double, _ hi: Double, maxCount: Int = 5) -> [Double] {
        values(lo * 60, hi * 60, steps: paceSteps, maxCount: maxCount).map { $0 / 60 }
    }

    /// "5" or "2,5"
    static func label(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : Format.decimal(String(format: "%.1f", v))
    }
}

// MARK: - Page

/// Laufen: the week first, the latest runs, then distance and pace as a chart, and the best values.
struct RunsPage: View {
    var body: some View {
        RunWeekCard()
        RunListCard()
        RunChartCard()
        RunBestCard()
    }
}

struct RunWeekCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let runs = store.state.runs.filter(\.isValid)
        let today = store.today
        let week = RunSummary.km(runs, from: DayKey.weekStart(today), to: today)
        let latest = runs.max { ($0.date, $0.path ?? $0.id) < ($1.date, $1.path ?? $1.id) }
        VStack(alignment: .leading, spacing: 14) {
            CardHeader("Laufen", systemImage: "figure.run") {
                WeeklyGoalMenu(week: week)
            }
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Diese Woche")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(RunFormat.km(week))
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: week))
                        Text("km")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                if let latest {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(latest.date == today ? "Heute" : latest.date == DayKey.adding(-1, to: today) ? "Gestern" : "Zuletzt am \(RunSummary.dayMonth(latest.date))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Text("\(RunTime.display(latest.seconds)) · \(RunTime.pace(latest.pace)) /km")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Paragraph(text: RunSummary.insight(runs, today: today))
            if !runs.isEmpty {
                RunMonthBars(months: RunSummary.months(runs, today: today, count: 10))
                    .frame(height: 92)
            }
            HStack(spacing: 10) {
                Button {
                    store.showRecorder = true
                } label: {
                    Label("Aufzeichnen", systemImage: "figure.run")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.run)
                .accessibilityLabel("Lauf aufzeichnen")
                Button {
                    store.runEntry = RunEntryRequest(run: nil, date: store.today)
                } label: {
                    Label("Eintragen", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .card()
    }
}

/// The optional weekly goal: a chip that shows what is left and opens the choice.
struct WeeklyGoalMenu: View {
    @Environment(Store.self) private var store
    var week: Double

    static let options: [Double] = [5, 10, 15, 20, 25, 30, 40]

    var body: some View {
        let goal = store.state.settings.runWeeklyGoalKm
        Menu {
            Picker("Wochenziel", selection: Binding(get: { goal }, set: { setGoal($0) })) {
                Text("Kein Wochenziel").tag(0.0)
                ForEach(Self.options, id: \.self) { km in
                    Text("\(Int(km)) km pro Woche").tag(km)
                }
            }
        } label: {
            chip(goal: goal)
        }
        .accessibilityLabel(goal > 0 ? "Wochenziel \(Int(goal)) Kilometer" : "Wochenziel festlegen")
        .accessibilityValue(goal > 0 ? (week >= goal ? "erreicht" : "noch \(RunFormat.one(goal - week)) Kilometer") : "")
    }

    private func setGoal(_ km: Double) {
        store.state.settings.runWeeklyGoalKm = km
        store.scheduleSave()
    }

    @ViewBuilder
    private func chip(goal: Double) -> some View {
        let reached = goal > 0 && week >= goal
        let tint: Color = goal <= 0 ? .secondary : reached ? .onTrack : .run
        let symbol = goal <= 0 ? "plus" : reached ? "checkmark" : "flag.checkered"
        Label(goal > 0 && !reached ? "noch \(RunFormat.one(goal - week)) km" : "Wochenziel", systemImage: symbol)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.14), in: .capsule)
    }
}

/// Kilometres per month as bars: a bar holds a sum, which is what bars are for (HIG, Charts).
struct RunMonthBars: View {
    var months: [RunSummary.Month]

    var body: some View {
        let current = months.last?.key
        let best = months.dropLast().filter { $0.km > 0 }.max { $0.km < $1.km }?.key
        let top = max(1, months.map(\.km).max() ?? 1)
        Chart(months) { m in
            BarMark(x: .value("Monat", m.key), y: .value("Kilometer", m.km), width: .ratio(0.62))
                .foregroundStyle(m.key == current ? Color.run : Color.run.opacity(0.38))
                .cornerRadius(4)
                .annotation(position: .top, spacing: 2) {
                    if (m.key == current || m.key == best) && m.km > 0 {
                        Text(RunFormat.one(m.km))
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(m.key == current ? Color.primary : Color.secondary)
                    }
                }
                .accessibilityLabel(Text(m.name))
                .accessibilityValue(Text("\(RunFormat.one(m.km)) Kilometer"))
        }
        .chartYScale(domain: 0...(top * 1.25))
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { v in
                AxisValueLabel {
                    if let key = v.as(String.self), let m = months.first(where: { $0.key == key }) {
                        Text(m.initial)
                            .font(.caption2.weight(key == current ? .bold : .regular))
                    }
                }
            }
        }
    }
}

// MARK: - Chart (Lauf Chart.canvas)

enum RunRange: String, CaseIterable, Identifiable {
    case quarter, half, year, all

    var id: String { rawValue }

    var label: String {
        switch self {
        case .quarter: return "3 Monate"
        case .half: return "6 Monate"
        case .year: return "Jahr"
        case .all: return "Alle"
        }
    }

    var days: Int? {
        switch self {
        case .quarter: return 91
        case .half: return 182
        case .year: return 365
        case .all: return nil
        }
    }
}

/// Distance against pace, coloured by the canvas' score. The summary sentence comes first, the time range is a
/// segmented control, rarely changed settings live in a menu and the formula behind the info button.
struct RunChartCard: View {
    @Environment(Store.self) private var store
    @AppStorage("TWRunRange") private var range: RunRange = .year
    @AppStorage("TWRunLimit") private var limit = 1.0
    @State private var mode3D = false
    @State private var swapped = false
    @State private var selected: String?
    @State private var showInfo = false

    static let limits: [Double] = [0.5, 1, 1.5, 2, 3]

    var body: some View {
        let all = RunChartModel.sorted(store.state.runs)
        let model = Self.window(all, range: range, today: store.today).flatMap { RunChartModel(runs: all, range: $0) }
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Distanz und Pace", systemImage: "chart.dots.scatter", insight: model.map(Self.insight)) {
                HStack(spacing: 14) {
                    Button {
                        showInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .accessibilityLabel("So wird bewertet")
                    .popover(isPresented: $showInfo) {
                        RunScoreInfo(model: model, limit: limit)
                            .presentationCompactAdaptation(.popover)
                    }
                    options
                }
                .font(.title3)
                .buttonStyle(.borderless)
            }
            if all.isEmpty {
                Text("Noch keine Läufe. Zeichne einen auf oder trag ihn ein; die Notizen aus deinem Ordner Laufzeiten erscheinen hier nach dem nächsten Abgleich.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Picker("Zeitraum", selection: $range) {
                    ForEach(RunRange.allCases) { r in
                        Text(r.label).tag(r)
                    }
                }
                .pickerStyle(.segmented)
                if let model {
                    Group {
                        if mode3D {
                            Run3DView(model: model, limit: limit, swapped: $swapped, selected: $selected)
                        } else {
                            Run2DChart(model: model, limit: limit, selected: $selected)
                                .frame(height: 280)
                        }
                    }
                    .transition(.opacity)
                    if let id = selected, let p = model.points.first(where: { $0.id == id }) {
                        RunTooltip(point: p)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    RunChartLegend(limit: limit, showsLines: !mode3D)
                    HStack {
                        Button {
                            withAnimation(.smooth) {
                                selected = nil
                                mode3D.toggle()
                            }
                        } label: {
                            Label(mode3D ? "Zurück zu 2D" : "In 3D ansehen", systemImage: mode3D ? "chart.dots.scatter" : "cube")
                        }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                        Spacer()
                        Text(model.points.count == 1 ? "1 Lauf" : "\(model.points.count) Läufe")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("Im gewählten Zeitraum gibt es keine Läufe.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .card()
        .animation(.smooth, value: selected)
        .animation(.smooth, value: range)
        .onChange(of: range) { _, _ in selected = nil }
    }

    private var options: some View {
        Menu {
            Picker("Darstellung", selection: $mode3D) {
                Label("2D", systemImage: "chart.dots.scatter").tag(false)
                Label("3D", systemImage: "cube").tag(true)
            }
            Picker("Farbskala", selection: $limit) {
                ForEach(Self.limits, id: \.self) { v in
                    Text("±\(RunFormat.short(v)) σ").tag(v)
                }
            }
            .pickerStyle(.menu)
            if mode3D {
                Toggle("Pace auf der X-Achse", isOn: $swapped)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("Darstellung und Farbskala")
    }

    /// Indices into the sorted runs for the chosen period; nil when it holds no run.
    static func window(_ all: [RunRecord], range: RunRange, today: String) -> ClosedRange<Int>? {
        guard !all.isEmpty else { return nil }
        guard let days = range.days else { return 0...(all.count - 1) }
        let cutoff = DayKey.adding(-days, to: today)
        guard let lo = all.firstIndex(where: { $0.date >= cutoff }) else { return nil }
        return lo...(all.count - 1)
    }

    /// What the chart says, in one or two sentences (HIG, Charts: summarize the main message).
    static func insight(_ m: RunChartModel) -> String {
        let n = m.points.count
        guard n >= 3 else {
            return n == 1 ? "Ein Lauf in diesem Zeitraum; für einen Zusammenhang braucht es mindestens drei."
                          : "Zwei Läufe in diesem Zeitraum; für einen Zusammenhang braucht es mindestens drei."
        }
        let r = "r\u{00A0}=\u{00A0}" + RunFormat.sigma(m.r).replacingOccurrences(of: "-", with: "−")
        var s: String
        if abs(m.r) < 0.2 {
            s = "Dein Tempo hängt kaum von der Strecke ab (\(r))."
        } else if m.r > 0 {
            s = "Längere Läufe sind bei dir \(m.r >= 0.5 ? "deutlich" : "etwas") langsamer (\(r))."
        } else {
            s = "Längere Läufe sind bei dir sogar \(m.r <= -0.5 ? "deutlich " : "")schneller (\(r))."
        }
        if let best = m.points.max(by: { $0.score < $1.score }) {
            s += " Am stärksten: \(RunFormat.one(best.distance)) km am \(RunSummary.dayMonth(best.run.date))."
        }
        return s
    }
}

/// The formula behind the colours, shown only when asked for.
struct RunScoreInfo: View {
    var model: RunChartModel?
    var limit: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("So entsteht die Farbe")
                .font(.headline)
            Text("Jeder Lauf bekommt einen Score aus Distanz und Pace: 0,65 × Distanz-σ + 0,35 × Pace-σ. σ misst, wie weit ein Wert vom Schnitt des Zeitraums abweicht, in Standardabweichungen. Rot liegt \(RunFormat.short(limit)) σ und mehr unter dem Schnitt, Grün im Schnitt, Blau \(RunFormat.short(limit)) σ darüber, Lila noch weiter.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let m = model {
                Text("Schnitt im Zeitraum: \(RunFormat.one(m.distMean)) km (σ \(RunFormat.one(m.distStd)) km) und \(RunTime.pace(m.paceMean)) min/km (σ \(RunTime.pace(m.paceStd))). Distanz und Pace: \(m.correlationLabel).")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(width: 320)
    }
}

struct RunChartLegend: View {
    var limit: Double
    var showsLines: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Text("unter deinem Schnitt")
                LinearGradient(stops: RunScale.legend(limit: limit).map { Gradient.Stop(color: Color(rgb: $0.color), location: $0.location) },
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 84, height: 7)
                    .clipShape(.capsule)
                Text("darüber")
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if showsLines {
                HStack(spacing: 16) {
                    HStack(spacing: 6) {
                        Capsule().fill(Color.trend).frame(width: 16, height: 2.5)
                        Text("Trend")
                    }
                    HStack(spacing: 6) {
                        DashSample().frame(width: 16, height: 2)
                        Text("dein Schnitt")
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(showsLines
            ? "Legende: Die Farbe zeigt, wie weit ein Lauf unter oder über deinem Schnitt liegt. Die Linie zeigt den Trend, gestrichelt ist dein Schnitt."
            : "Legende: Die Farbe zeigt, wie weit ein Lauf unter oder über deinem Schnitt liegt.")
    }
}

struct DashSample: View {
    var body: some View {
        GeometryReader { geo in
            Path { p in
                p.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
            }
            .stroke(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5]))
        }
    }
}

struct RunTooltip: View {
    var point: RunChartModel.Point

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Format.dayTitle(point.run.date))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
            Text("\(RunFormat.km(point.distance)) km · \(RunTime.display(point.run.seconds)) · \(RunTime.pace(point.pace)) min/km")
                .monospacedDigit()
            Text("Score \(RunFormat.signed(point.score)) σ, \(Self.relation(point.score)) (Distanz \(RunFormat.signed(point.zDist)) σ, Pace \(RunFormat.signed(point.zPace)) σ)")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.10), in: .rect(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    static func relation(_ score: Double) -> String {
        if abs(score) < 0.1 { return "im Schnitt" }
        return score > 0 ? "über deinem Schnitt" : "unter deinem Schnitt"
    }
}

/// Audio Graphs and a summary for VoiceOver (HIG, Charts: enhancing the accessibility of a chart).
struct RunChartDescriptor: AXChartDescriptorRepresentable {
    var model: RunChartModel

    func makeChartDescriptor() -> AXChartDescriptor {
        let x = AXNumericDataAxisDescriptor(title: "Distanz", range: model.xMin...model.xMax, gridlinePositions: []) { v in
            "\(RunFormat.one(v)) Kilometer"
        }
        let y = AXNumericDataAxisDescriptor(title: "Pace", range: model.yMin...model.yMax, gridlinePositions: []) { v in
            "\(RunTime.pace(v)) Minuten pro Kilometer"
        }
        let points = model.points.map { p in
            AXDataPoint(x: p.distance, y: p.pace, additionalValues: [], label: RunSummary.spokenDate(p.run.date))
        }
        let series = AXDataSeriesDescriptor(name: "Läufe", isContinuous: false, dataPoints: points)
        return AXChartDescriptor(title: "Distanz und Pace", summary: RunChartCard.insight(model), xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [series])
    }
}

/// The 2D view of the canvas: distance on x, pace on y (faster at the top), the period's mean dashed, linear trend.
/// Ticks on familiar steps, the pace axis on the trailing side so the chart keeps the card's leading edge,
/// and the whole plot is the target for a tap.
struct Run2DChart: View {
    var model: RunChartModel
    var limit: Double
    @Binding var selected: String?

    struct Dot: Identifiable {
        let id: String
        let x: Double
        let y: Double
        let rgb: RGB
        let selected: Bool
        let label: String
        let value: String
    }

    struct TrendPoint: Identifiable {
        let id: Int
        let x: Double
        let y: Double
    }

    private var dots: [Dot] {
        model.points.map { p in
            Dot(id: p.id, x: p.distance, y: -p.pace, rgb: RunScale.color(score: p.score, limit: limit), selected: p.id == selected,
                label: RunSummary.spokenDate(p.run.date), value: Self.spoken(p))
        }
    }

    private var trend: [TrendPoint] {
        let a: Double = -(model.slope * model.xMin + model.intercept)
        let b: Double = -(model.slope * model.xMax + model.intercept)
        return [TrendPoint(id: 0, x: model.xMin, y: a), TrendPoint(id: 1, x: model.xMax, y: b)]
    }

    @ChartContentBuilder
    private var means: some ChartContent {
        RuleMark(x: .value("Schnitt Distanz", model.distMean))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .foregroundStyle(Color.secondary.opacity(0.55))
        RuleMark(y: .value("Schnitt Pace", -model.paceMean))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .foregroundStyle(Color.secondary.opacity(0.55))
    }

    /// A ring in the background colour under the coloured dot, like the stroke in the canvas.
    @ChartContentBuilder
    private func mark(_ d: Dot) -> some ChartContent {
        let x: PlottableValue<Double> = .value("Distanz", d.x)
        let y: PlottableValue<Double> = .value("Pace", d.y)
        let size: CGFloat = d.selected ? 210 : 110
        PointMark(x: x, y: y)
            .foregroundStyle(d.selected ? Color.primary : Color(uiColor: .systemBackground))
            .symbolSize(size * 1.7)
            .accessibilityHidden(true)
        PointMark(x: x, y: y)
            .foregroundStyle(Color(rgb: d.rgb))
            .symbolSize(size)
            .accessibilityLabel(Text(d.label))
            .accessibilityValue(Text(d.value))
    }

    @ChartContentBuilder
    private var trendLine: some ChartContent {
        ForEach(trend) { t in
            LineMark(x: .value("Distanz", t.x), y: .value("Pace", t.y), series: .value("Linie", "Trend"))
                .foregroundStyle(Color.trend)
                .lineStyle(StrokeStyle(lineWidth: 2))
                .accessibilityHidden(true)
        }
    }

    var body: some View {
        let xTicks: [Double] = NiceTicks.values(model.xMin, model.xMax, steps: NiceTicks.distanceSteps)
        let yTicks: [Double] = NiceTicks.pace(model.yMin, model.yMax).map { -$0 }
        let points: [Dot] = dots
        Chart {
            means
            trendLine
            ForEach(points) { d in
                mark(d)
            }
        }
        .chartXScale(domain: model.xMin...model.xMax)
        .chartYScale(domain: (-model.yMax)...(-model.yMin))
        .chartXAxis {
            AxisMarks(values: xTicks) { v in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel {
                    if let d = v.as(Double.self) {
                        Text(d == xTicks.last ? "\(NiceTicks.label(d)) km" : NiceTicks.label(d))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: yTicks) { v in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel {
                    if let d = v.as(Double.self) { Text(RunTime.pace(-d)) }
                }
            }
        }
        .chartYAxisLabel(position: .top, alignment: .trailing) {
            Text("min/km")
        }
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(.rect)
                    .onTapGesture { location in
                        guard let frame = proxy.plotFrame else { return }
                        let origin = geo[frame].origin
                        var best: (id: String, d: CGFloat)?
                        for p in model.points {
                            guard let pos = proxy.position(for: (p.distance, -p.pace)) else { continue }
                            let d = hypot(pos.x + origin.x - location.x, pos.y + origin.y - location.y)
                            if d < (best?.d ?? 44) { best = (p.id, d) }
                        }
                        selected = best?.id == selected ? nil : best?.id
                    }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityChartDescriptor(RunChartDescriptor(model: model))
    }
}

extension Run2DChart {
    /// Actual values, no judgement words (HIG, Charts: accessibility labels).
    static func spoken(_ p: RunChartModel.Point) -> String {
        "\(RunFormat.km(p.distance)) Kilometer, Pace \(RunTime.pace(p.pace)) Minuten pro Kilometer, \(RunTooltip.relation(p.score))"
    }
}

// MARK: - 3D

/// A point in the camera space of the 3D view: x to the right, y up, z away from the viewer.
struct V3 {
    var x: Double
    var y: Double
    var z: Double

    static func - (a: V3, b: V3) -> V3 { V3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    func cross(_ o: V3) -> V3 { V3(x: y * o.z - z * o.y, y: z * o.x - x * o.z, z: x * o.y - y * o.x) }
    func dot(_ o: V3) -> Double { x * o.x + y * o.y + z * o.z }
    var normalized: V3 {
        let l = max(1e-9, sqrt(dot(self)))
        return V3(x: x / l, y: y / l, z: z / l)
    }
}

/// The camera of the canvas: turn around the vertical axis, tilt, then perspective. The box of side 120 units
/// with its labels fills a square of 300 units.
struct Run3DProjection {
    static let axisLen = 120.0
    static let focal = 520.0
    var rotY: Double
    var rotX: Double
    var zoom: Double
    var size: CGSize

    var unit: CGFloat { min(size.width, size.height) / 270 }

    func camera(_ x: Double, _ y: Double, _ z: Double) -> V3 {
        let half = Self.axisLen / 2
        let ry = rotY * .pi / 180, rx = rotX * .pi / 180
        let xc = x - half, yc = y - half, zc = z - half
        let x1 = xc * cos(ry) - zc * sin(ry)
        let z1 = xc * sin(ry) + zc * cos(ry)
        let y2 = yc * cos(rx) - z1 * sin(rx)
        let z2 = yc * sin(rx) + z1 * cos(rx)
        return V3(x: x1, y: y2, z: z2)
    }

    func scale(_ c: V3) -> Double { Self.focal / (Self.focal + c.z) * zoom }

    func screen(_ c: V3) -> CGPoint {
        let s = CGFloat(scale(c)) * unit
        return CGPoint(x: size.width / 2 + CGFloat(c.x) * s, y: size.height / 2 - CGFloat(c.y) * s)
    }

    /// Normalised coordinates, 0...1 on every axis.
    func point(_ x: Double, _ y: Double, _ z: Double) -> CGPoint {
        screen(camera(x * Self.axisLen, y * Self.axisLen, z * Self.axisLen))
    }
}

/// The 3D view of the canvas: distance, pace and date in one box. The two walls and the floor behind the data
/// carry the grid, the interpolated surface is lit from the upper left, and every run is a sphere with a thin line
/// down to its shadow on the floor. Opens as the flat chart and turns into the box, so the third axis is easy to read.
struct Run3DView: View {
    var model: RunChartModel
    var limit: Double
    @Binding var swapped: Bool
    @Binding var selected: String?
    @State private var rotY = 0.0
    @State private var rotX = 0.0
    @State private var zoom = 1.0
    @State private var dragStart: (y: Double, x: Double)?
    @State private var zoomStart: Double?
    @State private var introduced = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let resolution = 22

    enum Preset: String, CaseIterable, Identifiable {
        case schraeg, vorne, oben, seite

        var id: String { rawValue }

        var label: String {
            switch self {
            case .schraeg: return "Schräg"
            case .vorne: return "Vorne"
            case .oben: return "Oben"
            case .seite: return "Seite"
            }
        }

        /// Turn and tilt in degrees.
        var angles: (y: Double, x: Double) {
            switch self {
            case .schraeg: return (-35, -24)
            case .vorne: return (0, 0)
            case .oben: return (0, -90)
            case .seite: return (-90, 0)
            }
        }
    }

    var body: some View {
        let nodes = model.surface(swapped: swapped, resolution: Self.resolution)
        VStack(spacing: 10) {
            GeometryReader { geo in
                let size = geo.size
                Run3DScene(model: model, nodes: nodes, resolution: Self.resolution, limit: limit, swapped: swapped, selected: selected,
                           rotY: rotY, rotX: rotX, zoom: zoom, dark: scheme == .dark)
                    .contentShape(.rect)
                    .onTapGesture(count: 2) { go(to: .schraeg) }
                    .onTapGesture { location in select(at: location, size: size) }
                    .gesture(drag)
                    .simultaneousGesture(magnify)
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Dreidimensionale Ansicht: Distanz, Pace und Datum der Läufe im Zeitraum")
            .accessibilityHint("Dieselben Läufe gibt es als zweidimensionales Diagramm.")
            .accessibilityChartDescriptor(RunChartDescriptor(model: model))
            .accessibilityAction(named: "Ansicht zurücksetzen") { go(to: .schraeg) }
            HStack(spacing: 8) {
                ForEach(Preset.allCases) { p in
                    let active = isActive(p)
                    Button(p.label) { go(to: p) }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .tint(active ? Color.run : Color.secondary)
                        .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            Text("Ziehen dreht, zwei Finger zoomen, Doppeltippen richtet aus.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
        .onAppear(perform: intro)
        .sensoryFeedback(.selection, trigger: selected)
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { v in
                let start = dragStart ?? (y: rotY, x: rotX)
                if dragStart == nil { dragStart = start }
                rotY = start.y + Double(v.translation.width) * 0.45
                rotX = min(10, max(-90, start.x - Double(v.translation.height) * 0.45))
            }
            .onEnded { v in
                let start = dragStart ?? (y: rotY, x: rotX)
                dragStart = nil
                guard !reduceMotion else { return }
                // A little momentum in the direction of the swipe, easing out.
                let y = start.y + Double(v.predictedEndTranslation.width) * 0.45
                let x = min(10, max(-90, start.x - Double(v.predictedEndTranslation.height) * 0.45))
                withAnimation(.smooth(duration: 0.7)) {
                    rotY += (y - rotY) * 0.5
                    rotX += (x - rotX) * 0.5
                }
            }
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .onChanged { v in
                if zoomStart == nil { zoomStart = zoom }
                zoom = min(3, max(0.5, (zoomStart ?? 1) * Double(v.magnification)))
            }
            .onEnded { _ in zoomStart = nil }
    }

    private func select(at location: CGPoint, size: CGSize) {
        let pr = Run3DProjection(rotY: rotY, rotX: rotX, zoom: zoom, size: size)
        var best: (id: String, d: CGFloat)?
        for p in model.points {
            let pos = model.position(distance: p.distance, pace: p.pace, swapped: swapped)
            let c = pr.point(pos.x, pos.y, model.normZ(p.ts))
            let d = hypot(c.x - location.x, c.y - location.y)
            if d < (best?.d ?? 32) { best = (p.id, d) }
        }
        selected = best?.id == selected ? nil : best?.id
    }

    private func go(to preset: Preset) {
        let a = preset.angles
        // The shorter way round.
        var target = a.y
        while target - rotY > 180 { target -= 360 }
        while rotY - target > 180 { target += 360 }
        if reduceMotion {
            rotY = target
            rotX = a.x
            zoom = 1
        } else {
            withAnimation(.smooth(duration: 0.8)) {
                rotY = target
                rotX = a.x
                zoom = 1
            }
        }
    }

    private func isActive(_ p: Preset) -> Bool {
        let a = p.angles
        let d = abs((rotY - a.y).truncatingRemainder(dividingBy: 360))
        return min(d, 360 - d) < 1 && abs(rotX - a.x) < 1
    }

    /// Starts as the flat chart (distance and pace) and turns into the box: the date axis appears behind it.
    private func intro() {
        guard !introduced else { return }
        introduced = true
        let home = Preset.schraeg.angles
        guard !reduceMotion else {
            rotY = home.y
            rotX = home.x
            return
        }
        rotY = 0
        rotX = 0
        withAnimation(.smooth(duration: 1.3).delay(0.2)) {
            rotY = home.y
            rotX = home.x
        }
    }
}

/// The drawing of the 3D view; animatable, so turning to a preset and the momentum of a swipe run smoothly.
struct Run3DScene: View, Animatable {
    var model: RunChartModel
    var nodes: [RunChartModel.SurfaceNode]
    var resolution: Int
    var limit: Double
    var swapped: Bool
    var selected: String?
    var rotY: Double
    var rotX: Double
    var zoom: Double
    var dark: Bool

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
        get { AnimatablePair(AnimatablePair(rotY, rotX), zoom) }
        set {
            rotY = newValue.first.first
            rotX = newValue.first.second
            zoom = newValue.second
        }
    }

    struct Ticks {
        var x: [Double] = []
        var xLabels: [String] = []
        var y: [Double] = []
        var yLabels: [String] = []
        var z: [Double] = []
        var zLabels: [String] = []
    }

    var body: some View {
        Canvas { ctx, size in
            draw(ctx, Run3DProjection(rotY: rotY, rotX: rotX, zoom: zoom, size: size))
        }
    }

    /// Lighter (k above 1, towards white) or darker (k below 1) shade of a colour.
    static func shade(_ c: RGB, _ k: Double) -> RGB {
        if k <= 1 { return RGB(c.r * k, c.g * k, c.b * k) }
        let t = min(1, k - 1)
        return RGB(c.r + (255 - c.r) * t, c.g + (255 - c.g) * t, c.b + (255 - c.b) * t)
    }

    /// Of the faces at 0 and 1 on an axis (0 = x, 1 = y, 2 = z) the one farther away; the near one stays open.
    private func backFace(_ pr: Run3DProjection, axis: Int) -> Double {
        let L = Run3DProjection.axisLen
        func depth(_ at: Double) -> Double {
            switch axis {
            case 0: return pr.camera(at * L, L / 2, L / 2).z
            case 1: return pr.camera(L / 2, at * L, L / 2).z
            default: return pr.camera(L / 2, L / 2, at * L).z
            }
        }
        return depth(0) >= depth(1) ? 0 : 1
    }

    private func axisTicks() -> Ticks {
        let dist = NiceTicks.values(model.xMin, model.xMax, steps: NiceTicks.distanceSteps, maxCount: 4)
        let pace = NiceTicks.pace(model.yMin, model.yMax, maxCount: 4)
        let distPos = dist.map { model.normX($0) }
        let distLabels = dist.map { NiceTicks.label($0) }
        let pacePos = pace.map { model.normY($0) }
        let paceLabels = pace.map { RunTime.pace($0) }
        let months = monthTicks()
        if swapped {
            return Ticks(x: pacePos, xLabels: paceLabels, y: distPos, yLabels: distLabels, z: months.pos, zLabels: months.labels)
        }
        return Ticks(x: distPos, xLabels: distLabels, y: pacePos, yLabels: paceLabels, z: months.pos, zLabels: months.labels)
    }

    /// Month starts inside the date range, at most four.
    private func monthTicks() -> (pos: [Double], labels: [String]) {
        let first = DayKey.fromOrdinal(Int((model.zMin / 86_400_000).rounded(.up)))
        let last = DayKey.fromOrdinal(Int((model.zMax / 86_400_000).rounded(.down)))
        guard let y0 = Int(first.prefix(4)), let m0 = Int(first.dropFirst(5).prefix(2)),
              let y1 = Int(last.prefix(4)), let m1 = Int(last.dropFirst(5).prefix(2)) else { return ([], []) }
        var keys: [String] = []
        var i = y0 * 12 + m0 - 1
        if !first.hasSuffix("-01") { i += 1 }
        while i <= y1 * 12 + m1 - 1 {
            keys.append(String(format: "%04d-%02d-01", i / 12, i % 12 + 1))
            i += 1
        }
        let every = max(1, Int((Double(keys.count) / 4).rounded(.up)))
        let picked = keys.enumerated().filter { $0.offset % every == 0 }.map(\.element)
        var pos: [Double] = []
        var labels: [String] = []
        for k in picked {
            guard let o = DayKey.ordinal(k) else { continue }
            pos.append(model.normZ(Double(o) * 86_400_000))
            labels.append(RunSummary.monthShort(k))
        }
        return (pos, labels)
    }

    private func draw(_ ctx: GraphicsContext, _ pr: Run3DProjection) {
        let L = Run3DProjection.axisLen
        let u = pr.unit
        let ink = Color.secondary
        let floorY = backFace(pr, axis: 1)
        let backX = backFace(pr, axis: 0)
        let backZ = backFace(pr, axis: 2)
        let nearX = 1 - backX
        let nearZ = 1 - backZ
        let ticks = axisTicks()

        // Walls and floor behind the data, with their grid
        for axis in 0..<3 {
            let f = axis == 0 ? backX : axis == 1 ? floorY : backZ
            let corners: [(Double, Double, Double)]
            switch axis {
            case 0: corners = [(f, 0, 0), (f, 1, 0), (f, 1, 1), (f, 0, 1)]
            case 1: corners = [(0, f, 0), (1, f, 0), (1, f, 1), (0, f, 1)]
            default: corners = [(0, 0, f), (1, 0, f), (1, 1, f), (0, 1, f)]
            }
            var wall = Path()
            wall.addLines(corners.map { pr.point($0.0, $0.1, $0.2) })
            wall.closeSubpath()
            ctx.fill(wall, with: .color(ink.opacity(axis == 1 ? 0.10 : 0.05)))
            ctx.stroke(wall, with: .color(ink.opacity(0.30)), lineWidth: 0.8 * u)
            var grid = Path()
            func segment(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) {
                grid.move(to: pr.point(a.0, a.1, a.2))
                grid.addLine(to: pr.point(b.0, b.1, b.2))
            }
            switch axis {
            case 0:
                for t in ticks.y { segment((f, t, 0), (f, t, 1)) }
                for t in ticks.z { segment((f, 0, t), (f, 1, t)) }
            case 1:
                for t in ticks.x { segment((t, f, 0), (t, f, 1)) }
                for t in ticks.z { segment((0, f, t), (1, f, t)) }
            default:
                for t in ticks.x { segment((t, 0, f), (t, 1, f)) }
                for t in ticks.y { segment((0, t, f), (1, t, f)) }
            }
            ctx.stroke(grid, with: .color(ink.opacity(0.18)), lineWidth: 0.6 * u)
        }

        // Surface, lit from the upper left and painted back to front
        let g = resolution
        if nodes.count == g * g, g >= 2 {
            let light = V3(x: -0.35, y: 0.7, z: -0.62).normalized
            var quads: [(path: Path, fill: Color, edge: Color, depth: Double)] = []
            quads.reserveCapacity((g - 1) * (g - 1))
            for i in 0..<(g - 1) {
                for j in 0..<(g - 1) {
                    let n = [nodes[i * g + j], nodes[(i + 1) * g + j], nodes[(i + 1) * g + j + 1], nodes[i * g + j + 1]]
                    let c = n.map { pr.camera($0.x * L, $0.y * L, $0.z * L) }
                    let normal = (c[1] - c[0]).cross(c[3] - c[0]).normalized
                    let k = 0.6 + 0.48 * abs(normal.dot(light))
                    // A little toward grey, so the runs stand out in front of the surface.
                    let base = Self.soften(RunScale.color(score: n.reduce(0) { $0 + $1.score } / 4, limit: limit))
                    var path = Path()
                    path.addLines(c.map { pr.screen($0) })
                    path.closeSubpath()
                    quads.append((path, Color(rgb: Self.shade(base, k)), Color(rgb: Self.shade(base, k * 0.72)), c.reduce(0) { $0 + $1.z } / 4))
                }
            }
            for q in quads.sorted(by: { $0.depth > $1.depth }) {
                ctx.fill(q.path, with: .color(q.fill.opacity(0.86)))
                ctx.stroke(q.path, with: .color(q.edge.opacity(0.55)), lineWidth: 0.45 * u)
            }
        }

        // Runs: a thin line down to the shadow on the floor, then the sphere, back to front
        let runs = model.points.map { p -> (point: RunChartModel.Point, x: Double, y: Double, z: Double, cam: V3) in
            let pos = model.position(distance: p.distance, pace: p.pace, swapped: swapped)
            let z = model.normZ(p.ts)
            return (p, pos.x, pos.y, z, pr.camera(pos.x * L, pos.y * L, z * L))
        }.sorted { $0.cam.z > $1.cam.z }
        let tilt = CGFloat(max(0.18, abs(sin(rotX * .pi / 180))))
        for e in runs {
            let foot = pr.point(e.x, floorY, e.z)
            var drop = Path()
            drop.move(to: pr.screen(e.cam))
            drop.addLine(to: foot)
            ctx.stroke(drop, with: .color(ink.opacity(0.32)), style: StrokeStyle(lineWidth: 0.8 * u, dash: [2 * u, 2 * u]))
            let r = CGFloat(4.2 * pr.scale(e.cam)) * u
            ctx.fill(Path(ellipseIn: CGRect(x: foot.x - r, y: foot.y - r * tilt, width: 2 * r, height: 2 * r * tilt)),
                     with: .color(Color.black.opacity(dark ? 0.38 : 0.16)))
        }
        var selectedAt: (centre: CGPoint, radius: CGFloat, point: RunChartModel.Point)?
        for e in runs {
            let isSelected = e.point.id == selected
            let base = RunScale.color(score: e.point.score, limit: limit)
            let c = pr.screen(e.cam)
            let r = CGFloat(max(3.5, min(10, 6.2 * pr.scale(e.cam)))) * u * (isSelected ? 1.45 : 1)
            let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            let fog = max(0.7, min(1, 1.12 - (e.cam.z + L / 2) / L * 0.3))
            // Lit from the upper left like the surface: a bright highlight, the colour, a darker rim.
            let gradient = Gradient(stops: [.init(color: Color(rgb: Self.shade(base, 1.7)), location: 0),
                                            .init(color: Color(rgb: Self.shade(base, 1.08)), location: 0.45),
                                            .init(color: Color(rgb: Self.shade(base, 0.58)), location: 1)])
            ctx.drawLayer { layer in
                layer.opacity = fog
                layer.fill(Path(ellipseIn: rect), with: .radialGradient(gradient, center: CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.4),
                                                                         startRadius: 0, endRadius: r * 1.35))
                layer.stroke(Path(ellipseIn: rect), with: .color(isSelected ? Color.primary : Color.black.opacity(0.38)),
                             lineWidth: (isSelected ? 2 : 0.7) * u)
            }
            if isSelected { selectedAt = (c, r, e.point) }
        }

        // The chosen run's date and distance on a small plate above its sphere.
        let room = CGSize(width: 240 * u, height: 60 * u)
        var taken: [CGRect] = []
        if let s = selectedAt {
            let text = ctx.resolve(Text("\(RunSummary.dayMonth(s.point.run.date)) · \(RunFormat.one(s.point.distance)) km")
                .font(.system(size: 11 * u, weight: .semibold)).foregroundStyle(Color.primary))
            let size = text.measure(in: room)
            let at = CGPoint(x: s.centre.x, y: s.centre.y - s.radius - 6 * u - size.height / 2)
            let plate = CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height)
                .insetBy(dx: -6 * u, dy: -2.5 * u)
            ctx.fill(Path(roundedRect: plate, cornerRadius: plate.height / 2),
                     with: .color(dark ? Color.black.opacity(0.62) : Color.white.opacity(0.88)))
            ctx.draw(text, at: at, anchor: .center)
            taken.append(plate)
        }

        // Labels outside the edges next to the viewer; an axis seen end-on gets none. Every label keeps clear of its
        // edge by its own size; the title of a lying axis sits beyond its tick labels, that of an upright one above its
        // top end. A tick label that would touch one already drawn is left out.
        typealias Placed = (text: GraphicsContext.ResolvedText, centre: CGPoint, size: CGSize)
        let centre = pr.point(0.5, 0.5, 0.5)
        var titles: [Placed] = []
        var tickLabels: [Placed] = []
        func layout(_ a: CGPoint, _ b: CGPoint, ticks: [Double], labels: [String], title: String, at point: (Double) -> CGPoint) {
            let len = hypot(b.x - a.x, b.y - a.y)
            guard len > 40 * u else { return }
            let d = CGVector(dx: (b.x - a.x) / len, dy: (b.y - a.y) / len)
            let mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            var n = CGVector(dx: -d.dy, dy: d.dx)
            if n.dx * (mid.x - centre.x) + n.dy * (mid.y - centre.y) < 0 { n = CGVector(dx: -n.dx, dy: -n.dy) }
            func reach(_ s: CGSize) -> CGFloat { abs(n.dx) * s.width / 2 + abs(n.dy) * s.height / 2 }
            var extent: CGFloat = 0
            for (t, label) in zip(ticks, labels) {
                let text = ctx.resolve(Text(label).font(.system(size: 10 * u)).foregroundStyle(Color.secondary))
                let s = text.measure(in: room)
                let p = point(t)
                let gap = 6 * u + reach(s)
                tickLabels.append((text, CGPoint(x: p.x + n.dx * gap, y: p.y + n.dy * gap), s))
                extent = max(extent, 2 * reach(s))
            }
            let text = ctx.resolve(Text(title).font(.system(size: 11 * u, weight: .semibold)).foregroundStyle(Color.primary))
            let s = text.measure(in: room)
            if abs(d.dy) > 0.85 {
                let top = a.y < b.y ? a : b
                titles.append((text, CGPoint(x: top.x, y: top.y - 9 * u - s.height / 2), s))
            } else {
                let gap = 6 * u + extent + 5 * u + reach(s)
                titles.append((text, CGPoint(x: mid.x + n.dx * gap, y: mid.y + n.dy * gap), s))
            }
        }
        func place(_ item: Placed, force: Bool) {
            let rect = CGRect(x: item.centre.x - item.size.width / 2, y: item.centre.y - item.size.height / 2,
                              width: item.size.width, height: item.size.height)
            if !force, taken.contains(where: { $0.intersects(rect.insetBy(dx: -2 * u, dy: -1 * u)) }) { return }
            taken.append(rect)
            ctx.draw(item.text, at: item.centre, anchor: .center)
        }
        layout(pr.point(0, floorY, nearZ), pr.point(1, floorY, nearZ), ticks: ticks.x, labels: ticks.xLabels,
               title: swapped ? "Pace (min/km)" : "Distanz (km)") { pr.point($0, floorY, nearZ) }
        layout(pr.point(nearX, floorY, 0), pr.point(nearX, floorY, 1), ticks: ticks.z, labels: ticks.zLabels,
               title: "Datum") { pr.point(nearX, floorY, $0) }
        layout(pr.point(backX, 0, nearZ), pr.point(backX, 1, nearZ), ticks: ticks.y, labels: ticks.yLabels,
               title: swapped ? "Distanz (km)" : "Pace (min/km)") { pr.point(backX, $0, nearZ) }
        for t in titles { place(t, force: true) }
        for t in tickLabels { place(t, force: false) }
    }

    /// The surface's colour moved a little toward grey.
    static func soften(_ c: RGB) -> RGB {
        RGB(c.r + (140 - c.r) * 0.18, c.g + (140 - c.g) * 0.18, c.b + (148 - c.b) * 0.18)
    }
}

// MARK: - Best values and list

struct RunBestCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let runs = store.state.runs.filter(\.isValid)
        if let longest = runs.max(by: { $0.distanceKm < $1.distanceKm }) {
            let today = store.today
            let year = String(today.prefix(4))
            let yearRuns = runs.filter { $0.date.hasPrefix(year) }
            let yearKm = yearRuns.reduce(0) { $0 + $1.distanceKm }
            let fastest = runs.filter { $0.distanceKm >= 1 }.min { $0.pace < $1.pace }
            let streak = store.streak(store.habits.first { $0.key == "laufen" } ?? HabitConfig.defaults[4], upTo: today).current
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Bestwerte", systemImage: "trophy",
                           insight: "\(yearRuns.count == 1 ? "Ein Lauf" : "\(yearRuns.count) Läufe") in \(year), zusammen \(RunFormat.one(yearKm)) km.")
                HStack(spacing: 0) {
                    StatColumn(title: "Längster Lauf", value: "\(RunFormat.one(longest.distanceKm)) km", detail: DayKey.shortGerman(longest.date))
                    Divider().frame(height: 40)
                    if let fastest {
                        StatColumn(title: "Schnellste Pace", value: RunTime.pace(fastest.pace), detail: DayKey.shortGerman(fastest.date))
                        Divider().frame(height: 40)
                    }
                    StatColumn(title: "Serie", value: "\(streak)", detail: streak == 1 ? "Lauf" : "Läufe")
                }
            }
            .card()
        }
    }
}

struct RunListCard: View {
    @Environment(Store.self) private var store
    @State private var showAll = false
    @State private var detail: RunRecord?

    var body: some View {
        let runs = store.sortedRuns.reversed().map { $0 }
        let model = RunChartModel(runs: store.state.runs)
        if !runs.isEmpty {
            let shown = showAll ? runs : Array(runs.prefix(3))
            VStack(alignment: .leading, spacing: 10) {
                CardHeader("Letzte Läufe", systemImage: "list.bullet") {
                    Text(verbatim: "\(runs.count)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                ForEach(shown) { r in
                    Button {
                        detail = r
                    } label: {
                        RunRow(run: r, score: model?.points.first { $0.id == r.id }?.score, pending: store.state.runPending[r.id] != nil)
                    }
                    .buttonStyle(.plain)
                    if r.id != shown.last?.id { Divider().opacity(0.4) }
                }
                if runs.count > 3 {
                    Button(showAll ? "Weniger anzeigen" : "Alle \(runs.count) anzeigen") { withAnimation(.smooth) { showAll.toggle() } }
                        .font(.subheadline)
                        .buttonStyle(.borderless)
                }
            }
            .card()
            .sheet(item: $detail) { r in
                RunDetailSheet(run: r)
            }
        }
    }
}

struct RunRow: View {
    var run: RunRecord
    var score: Double?
    var pending: Bool

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(score.map { Color(rgb: RunScale.color(score: $0, limit: 1)) } ?? Color.secondary)
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.dayTitle(run.date)).font(.subheadline.weight(.semibold))
                Text("\(RunTime.display(run.seconds)) · \(RunTime.pace(run.pace)) min/km")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if run.hasRoute { Image(systemName: "map").font(.caption).foregroundStyle(.secondary) }
            if pending { Image(systemName: "arrow.up.circle").font(.caption).foregroundStyle(.secondary) }
            Text("\(RunFormat.km(run.distanceKm)) km")
                .font(.headline)
                .monospacedDigit()
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(score.map { RunTooltip.relation($0) } ?? "")
    }
}

struct RunDetailSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var run: RunRecord
    @State private var confirmDelete = false

    var body: some View {
        let route = RouteStore.load(run.id)
        let model = RunChartModel(runs: store.state.runs)
        let point = model?.points.first { $0.id == run.id }
        NavigationStack {
            List {
                if route.count >= 2 {
                    Section {
                        RouteMap(points: route)
                            .frame(height: 240)
                            .listRowInsets(EdgeInsets())
                    }
                }
                Section {
                    LabeledContent("Distanz", value: "\(RunFormat.km(run.distanceKm)) km")
                    LabeledContent("Zeit", value: RunTime.display(run.seconds))
                    LabeledContent("Pace", value: "\(RunTime.pace(run.pace)) min/km")
                    if let point {
                        LabeledContent("Score", value: RunFormat.sigma(point.score))
                        LabeledContent("Distanz im Vergleich", value: "\(RunFormat.signed(point.zDist)) σ")
                        LabeledContent("Pace im Vergleich", value: "\(RunFormat.signed(point.zPace)) σ")
                    }
                } footer: {
                    Text(run.path.map { "Notiz: \($0)" } ?? "Wird beim nächsten Abgleich als Notiz in Laufzeiten angelegt.")
                }
                Section {
                    Button("Bearbeiten") {
                        dismiss()
                        store.runEntry = RunEntryRequest(run: run, date: run.date)
                    }
                    Button("Lauf löschen", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle(Format.dayTitle(run.date))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .confirmationDialog("Lauf löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    store.deleteRun(run)
                    dismiss()
                }
            } message: {
                Text("Die Notiz wandert in Obsidian in den Papierkorb.")
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct RouteMap: View {
    var points: [RoutePoint]

    var body: some View {
        let coords = points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        Map(initialPosition: .automatic, interactionModes: [.pan, .zoom]) {
            MapPolyline(coordinates: coords)
                .stroke(Color.run, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            if let first = coords.first { Marker("Start", systemImage: "flag", coordinate: first).tint(.green) }
            if let last = coords.last { Marker("Ziel", systemImage: "flag.checkered", coordinate: last).tint(Color.run) }
        }
    }
}

// MARK: - Manual entry

struct RunEntrySheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let request: RunEntryRequest
    @State private var date = Date()
    @State private var distanceText = ""
    @State private var timeText = ""
    @State private var loaded = false
    @FocusState private var field: Int?

    private var km: Double? {
        Double(distanceText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)).flatMap { $0 > 0 && $0 < 400 ? $0 : nil }
    }

    private var seconds: Int? { RunTime.seconds(timeText).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Datum", selection: $date, in: ...Date(), displayedComponents: .date)
                    LabeledContent("Distanz") {
                        HStack(spacing: 4) {
                            TextField("5,02", text: $distanceText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .focused($field, equals: 0)
                            Text("km").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Zeit") {
                        TextField("27:13 oder 1:18:51", text: $timeText)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .focused($field, equals: 1)
                    }
                    if let km, let seconds {
                        LabeledContent("Pace", value: "\(RunTime.pace(Double(seconds) / 60 / km)) min/km")
                    }
                } footer: {
                    Text("Landet als Notiz JJJJ-MM-TT.md in Laufzeiten, mit distance und time wie deine bisherigen Läufe. Laufen wird an dem Tag abgehakt.")
                }
                if let run = request.run {
                    Section {
                        Button("Lauf löschen", role: .destructive) {
                            store.deleteRun(run)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(request.run == nil ? "Lauf eintragen" : "Lauf bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }
                        .disabled(km == nil || seconds == nil)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                date = DayKey.date(request.date) ?? Date()
                if let r = request.run {
                    distanceText = RunFormat.km(r.distanceKm)
                    timeText = RunTime.display(r.seconds)
                } else {
                    field = 0
                }
            }
        }
    }

    private func save() {
        guard let km, let seconds else { return }
        let key = DayKey.key(for: date)
        if let run = request.run {
            store.updateRun(run, date: key, distanceKm: km, seconds: seconds)
        } else {
            store.addRun(date: key, distanceKm: km, seconds: seconds, source: "manuell")
        }
        dismiss()
    }
}

// MARK: - GPS recording

struct RunRecorderView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var confirmStop = false
    @State private var result: RunResult?

    struct RunResult: Identifiable {
        var id = UUID()
        var date: String
        var km: Double
        var seconds: Int
        var points: [RoutePoint]
    }

    var body: some View {
        let r = store.recorder
        ZStack(alignment: .bottom) {
            Map(position: $camera) {
                UserAnnotation()
                if r.points.count >= 2 {
                    MapPolyline(coordinates: r.points.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                        .stroke(Color.run, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                }
            }
            .mapControls {
                MapUserLocationButton()
                MapCompass()
            }
            .ignoresSafeArea()

            VStack(spacing: 14) {
                if let result {
                    summary(result)
                } else {
                    panel(r)
                    controls(r)
                }
            }
            .padding(16)
        }
        .onAppear {
            if r.phase == .idle { r.prepare() }
        }
        .confirmationDialog("Lauf beenden?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Beenden und prüfen") {
                if let f = r.finish() { result = RunResult(date: f.date, km: f.km, seconds: f.seconds, points: f.points) }
            }
            Button("Verwerfen", role: .destructive) {
                r.discard()
                dismiss()
            }
        }
    }

    private func panel(_ r: RunRecorder) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(spacing: 10) {
                Text(RunTime.display(Int(r.elapsed(at: ctx.date))))
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                HStack(spacing: 0) {
                    metric("Distanz", "\(RunFormat.km(r.distance / 1000)) km")
                    metric("Pace aktuell", r.currentPace.map { RunTime.pace($0) } ?? "–")
                    metric("Pace Schnitt", r.averagePace.map { RunTime.pace($0) } ?? "–")
                }
                HStack(spacing: 6) {
                    Image(systemName: gpsSymbol(r.accuracy))
                    Text(gpsText(r))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if let e = r.lastError {
                    Text(e).font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func gpsSymbol(_ a: Double?) -> String {
        guard let a, a >= 0 else { return "location.slash" }
        return a <= 10 ? "location.fill" : a <= 25 ? "location" : "location.slash"
    }

    private func gpsText(_ r: RunRecorder) -> String {
        guard let a = r.accuracy, a >= 0 else { return r.phase == .locating ? "Suche GPS …" : "Kein GPS" }
        let q = a <= 10 ? "gut" : a <= 25 ? "brauchbar" : "zu ungenau, wird nicht gezählt"
        return "GPS ±\(Int(a.rounded())) m, \(q)"
    }

    @ViewBuilder
    private func controls(_ r: RunRecorder) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                switch r.phase {
                case .idle, .locating:
                    Button("Abbrechen") {
                        r.discard()
                        dismiss()
                    }
                    .buttonStyle(.glass)
                    Button {
                        r.begin()
                    } label: {
                        Label("Start", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.run)
                case .running:
                    Button {
                        r.pause()
                    } label: {
                        Label("Pause", systemImage: "pause.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    Button {
                        confirmStop = true
                    } label: {
                        Label("Beenden", systemImage: "stop.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.red)
                case .paused:
                    Button {
                        r.resumeFromPause()
                    } label: {
                        Label("Weiter", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Color.run)
                    Button {
                        confirmStop = true
                    } label: {
                        Label("Beenden", systemImage: "stop.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
            }
            .controlSize(.large)
            .font(.headline)
        }
    }

    private func summary(_ res: RunResult) -> some View {
        VStack(spacing: 14) {
            Text("Lauf vom \(Format.dayTitle(res.date))").font(.headline)
            HStack(spacing: 0) {
                metric("Distanz", "\(RunFormat.km(res.km)) km")
                metric("Zeit", RunTime.display(res.seconds))
                metric("Pace", res.km > 0 ? RunTime.pace(Double(res.seconds) / 60 / res.km) : "–")
            }
            if res.km < 0.05 {
                Text("Es wurde kaum Strecke gemessen. Ohne gutes GPS (draußen, freie Sicht) bleibt die Distanz bei null.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: 12) {
                Button("Verwerfen", role: .destructive) { dismiss() }
                    .buttonStyle(.glass)
                Button {
                    store.addRun(date: res.date, distanceKm: res.km, seconds: res.seconds, source: "gps", route: res.points)
                    dismiss()
                } label: {
                    Text("Speichern").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(Color.run)
                .disabled(res.km < 0.05)
            }
            .controlSize(.large)
        }
        .padding(18)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}
