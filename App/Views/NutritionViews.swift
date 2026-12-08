import SwiftUI
import TagwerkCore

extension Color {
    static let food = Color(hex: "#EF9F27")
    /// The app's colour language: green when the target is met, orange when there is too much (not red: nothing failed).
    static let nutritionOK = Color.onTrack
    static let nutritionHigh = Color.offTrack

    static func nutrition(_ status: NutritionCheck.Status?) -> Color {
        switch status {
        case .ok: return .nutritionOK
        case .high: return .nutritionHigh
        case .low: return .food
        case nil: return .secondary
        }
    }
}

// MARK: - Page

/// Ernährung: the last seven days as rings like the week strip of the Bilanz; a tap on a ring shows that day in the
/// card below, where adding sits too. Tolerances and the run surcharge are behind the info button.
struct NutritionPage: View {
    @Environment(Store.self) private var store

    var body: some View {
        let key = store.selectedDay
        if store.state.profile == nil { ProfilePromptCard() }
        NutritionWeekCard()
        NutritionSummaryCard(dayKey: key)
        MealsCard(dayKey: key)
        if store.state.profile != nil {
            Button {
                store.showProfile = true
            } label: {
                Label("Körperprofil und Ziele", systemImage: "person.crop.circle")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        FoodSourcesNote()
    }
}

struct FoodSourcesNote: View {
    var body: some View {
        Text("Nährwerte von Open Food Facts (ODbL) für Produkte mit Barcode und aus dem Bundeslebensmittelschlüssel 4.0 (Max Rubner-Institut, CC BY 4.0) für alles andere. Es sind Durchschnittswerte; 10 bis 20 Prozent Abweichung sind bei Lebensmitteln normal.")
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }
}

struct ProfilePromptCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Ziele berechnen", systemImage: "person.crop.circle.badge.plus")
            Text("Mit Größe, Gewicht, Körperfett und Zielgewicht rechnet Tagwerk deinen Bedarf an Kalorien, Protein, Fett und Kohlenhydraten. Ernährung wird dann abgehakt, sobald du im Ziel bist.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button("Körperprofil anlegen") { store.showProfile = true }
                .buttonStyle(.borderedProminent)
                .tint(Color.food)
        }
        .card()
    }
}

// MARK: - Week

/// Seven days as small rings: the ring is the day's calories against its target, the tick means the day was in the
/// target. The arrows page back by weeks; a tap on a ring chooses the day shown below.
struct NutritionWeekCard: View {
    @Environment(Store.self) private var store
    @State private var weeksBack = 0
    @State private var showInfo = false

    struct Day: Identifiable {
        let key: String
        /// Calories against the target; nil without entries or target.
        let fraction: Double?
        /// The food habit of the day; nil when nothing is known.
        let met: Bool?
        var id: String { key }
    }

    var body: some View {
        let today = store.today
        let end = DayKey.adding(-7 * weeksBack, to: today)
        let days = (0..<7).reversed().map { day(DayKey.adding(-$0, to: end)) }
        VStack(alignment: .leading, spacing: 14) {
            CardHeader("Ernährung", systemImage: "fork.knife", insight: Self.insight(days, today: today)) {
                Button {
                    showInfo = true
                } label: {
                    Image(systemName: "info.circle")
                }
                .font(.title3)
                .buttonStyle(.borderless)
                .accessibilityLabel("Ziele und Spielraum")
                .popover(isPresented: $showInfo) {
                    NutritionTargetsInfo(dayKey: store.selectedDay)
                        .presentationCompactAdaptation(.popover)
                }
            }
            HStack(spacing: 2) {
                arrow("chevron.left", "Vorige Woche") { page(weeksBack + 1) }
                ForEach(days) { d in
                    dayButton(d, today: today)
                }
                arrow("chevron.right", "Nächste Woche") { page(weeksBack - 1) }
                    .disabled(weeksBack == 0)
            }
            .sensoryFeedback(.selection, trigger: store.selectedDay)
        }
        .card()
        .onAppear {
            weeksBack = max(0, DayKey.distance(from: store.selectedDay, to: today) ?? 0) / 7
        }
    }

