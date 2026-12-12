import SwiftUI
import TagwerkCore

// MARK: - Heute: the expected rating and the levers (until the day is rated)

struct OutlookCard: View {
    @Environment(Store.self) private var store
    @State private var lever: Lever?
    @State private var testing: ExperimentTemplate?

    var body: some View {
        if let o = store.todayOutlook() {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Erwartet für heute")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text("Aus \(o.prognosis.sampleCount) Tagen")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.08), in: .capsule)
                }
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(StatsFormat.decimal(o.prognosis.value))
                        .font(.system(size: 52, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    if let w = o.withLevers {
                        let upTo = Text(StatsFormat.decimal(w)).foregroundStyle(Color.onTrack).fontWeight(.semibold)
                        Text("bis \(upTo) \(leverCount(o))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("noch ohne geprüfte Hebel")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                ExpectationBar(value: o.prognosis.value, upTo: o.withLevers)
                Paragraph(text: PrognosisModel.sentence(o.prognosis))
                if !o.levers.isEmpty || !o.suspicions.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline) {
                            SectionLabel(title: "Hebel heute", systemImage: "slider.horizontal.3")
                            Spacer(minLength: 8)
                            Text("Wirkung auf die Note")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.bottom, 4)
                        ForEach(o.levers) { l in
                            Button { lever = l } label: {
                                LeverRow(title: l.label, effect: l.effect, lo: l.lo, hi: l.hi, confirmed: true,
                                         note: l.lag == 1 ? "wirkt am Folgetag" : "geprüft \(l.tested)")
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(o.suspicions) { s in
                            Button { testing = s.template } label: {
                                LeverRow(title: s.title, effect: s.difference.diff, lo: s.difference.lo, hi: s.difference.hi, confirmed: false,
                                         note: "\(s.difference.nA) gegen \(s.difference.nB) Tage, tippen zum Testen")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .card()
            .sheet(item: $lever) { l in
                LeverDetailSheet(lever: l)
                    .environment(store)
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $testing) { t in
                NewExperimentSheet(preselected: [t], origin: "verdacht")
                    .environment(store)
            }
        } else {
            let n = store.ratedDays.count
            if n > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    CardHeader("Prognose", systemImage: "sparkles", insight: "Ab 20 bewerteten Tagen sagt Tagwerk morgens voraus, wie der Tag wird, und zeigt, was ihn hebt. Bisher sind es \(n).")
                }
                .card()
            }
        }
    }
}

extension OutlookCard {
    /// "mit einem Hebel", "mit 2 Hebeln"
    func leverCount(_ o: TodayOutlook) -> String {
        let n = o.levers.filter { $0.lag == 0 }.count
        return n == 1 ? "mit einem Hebel" : "mit \(n) Hebeln"
    }
}

/// The 0–10 scale with today's expectation; a dashed extension shows what the open levers could add.
struct ExpectationBar: View {
    var value: Double
    var upTo: Double?

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule()
                    .fill(Color.rating(value))
                    .frame(width: max(8, w * value / 10))
                if let up = upTo, up > value {
                    Rectangle()
                        .fill(Color.onTrack.opacity(0.85))
                        .mask {
                            HStack(spacing: 3) {
                                ForEach(0..<max(1, Int((up - value) * w / 10 / 7)), id: \.self) { _ in Rectangle().frame(width: 4) }
                            }
                        }
                        .frame(width: w * (up - value) / 10)
                        .offset(x: w * value / 10)
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// One lever: name and effect, the 95 % interval on an axis around zero. Untested ones are grey and dashed.
struct LeverRow: View {
    var title: String
    var effect: Double
    var lo: Double
    var hi: Double
    var confirmed: Bool
    var note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(StatsFormat.signed(effect) + (confirmed ? "" : " ?"))
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(confirmed ? Color.onTrack : .secondary)
            }
            IntervalAxis(effect: effect, lo: lo, hi: hi, confirmed: confirmed)
            HStack(spacing: 6) {
                Text(confirmed ? "geprüft" : "Verdacht")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(confirmed ? Color.onTrack : .secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background((confirmed ? Color.onTrack : Color.secondary).opacity(0.16), in: .capsule)
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(StatsFormat.signed(lo)) bis \(StatsFormat.signed(hi))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(.vertical, 8)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(confirmed ? "geprüft" : "Verdacht, nicht geprüft")")
        .accessibilityValue("\(StatsFormat.signed(effect)) Punkte, Intervall \(StatsFormat.signed(lo)) bis \(StatsFormat.signed(hi))")
    }
}

/// Zero line, interval bar and point; the axis widens for large effects.
struct IntervalAxis: View {
    var effect: Double
    var lo: Double
    var hi: Double
    var confirmed: Bool

    var body: some View {
        let minX = min(-1, lo - 0.2)
        let maxX = max(2, hi + 0.2)
        GeometryReader { geo in
            let w = geo.size.width
            let x = { (v: Double) in CGFloat((v - minX) / (maxX - minX)) * w }
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.primary.opacity(0.14)).frame(height: 1)
                Rectangle().fill(Color.primary.opacity(0.45)).frame(width: 1.5, height: 14).offset(x: x(0) - 0.75)
                if confirmed {
                    Capsule().fill(Color.onTrack.opacity(0.45)).frame(width: max(4, x(hi) - x(lo)), height: 5).offset(x: x(lo))
                } else {
                    Capsule().strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                        .frame(width: max(4, x(hi) - x(lo)), height: 7).offset(x: x(lo))
                }
                Circle()
                    .fill(confirmed ? Color.onTrack : Color.secondary)
                    .overlay(Circle().strokeBorder(Color(uiColor: .secondarySystemGroupedBackground), lineWidth: 2))
                    .frame(width: 12, height: 12)
                    .offset(x: x(effect) - 6)
            }
            .frame(height: 16)
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

struct LeverDetailSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let lever: Lever
    @State private var draft: PlannerDraft?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(StatsFormat.signed(lever.effect))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.onTrack)
                            .monospacedDigit()
                        Text(lever.lag == 0 ? "auf die Note desselben Tages" : "auf die Note am Folgetag")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    IntervalAxis(effect: lever.effect, lo: lever.lo, hi: lever.hi, confirmed: true)
                    Paragraph(text: "Im Experiment „\(lever.experimentTitle)“ lag die Note an Regeltagen um \(StatsFormat.signed(lever.effect)) über den Kontrolltagen; das 95-%-Intervall reicht von \(StatsFormat.signed(lever.lo)) bis \(StatsFormat.signed(lever.hi)) und liegt ganz über null.")
                    VStack(spacing: 0) {
                        row("Geprüft", lever.tested)
                        Divider()
                        row("Gilt bis", DayKey.longGerman(lever.validUntil))
                        Divider()
                        row("Danach", "wird neu geprüft")
                    }
                    .padding(.horizontal, 14)
                    .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: 18))
                    Button {
                        draft = plannerDraft()
                    } label: {
                        Label("Heute im Planer eintragen", systemImage: "calendar.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .padding(20)
            }
            .navigationTitle(lever.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fertig") { dismiss() } }
            }
            .sheet(item: $draft) { d in
                PlannerEditor(draft: d)
                    .environment(store)
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Text(value).foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .padding(.vertical, 11)
    }

    /// The next full hour today, before 17 o'clock for the run lever.
    private func plannerDraft() -> PlannerDraft {
        var d = PlannerDraft()
        d.kind = .termin
        d.title = lever.label
        let cal = Calendar.current
        let now = Date()
        var hour = cal.component(.hour, from: now) + 1
        if lever.label.contains("17 Uhr") { hour = min(hour, 15) }
        let start = cal.date(bySettingHour: max(6, min(21, hour)), minute: 0, second: 0, of: now) ?? now
        d.date = now
        d.start = start
        d.end = start.addingTimeInterval(45 * 60)
        return d
    }
}

// MARK: - Heute: the day's lots and whether they were kept

struct ExperimentDayCard: View {
    @Environment(Store.self) private var store
    let dayKey: String

    var body: some View {
        let lots = store.lots(on: dayKey)
        if let first = lots.first {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    SectionLabel(title: "Heute im Experiment", systemImage: "flask")
                    Spacer(minLength: 8)
                    if let n = first.experiment.dayNumber(dayKey) {
                        Text("Tag \(n) von \(first.experiment.length)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                ForEach(Array(lots.enumerated()), id: \.offset) { _, lot in
                    lotRow(lot.experiment, lot.factor, rule: lot.rule)
                }
            }
            .card()
        }
    }

    private func lotRow(_ e: Experiment, _ f: ExperimentFactor, rule: Bool) -> some View {
        let kept = ExperimentEvaluation.kept(f, day: dayKey, data: store.experimentData(dayKey))
        let manual = f.check == "manual"
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                Text(rule ? "R" : "K")
                    .font(.subheadline.weight(.heavy))
                    .frame(width: 34, height: 34)
                    .foregroundStyle(rule ? Color.white : Color.secondary)
                    .background {
                        if rule {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor)
                        } else {
                            RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.secondary, lineWidth: 1.5)
                        }
                    }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.label).font(.subheadline.weight(.semibold))
                    Text("\(rule ? "Regeltag" : "Kontrolltag") · \(rule ? f.rule : f.control)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            if dayKey <= store.today {
                HStack(spacing: 8) {
                    if manual || kept == nil {
                        Text("Eingehalten?")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Button {
                            store.setKept(e, factor: f.key, day: dayKey, value: kept == true && f.kept[dayKey] == true ? nil : true)
                        } label: {
                            Label("Ja", systemImage: kept == true ? "checkmark.circle.fill" : "checkmark.circle")
                        }
                        .buttonStyle(.bordered)
                        .tint(kept == true ? Color.onTrack : .secondary)
                        Button {
                            store.setKept(e, factor: f.key, day: dayKey, value: kept == false && f.kept[dayKey] == false ? nil : false)
                        } label: {
                            Label("Nein", systemImage: kept == false ? "xmark.circle.fill" : "xmark.circle")
                        }
                        .buttonStyle(.bordered)
                        .tint(kept == false ? Color.offTrack : .secondary)
                    } else {
                        Label(kept == true ? "Eingehalten, aus \(checkSource(f)) gelesen" : "Nicht eingehalten, aus \(checkSource(f)) gelesen",
                              systemImage: kept == true ? "checkmark.circle.fill" : "xmark.circle")
                            .font(.footnote)
                            .foregroundStyle(kept == true ? Color.onTrack : .secondary)
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private func checkSource(_ f: ExperimentFactor) -> String {
        if f.check.hasPrefix("protein") { return "der Ernährung" }
        return "dem Häkchen"
    }
}
