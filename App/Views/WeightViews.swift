import Accessibility
import Charts
import SwiftUI
import TagwerkCore
import UIKit

extension Color {
    /// The teal of the weight page; darker on light backgrounds, so points and spans keep a 3:1 contrast.
    static let weightTint = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 47 / 255, green: 181 / 255, blue: 164 / 255, alpha: 1)
            : UIColor(red: 19 / 255, green: 138 / 255, blue: 124 / 255, alpha: 1)
    })
}

enum WeightFormat {
    /// "71,6"
    static func kg(_ v: Double) -> String { Format.decimal(String(format: "%.1f", v)) }
    /// "+0,2", "−0,3" with a real minus sign.
    static func signed(_ v: Double) -> String { (v > 0 ? "+" : v < 0 ? "−" : "") + kg(abs(v)) }
    /// "75" or "75,5"
    static func short(_ v: Double) -> String { NiceTicks.label(v) }
    /// "0,25"
    static func rate(_ v: Double) -> String { Format.decimal(String(format: "%g", v)) }
}

struct WeightEntry: Identifiable, Hashable {
    let date: String
    let kg: Double
    var id: String { date }
}

/// One week or month of weigh-ins: the mean, and the lightest and heaviest day as its span.
struct WeightBucket: Identifiable, Hashable {
    /// The first day, "2026-12-07".
    let id: String
    /// On the axis: "KW 50", "Dez."
    let label: String
    /// In sentences: "KW 50", "Dezember"
    let name: String
    /// Above the number: "Wochenmittel KW 50", "Monatsmittel Dezember"
    let title: String
    /// For VoiceOver: "Kalenderwoche 50", "Dezember 2026"
    let spoken: String
    let end: String
    let entries: [WeightEntry]

    var start: String { id }
    var mean: Double? { entries.isEmpty ? nil : entries.reduce(0) { $0 + $1.kg } / Double(entries.count) }
    var low: Double? { entries.map(\.kg).min() }
    var high: Double? { entries.map(\.kg).max() }
}

enum WeightRange: String, CaseIterable, Identifiable {
    case weeks, months

    var id: String { rawValue }
    var label: String { self == .weeks ? "Wochen" : "Monate" }
}

