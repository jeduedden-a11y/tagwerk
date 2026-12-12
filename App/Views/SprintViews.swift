import SwiftUI
import TagwerkCore

/// Opened by the notification at the start of a free window: pick one of three tasks, then the Lock Screen takes over.
struct SprintSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let window: FreeWindow
    @State private var choice: String?
    @State private var own = ""

    private var nowMinutes: Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    var body: some View {
        let candidates = store.sprintCandidates()
        let over = window.date < store.today || (window.date == store.today && window.end <= nowMinutes)
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(window.reason).font(.headline)
                        Text(timeLine)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("Umkehrpunkt \(Planner.clock(window.turnPoint)): Wer bis dahin nicht angefangen hat, lässt die Lücke gehen.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                if over {
                    Section {
                        Text("Diese Lücke ist schon vorbei.").foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        ForEach(candidates, id: \.id) { c in
                            Button {
                                choice = c.id
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: choice == c.id ? "largecircle.fill.circle" : "circle")
                                        .foregroundStyle(choice == c.id ? Color.accentColor : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(c.title).foregroundStyle(.primary)
                                        Text(subtitle(c)).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(choice == c.id ? [.isSelected] : [])
                        }
                        TextField("Oder etwas anderes", text: $own)
                            .onChange(of: own) { _, v in if !v.isEmpty { choice = nil } }
                    } header: {
                        Text("Eine Aufgabe für die Lücke")
                    } footer: {
                        Text("Zuerst kommt, was wichtig ist und noch nicht drängt: die Arbeit, für die sonst nie Zeit ist.")
                    }
                }
            }
            .navigationTitle("Freistunden-Sprint")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Auslassen") {
                        store.skipWindow(window)
                        dismiss()
                    }
                    .disabled(over)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Starten") {
                        let picked = candidates.first { $0.id == choice }
                        let title = picked?.title ?? own
                        store.startSprint(window, taskId: picked?.id, title: title)
                        dismiss()
                    }
                    .disabled(over || (choice == nil && own.trimmingCharacters(in: .whitespaces).isEmpty))
                }
            }
            .onAppear {
                if choice == nil { choice = candidates.first?.id }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// "09:40–10:40 · 60 Minuten · bis Geschichte, A112"
    private var timeLine: String {
        var text = "\(Planner.clock(window.start))–\(Planner.clock(window.end)) · \(window.minutes) Minuten"
        if let next = window.next { text += " · bis " + next }
        return text
    }

    private func subtitle(_ c: SprintSuggestions.Candidate) -> String {
        let q = Quadrant.of(date: c.due, wichtig: c.wichtig, completed: false, today: store.today)
        let due = c.due.map { " · fällig \(Format.due($0, today: store.today))" } ?? ""
        return q.title + due
    }
}

/// Einstellungen › Freistunden-Sprint, with the trial run. Edits the settings draft; "Fertig" saves it.
struct SprintSettingsSection: View {
    @Environment(Store.self) private var store
    @Binding var settings: AppSettings

    var body: some View {
        Section {
            Toggle("Bei Entfall und Lücken", isOn: $settings.sprintEnabled)
            if settings.sprintEnabled {
                Stepper("Ab \(settings.sprintMinMinutes) Minuten", value: $settings.sprintMinMinutes, in: 15...90, step: 5)
                Toggle("Auch nach Schulschluss", isOn: $settings.sprintAfterSchool)
                VStack(alignment: .leading, spacing: 8) {
                    let trial = store.sprintTrial
                    Text("Probelauf: \(trial.filter { $0 == .genutzt }.count) von \(SprintTrial.length) Lücken genutzt")
                    HStack(spacing: 4) {
                        ForEach(0..<SprintTrial.length, id: \.self) { i in
                            let o = i < trial.count ? trial[i] : nil
                            Text(o?.symbol ?? "")
                                .font(.caption.weight(.heavy))
                                .frame(width: 24, height: 22)
                                .foregroundStyle(.black)
                                .background(color(o), in: .rect(cornerRadius: 5))
                                .accessibilityLabel(o.map(label) ?? "noch offen")
                        }
                    }
                    Text("✓ genutzt · – bewusst nicht · × verstrichen. Weniger als 3 von 10 genutzt: Der Sprint schaltet sich ab. Wieder einschalten startet einen neuen Probelauf.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("Freistunden-Sprint")
        } footer: {
            Text("Tagwerk meldet sich, wenn WebUntis eine Lücke zeigt. Ein Tipp öffnet die Auswahl, danach zählt die Live Activity auf dem Sperrbildschirm bis zur nächsten Stunde.")
        }
    }

    private func color(_ o: SprintOutcome?) -> Color {
        switch o {
        case .genutzt: return .green
        case .abgelehnt: return .yellow
        case .verstrichen: return Color(red: 1, green: 0.42, blue: 0.38)
        case nil: return Color.secondary.opacity(0.25)
        }
    }

    private func label(_ o: SprintOutcome) -> String {
        switch o {
        case .genutzt: return "genutzt"
        case .abgelehnt: return "bewusst nicht"
        case .verstrichen: return "verstrichen"
        }
    }
}

/// Einstellungen › Labor: the morning lot and what the suspicion search may read.
struct LaborSettingsSection: View {
    @Binding var settings: AppSettings

    var body: some View {
        Section {
            Toggle("Los des Tages am Morgen", isOn: $settings.lotReminder)
            if settings.lotReminder {
                DatePicker("Uhrzeit", selection: Binding(get: {
                    Calendar.current.date(bySettingHour: settings.lotMinutes / 60, minute: settings.lotMinutes % 60, second: 0, of: Date()) ?? Date()
                }, set: { d in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                    settings.lotMinutes = (c.hour ?? 6) * 60 + (c.minute ?? 45)
                }), displayedComponents: .hourAndMinute)
            }
            ForEach(Insights.groups, id: \.self) { g in
                Toggle(groupLabel(g), isOn: Binding(get: { settings.insightGroups.contains(g) }, set: { on in
                    var list = settings.insightGroups.filter { $0 != g }
                    if on { list.append(g) }
                    settings.insightGroups = list
                }))
            }
        } header: {
            Text("Labor")
        } footer: {
            Text("Der Verdachts-Rechner vergleicht diese Daten mit deiner Note, alles auf dem iPhone. Experimente legt das Plugin als Notiz im Vault an.")
        }
    }

    private func groupLabel(_ g: String) -> String {
        switch g {
        case "gewohnheiten": return "Gewohnheiten"
        case "laeufe": return "Läufe"
        case "ernaehrung": return "Ernährung"
        case "schule": return "Schule und Termine"
        default: return g
        }
    }
}
