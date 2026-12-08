import SwiftUI
import TagwerkCore

struct TasksView: View {
    @Environment(Store.self) private var store
    @Binding var showSettings: Bool
    @State private var showNew = false
    @State private var editing: TaskItem?
    @State private var showDone = false

    private let order: [Quadrant] = [.urgentImportant, .important, .urgent, .neither, .backlog]

    var body: some View {
        let today = store.today
        let open = store.state.tasks.filter { !$0.completed }
        let done = store.state.tasks.filter(\.completed).sorted { ($0.completedOn ?? $0.date ?? "") > ($1.completedOn ?? $1.date ?? "") }
        let groups: [TaskGroup] = order.compactMap { q -> TaskGroup? in
            let items = open.filter { $0.quadrant(today: today) == q }.sorted { ($0.date ?? "9999", $0.title) < ($1.date ?? "9999", $1.title) }
            return items.isEmpty ? nil : TaskGroup(quadrant: q, tasks: items)
        }
        let monday = Planner.monday(of: today)
        let doneThisWeek = done.filter { ($0.completedOn ?? "") >= monday }.count
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    if !groups.isEmpty {
                        Section {
                            TasksOverview(groups: groups, open: open, doneThisWeek: doneThisWeek, today: today) { group in
                                guard let first = group.tasks.first else { return }
                                withAnimation(.smooth) { proxy.scrollTo(first.id, anchor: UnitPoint(x: 0.5, y: 0.15)) }
                            }
                        }
                    }
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.tasks) { task in
                                row(task)
                            }
                        } header: {
                            QuadrantHeader(quadrant: group.quadrant, count: group.tasks.count)
                        }
                    }
                    if !done.isEmpty {
                        Section {
                            DisclosureGroup(isExpanded: $showDone) {
                                ForEach(done.prefix(40)) { task in
                                    row(task)
                                }
                            } label: {
                                Text("Erledigt (\(done.count))")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .overlay {
                    if store.state.tasks.isEmpty {
                        ContentUnavailableView {
                            Label("Keine Aufgaben", systemImage: "checklist")
                        } description: {
                            Text("Mit + legst du eine an. Sie landet als Notiz in 01 Leben/Tasks und erscheint auf deinem Board.")
                        }
                    }
                }
                .navigationTitle("Aufgaben")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showSettings = true
                        } label: {
                            Label("Einstellungen", systemImage: "gearshape")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showNew = true
                        } label: {
                            Label("Neue Aufgabe", systemImage: "plus")
                        }
                        .buttonStyle(.glassProminent)
                    }
                }
                .sheet(isPresented: $showNew) {
                    TaskEditor(task: nil)
                        .presentationDetents([.medium, .large])
                }
                .sheet(item: $editing) { task in
                    TaskEditor(task: task)
                        .presentationDetents([.medium, .large])
                }
            }
        }
    }

    private func row(_ task: TaskItem) -> some View {
        TaskRow(task: task, today: store.today)
            .contentShape(.rect)
            .onTapGesture { editing = task }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button {
                    store.toggleCompleted(task)
                } label: {
                    Label(task.completed ? "Offen" : "Erledigt", systemImage: task.completed ? "arrow.uturn.backward" : "checkmark")
                }
                .tint(.green)
            }
            .swipeActions(edge: .trailing) {
                Button {
                    store.toggleWichtig(task)
                } label: {
                    Label(task.wichtig ? "Nicht wichtig" : "Wichtig", systemImage: task.wichtig ? "star.slash" : "star.fill")
                }
                .tint(.orange)
                Button {
                    editing = task
                } label: {
                    Label("Bearbeiten", systemImage: "pencil")
                }
                .tint(.gray)
            }
    }
}

/// The open tasks of one group, in the order of the list.
struct TaskGroup: Identifiable {
    var quadrant: Quadrant
    var tasks: [TaskItem]
    var id: String { quadrant.rawValue }
}

struct QuadrantHeader: View {
    var quadrant: Quadrant
    var count: Int