enum WeightStats {
    /// Familiar steps for the kilogram axis (HIG, Charts).
    static let tickSteps: [Double] = [0.1, 0.2, 0.5, 1, 2, 5, 10, 20]
    static let numberWords = ["null", "einer", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht"]

    private static let iso = Calendar(identifier: .iso8601)

    /// Every weigh-in from the daily notes, oldest first.
    static func entries(_ state: AppState) -> [WeightEntry] {
        state.days.values
            .compactMap { d in d.weightValue.map { WeightEntry(date: d.date, kg: $0) } }
            .filter { DayKey.ordinal($0.date) != nil && $0.kg.isFinite }
            .sorted { $0.date < $1.date }
    }

    /// The calendar week as on German calendars (ISO 8601).
    static func calendarWeek(_ key: String) -> Int {
        guard let d = DayKey.date(key) else { return 0 }
        return iso.component(.weekOfYear, from: d)
    }

    static func week(starting start: String, entries: [WeightEntry]) -> WeightBucket {
        let kw = calendarWeek(start)
        let end = DayKey.adding(6, to: start)
        return WeightBucket(id: start, label: "KW \(kw)", name: "KW \(kw)", title: "Wochenmittel KW \(kw)",
                            spoken: "Kalenderwoche \(kw)", end: end,
                            entries: entries.filter { $0.date >= start && $0.date <= end })
    }

    /// Monday-to-Sunday weeks up to the current one: at most `count`, none before the first weigh-in, at least three.
    static func weeks(_ all: [WeightEntry], today: String, count: Int = 8) -> [WeightBucket] {
        let current = DayKey.weekStart(today)
        var span = count
        if let first = all.first {
            let back = (DayKey.distance(from: DayKey.weekStart(first.date), to: current) ?? 0) / 7
            span = min(count, max(3, back + 1))
        }
        return (0..<span).reversed().map { back in week(starting: DayKey.adding(-7 * back, to: current), entries: all) }
    }

    /// Calendar months up to the current one, limited like the weeks.
    static func months(_ all: [WeightEntry], today: String, count: Int = 12) -> [WeightBucket] {
        guard let y = Int(today.prefix(4)), let m = Int(today.dropFirst(5).prefix(2)) else { return [] }
        let current = y * 12 + m - 1
        var span = count
        if let first = all.first, let fy = Int(first.date.prefix(4)), let fm = Int(first.date.dropFirst(5).prefix(2)) {
            span = min(count, max(3, current - (fy * 12 + fm - 1) + 1))
        }
        return (0..<span).reversed().map { back in
            let i = current - back
            let yy = i / 12
            let mm = i % 12 + 1
            let start = String(format: "%04d-%02d-01", yy, mm)
            let next = mm == 12 ? String(format: "%04d-01-01", yy + 1) : String(format: "%04d-%02d-01", yy, mm + 1)
            let end = DayKey.adding(-1, to: next)
            let name = RunSummary.monthNames[mm - 1]
            return WeightBucket(id: start, label: RunSummary.monthShortNames[mm - 1], name: name, title: "Monatsmittel \(name)",
                                spoken: "\(name) \(yy)", end: end, entries: all.filter { $0.date >= start && $0.date <= end })
        }
    }

    /// The weeks that have weigh-ins, newest first.
    static func filledWeeks(_ all: [WeightEntry]) -> [WeightBucket] {
        Set(all.map { DayKey.weekStart($0.date) }).sorted(by: >).map { week(starting: $0, entries: all) }
    }

    /// "7.–13. Dez.", "30. Nov. – 6. Dez.", with the year when it is not this one.
    static func span(_ b: WeightBucket, today: String) -> String {
        let a = b.start.split(separator: "-").compactMap { Int($0) }
        let e = b.end.split(separator: "-").compactMap { Int($0) }
        guard a.count == 3, e.count == 3, (1...12).contains(a[1]), (1...12).contains(e[1]) else { return "" }
        let year = String(e[0]) == String(today.prefix(4)) ? "" : " \(e[0])"
        let endMonth = RunSummary.monthShortNames[e[1] - 1]
        if a[1] == e[1] { return "\(a[2]).–\(e[2]). \(endMonth)\(year)" }
        return "\(a[2]). \(RunSummary.monthShortNames[a[1] - 1]) – \(e[2]). \(endMonth)\(year)"
    }

    /// Change of the mean per bucket, least squares over the positions; an empty bucket keeps its place.
    static func slope(_ buckets: ArraySlice<WeightBucket>) -> Double? {
        var xs: [Double] = []
        var ys: [Double] = []
        for (i, b) in buckets.enumerated() {
            if let m = b.mean {
                xs.append(Double(i))
                ys.append(m)
            }
        }
        guard xs.count >= 2 else { return nil }
        let n = Double(xs.count)
        let mx = xs.reduce(0, +) / n
        let my = ys.reduce(0, +) / n
        var sxy = 0.0
        var sxx = 0.0
        for k in xs.indices {
            sxy += (xs[k] - mx) * (ys[k] - my)
            sxx += (xs[k] - mx) * (xs[k] - mx)
        }
        return sxx > 0 ? sxy / sxx : nil
    }

    struct Change {
        let delta: Double
        let previous: Double
        /// "zur Vorwoche", "seit KW 47", "zum Vormonat", "seit Oktober"
        let reference: String

        var text: String { "\(abs(delta) < 0.05 ? "±0,0" : WeightFormat.signed(delta)) kg \(reference)" }
        var symbol: String { abs(delta) < 0.05 ? "equal" : delta > 0 ? "arrow.up.right" : "arrow.down.right" }
    }

    /// The bucket's mean against the one before it that has weigh-ins.
    static func change(_ buckets: [WeightBucket], focus: String, monthly: Bool) -> Change? {
        guard let i = buckets.firstIndex(where: { $0.id == focus }), let mean = buckets[i].mean,
              let j = buckets[..<i].lastIndex(where: { $0.mean != nil }), let before = buckets[j].mean else { return nil }
        let reference: String
        if j == i - 1 {
            reference = monthly ? "zum Vormonat" : "zur Vorwoche"
        } else {
            reference = "seit \(buckets[j].name)"
        }
        return Change(delta: mean - before, previous: before, reference: reference)
    }

    /// Toward the goal green, away from it orange; without a goal, or at it, no judgement.
    static func tint(_ delta: Double, from: Double, target: Double?) -> Color {
        guard abs(delta) >= 0.05, let target, abs(target - from) >= 0.5 else { return .secondary }
        return (target - from) * delta > 0 ? .onTrack : .offTrack
    }

    /// The same judgement in words, for VoiceOver.
    static func direction(_ delta: Double, from: Double, target: Double?) -> String {
        guard abs(delta) >= 0.05, let target, abs(target - from) >= 0.5 else { return "" }
        return (target - from) * delta > 0 ? "in Richtung deines Ziels" : "weg von deinem Ziel"
    }

    /// "etwa Mitte März", with the year when it is more than eleven months away.
    static func when(weeks: Double, from today: String) -> String {
        let days = Int((weeks * 7).rounded())
        let p = DayKey.adding(days, to: today).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return "" }
        let part = p[2] <= 10 ? "Anfang" : p[2] <= 20 ? "Mitte" : "Ende"
        return "etwa \(part) \(RunSummary.monthNames[p[1] - 1])" + (days > 330 ? " \(p[0])" : "")
    }

