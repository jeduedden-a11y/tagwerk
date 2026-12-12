import SwiftUI
import TagwerkCore

struct FitnessView: View {
    @Environment(Store.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Binding var showSettings: Bool

    var body: some View {
        @Bindable var store = store
        let wide = sizeClass == .regular
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if wide {
                        FitnessOverview()
                            .padding(.bottom, 4)
                    }
                    switch store.fitnessPage {
                    case .ernaehrung: NutritionPage()
                    case .gym: GymPage()
                    case .laufen: RunsPage()
                    case .gewicht: WeightPage()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
                .readableColumn()
                .animation(.smooth, value: store.fitnessPage)
            }
            .scrollDismissesKeyboard(.interactively)
            // Screenshot runs only: -TWScroll unten starts the page at its end.
            .defaultScrollAnchor(UserDefaults.standard.string(forKey: "TWScroll") == "unten" ? .bottom : nil)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Fitness")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // On the iPad the tiles of the overview switch the page; the segmented control stays on the iPhone.
                if !wide {
                    ToolbarItem(placement: .principal) {
                        Picker("Bereich", selection: $store.fitnessPage) {
                            ForEach(FitnessPage.allCases) { p in Text(p.title).tag(p) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 340)
                    }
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
    }
}

/// iPad in regular width: Ernährung, Laufen and Gewicht side by side, each with its main number (design C).
/// A tile shows its whole page below, in place of the iPhone's segmented control.
struct FitnessOverview: View {
    @Environment(Store.self) private var store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let today = store.today
        HStack(alignment: .top, spacing: 12) {
            tile(.ernaehrung, systemImage: "fork.knife", tint: Color.food, value: nutritionValue(today), detail: nutritionDetail(today))
            tile(.gym, systemImage: "dumbbell.fill", tint: Color.gym, value: gymValue(today), detail: gymDetail())
            tile(.laufen, systemImage: "figure.run", tint: Color.run, value: runValue(today), detail: runDetail())
            tile(.gewicht, systemImage: "scalemass.fill", tint: Color.weightTint, value: weightValue(), detail: weightDetail())
        }
    }

    private func tile(_ page: FitnessPage, systemImage: String, tint: Color, value: String, detail: String) -> some View {
        let selected = store.fitnessPage == page
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return Button {
            withAnimation(.smooth) { store.fitnessPage = page }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Label(page.title, systemImage: systemImage)
                    .font(.headline)
                    .foregroundStyle(selected ? tint : Color.primary)
                Text(value)
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(.regularMaterial)
                    if selected { shape.fill(tint.opacity(0.14)) }
                }
            }
            .overlay {
                shape.strokeBorder(selected ? tint.opacity(0.6) : Color.primary.opacity(scheme == .dark ? 0.10 : 0.05),
                                   lineWidth: selected ? 1.5 : 0.5)
            }
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityHint("Zeigt darunter die ganze Seite \(page.title).")
    }

    // MARK: Numbers

    /// "14 Sätze"
    private func gymValue(_ today: String) -> String {
        let sets = store.state.workouts.filter { $0.date >= DayKey.weekStart(today) && $0.date <= today }.reduce(0) { $0 + $1.workingSets }
        return sets == 1 ? "1 Satz" : "\(sets) Sätze"
    }

    private func gymDetail() -> String {
        guard let lead = store.nextLead.flatMap(store.exercise) else { return "diese Woche" }
        return "diese Woche, nächste Leitübung \(lead.name)"
    }

    /// "1.276 / 3.157 kcal"
    private func nutritionValue(_ today: String) -> String {
        let eaten = NutritionFormat.kcal(store.foodDay(today).totals.kcal)
        guard let t = store.targets(for: today) else { return "\(eaten) kcal" }
        return "\(eaten) / \(NutritionFormat.kcal(t.kcal)) kcal"
    }

    private func nutritionDetail(_ today: String) -> String {
        if store.state.profile == nil { return "Mit dem Körperprofil gibt es Tagesziele." }
        if store.foodDay(today).entries.isEmpty { return "Heute noch nichts eingetragen." }
        guard let protein = store.checks(for: today).first(where: { $0.kind == .protein }) else { return "Heute" }
        return "Protein \(NutritionFormat.grams(protein.value)) von \(Int(protein.target.rounded())) g"
    }

    private func weekKm(_ today: String) -> Double {
        RunSummary.km(store.state.runs.filter(\.isValid), from: DayKey.weekStart(today), to: today)
    }

    /// "5,02 km"
    private func runValue(_ today: String) -> String {
        "\(RunFormat.km(weekKm(today))) km"
    }

    private func runDetail() -> String {
        let goal = store.state.settings.runWeeklyGoalKm
        return goal > 0 ? "diese Woche, Ziel \(Int(goal)) km" : "diese Woche"
    }

    /// "71,6 kg"
    private func weightValue() -> String {
        guard let latest = WeightStats.entries(store.state).last else { return "–" }
        return "\(WeightFormat.kg(latest.kg)) kg"
    }

    private func weightDetail() -> String {
        guard let latest = WeightStats.entries(store.state).last else { return "Noch kein Gewicht eingetragen." }
        guard let target = store.state.profile?.targetWeight else { return "zuletzt am \(Format.dayTitle(latest.date))" }
        let left = abs(target - latest.kg)
        if left < 0.05 { return "Ziel \(WeightFormat.kg(target)) kg erreicht" }
        return "Ziel \(WeightFormat.kg(target)) kg, noch \(WeightFormat.kg(left)) kg"
    }
}
