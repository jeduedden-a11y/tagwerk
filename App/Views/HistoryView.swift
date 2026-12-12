import Charts
import SwiftUI
import TagwerkCore

/// Verlauf as its own tab (regular width).
struct HistoryView: View {
    @Binding var showSettings: Bool

    var body: some View {
        NavigationStack {
            HistoryContent(showSettings: $showSettings)
        }
    }
}

/// The page itself; in compact width it is pushed onto Heute. First the Bilanz of the habits,
/// then the days themselves: rating and weight over a chosen span.
struct HistoryContent: View {
    @Environment(Store.self) private var store
    @Binding var showSettings: Bool
    @State private var window = 30

    var body: some View {
        @Bindable var store = store
        Group {
            if store.historyPage == .labor {
                LaborPage()
            } else {
                bilanz
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(store.historyPage.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Bereich", selection: $store.historyPage.animation(.smooth)) {
                    ForEach(HistoryPage.allCases) { p in Text(p.title).tag(p) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showSettings = true
                } label: {
                    Label("Einstellungen", systemImage: "gearshape")
                }
            }
        }
    }

    private var bilanz: some View {
        ScrollView {
            VStack(spacing: 14) {
                BalanceSection()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Tage im Verlauf")
                        .font(.title3.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Picker("Zeitraum", selection: $window.animation(.smooth)) {
                        Text("7 Tage").tag(7)
                        Text("30 Tage").tag(30)
                        Text("90 Tage").tag(90)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.top, 10)
                .padding(.horizontal, 4)
                RatingChartCard(window: window)
                WeightChartCard(window: window)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
            .readableColumn()
        }
    }
}

private struct RatingPoint: Identifiable {
    var key: String
    var date: Date
    var rating: Double
    var id: String { key }
}

struct RatingChartCard: View {
    @Environment(Store.self) private var store
    var window: Int

    var body: some View {
        let first = DayKey.adding(-(window - 1), to: store.today)
        let points: [RatingPoint] = store.ratedDays
            .filter { $0.date >= first }
            .compactMap { d in
                guard let r = d.ratingValue, let date = DayKey.date(d.date) else { return nil }
                return RatingPoint(key: d.date, date: date, rating: r)
            }
        let avg = points.isEmpty ? nil : points.map(\.rating).reduce(0, +) / Double(points.count)
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Bewertung", systemImage: "chart.bar.fill", insight: insight(points, average: avg)) {
                if let avg {
                    Text(Format.rating(avg))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.rating(avg).opacity(0.22), in: .capsule)
                        .contentTransition(.numericText(value: avg))
                        .accessibilityLabel("Schnitt \(Format.rating(avg))")
                }
            }
            if !points.isEmpty {
                Chart {
                    ForEach(points) { p in
                        BarMark(x: .value("Tag", p.date, unit: .day), y: .value("Bewertung", p.rating))
                            .foregroundStyle(Color.rating(p.rating))
                            .cornerRadius(3)
                            .accessibilityLabel(Format.dayTitle(p.key))
                            .accessibilityValue(Format.rating(p.rating))
                    }
                    if let avg {
                        RuleMark(y: .value("Schnitt", avg))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .foregroundStyle(.secondary)
                    }
                }
                .chartYScale(domain: 0...10)
                .chartYAxis {
                    AxisMarks(values: [0, 2.5, 5, 7.5, 10]) { v in
                        AxisGridLine()
                        AxisValueLabel {
                            if let d = v.as(Double.self) { Text(Format.rating(d)) }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks(preset: .aligned, values: .stride(by: .day, count: window <= 7 ? 1 : (window <= 30 ? 7 : 21))) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.day().month(.defaultDigits).locale(germanLocale))
                    }
                }
                .frame(height: 190)
            }
            Text("Farben wie im Rating-Diagramm deiner Übersicht: rot bis grün bis 8,75, darüber blau, ab 9,5 lila.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .card()
    }

    /// "23 bewertete Tage, im Schnitt 7,4; die letzte Woche liegt mit 7,9 darüber."
    private func insight(_ points: [RatingPoint], average: Double?) -> String {
        guard let average else { return "Noch keine Bewertungen in diesem Zeitraum." }
        let days = points.count == 1 ? "1 bewerteter Tag" : "\(points.count) bewertete Tage"
        let base = "\(days), im Schnitt \(Format.rating(average))"
        guard window > 7 else { return base + "." }
        let weekStart = DayKey.adding(-6, to: store.today)
        let recent = points.filter { $0.key >= weekStart }.map(\.rating)
        guard !recent.isEmpty else { return base + "." }
        let r = recent.reduce(0, +) / Double(recent.count)
        let diff = r - average
        let position: String
        if abs(diff) < 0.25 {
            position = "liegt mit \(Format.rating(r)) im Schnitt"
        } else if diff > 0 {
            position = "liegt mit \(Format.rating(r)) darüber"
        } else {
            position = "liegt mit \(Format.rating(r)) darunter"
        }
        return base + "; die letzte Woche \(position)."
    }
}

private struct WeightPoint: Identifiable {
    var date: Date
    var kg: Double
    var id: Date { date }
}

struct WeightChartCard: View {
    @Environment(Store.self) private var store
    var window: Int

    var body: some View {
        let first = DayKey.adding(-(window - 1), to: store.today)
        let points: [WeightPoint] = store.state.days.values
            .filter { $0.date >= first }
            .compactMap { d in
                guard let w = d.weightValue, let date = DayKey.date(d.date) else { return nil }
                return WeightPoint(date: date, kg: w)
            }
            .sorted { $0.date < $1.date }
        if points.count >= 2 {
            let lo = (points.map(\.kg).min() ?? 70) - 1
            let hi = (points.map(\.kg).max() ?? 80) + 1
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Gewicht", systemImage: "scalemass.fill", insight: insight(points))
                Chart(points) { p in
                    LineMark(x: .value("Tag", p.date, unit: .day), y: .value("kg", p.kg))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Tag", p.date, unit: .day), y: .value("kg", p.kg))
                        .symbolSize(24)
                }
                .chartYScale(domain: lo...hi)
                .chartXAxis {
                    AxisMarks(preset: .aligned, values: .stride(by: .day, count: window <= 7 ? 1 : (window <= 30 ? 7 : 21))) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.day().month(.defaultDigits).locale(germanLocale))
                    }
                }
                .frame(height: 150)
            }
            .card()
        }
    }

    /// "−0,8 kg seit Mo, 9. November, jetzt 77,6 kg."
    private func insight(_ points: [WeightPoint]) -> String {
        guard let a = points.first, let b = points.last else { return "" }
        let since = Format.dayTitle(DayKey.key(for: a.date))
        let now = Self.kg(b.kg)
        let delta = b.kg - a.kg
        // The same weight as then, not "unchanged": the line may have gone up and down in between.
        if abs(delta) < 0.05 { return "\(now) kg, so viel wie am \(since)." }
        return "\(delta > 0 ? "+" : "−")\(Self.kg(abs(delta))) kg seit \(since), jetzt \(now) kg."
    }

    private static func kg(_ v: Double) -> String { Format.decimal(String(format: "%.1f", v)) }
}