    /// The summary above the chart: where the mean has been going, and what that means for the goal.
    static func insight(_ buckets: [WeightBucket], monthly: Bool, latest: WeightEntry?, profile: BodyProfile?, today: String) -> String {
        let noun = monthly ? "Monatsmittel" : "Wochenmittel"
        guard let end = buckets.lastIndex(where: { $0.mean != nil }) else {
            return monthly ? "In diesen Monaten hast du kein Gewicht eingetragen." : "In diesen Wochen hast du kein Gewicht eingetragen."
        }
        var start = max(0, end - 4)
        while start < end, buckets[start].mean == nil { start += 1 }
        let recent = buckets[start...end]
        let means = recent.compactMap(\.mean)
        guard means.count >= 2, let perBucket = slope(recent) else {
            return monthly ? "Ab dem zweiten Monat mit Einträgen zeigt sich hier, wohin dein Monatsmittel geht."
                : "Ab der zweiten Woche mit Einträgen zeigt sich hier, wohin dein Wochenmittel geht."
        }
        let perWeek = monthly ? perBucket * 7 / 30.44 : perBucket
        let flat = abs(perWeek) < 0.1
        let since = "Seit \(numberWords[min(recent.count, numberWords.count - 1)]) \(monthly ? "Monaten" : "Wochen")"
        let lo = WeightFormat.kg(means.min() ?? 0)
        let hi = WeightFormat.kg(means.max() ?? 0)
        var text: String
        if flat {
            text = lo == hi ? "\(since) liegt dein \(noun) bei \(lo) kg." : "\(since) pendelt dein \(noun) zwischen \(lo) und \(hi) kg."
        } else {
            let unit = monthly ? "Monat" : "Woche"
            text = "\(since) \(perBucket > 0 ? "steigt" : "sinkt") dein \(noun) um etwa \(WeightFormat.kg(abs(perBucket))) kg pro \(unit)."
        }
        if let profile, let target = profile.targetWeight, let now = latest?.kg {
            let diff = target - now
            let goal = "\(WeightFormat.short(target)) kg"
            if abs(diff) < 0.5 {
                text += " Du bist an deinem Ziel von \(goal)."
            } else if !flat, (perWeek > 0) == (diff > 0) {
                let weeks = abs(diff) / abs(perWeek)
                if weeks <= 104 { text += " In diesem Tempo bist du \(when(weeks: weeks, from: today)) bei \(goal)." }
            } else if profile.weeklyRate > 0 {
                let weeks = abs(diff) / profile.weeklyRate
                text += " Mit \(WeightFormat.rate(profile.weeklyRate)) kg pro Woche wärst du \(when(weeks: weeks, from: today)) bei \(goal)."
            }
        } else if !monthly {
            let swing = recent.compactMap { b -> Double? in
                guard let h = b.high, let l = b.low else { return nil }
                return h - l
            }.max() ?? 0
            if swing >= 0.3 { text += " Innerhalb einer Woche schwankt es um bis zu \(WeightFormat.kg(swing)) kg, das ist normal." }
        }
        return text
    }

    /// Kalorienziel folgt dem Gewicht: what the last weeks say about the daily target.
    struct CalorieAdvice {
        /// Change of the daily target, kcal (positive means more).
        let kcal: Double
        let text: String
        /// The logged days missed the current target in the direction that explains the trend.
        let missedTarget: Bool
    }

