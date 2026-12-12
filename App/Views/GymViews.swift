import Charts
import SwiftUI
import TagwerkCore

extension Color {
    /// The Gym habit's green.
    static let gym = Color(hex: "#2CC742")
}

// MARK: - Page

struct GymPage: View {
    @Environment(Store.self) private var store
    @State private var editing: Workout?

    var body: some View {
        let todays = store.workouts(on: store.today)
        VStack(spacing: 14) {
            TodayGymCard(workouts: todays, onEdit: { editing = $0 }, onNew: { editing = starter() })
            BodyMapCard()
            WeeklySetsCard()
            LeadCurvesCard()
            WorkoutHistoryCard(onEdit: { editing = $0 })
        }
        .sheet(item: $editing) { w in
            WorkoutEditor(workout: w, isNew: !store.state.workouts.contains { $0.id == w.id })
                .environment(store)
        }
        .task {
            // Screenshot runs only: -TWSheet training opens a new training, -TWSheet uebungen also the exercise list.
            let sheet = UserDefaults.standard.string(forKey: "TWSheet") ?? ""
            guard sheet == "training" || sheet == "uebungen" else { return }
            try? await Task.sleep(for: .milliseconds(500))
            editing = starter()
        }
    }

    /// A new training with the lead lift already in it, its last values as the ghost to beat.
    private func starter() -> Workout {
        var w = store.newWorkout(on: store.today)
        if let lead = w.lead, let ex = store.exercise(lead) {
            w.exercises = [WorkoutEditor.prefilled(ex, store: store, day: w.date)]
        }
        return w
    }
}