    private func day(_ key: String) -> Day {
        let food = store.foodDay(key)
        let has = !food.entries.isEmpty
        let target = has ? store.targets(for: key)?.kcal : nil
        var fraction = target.map { $0 > 0 ? food.totals.kcal / $0 : 0 }
        var met = store.day(key).habits["food"]
        if met == nil, has, target != nil { met = NutritionEvaluation.met(store.checks(for: key)) }
        if fraction == nil, met == true { fraction = 1 }
        return Day(key: key, fraction: fraction, met: met)
    }

    private func page(_ to: Int) {
        let target = max(0, to)
        withAnimation(.smooth) {
            weeksBack = target
            store.selectedDay = DayKey.adding(-7 * target, to: store.today)
        }
    }

    private func arrow(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .frame(width: 22, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    private func dayButton(_ d: Day, today: String) -> some View {
        let selected = d.key == store.selectedDay
        let isToday = d.key == today
        return Button {
            withAnimation(.smooth) { store.selectedDay = d.key }
        } label: {
            VStack(spacing: 5) {
                Text(DayKey.weekdayShortName(d.key))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                FoodDayRing(fraction: d.fraction, met: d.met, missed: d.met == false && d.key < today)
                    .frame(width: 34, height: 34)
                Text(verbatim: "\(Int(d.key.suffix(2)) ?? 0)")
                    .font(.caption.weight(isToday ? .bold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(isToday ? Color.primary : Color.secondary)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(selected ? Color.food.opacity(0.16) : Color.clear, in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(DayKey.longGerman(d.key))
        .accessibilityValue(Self.spoken(d))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    static func spoken(_ d: Day) -> String {
        var parts: [String] = []
        if let f = d.fraction { parts.append("\(Int((f * 100).rounded())) Prozent der Kalorien") }
        switch d.met {
        case true?: parts.append("im Ziel")
        case false?: parts.append("nicht im Ziel")
        case nil: if d.fraction == nil { parts.append("nichts eingetragen") }
        }
        return parts.joined(separator: ", ")
    }

    /// "Seit Mittwoch 5 von 6 Tagen im Ziel, nur am Donnerstag nicht."
    static func insight(_ days: [Day], today: String) -> String {
        let current = days.last?.key == today
        let past = days.filter { $0.key < today }
        guard let first = past.first, let last = past.last, past.contains(where: { $0.met != nil }) else {
            return current ? "Die Ringe füllen sich, sobald du einträgst; ein Haken heißt, der Tag war im Ziel."
                           : "In dieser Woche ist nichts eingetragen."
        }
        let met = past.filter { $0.met == true }
        let missed = past.filter { $0.met != true }
        let span = current ? "Seit \(DayKey.weekdayName(first.key))"
                           : "Vom \(RunSummary.dayMonth(first.key)) bis \(RunSummary.dayMonth(last.key))"
        if missed.isEmpty { return "\(span) jeden Tag im Ziel." }
        if met.isEmpty { return "\(span) an keinem Tag im Ziel." }
        let tail = missed.count == 1 ? ", nur am \(DayKey.weekdayName(missed[0].key)) nicht." : "."
        return "\(span) \(met.count) von \(past.count) Tagen im Ziel\(tail)"
    }
}

/// A day of the week strip: calories as a ring, a tick when the day was in the target.
struct FoodDayRing: View {
    var fraction: Double?
    var met: Bool?
    /// A past day that was not in the target: the ring stays paler.
    var missed: Bool

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.16), lineWidth: 5)
            Circle()
                .trim(from: 0, to: min(1, fraction ?? 0))
                .stroke(Color.food.opacity(missed ? 0.5 : 1), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if met == true {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(Color.onTrack)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.smooth, value: fraction)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: met)
        .accessibilityHidden(true)
    }
}

/// What the rings and the tick mean, and the corridor of the chosen day.
struct NutritionTargetsInfo: View {
    @Environment(Store.self) private var store
    var dayKey: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Ziele und Spielraum")
                .font(.headline)
            Text("Der Ring zeigt die Kalorien des Tages gegen sein Ziel. Den Haken gibt es, wenn alle Vorgaben im Spielraum liegen; ein Lauf erhöht das Ziel am selben Tag.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let t = store.targets(for: dayKey), let p = store.state.profile {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Self.lines(t, p), id: \.self) { line in
                        Text(line)
                            .font(.subheadline)
                            .monospacedDigit()
                    }
                }
            } else {
                Text("Ohne Körperprofil und Gewicht gibt es keine Ziele.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(18)
        .frame(width: 320)
    }

    static func lines(_ t: NutritionTargets, _ p: BodyProfile) -> [String] {
        let tol = p.tolerance / 100
        var parts = ["Kalorien \(NutritionFormat.kcal(t.kcal * (1 - tol)))–\(NutritionFormat.kcal(t.kcal * (1 + tol))) (Ziel \(NutritionFormat.kcal(t.kcal)), ±\(Int(p.tolerance)) %)"]
        if p.checkProtein { parts.append("Protein ab \(Int((t.protein * (1 - tol)).rounded())) g") }
        if p.checkFat { parts.append("Fett \(Int((t.fat * (1 - tol)).rounded()))–\(Int((t.fat * (1 + tol)).rounded())) g") }
        if p.checkCarbs { parts.append("Kohlenhydrate \(Int((t.carbs * (1 - tol)).rounded()))–\(Int((t.carbs * (1 + tol)).rounded())) g") }
        if p.checkFiber { parts.append("Ballaststoffe ab \(Int((t.fiber * (1 - tol)).rounded())) g") }
        if t.runKcal > 1 { parts.append("inklusive \(NutritionFormat.kcal(t.runKcal)) kcal für den Lauf") }
        if abs(t.adjustKcal) > 0.5 {
            parts.append("inklusive \(t.adjustKcal > 0 ? "+" : "−")\(NutritionFormat.kcal(abs(t.adjustKcal))) kcal Anpassung an deinen Gewichtsverlauf")
        }
        return parts
    }
}

// MARK: - Day

/// The chosen day: ring and bars, one sentence on what the tick still needs, and adding.
struct NutritionSummaryCard: View {
    @Environment(Store.self) private var store
    var dayKey: String

    var body: some View {
        let day = store.foodDay(dayKey)
        let totals = day.totals
        let targets = store.targets(for: dayKey)
        let checks = store.checks(for: dayKey)
        let has = !day.entries.isEmpty
        let met = has && NutritionEvaluation.met(checks)
        let manual = store.day(dayKey).manualHabits.contains("food")
        let profile = store.state.profile
        let past = dayKey < store.today
        let tint: Color = met ? .onTrack : past ? .offTrack : .secondary
        VStack(alignment: .leading, spacing: 14) {
            CardHeader(Self.title(dayKey, today: store.today), systemImage: "chart.pie.fill") {
                if has, targets != nil {
                    Label(met ? "Im Ziel" : past ? "Nicht im Ziel" : "Noch offen",
                          systemImage: met ? "checkmark.seal.fill" : past ? "xmark.circle" : "circle.dashed")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(tint.opacity(0.14), in: .capsule)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: met)
                }
            }
            HStack(alignment: .center, spacing: 18) {
                KcalRing(value: totals.kcal, target: targets?.kcal, status: has ? checks.first?.status : nil)
                    .frame(width: 112, height: 112)
                    .goalReached(met, id: dayKey)
                VStack(alignment: .leading, spacing: 10) {
                    MacroBar(label: "Protein", value: totals.protein, target: targets?.protein, status: status(.protein, checks, has),
                             checked: profile?.checkProtein ?? true)
                    MacroBar(label: "Fett", value: totals.fat, target: targets?.fat, status: status(.fat, checks, has),
                             checked: profile?.checkFat ?? true)
                    MacroBar(label: "Kohlenhydrate", value: totals.carbs, target: targets?.carbs, status: status(.carbs, checks, has),
                             checked: profile?.checkCarbs ?? true)
                    if profile?.checkFiber == true {
                        MacroBar(label: "Ballaststoffe", value: totals.fiber ?? 0, target: targets?.fiber, status: status(.fiber, checks, has))
                    }
                }
            }
            Paragraph(text: statusLine(has: has, met: met, checks: checks, targets: targets))
            FoodAddRow(dayKey: dayKey)
            if manual && has {
                Button("Ernährung wieder nach den Zielen abhaken") { store.resumeAutoFood(dayKey) }
                    .font(.footnote)
                    .buttonStyle(.borderless)
            }
        }
        .card()
        .animation(.smooth, value: totals.kcal)
    }

    private func status(_ kind: NutritionCheck.Kind, _ checks: [NutritionCheck], _ has: Bool) -> NutritionCheck.Status? {
        guard has else { return nil }
        return checks.first { $0.kind == kind }?.status
    }

    private func statusLine(has: Bool, met: Bool, checks: [NutritionCheck], targets: NutritionTargets?) -> String {
        if store.state.profile == nil { return "Ohne Körperprofil gibt es keine Ziele, eingetragen wird trotzdem." }
        if targets == nil { return "Für die Ziele fehlt noch dein Gewicht: unter Gewicht oder im Körperprofil eintragen." }
        if !has { return dayKey == store.today ? "Noch nichts eingetragen. Scannen geht am schnellsten." : "An diesem Tag ist nichts eingetragen." }
        if met { return "Alle Vorgaben erfüllt, Ernährung ist abgehakt." }
        return Self.sentence(checks, past: dayKey < store.today)
    }

    /// "Heute", "Gestern", "Mo., 7. Dezember"
    static func title(_ key: String, today: String) -> String {
        if key == today { return "Heute" }
        if key == DayKey.adding(-1, to: today) { return "Gestern" }
        return Format.dayTitle(key)
    }

    /// One sentence: what the tick still needs, and what is over. Counts to the edge of the corridor like statusText.
    static func sentence(_ checks: [NutritionCheck], past: Bool = false) -> String {
        let lows = checks.filter { $0.status == .low }.map { amount($0, max(0, $0.lower - $0.value)) }
        let highs = checks.filter { $0.status == .high }.map { amount($0, max(0, $0.value - ($0.upper ?? $0.value))) }
        switch (lows.isEmpty, highs.isEmpty, past) {
        case (false, true, false): return "Noch \(list(lows)) bis zum Haken."
        case (true, false, false): return "\(list(highs)) zu viel für den Haken."
        case (false, false, false): return "Noch \(list(lows)) bis zum Haken, aber \(list(highs)) zu viel."
        case (false, true, true): return "Für den Haken fehlten \(list(lows))."
        case (true, false, true): return "Für den Haken waren \(list(highs)) zu viel."
        case (false, false, true): return "Für den Haken fehlten \(list(lows)), und \(list(highs)) waren zu viel."
        case (true, true, _): return "Alle Vorgaben erfüllt, Ernährung ist abgehakt."
        }
    }

    /// "1.565 kcal", "8 g Protein"
    static func amount(_ c: NutritionCheck, _ v: Double) -> String {
        c.kind == .kcal ? "\(NutritionFormat.kcal(v)) kcal" : "\(NutritionFormat.grams(v)) g \(c.label)"
    }

    /// "a", "a und b", "a, b und c"
    static func list(_ items: [String]) -> String {
        guard let last = items.last, items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " und " + last
    }
}

struct KcalRing: View {
    var value: Double
    var target: Double?
    var status: NutritionCheck.Status?

    var body: some View {
        let fraction = target.map { $0 > 0 ? value / $0 : 0 } ?? 0
        let color = target == nil ? Color.food : Color.nutrition(status ?? .low)
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 12)
            Circle()
                .trim(from: 0, to: min(1, fraction))
                .stroke(color.gradient, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if fraction > 1 {
                Circle()
                    .trim(from: 0, to: min(1, fraction - 1))
                    .stroke(Color.nutritionHigh.opacity(0.85), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(14)
            }
            VStack(spacing: 0) {
                Text(NutritionFormat.kcal(value))
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: value))
                Text(target.map { "von \(NutritionFormat.kcal($0))" } ?? "kcal")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if target != nil {
                    Text("kcal").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Kalorien")
        .accessibilityValue(target.map { "\(NutritionFormat.kcal(value)) von \(NutritionFormat.kcal($0))" } ?? NutritionFormat.kcal(value))
    }
}

struct MacroBar: View {
    var label: String
    var value: Double
    var target: Double?
    var status: NutritionCheck.Status?
    /// false: the target is only a guide value and does not decide the tick, so the bar stays muted.
    var checked = true

    private var fill: Color {
        if target != nil && !checked { return Color.food.opacity(0.4) }
        return Color.nutrition(status ?? (target == nil ? nil : .low))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(checked ? .primary : .secondary)
                Spacer(minLength: 4)
                Text(target.map { "\(NutritionFormat.grams(value)) / \(Int($0.rounded())) g" } ?? "\(NutritionFormat.grams(value)) g")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            GeometryReader { geo in
                let scale = max((target ?? value) * 1.25, value, 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15))
                    Capsule()
                        .fill(fill.gradient)
                        .frame(width: max(4, geo.size.width * min(1, value / scale)))
                    if let target {
                        Rectangle()
                            .fill(Color.primary.opacity(0.45))
                            .frame(width: 1.5)
                            .offset(x: geo.size.width * target / scale)
                    }
                }
            }
            .frame(height: 7)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(target != nil && !checked ? "Richtwert, zählt nicht für den Haken" : "")
    }
}

// MARK: - Adding

/// Scanning first, the other ways as round buttons, then what was eaten lately with its usual amount.
struct FoodAddRow: View {
    @Environment(Store.self) private var store
    var dayKey: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button {
                    open(.scan)
                } label: {
                    Label("Scannen", systemImage: "barcode.viewfinder")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color(white: 0.1))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.food)
                round("Suchen", "magnifyingglass", .search)
                round("Foto", "camera.fill", .photo)
                round("Beschreiben", "text.bubble.fill", .describe)
            }
            .controlSize(.large)
            let recent = store.recentFoods.prefix(14)
            if !recent.isEmpty {
                Text("Zuletzt gegessen")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(recent)) { r in
                            Button {
                                store.capture = FoodCapture(mode: .item(r.item, grams: r.lastGrams), day: dayKey)
                            } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(r.item.name).font(.footnote.weight(.semibold)).lineLimit(1)
                                    Text(r.lastGrams.map { "\(NutritionFormat.amount($0)) \(r.item.unit)" } ?? r.item.brand ?? " ")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: 150, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.food.opacity(0.12), in: .rect(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                }
                .scrollClipDisabled()
            }
            Button {
                store.capture = FoodCapture(mode: .manual, day: dayKey)
            } label: {
                Label("Von Hand eintragen", systemImage: "square.and.pencil")
            }
            .font(.subheadline)
            .buttonStyle(.borderless)
        }
    }

    private func open(_ mode: FoodCapture.Mode) {
        store.capture = FoodCapture(mode: mode, day: dayKey)
    }

    private func round(_ title: String, _ symbol: String, _ mode: FoodCapture.Mode) -> some View {
        Button {
            open(mode)
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .tint(Color.food)
        .accessibilityLabel(title)
    }
}