    /// From four weekly means on: when the mean keeps less than half (or more than twice) the planned pace, the change
    /// that closes the gap. `intakeGap` is the mean of logged intake minus target over the last two weeks.
    static func calorieAdvice(_ buckets: [WeightBucket], latest: WeightEntry?, profile: BodyProfile?, intakeGap: Double?) -> CalorieAdvice? {
        guard let profile, let target = profile.targetWeight, profile.weeklyRate > 0, let now = latest?.kg, abs(target - now) >= 0.5,
              let end = buckets.lastIndex(where: { $0.mean != nil }) else { return nil }
        var start = max(0, end - 4)
        while start < end, buckets[start].mean == nil { start += 1 }
        let recent = buckets[start...end]
        guard recent.compactMap(\.mean).count >= 4, let observed = slope(recent) else { return nil }
        let planned = (target > now ? 1.0 : -1.0) * profile.weeklyRate
        guard let kcal = NutritionCalculator.adjustment(observed: observed, planned: planned) else { return nil }
        let weeks = numberWords[min(recent.count, numberWords.count - 1)]
        let pace = (observed >= 0 ? "+" : "−") + Format.decimal(String(format: "%.2f", abs(observed)))
        let plan = (planned > 0 ? "+" : "−") + WeightFormat.rate(abs(planned))
        let way: String
        if observed * planned <= 0 {
            way = "nicht in Richtung deines Ziels voran"
        } else {
            way = abs(observed) > abs(planned) ? "schneller voran als geplant" : "langsamer voran als geplant"
        }
        var text = "In den letzten \(weeks) Wochen kam dein Wochenmittel \(way): etwa \(pace) kg pro Woche statt \(plan) kg."
        if let gap = intakeGap, gap * kcal < 0, abs(gap) >= 150 {
            text += " An den eingetragenen Tagen lagst du aber im Schnitt \(NutritionFormat.kcal(abs(gap))) kcal \(gap < 0 ? "unter" : "über") deinem Ziel; "
                + "triff zuerst das, bevor du es \(kcal > 0 ? "erhöhst" : "senkst")."
            return CalorieAdvice(kcal: kcal, text: text, missedTarget: true)
        }
        text += " Rund \(NutritionFormat.kcal(abs(kcal))) kcal \(kcal > 0 ? "mehr" : "weniger") am Tag gleichen das aus."
        return CalorieAdvice(kcal: kcal, text: text, missedTarget: false)
    }
}

// MARK: - Page

/// Gewicht: the mean of each week with its span, the latest numbers, then the weigh-ins by calendar week.
struct WeightPage: View {
    var body: some View {
        WeightTrendCard()
        WeightStatsCard()
        // Sundays: one suggestion from weight trend and strength curves (GymViews.swift), confirmed by hand.
        RegulatorCard()
        MeasuredExpenditureCard()
        WeightEntriesCard()
    }
}

struct WeightTrendCard: View {
    @Environment(Store.self) private var store
    @AppStorage("TWWeightRange") private var range: WeightRange = .weeks
    @State private var selected: String?

    var body: some View {
        let all = WeightStats.entries(store.state)
        let monthly = range == .months
        let buckets = monthly ? WeightStats.months(all, today: store.today) : WeightStats.weeks(all, today: store.today)
        let latest = buckets.last(where: { $0.mean != nil })
        let focus = buckets.first(where: { $0.id == selected && $0.mean != nil }) ?? latest
        let insight = WeightStats.insight(buckets, monthly: monthly, latest: all.last, profile: store.state.profile, today: store.today)
        VStack(alignment: .leading, spacing: 14) {
            CardHeader("Gewicht", systemImage: "scalemass.fill") {
                addButton
            }
            if all.isEmpty {
                Paragraph(text: "Noch kein Gewicht eingetragen. Wiege dich am besten morgens nach dem Aufstehen; hier erscheint dann das Mittel jeder Woche, einzelne Ausreißer fallen darin kaum auf.")
            } else {
                if let focus, let mean = focus.mean {
                    headline(focus, mean: mean, change: WeightStats.change(buckets, focus: focus.id, monthly: monthly))
                }
                Paragraph(text: insight)
                Picker("Zeitraum", selection: $range) {
                    ForEach(WeightRange.allCases) { r in
                        Text(r.label).tag(r)
                    }
                }
                .pickerStyle(.segmented)
                if let focus {
                    WeightMeansChart(buckets: buckets, focus: focus.id, monthly: monthly, summary: insight, selected: $selected)
                        .frame(height: 200)
                }
            }
        }
        .card()
        .onChange(of: range) { _, _ in selected = nil }
    }

    private var addButton: some View {
        Button {
            store.weightEntry = WeightEntryRequest(date: store.today)
        } label: {
            Label("Eintragen", systemImage: "plus")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.weightTint)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.weightTint.opacity(0.14), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Gewicht eintragen")
    }