struct TodayGymCard: View {
    @Environment(Store.self) private var store
    let workouts: [Workout]
    var onEdit: (Workout) -> Void
    var onNew: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let lead = store.nextLead.flatMap(store.exercise)
            CardHeader("Training", systemImage: "dumbbell.fill",
                       insight: workouts.isEmpty
                           ? (lead.map { "Nächste Leitübung: \($0.name). Ihr schwerster Satz zeichnet die Kraftkurve." } ?? "Erfasse Übungen mit Maschine, Gewicht und Sätzen.")
                           : nil)
            ForEach(workouts) { w in
                Button { onEdit(w) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(summary(w)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text(w.exercises.map(\.name).joined(separator: ", ")).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            Button(action: onNew) {
                Label(workouts.isEmpty ? "Training erfassen" : "Weiteres Training", systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.gym)
            .controlSize(.large)
        }
        .card()
    }

    private func summary(_ w: Workout) -> String {
        var parts = ["\(w.workingSets) Sätze", "\(StrengthFormat.kg(w.volume)) kg bewegt"]
        if let l = w.leadSet { parts.insert("\(l.exercise.name) \(StrengthFormat.set(l.set))", at: 0) }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Body map

/// Training load as a lightness ramp of the Gym green: more sets are lighter on dark surfaces and darker
/// on light ones, so the order reads the same in both appearances. Untrained muscles stay neutral grey.
enum MuscleHeat {
    static let cap = 20.0

    private static func stops(dark: Bool) -> [(Double, (Double, Double, Double))] {
        dark ? [(0, (0.11, 0.40, 0.18)), (0.5, (0.17, 0.78, 0.26)), (1, (0.68, 0.97, 0.74))]
             : [(0, (0.72, 0.90, 0.76)), (0.5, (0.17, 0.72, 0.25)), (1, (0.04, 0.38, 0.12))]
    }

    static func color(_ sets: Double, dark: Bool) -> Color {
        guard sets > 0 else { return Color.primary.opacity(dark ? 0.13 : 0.09) }
        let t = min(sets, cap) / cap
        let s = stops(dark: dark)
        let i = t <= 0.5 ? 0 : 1
        let (t0, a) = s[i]
        let (t1, b) = s[i + 1]
        let f = (t - t0) / (t1 - t0)
        return Color(red: a.0 + (b.0 - a.0) * f, green: a.1 + (b.1 - a.1) * f, blue: a.2 + (b.2 - a.2) * f)
    }

    static func ramp(dark: Bool) -> LinearGradient {
        LinearGradient(colors: [0.5, 5, 10, 15, 20].map { color($0, dark: dark) }, startPoint: .leading, endPoint: .trailing)
    }
}

/// Front and back of an anatomical figure; every muscle group is filled by its working sets in the last
/// seven days. Tapping a group selects it on both sides and shows its numbers.
struct BodyMapCard: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected: Muscle?
    @State private var revealed = false

    var body: some View {
        let sets = store.weeklyMuscleSets
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Beanspruchte Muskeln", systemImage: "figure.strengthtraining.traditional",
                       insight: insight(sets))
            HStack(alignment: .top, spacing: 6) {
                AnatomyFigure(front: true, sets: sets, selected: $selected, revealed: revealed)
                AnatomyFigure(front: false, sets: sets, selected: $selected, revealed: revealed)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 340)
            HeatLegend()
            if let m = selected {
                MuscleDetail(muscle: m, sets: sets[m] ?? 0)
                    .transition(.opacity)
            }
        }
        .card()
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        .onAppear {
            // The one moment of motion: the muscles take their colour once, from the feet up.
            if reduceMotion { revealed = true } else { withAnimation { revealed = true } }
        }
    }

    private func insight(_ sets: [Muscle: Double]) -> String {
        let trained = sets.filter { $0.value > 0 }
        if trained.isEmpty { return "Diese Woche noch kein Training erfasst. Tippe auf einen Muskel für Details." }
        let low = Muscle.allCases.filter { (sets[$0] ?? 0) > 0 && (sets[$0] ?? 0) < Muscle.weeklyRange.lowerBound }
        let most = trained.values.max() ?? 0
        let tops = Muscle.allCases.filter { (sets[$0] ?? 0) == most }
        var text = "Am meisten: \(tops.prefix(3).map(\.label).joined(separator: ", ")) mit \(tops.count > 1 ? "je " : "")\(StrengthFormat.kg(most)) Sätzen."
        if low.count == trained.count {
            text += " Alle trainierten Gruppen liegen noch unter dem Richtwert von 10 Sätzen pro Woche."
        } else {
            let rest = low.filter { !tops.contains($0) }
            if !rest.isEmpty { text += " Unter dem Richtwert von 10: \(rest.prefix(3).map(\.label).joined(separator: ", "))." }
        }
        return text
    }
}

struct AnatomyFigure: View {
    let front: Bool
    let sets: [Muscle: Double]
    @Binding var selected: Muscle?
    var revealed: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let parts = front ? BodyArt.frontPaths : BodyArt.backPaths
        let dark = scheme == .dark
        VStack(spacing: 6) {
            ZStack {
                ArtShape(art: BodyArt.silhouettePath)
                    .fill(LinearGradient(colors: [Color.primary.opacity(dark ? 0.11 : 0.09), Color.primary.opacity(dark ? 0.05 : 0.04)],
                                         startPoint: .top, endPoint: .bottom))
                    .onTapGesture { selected = nil }
                    .accessibilityHidden(true)
                ForEach(Array(parts.enumerated()), id: \.offset) { i, part in
                    muscle(part.muscle, path: part.path, index: i, count: parts.count, dark: dark)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(front ? "Körper von vorne" : "Körper von hinten")
            Text(front ? "Vorne" : "Hinten").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func muscle(_ m: Muscle, path: Path, index: Int, count: Int, dark: Bool) -> some View {
        let value = sets[m] ?? 0
        let isSelected = selected == m
        let shape = ArtShape(art: path)
        let tint = MuscleHeat.color(revealed ? value : 0, dark: dark)
        // Feet first: the list runs head to toe, so the delay counts down.
        let delay = Double(count - index) * 0.035
        return shape
            .fill(tint.gradient)
            .opacity(selected == nil || isSelected ? 1 : 0.4)
            .overlay {
                if isSelected { shape.stroke(Color.primary, lineWidth: 1.5) }
            }
            .shadow(color: isSelected && !reduceTransparency ? MuscleHeat.color(max(value, 10), dark: dark).opacity(0.75) : .clear, radius: 8)
            .contentShape(shape)
            .onTapGesture { selected = isSelected ? nil : m }
            .animation(reduceMotion ? nil : .smooth(duration: 0.6).delay(delay), value: revealed)
            .accessibilityElement()
            .accessibilityLabel(m.label)
            .accessibilityValue("\(StrengthFormat.kg(value)) Sätze in sieben Tagen, Richtwert 10 bis 20")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { selected = isSelected ? nil : m }
    }
}

/// The colour scale under the figure: the numbers say what the shades mean.
struct HeatLegend: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Capsule()
                .fill(MuscleHeat.ramp(dark: scheme == .dark))
                .frame(height: 8)
                .overlay {
                    GeometryReader { geo in
                        Rectangle().fill(Color.primary.opacity(0.55)).frame(width: 1.5, height: 14)
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                }
            HStack {
                Text("1 Satz")
                Spacer()
                Text("10 · Richtwert")
                Spacer()
                Text("20+")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Farbskala")
        .accessibilityValue("Je mehr Sätze in sieben Tagen, desto kräftiger das Grün; grau heißt nicht trainiert.")
    }
}

struct MuscleDetail: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var scheme
    let muscle: Muscle
    let sets: Double

    var body: some View {
        let last = StrengthStats.lastTrained(store.state.workouts, muscle: muscle)
        let recovered = StrengthStats.isRecovered(store.state.workouts, muscle: muscle, today: store.today)
        let lastText = last.map { l -> String in
            let d = DayKey.distance(from: l, to: store.today) ?? 0
            return d == 0 ? "heute" : d == 1 ? "gestern" : "vor \(d) Tagen"
        } ?? "noch nie erfasst"
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: last == nil ? "circle.dashed" : recovered ? "checkmark.circle.fill" : "hourglass.circle.fill")
                .font(.title2)
                .foregroundStyle(last == nil ? Color.secondary : recovered ? Color.onTrack : Color.offTrack)
                .symbolEffect(.bounce, value: muscle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(muscle.label).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    Text("\(StrengthFormat.kg(sets)) von 10–20 Sätzen").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                }
                GeometryReader { geo in
                    let w = geo.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule().fill(MuscleHeat.ramp(dark: scheme == .dark))
                            .frame(width: w)
                            .mask(alignment: .leading) { Capsule().frame(width: max(6, w * min(sets, 20) / 20)) }
                        Rectangle().fill(Color.primary.opacity(0.5)).frame(width: 1.5).offset(x: w / 2)
                    }
                }
                .frame(height: 6)
                Text(last == nil ? "Noch nie erfasst" : "Zuletzt \(lastText) · \(recovered ? "erholt" : "noch in der Erholung")")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// A path drawn in the 200 × 440 grid of `BodyArt`, scaled to fit and centred.
struct ArtShape: Shape {
    let art: Path

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width / BodyArt.size.width, rect.height / BodyArt.size.height)
        let dx = rect.minX + (rect.width - BodyArt.size.width * s) / 2
        let dy = rect.minY + (rect.height - BodyArt.size.height * s) / 2
        return art.applying(CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: dx, ty: dy))
    }
}