// MARK: - Log

struct MealsCard: View {
    @Environment(Store.self) private var store
    var dayKey: String

    var body: some View {
        let day = store.foodDay(dayKey)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(title: "Mahlzeiten", systemImage: "list.bullet.rectangle")
                Spacer()
                if day.pending != nil {
                    Image(systemName: store.heldForPlugin > 0 ? "puzzlepiece.extension" : "arrow.up.circle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Noch nicht im Vault")
                }
            }
            if day.entries.isEmpty {
                Text("Noch keine Einträge an diesem Tag.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(Meal.allCases) { meal in
                let entries = day.entries.filter { $0.meal == meal }.sorted { $0.time < $1.time }
                if !entries.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label(meal.label, systemImage: meal.symbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(NutritionFormat.kcal(entries.reduce(0) { $0 + $1.nutrients.kcal })) kcal")
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        ForEach(entries) { e in
                            Button {
                                store.capture = FoodCapture(mode: .entry(e), day: dayKey)
                            } label: {
                                FoodEntryRow(entry: e)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    store.addFood([e.item.entry(grams: e.grams, meal: Meal.guess(hour: Calendar.current.component(.hour, from: Date())),
                                                                time: Self.now())], on: store.today)
                                } label: {
                                    Label("Heute noch einmal", systemImage: "arrow.counterclockwise")
                                }
                                Button(role: .destructive) {
                                    store.removeFood(e.id, on: dayKey)
                                } label: {
                                    Label("Löschen", systemImage: "trash")
                                }
                            }
                        }
                    }
                    if meal != Meal.allCases.last { Divider().opacity(0.4) }
                }
            }
        }
        .card()
    }

    static func now() -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return String(format: "%02d:%02d", c.hour ?? 12, c.minute ?? 0)
    }
}