    /// What the number is, then the mean in large type with its change as a chip beside it; the chip moves below
    /// the number when larger text leaves no room.
    private func headline(_ focus: WeightBucket, mean: Double, change: WeightStats.Change?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(focus.title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .lastTextBaseline, spacing: 12) {
                    number(focus, mean: mean)
                    Spacer(minLength: 8)
                    if let change { chip(change) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    number(focus, mean: mean)
                    if let change { chip(change) }
                }
            }
        }
    }

    private func number(_ focus: WeightBucket, mean: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(WeightFormat.kg(mean))
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .monospacedDigit()
                .contentTransition(.numericText(value: mean))
            Text("kg")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(focus.title)
        .accessibilityValue("\(WeightFormat.kg(mean)) Kilogramm")
    }

    private func chip(_ c: WeightStats.Change) -> some View {
        let target = store.state.profile?.targetWeight
        let tint = WeightStats.tint(c.delta, from: c.previous, target: target)
        return Label(c.text, systemImage: c.symbol)
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.14), in: .capsule)
            .accessibilityValue(WeightStats.direction(c.delta, from: c.previous, target: target))
    }
}

// MARK: - Chart

/// The mean of each week as a point, the lightest to the heaviest day as a capsule behind it: a range shows the
/// spread of the days without a dot for each (HIG, Charts). Kilograms on the trailing side like the run chart;
/// a tap on a week shows its mean above the chart, a second tap goes back to the latest one.
struct WeightMeansChart: View {
    var buckets: [WeightBucket]
    var focus: String
    var monthly: Bool
    var summary: String
    @Binding var selected: String?

    struct Piece: Identifiable {
        let id: String
        let mean: Double
        let series: Int
    }

    /// The line between the means; a bucket without weigh-ins breaks it instead of bridging the gap.
    private var pieces: [Piece] {
        var out: [Piece] = []
        var series = 0
        var gap = false
        for b in buckets {
            guard let m = b.mean else {
                gap = true
                continue
            }
            if gap && !out.isEmpty { series += 1 }
            gap = false
            out.append(Piece(id: b.id, mean: m, series: series))
        }
        return out
    }

    /// Every label up to eight weeks or six months, otherwise every second one, counted from the newest.
    private var labelled: [String] {
        let every = buckets.count > (monthly ? 6 : 8) ? 2 : 1
        return buckets.indices.filter { (buckets.count - 1 - $0) % every == 0 }.map { buckets[$0].id }
    }

    /// Actual values, no judgement words (HIG, Charts: accessibility labels).
    static func spoken(_ b: WeightBucket) -> String {
        guard let mean = b.mean, let low = b.low, let high = b.high else { return "keine Einträge" }
        if b.entries.count == 1 { return "\(WeightFormat.kg(mean)) Kilogramm, ein Eintrag" }
        return "Mittel \(WeightFormat.kg(mean)) Kilogramm, von \(WeightFormat.kg(low)) bis \(WeightFormat.kg(high)), \(b.entries.count) Einträge"
    }

    @ChartContentBuilder
    private func span(_ b: WeightBucket, nub: Double) -> some ChartContent {
        BarMark(x: .value(monthly ? "Monat" : "Woche", b.id),
                yStart: .value("Leichtester Tag", (b.low ?? 0) - nub),
                yEnd: .value("Schwerster Tag", (b.high ?? 0) + nub),
                width: .fixed(14))
            .foregroundStyle(Color.weightTint.opacity(b.id == focus ? 0.36 : 0.2))
            .cornerRadius(7)
            .accessibilityHidden(true)
    }

    /// A ring under the dot, in the primary colour for the week shown above the chart.
    @ChartContentBuilder
    private func point(_ b: WeightBucket) -> some ChartContent {
        let isFocus = b.id == focus
        let x: PlottableValue<String> = .value(monthly ? "Monat" : "Woche", b.id)
        let y: PlottableValue<Double> = .value("Mittel", b.mean ?? 0)
        PointMark(x: x, y: y)
            .foregroundStyle(isFocus ? Color.primary : Color(uiColor: .systemBackground))
            .symbolSize(isFocus ? 230 : 120)
            .accessibilityHidden(true)
        PointMark(x: x, y: y)
            .foregroundStyle(Color.weightTint)
            .symbolSize(isFocus ? 110 : 60)
            .accessibilityLabel(Text(b.spoken))
            .accessibilityValue(Text(Self.spoken(b)))
    }