    /// The groups as one ramp of the accent colour, strongest for what is urgent and important.
    /// Red and orange stay free for their meaning across the app: overdue and off track.
    static func color(_ quadrant: Quadrant) -> Color {
        switch quadrant {
        case .urgentImportant: return Color.accentColor
        case .important: return Color.accentColor.opacity(0.68)
        case .urgent: return Color.accentColor.opacity(0.42)
        case .neither: return Color.gray
        case .backlog: return Color(uiColor: .systemGray3)
        case .done: return Color.onTrack
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Self.color(quadrant)).frame(width: 8, height: 8)
            Text(quadrant.title)
            Spacer()
            Text("\(count)").monospacedDigit()
        }
        .font(.footnote.weight(.semibold))
        .accessibilityElement(children: .combine)
    }
}

/// Above the list: one sentence on what is due today and what is overdue, then each group as a tile with
/// its next task. A tile jumps to its group in the list.
struct TasksOverview: View {
    var groups: [TaskGroup]
    var open: [TaskItem]
    var doneThisWeek: Int
    var today: String
    var jump: (TaskGroup) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = typeSize.isAccessibilitySize ? 1 : 2
        let starts = Array(stride(from: 0, to: groups.count, by: columns))
        let counts: String = doneThisWeek > 0 ? "\(open.count) offen · \(doneThisWeek) erledigt" : "\(open.count) offen"
        let spoken: String = doneThisWeek > 0 ? "\(open.count) offen, \(doneThisWeek) diese Woche erledigt" : "\(open.count) offen"
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Überblick", systemImage: "square.grid.2x2.fill", insight: Self.insight(open, today: today)) {
                Text(verbatim: counts)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(spoken)
            }
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(starts, id: \.self) { start in
                    GridRow {
                        ForEach(start..<min(start + columns, groups.count), id: \.self) { index in
                            tile(groups[index])
                        }
                        if start + columns > groups.count {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func tile(_ group: TaskGroup) -> some View {
        let next = group.tasks.first
        let due = next?.date.map { Format.due($0, today: today) }
        let overdue = next?.date.map { $0 < today } ?? false
        let count: String = group.tasks.count == 1 ? "1 Aufgabe" : "\(group.tasks.count) Aufgaben"
        let label: String = "\(group.quadrant.title), \(count)"
        var value = ""
        if let next {
            value = "Als Nächstes \(next.title)"
            if let due { value += ", \(due)" }
        }
        return Button {
            jump(group)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(QuadrantHeader.color(group.quadrant))
                        .frame(width: 8, height: 8)
                    Text(group.quadrant.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Text(verbatim: "\(group.tasks.count)")
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
                if let next {
                    Text(next.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                if let due {
                    Text(due)
                        .font(.caption)
                        .foregroundStyle(overdue ? Color.overdue : Color.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Self.fill(group.quadrant), in: .rect(cornerRadius: 16, style: .continuous))
            .contentShape(.rect(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityHint("Zeigt die Gruppe in der Liste.")
        .accessibilityAddTraits(.isButton)
    }

    private static func fill(_ quadrant: Quadrant) -> Color {
        switch quadrant {
        case .neither, .backlog, .done: return Color(uiColor: .tertiarySystemFill)
        default: return QuadrantHeader.color(quadrant).opacity(0.16)
        }
    }

    /// "Heute ist nichts fällig. „Buch zurückgeben“ ist seit 2 Tagen überfällig."
    static func insight(_ open: [TaskItem], today: String) -> String {
        let dated = open.filter { $0.date != nil }.sorted { ($0.date ?? "", $0.title) < ($1.date ?? "", $1.title) }
        let overdue = dated.filter { ($0.date ?? "") < today }
        let dueToday = dated.filter { $0.date == today }
        var parts: [String] = []
        switch dueToday.count {
        case 0: parts.append("Heute ist nichts fällig.")
        case 1: parts.append("Heute fällig: „\(dueToday[0].title)“.")
        default: parts.append("Heute sind \(dueToday.count) Aufgaben fällig.")
        }
        if let oldest = overdue.first, let date = oldest.date {
            if overdue.count == 1 {
                parts.append("„\(oldest.title)“ ist \(Format.due(date, today: today)).")
            } else {
                parts.append("\(overdue.count) Aufgaben sind überfällig, am längsten „\(oldest.title)“.")
            }
        } else if let next = dated.first(where: { ($0.date ?? "") > today }), let date = next.date {
            let when = Format.due(date, today: today)
            let far = (DayKey.distance(from: today, to: date) ?? 0) > 6
            let phrase: String = far ? "Am \(when)" : String(when.prefix(1)).uppercased() + String(when.dropFirst())
            parts.append("\(phrase) fällig: „\(next.title)“.")
        } else if dated.isEmpty {
            parts.append("Keine deiner offenen Aufgaben hat ein Datum.")
        }
        return parts.joined(separator: " ")
    }
}

struct TaskRow: View {
    @Environment(Store.self) private var store
    var task: TaskItem
    var today: String

    var body: some View {
        let overdue = !task.completed && (task.date.map { $0 < today } ?? false)
        HStack(alignment: .top, spacing: 12) {
            Button {
                store.toggleCompleted(task)
            } label: {
                Image(systemName: task.completed ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(task.completed ? Color.onTrack : (overdue ? Color.overdue : Color.secondary))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.success, trigger: task.completed) { _, new in new }
            .accessibilityLabel(task.completed ? "Als offen markieren" : "Als erledigt markieren")

            VStack(alignment: .leading, spacing: 3) {
                Text(task.title)
                    .font(.body)
                    .strikethrough(task.completed)
                    .foregroundStyle(task.completed ? .secondary : .primary)
                HStack(spacing: 8) {
                    if let date = task.date {
                        Label(Format.due(date, today: today), systemImage: "calendar")
                            .foregroundStyle(overdue ? Color.overdue : Color.secondary)
                    } else if !task.completed {
                        Label("ohne Datum", systemImage: "tray")
                            .foregroundStyle(.secondary)
                    }
                    if task.isPending {
                        Label("unterwegs", systemImage: "arrow.up.circle")
                            .foregroundStyle(.tertiary)
                    }
                }
                .font(.caption)
                .labelStyle(.titleAndIcon)
                if let notes = task.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            if task.wichtig {
                Image(systemName: "star.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .accessibilityLabel("wichtig")
                    .padding(.top, 6)
            }
        }
        .padding(.vertical, 2)
    }
}

struct TaskEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    var task: TaskItem?

    @State private var title = ""
    @State private var wichtig = false
    @State private var hasDate = false
    @State private var date = Date()
    @State private var notes = ""
    @FocusState private var titleFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titel", text: $title, axis: .vertical)
                        .font(.body.weight(.medium))
                        .focused($titleFocused)
                    Toggle(isOn: $wichtig) {
                        Label("Wichtig", systemImage: "star.fill")
                    }
                }
                Section {
                    Toggle(isOn: $hasDate.animation(.smooth)) {
                        Label("Fällig am", systemImage: "calendar")
                    }
                    if hasDate {
                        DatePicker("Datum", selection: $date, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .environment(\.locale, germanLocale)
                    }
                } footer: {
                    Text(hasDate
                         ? "Erinnerung am Fälligkeitstag um \(minutes(store.state.settings.taskReminderMinutes)), bei wichtigen Aufgaben zusätzlich am Vorabend."
                         : "Ohne Datum landet die Aufgabe im Backlog, wie auf deinem Board.")
                }
                if task == nil {
                    Section("Notiz") {
                        TextField("Optional", text: $notes, axis: .vertical)
                    }
                } else if let path = task?.path {
                    Section {
                        LabeledContent("Notiz im Vault", value: path.replacingOccurrences(of: "01 Leben/Tasks/", with: ""))
                    }
                }
            }
            .navigationTitle(task == nil ? "Neue Aufgabe" : "Aufgabe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Abbrechen", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(task == nil ? "Hinzufügen" : "Sichern") {
                        save()
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func minutes(_ m: Int) -> String { String(format: "%d:%02d Uhr", m / 60, m % 60) }

    private func load() {
        if let task {
            title = task.title
            wichtig = task.wichtig
            if let d = task.date.flatMap({ DayKey.date($0) }) {
                hasDate = true
                date = d
            }
        } else {
            titleFocused = true
        }
    }

    private func save() {
        let key = hasDate ? DayKey.key(for: date) : nil
        if let task {
            store.updateTask(task, title: title, date: key, wichtig: wichtig)
        } else {
            store.addTask(title: title, date: key, wichtig: wichtig, notes: notes.isEmpty ? nil : notes)
        }
        if key != nil {
            Task {
                if !(await Notifier.isAuthorized()) { _ = await Notifier.requestAuthorization() }
                store.scheduleNotifications()
            }
        }
    }
}