extension BodyArt {
    static let silhouettePath = BodyArt.parse(BodyArt.silhouette)
    static let frontPaths: [(muscle: Muscle, path: Path)] = BodyArt.front.map { (muscle: $0.muscle, path: BodyArt.merged($0.paths)) }
    static let backPaths: [(muscle: Muscle, path: Path)] = BodyArt.back.map { (muscle: $0.muscle, path: BodyArt.merged($0.paths)) }

    static func merged(_ ds: [String]) -> Path {
        var p = Path()
        for d in ds { p.addPath(parse(d)) }
        return p
    }

    /// The subset of SVG path data the generator writes: absolute M, L, C and Z.
    static func parse(_ d: String) -> Path {
        var p = Path()
        let tokens = d.split(whereSeparator: { $0 == " " || $0 == "," }).map(String.init)
        var i = 0
        var command = "M"
        func point() -> CGPoint? {
            guard i + 1 < tokens.count, let x = Double(tokens[i]), let y = Double(tokens[i + 1]) else { return nil }
            i += 2
            return CGPoint(x: x, y: y)
        }
        while i < tokens.count {
            let t = tokens[i]
            if let c = t.first, c.isLetter {
                command = t
                i += 1
                if command == "Z" { p.closeSubpath() }
                continue
            }
            switch command {
            case "M":
                guard let a = point() else { return p }
                p.move(to: a)
                command = "L"
            case "L":
                guard let a = point() else { return p }
                p.addLine(to: a)
            case "C":
                guard let c1 = point(), let c2 = point(), let e = point() else { return p }
                p.addCurve(to: e, control1: c1, control2: c2)
            default:
                i += 1
            }
        }
        return p
    }
}

