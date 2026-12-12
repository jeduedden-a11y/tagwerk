import SwiftUI
import TagwerkCore

/// Verlauf › Labor: running experiments, the register of confirmed levers, suspicions from the own data, what did not hold.
struct LaborPage: View {
    @Environment(Store.self) private var store
    @State private var newExperiment: NewExperimentRequest?

    var body: some View {
        let today = store.today
        let experiments = store.sortedExperiments
        let active = experiments.filter { [.planned, .running, .waiting].contains($0.phase(today: today)) }
        let done = experiments.filter { $0.phase(today: today) == .done }
        let register = store.leverRegister
        ScrollView {
            VStack(spacing: 14) {
                ForEach(active) { e in
                    NavigationLink(value: e.id) {
                        RunningExperimentCard(experiment: e)
                    }
                    .buttonStyle(PressableStyle())
                }
                Button {
                    newExperiment = NewExperimentRequest(templates: [], origin: "vorlage")
                } label: {
                    Label(active.isEmpty ? "Experiment anlegen" : "Weiteres Experiment anlegen", systemImage: "plus.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                RegisterCard(active: register.active, expired: register.expired)
                SuspicionsCard(onTest: { t in newExperiment = NewExperimentRequest(templates: [t], origin: "verdacht") })
                if !done.isEmpty {
                    FinishedExperimentsCard(experiments: done)
                }
                if !register.refuted.isEmpty {
                    RefutedCard(items: register.refuted)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 28)
            .readableColumn()
        }
        .navigationDestination(for: String.self) { id in
            if let e = store.state.experiments.first(where: { $0.id == id }) {
                ExperimentDetailView(experimentId: e.id)
            }
        }
        .sheet(item: $newExperiment) { r in
            NewExperimentSheet(preselected: r.templates, origin: r.origin)
                .environment(store)
        }
    }
}

struct NewExperimentRequest: Identifiable {
    var id = UUID()
    var templates: [ExperimentTemplate]
    var origin: String
}

/// The plan of a running experiment as a grid of lots, one row per factor.
struct RunningExperimentCard: View {
    @Environment(Store.self) private var store
    let experiment: Experiment

    var body: some View {
        let e = experiment
        let today = store.today
        let phase = e.phase(today: today)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(e.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(status(e, phase: phase, today: today))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            LotGrid(experiment: e, today: today)
            Paragraph(text: explanation(e, phase: phase))
        }
        .card()
        .contentShape(.rect)
    }

    private func status(_ e: Experiment, phase: Experiment.Phase, today: String) -> String {
        switch phase {
        case .planned: return "ab \(DayKey.shortGerman(e.start))"
        case .running: return "Tag \(e.dayNumber(today) ?? 1) von \(e.length)"
        case .waiting: return "Auswertung folgt"
        case .done: return "ausgewertet"
        case .cancelled: return "abgebrochen"
        }
    }

    private func explanation(_ e: Experiment, phase: Experiment.Phase) -> String {
        let perSide = max(2, e.length / 2)
        let mde = ExperimentEvaluation.detectableEffect(sd: store.ratingSpread, perSide: perSide)
        let result = phase == .waiting
            ? "Es fehlen noch Noten bis \(DayKey.shortGerman(e.lastOutcomeDay)); danach erscheint das Ergebnis."
            : "Das Ergebnis kommt nach dem \(DayKey.shortGerman(e.lastOutcomeDay)). Bis dahin zeigt Tagwerk keine Zwischenstände, damit sie deine Bewertung nicht beeinflussen."
        return "\(result) Bei deiner Schwankung erkennt dieser Plan Wirkungen ab etwa \(StatsFormat.decimal(mde)) Punkten sicher."
    }
}

struct LotGrid: View {
    let experiment: Experiment
    let today: String

    var body: some View {
        let days = experiment.days
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(experiment.factors.enumerated()), id: \.offset) { i, f in
                HStack(spacing: 6) {
                    Text(f.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: 84, alignment: .leading)
                    HStack(spacing: 3) {
                        ForEach(days, id: \.self) { d in
                            cell(rule: f.isRuleDay(d), color: LotGrid.tint(i), past: d < today, isToday: d == today)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(f.label)
                .accessibilityValue("\(f.ruleDays.count) Regeltage, \(days.count - f.ruleDays.count) Kontrolltage")
            }
            HStack(spacing: 14) {
                legend(filled: true, color: LotGrid.tint(0), text: "Regel")
                legend(filled: false, color: .secondary, text: "Kontrolle")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }

    static func tint(_ i: Int) -> Color { i == 0 ? Color.accentColor : i == 1 ? Color.food : Color.trend }

    private func cell(rule: Bool, color: Color, past: Bool, isToday: Bool) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(rule ? color : Color.clear)
            .overlay {
                if !rule { RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Color.secondary, lineWidth: 1.2) }
            }
            .overlay {
                if isToday { RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.primary, lineWidth: 2).padding(-2) }
            }
            .opacity(past ? 0.45 : 1)
            .frame(maxWidth: 16)
            .frame(height: 14)
    }

    private func legend(filled: Bool, color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(filled ? color : .clear)
                .overlay { if !filled { RoundedRectangle(cornerRadius: 2).strokeBorder(color, lineWidth: 1) } }
                .frame(width: 10, height: 10)
            Text(text)
        }
    }
}

struct RegisterCard: View {
    let active: [Lever]
    let expired: [Lever]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader("Hebel-Register", systemImage: "chart.bar.doc.horizontal",
                       insight: active.isEmpty ? "Noch leer. Hier steht ein Hebel erst, wenn ein Experiment ihn bestätigt hat." : "Bestätigte Wirkungen, jede gilt zwölf Wochen und wird dann neu geprüft.") {
                if !active.isEmpty {
                    Text("\(active.count) geprüft").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            ForEach(active) { l in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.label).font(.subheadline.weight(.semibold))
                        Text("gilt bis \(DayKey.shortGerman(l.validUntil)) · \(l.lag == 0 ? "selber Tag" : "Folgetag")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(StatsFormat.signed(l.effect)).font(.headline).foregroundStyle(Color.onTrack).monospacedDigit()
                        Text("\(StatsFormat.signed(l.lo)) bis \(StatsFormat.signed(l.hi))").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .accessibilityElement(children: .combine)
                if l.id != active.last?.id { Divider() }
            }
            if !expired.isEmpty {
                Text("Abgelaufen und neu zu prüfen: \(expired.map(\.label).joined(separator: ", "))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }
}

struct SuspicionsCard: View {
    @Environment(Store.self) private var store
    var onTest: (ExperimentTemplate) -> Void

    var body: some View {
        let list = store.suspicions()
        VStack(alignment: .leading, spacing: 10) {
            CardHeader("Verdacht aus deinen Daten", systemImage: "magnifyingglass",
                       insight: list.isEmpty
                           ? "Noch nichts, das sich deutlich abhebt. Je mehr Tage bewertet sind, desto eher zeigt sich etwas."
                           : "Unterschiede, deren 95-%-Intervall null nicht enthält. Bei so vielen Vergleichen ist manches Zufall; deshalb lässt es sich testen.")
            ForEach(list) { s in
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(s.title).font(.subheadline.weight(.semibold))
                        Text(s.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if let t = s.template {
                        Button("Testen") { onTest(t) }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.borderless)
                    }
                }
                if s.id != list.last?.id { Divider() }
            }
        }
        .card()
    }
}

struct FinishedExperimentsCard: View {
    let experiments: [Experiment]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader("Abgeschlossen", systemImage: "checkmark.seal")
            ForEach(experiments) { e in
                NavigationLink(value: e.id) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).multilineTextAlignment(.leading)
                            Text("\(DayKey.shortGerman(e.start))–\(DayKey.shortGerman(e.end)) · \(verdicts(e))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if e.id != experiments.last?.id { Divider() }
            }
        }
        .card()
    }

    private func verdicts(_ e: Experiment) -> String {
        e.results.map { r in
            let label = e.factors.first { $0.key == r.key }?.label ?? r.key
            return "\(label): \(ExperimentVerdict(rawValue: r.verdict)?.title ?? r.verdict)"
        }.joined(separator: ", ")
    }
}

struct RefutedCard: View {
    let items: [(Experiment, FactorResult)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader("Irrtümer über mich", systemImage: "xmark.seal", insight: "Vermutungen, die der Münzwurf nicht bestätigt hat.")
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                let (e, r) = item
                let f = e.factors.first { $0.key == r.key }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("„\(f?.hypothesis ?? r.key)“").font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        Label(ExperimentVerdict(rawValue: r.verdict)?.title ?? r.verdict, systemImage: "xmark")
                            .labelStyle(.titleAndIcon)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.offTrack)
                    }
                    Text("\(StatsFormat.signed(r.diff)) (\(StatsFormat.signed(r.lo)) bis \(StatsFormat.signed(r.hi))), \(DayKey.shortGerman(e.start))–\(DayKey.shortGerman(e.end))")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}

// MARK: - Detail

struct ExperimentDetailView: View {
    @Environment(Store.self) private var store
    let experimentId: String
    @State private var confirmCancel = false

    var body: some View {
        if let e = store.state.experiments.first(where: { $0.id == experimentId }) {
            let phase = e.phase(today: store.today)
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(DayKey.longGerman(e.start)) bis \(DayKey.longGerman(e.end))")
                            .font(.subheadline).foregroundStyle(.secondary)
                        LotGrid(experiment: e, today: store.today)
                    }
                    .card()
                    if phase == .done {
                        ResultCard(experiment: e)
                    }
                    ForEach(e.factors) { f in
                        FactorCard(experiment: e, factor: f)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        CardHeader("Entscheidungsregel", systemImage: "scale.3d",
                                   insight: "Vorab festgelegt: Gewertet wird nach Los, auch an Tagen, an denen die Regel nicht eingehalten wurde. Intervall über null: bestätigt, als Hebel für zwölf Wochen. Unter null: widerlegt. Enthält null und Unterschied ab +0,5: um 14 Tage verlängern. Sonst: kein Hinweis.")
                    }
                    .card()
                    if phase == .planned || phase == .running {
                        Button(role: .destructive) { confirmCancel = true } label: {
                            Label("Experiment abbrechen", systemImage: "stop.circle").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .confirmationDialog("Experiment abbrechen?", isPresented: $confirmCancel, titleVisibility: .visible) {
                            Button("Abbrechen", role: .destructive) { store.cancelExperiment(e) }
                            Button("Weiterlaufen lassen", role: .cancel) {}
                        } message: {
                            Text("Es wird nicht ausgewertet. Die Notiz bleibt im Vault.")
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
                .readableColumn()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(e.title)
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("Experiment nicht gefunden", systemImage: "flask")
        }
    }
}

struct ResultCard: View {
    @Environment(Store.self) private var store
    let experiment: Experiment

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Ergebnis", systemImage: "checkmark.seal")
            ForEach(experiment.results, id: \.key) { r in
                let f = experiment.factors.first { $0.key == r.key }
                let verdict = ExperimentVerdict(rawValue: r.verdict)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(f?.label ?? r.key).font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        Text(verdict?.title ?? r.verdict)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(verdict == .bestaetigt ? Color.onTrack : verdict == .widerlegt ? Color.offTrack : .secondary)
                    }
                    IntervalAxis(effect: r.diff, lo: r.lo, hi: r.hi, confirmed: verdict == .bestaetigt)
                    Text("\(StatsFormat.signed(r.diff)) im Mittel, 95-%-Intervall \(StatsFormat.signed(r.lo)) bis \(StatsFormat.signed(r.hi)); \(r.nRule) Regel- gegen \(r.nControl) Kontrolltage.")
                        .font(.caption).foregroundStyle(.secondary)
                    if verdict == .unklar {
                        Button {
                            store.extendExperiment(experiment)
                        } label: {
                            Label("Um 14 Tage verlängern", systemImage: "calendar.badge.plus")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}

/// One factor: what is asked, and every day so far with its lot and whether it was kept.
struct FactorCard: View {
    @Environment(Store.self) private var store
    let experiment: Experiment
    let factor: ExperimentFactor

    var body: some View {
        let f = factor
        let shown = experiment.days.filter { $0 <= store.today }
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(f.label, systemImage: "flask", insight: f.hypothesis)
            VStack(alignment: .leading, spacing: 4) {
                Text("Regeltag: \(f.rule)")
                Text("Kontrolltag: \(f.control)")
                Text("Gemessen: \(f.outcomeLabel)")
                Text("Geprüft: \(checkText(f))")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            if !shown.isEmpty {
                Divider()
                ForEach(shown.reversed(), id: \.self) { d in
                    let rule = f.isRuleDay(d)
                    let kept = ExperimentEvaluation.kept(f, day: d, data: store.experimentData(d))
                    HStack {
                        Text("\(DayKey.weekdayShortName(d)) \(DayKey.shortGerman(d))")
                            .font(.subheadline)
                            .monospacedDigit()
                            .frame(width: 74, alignment: .leading)
                        Text(rule ? "Regel" : "Kontrolle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Menu {
                            Button { store.setKept(experiment, factor: f.key, day: d, value: true) } label: { Label("Eingehalten", systemImage: "checkmark.circle") }
                            Button { store.setKept(experiment, factor: f.key, day: d, value: false) } label: { Label("Nicht eingehalten", systemImage: "xmark.circle") }
                            Button { store.setKept(experiment, factor: f.key, day: d, value: nil) } label: { Label("Offen", systemImage: "circle.dashed") }
                        } label: {
                            Label(kept == nil ? "offen" : kept == true ? "eingehalten" : "nicht eingehalten",
                                  systemImage: kept == nil ? "circle.dashed" : kept == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .font(.subheadline)
                                .foregroundStyle(kept == true ? Color.onTrack : kept == false ? Color.offTrack : .secondary)
                        }
                    }
                }
            }
        }
        .card()
    }

    private func checkText(_ f: ExperimentFactor) -> String {
        if f.check.hasPrefix("habit:") {
            let key = String(f.check.dropFirst(6))
            return "über das Häkchen \(store.habits.first { $0.key == key }?.label ?? key)"
        }
        if f.check.hasPrefix("protein:") {
            let p = f.check.split(separator: ":").compactMap { Double($0) }
            if p.count == 2 { return "aus der Ernährung (Regel ab \(Int(p[0])) g, Kontrolle bis \(Int(p[1])) g)" }
        }
        return "von Hand, auf Heute"
    }
}

// MARK: - New experiment

struct NewExperimentSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let preselected: [ExperimentTemplate]
    let origin: String
    @State private var chosen: [String] = []
    @State private var length = 14
    @State private var start = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()

    private var templates: [ExperimentTemplate] {
        var list = preselected
        for t in ExperimentTemplate.builtIn(habits: store.habits) where !list.contains(where: { $0.id == t.id }) { list.append(t) }
        return list
    }

    var body: some View {
        let picked = templates.filter { chosen.contains($0.id) }
        NavigationStack {
            Form {
                Section {
                    ForEach(templates) { t in
                        Button {
                            toggle(t.id)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: chosen.contains(t.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(chosen.contains(t.id) ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(t.factor.label).font(.body.weight(.semibold)).foregroundStyle(.primary)
                                    Text(t.factor.hypothesis).font(.footnote).foregroundStyle(.secondary)
                                    Text("\(t.factor.outcomeLabel) · \(t.summary)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!chosen.contains(t.id) && chosen.count >= 2)
                    }
                } header: {
                    Text("Was soll getestet werden?")
                } footer: {
                    Text("Bis zu zwei gleichzeitig. Jede Vermutung bekommt ihr eigenes Los; so nutzt jede alle Tage.")
                }
                Section {
                    Picker("Dauer", selection: $length) {
                        Text("14 Tage").tag(14)
                        Text("21 Tage").tag(21)
                        Text("28 Tage").tag(28)
                    }
                    .pickerStyle(.segmented)
                    DatePicker("Beginn", selection: $start, in: Date()..., displayedComponents: .date)
                } header: {
                    Text("Plan")
                } footer: {
                    let mde = ExperimentEvaluation.detectableEffect(sd: store.ratingSpread, perSide: length / 2)
                    Text("Bei deiner Schwankung (±\(StatsFormat.decimal(store.ratingSpread))) erkennt ein Plan über \(length) Tage Wirkungen ab etwa \(StatsFormat.decimal(mde)) Punkten sicher. Jeden Morgen kommt eine Mitteilung mit dem Los des Tages.")
                }
                if !picked.isEmpty {
                    Section("Regeln") {
                        ForEach(picked) { t in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t.factor.label).font(.subheadline.weight(.semibold))
                                Text("Regeltag: \(t.factor.rule)").font(.footnote)
                                Text("Kontrolltag: \(t.factor.control)").font(.footnote)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Neues Experiment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Anlegen") {
                        store.createExperiment(picked, start: DayKey.key(for: start), length: length, origin: origin)
                        dismiss()
                    }
                    .disabled(picked.isEmpty)
                }
            }
            .onAppear {
                if chosen.isEmpty { chosen = preselected.map(\.id) }
            }
        }
    }

    private func toggle(_ id: String) {
        if let i = chosen.firstIndex(of: id) {
            chosen.remove(at: i)
        } else if chosen.count < 2 {
            chosen.append(id)
        }
    }
}