    var body: some View {
        let filled: [WeightBucket] = buckets.filter { $0.mean != nil }
        let lo: Double = filled.compactMap(\.low).min() ?? 0
        let hi: Double = filled.compactMap(\.high).max() ?? 1
        let pad: Double = max(0.2, (hi - lo) * 0.15)
        let yLo: Double = lo - pad
        let yHi: Double = hi + pad
        let ticks: [Double] = NiceTicks.values(yLo, yHi, steps: WeightStats.tickSteps, maxCount: 4)
        let nub: Double = (yHi - yLo) * 0.025
        let line: [Piece] = pieces
        let ids: [String] = buckets.map(\.id)
        let labels: [String] = labelled
        Chart {
            ForEach(filled) { b in
                span(b, nub: nub)
            }
            ForEach(line) { p in
                LineMark(x: .value(monthly ? "Monat" : "Woche", p.id), y: .value("Mittel", p.mean), series: .value("Abschnitt", p.series))
                    .foregroundStyle(Color.primary.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .accessibilityHidden(true)
            }
            ForEach(filled) { b in
                point(b)
            }
        }
        .chartXScale(domain: ids)
        .chartYScale(domain: yLo...yHi)
        .chartXAxis {
            AxisMarks(values: labels) { v in
                AxisValueLabel {
                    if let id = v.as(String.self), let b = buckets.first(where: { $0.id == id }) {
                        Text(b.label)
                            .font(.caption2.weight(id == focus ? .semibold : .regular))
                            .foregroundStyle(id == focus ? Color.primary : Color.secondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: ticks) { v in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.15))
                AxisValueLabel {
                    if let d = v.as(Double.self) { Text(NiceTicks.label(d)) }
                }
            }
        }
        .chartYAxisLabel(position: .top, alignment: .trailing) {
            Text("kg")
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(.rect)
                    .onTapGesture { location in
                        guard let frame = proxy.plotFrame else { return }
                        let id = proxy.value(atX: location.x - geo[frame].origin.x, as: String.self)
                        let hit = buckets.first(where: { $0.id == id && $0.mean != nil })?.id
                        let next: String? = hit == selected ? nil : hit
                        withAnimation(.snappy) { selected = next }
                    }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityChartDescriptor(WeightChartDescriptor(buckets: buckets, monthly: monthly, summary: summary))
    }
}

struct WeightChartDescriptor: AXChartDescriptorRepresentable {
    var buckets: [WeightBucket]
    var monthly: Bool
    var summary: String

    func makeChartDescriptor() -> AXChartDescriptor {
        let filled = buckets.filter { $0.mean != nil }
        let lo = filled.compactMap(\.low).min() ?? 0
        let hi = max(filled.compactMap(\.high).max() ?? 1, lo + 0.1)
        let x = AXCategoricalDataAxisDescriptor(title: monthly ? "Monat" : "Woche", categoryOrder: buckets.map(\.spoken))
        let y = AXNumericDataAxisDescriptor(title: "Gewicht", range: lo...hi, gridlinePositions: []) { v in
            "\(WeightFormat.kg(v)) Kilogramm"
        }
        let points = filled.map { b in
            AXDataPoint(x: b.spoken, y: b.mean ?? 0, additionalValues: [], label: nil)
        }
        let series = AXDataSeriesDescriptor(name: monthly ? "Monatsmittel" : "Wochenmittel", isContinuous: true, dataPoints: points)
        return AXChartDescriptor(title: "Gewicht", summary: summary, xAxis: x, yAxis: y, additionalAxes: [], series: [series])
    }
}

// MARK: - Numbers

/// The lower part of draft A: the latest weigh-in with its change, the mean of 30 days and the time to the goal.
struct WeightStatsCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let all = WeightStats.entries(store.state)
        if let last = all.last {
            let today = store.today
            let from = DayKey.adding(-29, to: today)
            let month = all.filter { $0.date >= from && $0.date <= today }
            let mean = month.isEmpty ? nil : month.reduce(0) { $0 + $1.kg } / Double(month.count)
            HStack(alignment: .top, spacing: 0) {
                latest(last, before: all.dropLast().last, today: today)
                Divider().frame(height: 44)
                StatColumn(title: "30 Tage", value: mean.map { "\(WeightFormat.kg($0)) kg" } ?? "–",
                           detail: mean == nil ? "keine Einträge" : "Mittel")
                Divider().frame(height: 44)
                goal(last)
            }
            .card(padding: 14)
        }
    }

    private func latest(_ last: WeightEntry, before: WeightEntry?, today: String) -> StatColumn {
        let title = last.date == today ? "Heute" : last.date == DayKey.adding(-1, to: today) ? "Gestern" : "Am \(DayKey.shortGerman(last.date))"
        let value = "\(WeightFormat.kg(last.kg)) kg"
        guard let before else { return StatColumn(title: title, value: value, detail: "erster Eintrag") }
        let delta = last.kg - before.kg
        if abs(delta) < 0.05 { return StatColumn(title: title, value: value, detail: "wie zuvor") }
        let tint = WeightStats.tint(delta, from: before.kg, target: store.state.profile?.targetWeight)
        return StatColumn(title: title, value: value, detail: "\(WeightFormat.signed(delta)) kg", detailTint: tint)
    }

    @ViewBuilder
    private func goal(_ last: WeightEntry) -> some View {
        if let p = store.state.profile, let target = p.targetWeight {
            let diff = target - last.kg
            let title = "Bis \(WeightFormat.short(target)) kg"
            if abs(diff) < 0.5 {
                StatColumn(title: "Ziel \(WeightFormat.short(target)) kg", value: "erreicht", tint: .onTrack)
            } else if p.weeklyRate > 0 {
                let weeks = Int((abs(diff) / p.weeklyRate).rounded(.up))
                StatColumn(title: title, value: "\(weeks)", detail: weeks == 1 ? "Woche" : "Wochen")
            } else {
                StatColumn(title: title, value: "\(WeightFormat.kg(abs(diff))) kg", detail: diff > 0 ? "zuzunehmen" : "abzunehmen")
            }
        } else {
            Button {
                store.showProfile = true
            } label: {
                StatColumn(title: "Ziel", value: "festlegen", detail: "im Körperprofil", tint: .accentColor)
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Entries

/// The weigh-ins by calendar week, newest first; a tap on a day opens it for changing or deleting.
/// Kalorienziel folgt dem Gewicht: when the weekly mean lags behind the planned pace for weeks, a change of the
/// daily target to take over or put aside. Quiet for three weeks after a change and two weeks after "Nicht jetzt".
struct WeightCalorieCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        if let advice = advice() {
            let base = store.targets(for: store.today).map { $0.kcal - $0.runKcal }
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Kalorienziel", systemImage: "flame.fill", insight: advice.text)
                if let base, !advice.missedTarget {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Tagesziel ohne Lauf")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text("\(NutritionFormat.kcal(base)) → \(NutritionFormat.kcal(base + advice.kcal)) kcal")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Tagesziel ohne Lauf")
                    .accessibilityValue("von \(NutritionFormat.kcal(base)) auf \(NutritionFormat.kcal(base + advice.kcal)) Kilokalorien")
                }
                HStack(spacing: 10) {
                    if !advice.missedTarget {
                        Button("Übernehmen") { store.acceptKcalAdjust(advice.kcal) }
                            .buttonStyle(.borderedProminent)
                    }
                    Button(advice.missedTarget ? "Verstanden" : "Nicht jetzt") { store.dismissKcalHint() }
                        .buttonStyle(.bordered)
                }
                Text(caption())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .card()
            .transition(.opacity)
        }
    }

    /// The rule behind the numbers, with the weekly rate from the body profile.
    private func caption() -> String {
        let rate = store.state.profile?.weeklyRate ?? 0.25
        let perDay = NutritionFormat.kcal(rate * NutritionCalculator.kcalPerKg / 7)
        return "7.700 kcal je Kilogramm: \(WeightFormat.rate(rate)) kg pro Woche sind rund \(perDay) kcal am Tag. "
            + "Eine Änderung gilt ab heute, frühere Tage behalten ihr Ziel; zurücksetzen kannst du sie im Körperprofil."
    }

    private func advice() -> WeightStats.CalorieAdvice? {
        let today = store.today
        if let dismissed = store.state.kcalHintDismissed, (DayKey.distance(from: dismissed, to: today) ?? 99) < 14 { return nil }
        if let last = store.lastKcalAdjustDay, (DayKey.distance(from: last, to: today) ?? 99) < 21 { return nil }
        let all = WeightStats.entries(store.state)
        let weeks = WeightStats.weeks(all, today: today)
        return WeightStats.calorieAdvice(weeks, latest: all.last, profile: store.state.profile, intakeGap: intakeGap())
    }

    /// Mean of logged intake minus target over the last two weeks, from five logged days on.
    private func intakeGap() -> Double? {
        var gaps: [Double] = []
        for back in 1...14 {
            let key = DayKey.adding(-back, to: store.today)
            let day = store.foodDay(key)
            guard !day.entries.isEmpty, let t = store.targets(for: key) else { continue }
            gaps.append(day.totals.kcal - t.kcal)
        }
        guard gaps.count >= 5 else { return nil }
        return gaps.reduce(0, +) / Double(gaps.count)
    }
}

struct WeightEntriesCard: View {
    @Environment(Store.self) private var store
    @State private var showAll = false

    var body: some View {
        let weeks = WeightStats.filledWeeks(WeightStats.entries(store.state))
        if !weeks.isEmpty {
            let shown = showAll ? weeks : Array(weeks.prefix(3))
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Einträge", systemImage: "list.bullet")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shown) { w in
                        if w.id != shown.first?.id {
                            Divider().padding(.vertical, 10)
                        }
                        row(w)
                    }
                }
                if weeks.count > 3 {
                    Button(showAll ? "Weniger anzeigen" : "Alle \(weeks.count) Wochen anzeigen") {
                        withAnimation(.smooth) { showAll.toggle() }
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .card()
        }
    }

    private func row(_ w: WeightBucket) -> some View {
        let span = WeightStats.span(w, today: store.today)
        let mean = WeightFormat.kg(w.mean ?? 0)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(w.label)
                    .font(.subheadline.weight(.semibold))
                Text(span)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text("Ø \(mean) kg")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(w.spoken), \(span)")
            .accessibilityValue("Mittel \(mean) Kilogramm")
            FlowLayout(spacing: 6, lineSpacing: 6) {
                ForEach(Array(w.entries.reversed())) { e in
                    chip(e)
                }
            }
        }
    }

    private func chip(_ e: WeightEntry) -> some View {
        Button {
            store.weightEntry = WeightEntryRequest(date: e.date)
        } label: {
            HStack(spacing: 5) {
                Text("\(DayKey.weekdayShortName(e.date)) \(DayKey.shortGerman(e.date))")
                    .foregroundStyle(.secondary)
                Text(WeightFormat.kg(e.kg))
                    .fontWeight(.semibold)
            }
            .font(.footnote)
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.secondary.opacity(0.12), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(DayKey.longGerman(e.date)), \(WeightFormat.kg(e.kg)) Kilogramm")
        .accessibilityHint("Öffnet den Eintrag zum Ändern oder Löschen")
    }
}

// MARK: - Entry

/// Enter or change the weight of a day: the number first with the keyboard up, the day below it.
struct WeightEntrySheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var request: WeightEntryRequest
    @State private var day = Date()
    @State private var text = ""
    @State private var loaded = false
    @FocusState private var focused: Bool

    private var key: String { DayKey.key(for: day) }

    private var value: Double? {
        let cleaned = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        return Double(cleaned).flatMap { (20...400).contains($0) ? $0 : nil }
    }

    var body: some View {
        let existing = store.day(key).weightValue
        let before = store.state.days.values.filter { $0.date < key && $0.weightValue != nil }.max { $0.date < $1.date }
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        TextField(before?.weightValue.map(WeightFormat.kg) ?? "0,0", text: $text)
                            .keyboardType(.decimalPad)
                            .font(.system(size: 44, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .focused($focused)
                            .accessibilityLabel("Gewicht in Kilogramm")
                        Text("kg")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    DatePicker("Tag", selection: $day, in: ...Date(), displayedComponents: .date)
                } footer: {
                    Text(Self.footer(before: before))
                }
                if let existing {
                    Section {
                        Button("Eintrag löschen", role: .destructive) { delete(existing) }
                    }
                }
            }
            .navigationTitle(existing == nil ? "Gewicht eintragen" : "Gewicht ändern")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") { save() }
                        .disabled(value == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            guard !loaded else { return }
            loaded = true
            day = DayKey.date(request.date) ?? Date()
            text = Format.decimal(store.day(request.date).weight)
            focused = true
        }
        .onChange(of: key) { _, k in text = Format.decimal(store.day(k).weight) }
    }

    static func footer(before: DayEntry?) -> String {
        let tip = "Am besten morgens nach dem Aufstehen wiegen, dann schwankt es am wenigsten."
        guard let before, let w = before.weightValue else { return tip }
        return "Davor \(WeightFormat.kg(w)) kg am \(DayKey.shortGerman(before.date)) \(tip)"
    }

    private func save() {
        guard let value else { return }
        store.setWeight(String(format: "%.1f", value), on: key)
        store.flash("\(WeightFormat.kg(value)) kg eingetragen")
        dismiss()
    }

    private func delete(_ old: Double) {
        let k = key
        let s = store
        s.setWeight("", on: k)
        s.offerUndo("Gewicht vom \(DayKey.shortGerman(k)) gelöscht") {
            s.setWeight(String(format: "%.1f", old), on: k)
        }
        dismiss()
    }
}