// MARK: - Weekly sets

struct WeeklySetsCard: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let sets = store.weeklyMuscleSets
        let rows: [Muscle] = Muscle.allCases.filter { (sets[$0] ?? 0) > 0 }.sorted { (sets[$0] ?? 0) > (sets[$1] ?? 0) }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                CardHeader("Sätze pro Muskel", systemImage: "chart.bar.xaxis", insight: "Arbeitssätze der letzten sieben Tage, Nebenmuskeln zählen halb. Der Streifen markiert den Richtwert von 10 bis 20.")
                ForEach(rows) { m in
                    let n = sets[m] ?? 0
                    HStack(spacing: 10) {
                        Text(m.label).font(.subheadline).frame(width: 128, alignment: .leading).lineLimit(1)
                        GeometryReader { geo in
                            let w = geo.size.width
                            let scale = { (v: Double) in CGFloat(min(v, 25) / 25) * w }
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Rectangle().fill(Color.gym.opacity(0.18)).frame(width: scale(20) - scale(10)).offset(x: scale(10))
                                Capsule().fill(MuscleHeat.color(n, dark: scheme == .dark).gradient).frame(width: max(4, scale(n)))
                            }
                        }
                        .frame(height: 10)
                        Text(StrengthFormat.kg(n)).font(.subheadline.weight(.semibold)).monospacedDigit().frame(width: 34, alignment: .trailing)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(m.label)
                    .accessibilityValue("\(StrengthFormat.kg(n)) Sätze, Richtwert 10 bis 20")
                }
            }
            .card()
        }
    }
}

// MARK: - Strength curves