struct FoodEntryRow: View {
    var entry: FoodEntry

    var body: some View {
        let n = entry.nutrients
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.brand.map { "\(entry.name) · \($0)" } ?? entry.name)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text("\(entry.amountLabel) · \(entry.time)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(NutritionFormat.kcal(n.kcal)) kcal")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                Text("P \(NutritionFormat.grams(n.protein)) · F \(NutritionFormat.grams(n.fat)) · K \(NutritionFormat.grams(n.carbs))")
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Doppeltippen zum Bearbeiten")
    }
}

// MARK: - Today

struct NutritionTodayCard: View {
    @Environment(Store.self) private var store
    var dayKey: String

    var body: some View {
        let day = store.foodDay(dayKey)
        let targets = store.targets(for: dayKey)
        let checks = store.checks(for: dayKey)
        let kcalStatus = day.entries.isEmpty ? nil : checks.first?.status
        let protein = checks.first { $0.kind == .protein }
        VStack(alignment: .leading, spacing: 10) {
            CardHeader("Ernährung", systemImage: "fork.knife") {
                Text(targets.map { "\(NutritionFormat.kcal(day.totals.kcal)) / \(NutritionFormat.kcal($0.kcal)) kcal" } ?? "\(NutritionFormat.kcal(day.totals.kcal)) kcal")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            if let t = targets {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.15))
                        Capsule()
                            .fill(Color.nutrition(kcalStatus ?? .low).gradient)
                            .frame(width: max(4, geo.size.width * min(1, day.totals.kcal / max(1, t.kcal))))
                    }
                }
                .frame(height: 8)
                if let protein {
                    let rest: String = protein.status == .ok ? "im Ziel" : "für den Haken \(protein.statusText)"
                    Text("Protein \(NutritionFormat.grams(protein.value)) von \(Int(protein.target.rounded())) g · \(rest)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if store.state.profile == nil {
                Text("Körperprofil anlegen, dann gibt es Ziele und Ernährung hakt sich selbst ab.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button {
                    store.capture = FoodCapture(mode: .scan, day: dayKey)
                } label: {
                    Label("Scannen", systemImage: "barcode.viewfinder")
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.food)
                Menu {
                    Button { store.capture = FoodCapture(mode: .search, day: dayKey) } label: { Label("Suchen", systemImage: "magnifyingglass") }
                    Button { store.capture = FoodCapture(mode: .photo, day: dayKey) } label: { Label("Foto", systemImage: "camera") }
                    Button { store.capture = FoodCapture(mode: .describe, day: dayKey) } label: { Label("Beschreiben", systemImage: "text.bubble") }
                    Button { store.capture = FoodCapture(mode: .manual, day: dayKey) } label: { Label("Von Hand", systemImage: "square.and.pencil") }
                } label: {
                    Label("Eintragen", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                Spacer()
                Button {
                    store.selectedDay = dayKey
                    store.fitnessPage = .ernaehrung
                    store.requestedTab = .fitness
                } label: {
                    Image(systemName: "chevron.right")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Ernährung öffnen")
            }
            .font(.subheadline.weight(.semibold))
        }
        .card()
    }
}

// MARK: - Profile

struct BodyProfileSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = BodyProfile()
    @State private var weightText = ""
    @State private var heightText = ""
    @State private var bodyFatText = ""
    @State private var targetText = ""
    @State private var loaded = false

    private static let rates: [Double] = [0.1, 0.25, 0.5, 0.75, 1.0]

    private func number(_ s: String) -> Double? {
        Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private var weight: Double? { number(weightText).flatMap { (25...300).contains($0) ? $0 : nil } }

    private var edited: BodyProfile {
        var p = draft
        if let h = number(heightText), (100...250).contains(h) { p.heightCm = h }
        p.bodyFat = number(bodyFatText).flatMap { (3...60).contains($0) ? $0 : nil }
        p.targetWeight = number(targetText).flatMap { (30...300).contains($0) ? $0 : nil }
        return p
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    numberRow("Gewicht", text: $weightText, unit: "kg", prompt: "75,0")
                    numberRow("Größe", text: $heightText, unit: "cm", prompt: "180")
                    Picker("Geburtsjahr", selection: $draft.birthYear) {
                        ForEach((1950...2015).reversed(), id: \.self) { Text(String($0)).tag($0) }
                    }
                    Picker("Geschlecht", selection: $draft.sex) {
                        ForEach(Sex.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    numberRow("Körperfett", text: $bodyFatText, unit: "%", prompt: "optional")
                } header: {
                    Text("Körper")
                } footer: {
                    Text("Das Gewicht landet in der heutigen Daily Note. Mit Körperfett rechnet Tagwerk den Grundumsatz aus der fettfreien Masse (Katch-McArdle), ohne mit Mifflin-St Jeor.")
                }

                Section {
                    numberRow("Zielgewicht", text: $targetText, unit: "kg", prompt: "optional")
                    Picker("Tempo", selection: $draft.weeklyRate) {
                        ForEach(Self.rates, id: \.self) { r in Text("\(Format.decimal(String(format: r == 0.25 || r == 0.75 ? "%.2f" : "%.1f", r))) kg pro Woche").tag(r) }
                    }
                    Picker("Alltag und Training", selection: $draft.activity) {
                        ForEach(ActivityLevel.allCases) { a in
                            VStack(alignment: .leading) {
                                Text(a.label)
                                Text(a.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            .tag(a)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Toggle("Läufe zum Tagesbedarf addieren", isOn: $draft.addRuns)
                } header: {
                    Text("Ziel")
                } footer: {
                    Text("Läufe zählen extra: rund 1 kcal je kg Körpergewicht und Kilometer, abzüglich dessen, was der Aktivitätsfaktor für die Zeit schon enthält. Gym und Alltag stecken im Faktor.")
                }

                Section("Makronährstoffe") {
                    Stepper(value: $draft.proteinPerKg, in: 1.0...2.6, step: 0.1) {
                        LabeledContent("Protein", value: "\(Format.decimal(String(format: "%.1f", draft.proteinPerKg))) g je kg")
                    }
                    Stepper(value: $draft.fatPercent, in: 20...40, step: 1) {
                        LabeledContent("Fett", value: "\(Int(draft.fatPercent)) % der Energie")
                    }
                }

                Section {
                    Stepper(value: $draft.tolerance, in: 5...25, step: 1) {
                        LabeledContent("Spielraum", value: "±\(Int(draft.tolerance)) %")
                    }
                    Toggle("Proteinziel erreicht", isOn: $draft.checkProtein)
                    Toggle("Fett im Zielbereich", isOn: $draft.checkFat)
                    Toggle("Kohlenhydrate im Zielbereich", isOn: $draft.checkCarbs)
                    Toggle("Ballaststoffe erreicht", isOn: $draft.checkFiber)
                } header: {
                    Text("Ernährung abhaken, wenn")
                } footer: {
                    Text("Die Kalorien müssen immer im Spielraum liegen. Protein und Ballaststoffe zählen als Untergrenze, Fett und Kohlenhydrate als Bereich. Von Hand gesetzte Häkchen haben Vorrang.")
                }

                if let w = weight ?? store.weight(on: store.today) {
                    let t = NutritionCalculator.targets(profile: edited, weightKg: w, year: Int(store.today.prefix(4)) ?? 2026,
                                                        adjustKcal: store.kcalAdjust(on: store.today))
                    Section {
                        LabeledContent("Grundumsatz", value: "\(NutritionFormat.kcal(t.bmr)) kcal")
                        LabeledContent("Gesamtbedarf", value: "\(NutritionFormat.kcal(t.tdee)) kcal")
                        if abs(t.goalKcal) > 0.5 {
                            LabeledContent(t.goalKcal > 0 ? "Überschuss" : "Defizit", value: "\(t.goalKcal > 0 ? "+" : "−")\(NutritionFormat.kcal(abs(t.goalKcal))) kcal")
                        }
                        if abs(t.adjustKcal) > 0.5 {
                            LabeledContent("Anpassung an deinen Verlauf", value: "\(t.adjustKcal > 0 ? "+" : "−")\(NutritionFormat.kcal(abs(t.adjustKcal))) kcal")
                            Button("Anpassung zurücksetzen", role: .destructive) { store.resetKcalAdjust() }
                        }
                        LabeledContent("Tagesziel", value: "\(NutritionFormat.kcal(t.kcal)) kcal")
                        LabeledContent("Protein", value: "\(Int(t.protein.rounded())) g")
                        LabeledContent("Fett", value: "\(Int(t.fat.rounded())) g")
                        LabeledContent("Kohlenhydrate", value: "\(Int(t.carbs.rounded())) g")
                    } header: {
                        Text("Ergebnis an einem Tag ohne Lauf")
                    } footer: {
                        Text("\(t.formula), Aktivitätsfaktor \(Format.decimal(String(edited.activity.pal))), 7.700 kcal je kg Gewichtsänderung.\(t.limited ? " Begrenzt: höchstens 20 % über oder 25 % unter dem Bedarf, nie unter dem Grundumsatz." : "") Alle Formeln sind Schätzungen mit etwa ±10 % Streuung; der Gewichtsverlauf zeigt nach zwei, drei Wochen, ob die Menge stimmt.")
                    }
                }
            }
            .navigationTitle("Körperprofil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        store.saveProfile(edited, weight: weight)
                        dismiss()
                    }
                    .disabled(weight == nil && store.weight(on: store.today) == nil)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                draft = store.state.profile ?? BodyProfile()
                heightText = String(format: "%.0f", draft.heightCm)
                bodyFatText = draft.bodyFat.map { Format.decimal(String(format: "%.1f", $0)) } ?? ""
                targetText = draft.targetWeight.map { Format.decimal(String(format: "%.1f", $0)) } ?? ""
                weightText = store.weight(on: store.today).map { Format.decimal(String(format: "%.1f", $0)) } ?? ""
                if !Self.rates.contains(draft.weeklyRate) { draft.weeklyRate = 0.25 }
            }
        }
    }

    private func numberRow(_ title: String, text: Binding<String>, unit: String, prompt: String) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField(prompt, text: text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }
}