struct LeadCurvesCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let curves = store.leadCurves().filter { !$0.points.isEmpty }
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Kraftkurve", systemImage: "chart.line.uptrend.xyaxis",
                       insight: curves.isEmpty
                           ? "Sobald eine Leitübung erfasst ist, zeigt die Kurve ihr geschätztes Maximalgewicht (e1RM) über die Zeit."
                           : "Geschätztes Maximalgewicht der Leitübungen aus dem schwersten Satz (Epley).")
            if !curves.isEmpty {
                Chart {
                    ForEach(curves) { c in
                        ForEach(Array(c.points.enumerated()), id: \.offset) { _, p in
                            if let d = DayKey.date(p.date) {
                                LineMark(x: .value("Datum", d), y: .value("e1RM", p.e1rm))
                                    .foregroundStyle(by: .value("Übung", c.exercise.name))
                                    .interpolationMethod(.monotone)
                                PointMark(x: .value("Datum", d), y: .value("e1RM", p.e1rm))
                                    .foregroundStyle(by: .value("Übung", c.exercise.name))
                                    .symbolSize(24)
                            }
                        }
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxisLabel("kg")
                .frame(height: 180)
                .accessibilityLabel("Kraftkurve der Leitübungen")
                ForEach(curves) { c in
                    HStack {
                        Text(c.exercise.name).font(.subheadline)
                        Spacer(minLength: 8)
                        if let last = c.points.last {
                            Text("\(StatsFormat.decimal(last.e1rm)) kg").font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                        if let t = c.trend {
                            Text("\(StatsFormat.signed(t)) %/Woche")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(t <= -1 ? Color.offTrack : t >= 0.5 ? Color.onTrack : .secondary)
                                .monospacedDigit()
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .card()
    }
}

// MARK: - History

struct WorkoutHistoryCard: View {
    @Environment(Store.self) private var store
    var onEdit: (Workout) -> Void
    @State private var showAll = false

    private func line(_ w: Workout) -> String {
        var text = "\(w.workingSets) Sätze"
        if let l = w.leadSet { text += " · \(l.exercise.name) \(StrengthFormat.set(l.set))" }
        return text
    }

    var body: some View {
        let list = store.sortedWorkouts.filter { $0.date < store.today }
        if !list.isEmpty {
            let shown = showAll ? list : Array(list.prefix(5))
            VStack(alignment: .leading, spacing: 10) {
                CardHeader("Frühere Trainings", systemImage: "clock.arrow.circlepath")
                ForEach(shown) { w in
                    Button { onEdit(w) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Format.dayTitle(w.date)).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text(line(w))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if w.id != shown.last?.id { Divider() }
                }
                if list.count > 5 {
                    Button(showAll ? "Weniger anzeigen" : "Alle \(list.count) anzeigen") { withAnimation(.smooth) { showAll.toggle() } }
                        .font(.subheadline.weight(.semibold))
                }
            }
            .card()
        }
    }
}

// MARK: - Editor

struct WorkoutEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var workout: Workout
    let isNew: Bool
    @State private var picking = false
    @State private var confirmDelete = false

    /// An exercise with the sets of last time, so only the difference needs typing.
    static func prefilled(_ ex: Exercise, store: Store, day: String) -> WorkoutExercise {
        if let prev = StrengthStats.previous(store.state.workouts, exerciseId: ex.id, before: day) {
            return WorkoutExercise(exercise: ex, machine: prev.exercise.machine, setting: prev.exercise.setting, sets: prev.exercise.sets)
        }
        return WorkoutExercise(exercise: ex, sets: [WorkoutSet(kg: 0, reps: ex.repRange.lowerBound)])
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Tag", selection: Binding(get: { DayKey.date(workout.date) ?? Date() }, set: { workout.date = DayKey.key(for: $0) }),
                               in: ...Date(), displayedComponents: .date)
                    Stepper(workout.minutes.map { "Dauer \($0) Minuten" } ?? "Dauer offen", value: Binding(get: { workout.minutes ?? 0 }, set: { workout.minutes = $0 == 0 ? nil : $0 }), in: 0...240, step: 5)
                    if let lead = workout.lead.flatMap(store.exercise) {
                        Label("Leitübung: \(lead.name). Ihr schwerster Satz zählt für die Kraftkurve.", systemImage: "star.fill")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if !workout.exercises.contains(where: { $0.exerciseId == lead.id }) {
                            Button("Leitübung hinzufügen") {
                                workout.exercises.insert(WorkoutEditor.prefilled(lead, store: store, day: workout.date), at: 0)
                            }
                        }
                    }
                }
                ForEach($workout.exercises) { $ex in
                    ExerciseSection(exercise: $ex, day: workout.date, isLead: ex.exerciseId == workout.lead) {
                        workout.exercises.removeAll { $0.id == ex.id }
                    }
                }
                Section {
                    Button {
                        picking = true
                    } label: {
                        Label("Übung hinzufügen", systemImage: "plus.circle.fill")
                    }
                    TextField("Notiz zum Training", text: Binding(get: { workout.notes ?? "" }, set: { workout.notes = $0.isEmpty ? nil : $0 }), axis: .vertical)
                }
                if !isNew {
                    Section {
                        Button("Training löschen", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "Training" : Format.dayTitle(workout.date))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        store.saveWorkout(workout)
                        dismiss()
                    }
                    .disabled(workout.exercises.allSatisfy { $0.workingSets.isEmpty })
                }
            }
            .task {
                // Screenshot runs only: -TWSheet uebungen.
                guard isNew, UserDefaults.standard.string(forKey: "TWSheet") == "uebungen" else { return }
                try? await Task.sleep(for: .milliseconds(700))
                picking = true
            }
            .sheet(isPresented: $picking) {
                ExercisePicker { ex in
                    workout.exercises.append(WorkoutEditor.prefilled(ex, store: store, day: workout.date))
                }
                .environment(store)
            }
            .confirmationDialog("Training löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) {
                    store.deleteWorkout(workout)
                    dismiss()
                }
            } message: {
                Text("Die Notiz im Vault kommt in den Papierkorb.")
            }
        }
    }
}

struct ExerciseSection: View {
    @Environment(Store.self) private var store
    @Binding var exercise: WorkoutExercise
    let day: String
    let isLead: Bool
    var onRemove: () -> Void

    var body: some View {
        let lib = store.exercise(exercise.exerciseId)
        let prev = StrengthStats.previous(store.state.workouts, exerciseId: exercise.exerciseId, before: day)
        Section {
            TextField("Maschine, z. B. Gym80", text: Binding(get: { exercise.machine ?? "" }, set: { exercise.machine = $0.isEmpty ? nil : $0 }))
            TextField("Einstellung, z. B. Sitz 4", text: Binding(get: { exercise.setting ?? "" }, set: { exercise.setting = $0.isEmpty ? nil : $0 }))
            if let prev {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Letztes Mal (\(Format.dayTitle(prev.date))): \(prev.exercise.workingSets.map(StrengthFormat.set).joined(separator: ", "))")
                    if let lib, let s = StrengthStats.suggestion(last: prev.exercise, exercise: lib) {
                        Text(s.text)
                    }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
            ForEach(exercise.sets.indices, id: \.self) { i in
                // A guarded binding: a row that is being deleted must not read past the end.
                SetRow(index: i, set: Binding(get: { i < exercise.sets.count ? exercise.sets[i] : WorkoutSet(kg: 0, reps: 0) },
                                              set: { if i < exercise.sets.count { exercise.sets[i] = $0 } }),
                       warmupCount: exercise.sets.prefix(i).filter(\.warmup).count)
            }
            .onDelete { exercise.sets.remove(atOffsets: $0) }
            HStack {
                Button {
                    let last = exercise.sets.last ?? WorkoutSet(kg: 0, reps: lib?.repRange.lowerBound ?? 8)
                    exercise.sets.append(WorkoutSet(kg: last.kg, reps: last.reps))
                } label: {
                    Label("Satz", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                Spacer()
                Button(role: .destructive, action: onRemove) {
                    Label("Übung entfernen", systemImage: "trash")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("\(exercise.name) entfernen")
            }
        } header: {
            HStack(spacing: 6) {
                Text(exercise.name)
                if isLead { Image(systemName: "star.fill").foregroundStyle(.yellow).accessibilityLabel("Leitübung") }
                Spacer()
                Text(exercise.equipment.label).textCase(nil)
            }
        } footer: {
            Text(([exercise.primary.map(\.label).joined(separator: ", ")] + (exercise.secondary.isEmpty ? [] : ["daneben " + exercise.secondary.map(\.label).joined(separator: ", ")])).joined(separator: "; "))
        }
    }
}

struct SetRow: View {
    let index: Int
    @Binding var set: WorkoutSet
    let warmupCount: Int

    var body: some View {
        HStack(spacing: 10) {
            Text(set.warmup ? "A" : "\(index + 1 - warmupCount)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(set.warmup ? .secondary : .primary)
                .frame(width: 22)
                .accessibilityLabel(set.warmup ? "Aufwärmsatz" : "Satz \(index + 1 - warmupCount)")
            TextField("kg", value: $set.kg, format: .number.precision(.fractionLength(0...2)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 64)
                .accessibilityLabel("Gewicht in Kilogramm")
            Text("kg ×").foregroundStyle(.secondary)
            TextField("Wdh.", value: $set.reps, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 40)
                .accessibilityLabel("Wiederholungen")
            Spacer(minLength: 4)
            Toggle("Aufwärmen", isOn: $set.warmup)
                .toggleStyle(.button)
                .labelStyle(.titleOnly)
                .font(.caption)
                .controlSize(.small)
        }
        .monospacedDigit()
    }
}

struct ExercisePicker: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onPick: (Exercise) -> Void
    @State private var query = ""
    @State private var creating = false

    var body: some View {
        let list = ExerciseLibrary.search(query, custom: store.state.customExercises)
        NavigationStack {
            List {
                Section {
                    Button { creating = true } label: { Label("Eigene Übung oder Maschine", systemImage: "plus") }
                }
                ForEach(groups(list)) { g in
                    Section(g.id) {
                        ForEach(g.items) { e in
                            Button {
                                onPick(e)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.name).foregroundStyle(.primary)
                                    Text("\(e.equipment.label) · \(e.primary.map(\.label).joined(separator: ", "))").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Übung, Gerät oder Muskel")
            .navigationTitle("Übung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } } }
            .sheet(isPresented: $creating) {
                CustomExerciseSheet { e in
                    onPick(e)
                    dismiss()
                }
                .environment(store)
            }
        }
    }

    struct ExerciseGroup: Identifiable {
        var id: String
        var items: [Exercise]
    }

    /// Grouped by the first primary muscle, in the order of the body map.
    private func groups(_ list: [Exercise]) -> [ExerciseGroup] {
        var out: [ExerciseGroup] = []
        let custom = list.filter { $0.id.hasPrefix("eigene-") }
        if !custom.isEmpty { out.append(ExerciseGroup(id: "Eigene", items: custom)) }
        for m in Muscle.allCases {
            let items = list.filter { !$0.id.hasPrefix("eigene-") && $0.primary.first == m }
            if !items.isEmpty { out.append(ExerciseGroup(id: m.label, items: items)) }
        }
        return out
    }
}

struct CustomExerciseSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onCreate: (Exercise) -> Void
    @State private var name = ""
    @State private var equipment: Equipment = .maschine
    @State private var primary: Set<Muscle> = []
    @State private var secondary: Set<Muscle> = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, z. B. Brustpresse sitzend", text: $name)
                    Picker("Gerät", selection: $equipment) {
                        ForEach(Equipment.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                Section("Hauptmuskeln") {
                    ForEach(Muscle.allCases) { m in
                        Toggle(m.label, isOn: Binding(get: { primary.contains(m) }, set: { on in
                            if on { primary.insert(m); secondary.remove(m) } else { primary.remove(m) }
                        }))
                    }
                }
                Section("Daneben beansprucht") {
                    ForEach(Muscle.allCases.filter { !primary.contains($0) }) { m in
                        Toggle(m.label, isOn: Binding(get: { secondary.contains(m) }, set: { on in
                            if on { secondary.insert(m) } else { secondary.remove(m) }
                        }))
                    }
                }
            }
            .navigationTitle("Eigene Übung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Anlegen") {
                        let e = store.addCustomExercise(name: name.trimmingCharacters(in: .whitespaces), equipment: equipment,
                                                        primary: Muscle.allCases.filter { primary.contains($0) },
                                                        secondary: Muscle.allCases.filter { secondary.contains($0) })
                        onCreate(e)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || primary.isEmpty)
                }
            }
        }
    }
}

// MARK: - Regulator and measured use (Fitness › Gewicht)

struct RegulatorCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        if let advice = store.regulatorAdvice() {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Wochenregler", systemImage: "dial.medium", insight: advice.text)
                if advice.kcal != 0 || advice.proteinPerKg != nil {
                    HStack(spacing: 10) {
                        Button("Übernehmen") { withAnimation(.smooth) { store.answerRegulator(advice, accept: true) } }
                            .buttonStyle(.borderedProminent)
                        Button("Nicht jetzt") { withAnimation(.smooth) { store.answerRegulator(advice, accept: false) } }
                            .buttonStyle(.bordered)
                    }
                } else {
                    Button("Verstanden") { withAnimation(.smooth) { store.answerRegulator(advice, accept: false) } }
                        .buttonStyle(.bordered)
                }
                Text("Kommt sonntags. Grundlage sind der geglättete Gewichtstrend der letzten drei Wochen und die Kraftkurve der Leitübungen; nichts ändert sich ohne dein Tippen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .card()
            .transition(.opacity)
        }
    }
}

struct MeasuredExpenditureCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        if let m = store.measuredExpenditure() {
            let formula = store.targets(for: store.today).map { $0.tdee }
            VStack(alignment: .leading, spacing: 10) {
                CardHeader("Realer Umsatz", systemImage: "flame", insight: sentence(m, formula: formula))
                HStack(alignment: .firstTextBaseline) {
                    Text("\(NutritionFormat.kcal(m.kcal)) kcal").font(.title2.weight(.bold)).monospacedDigit()
                    Text("pro Tag").font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    if let formula {
                        Text("Formel \(NutritionFormat.kcal(formula))").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                .accessibilityElement(children: .combine)
                Text("Aus \(m.loggedDays) erfassten Tagen der letzten \(m.windowDays) und dem Gewichtstrend. Lückenhaft erfasste Tage machen den Wert zu niedrig.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .card()
        }
    }

    private func sentence(_ m: MeasuredExpenditure, formula: Double?) -> String {
        let rate = "\(StatsFormat.signed(m.weeklyRate)) kg pro Woche bei \(NutritionFormat.kcal(m.intake)) kcal im Schnitt."
        guard let f = formula else { return rate }
        let diff = m.kcal - f
        if abs(diff) < 100 { return "\(rate) Formel und Messung liegen nah beieinander." }
        return "\(rate) Dein Körper verbraucht etwa \(NutritionFormat.kcal(abs(diff))) kcal \(diff > 0 ? "mehr" : "weniger") als die Formel annimmt."
    }
}

// MARK: - Settings

struct GymSettingsSection: View {
    @Environment(Store.self) private var store
    @Binding var settings: AppSettings

    var body: some View {
        Section {
            NavigationLink {
                LeadListEditor(leads: $settings.gymLeads)
                    .environment(store)
            } label: {
                LabeledContent("Leitübungen", value: settings.gymLeads.compactMap { store.exercise($0)?.name }.joined(separator: ", "))
            }
        } header: {
            Text("Gym")
        } footer: {
            Text("Die Leitübungen wechseln sich ab, eine pro Training. Ihr schwerster Satz zeichnet die Kraftkurve, die sonntags in den Wochenregler eingeht.")
        }
    }
}

struct LeadListEditor: View {
    @Environment(Store.self) private var store
    @Binding var leads: [String]

    var body: some View {
        List {
            Section {
                ForEach(leads, id: \.self) { id in
                    Text(store.exercise(id)?.name ?? id)
                }
                .onDelete { leads.remove(atOffsets: $0) }
                .onMove { leads.move(fromOffsets: $0, toOffset: $1) }
            } footer: {
                Text("Wischen zum Entfernen, halten und ziehen zum Sortieren.")
            }
            Section("Hinzufügen") {
                ForEach(store.allExercises.filter { !leads.contains($0.id) }) { e in
                    Button {
                        leads.append(e.id)
                    } label: {
                        HStack {
                            Text(e.name).foregroundStyle(.primary)
                            Spacer()
                            if e.compound { Text("Grundübung").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Leitübungen")
        .toolbar { EditButton() }
    }
}
