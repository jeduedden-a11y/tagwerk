import SwiftUI
import TagwerkCore

extension Suggestion {
    /// Below 0.6 the model or the rules were unsure: these show their text passage and are the first to go.
    var isUncertain: Bool { confidence < 0.6 }
}

enum SuggestionFilter: String, CaseIterable, Identifiable {
    case alle, sicher, unsicher

    var id: String { rawValue }

    var title: String {
        switch self {
        case .alle: return "Alle"
        case .sicher: return "Sicher"
        case .unsicher: return "Unsicher"
        }
    }

    func matches(_ s: Suggestion) -> Bool {
        switch self {
        case .alle: return true
        case .sicher: return !s.isUncertain
        case .unsicher: return s.isUncertain
        }
    }
}

// MARK: - Sorting out suggestions quickly

/// One suggestion per row: a tap on the check takes it over, a tap on the cross drops it; swiping does the same,
/// and every drop can be taken back. Uncertain ones can go all at once.
struct SuggestionsSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var filter: SuggestionFilter = .alle
    @State private var editing: Suggestion?
    @State private var showPaste = false
    @State private var bulk: [Suggestion] = []
    @State private var confirmBulk = false

    var body: some View {
        let all = store.openSuggestions
        let shown = all.filter { filter.matches($0) }
        let uncertain = all.filter(\.isUncertain)
        NavigationStack {
            List {
                if !all.isEmpty && !uncertain.isEmpty && uncertain.count < all.count {
                    Section {
                        Picker("Auswahl", selection: $filter.animation(.smooth)) {
                            ForEach(SuggestionFilter.allCases) { f in
                                Text(verbatim: "\(f.title) \(Self.count(f, in: all))").tag(f)
                            }
                        }
                        .pickerStyle(.segmented)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
                Section {
                    ForEach(shown) { s in
                        SuggestionTriageRow(suggestion: s, edit: { editing = s })
                    }
                } footer: {
                    if !shown.isEmpty {
                        Text("Nach rechts wischen übernimmt, nach links verwirft. Übernommene Termine landen in 01 Leben/Termine und, wenn eingestellt, in deinem Kalender.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if shown.isEmpty {
                    ContentUnavailableView {
                        Label(all.isEmpty ? "Alles sortiert" : "Nichts in dieser Auswahl",
                              systemImage: all.isEmpty ? "checkmark.circle" : "line.3.horizontal.decrease.circle")
                    } description: {
                        Text(all.isEmpty ? "Neue Vorschläge erscheinen, sobald in deinen Mails Termine stehen." : "Wähle oben eine andere Auswahl.")
                    }
                }
            }
            .navigationTitle("Terminvorschläge")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        if !uncertain.isEmpty {
                            Button(role: .destructive) {
                                bulk = uncertain
                                confirmBulk = true
                            } label: {
                                Label("Unsichere verwerfen (\(uncertain.count))", systemImage: "xmark.circle")
                            }
                        }
                        if shown.count > 1 {
                            Button(role: .destructive) {
                                bulk = shown
                                confirmBulk = true
                            } label: {
                                Label("Alle angezeigten verwerfen (\(shown.count))", systemImage: "xmark.circle.fill")
                            }
                        }
                        Button {
                            showPaste = true
                        } label: {
                            Label("Text einfügen", systemImage: "doc.on.clipboard")
                        }
                        Button {
                            Task { await store.checkMail() }
                        } label: {
                            Label("Postfächer prüfen", systemImage: "arrow.clockwise")
                        }
                        .disabled(store.mailInFlight)
                    } label: {
                        Label("Mehr", systemImage: "ellipsis")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .confirmationDialog(bulk.count == 1 ? "Einen Vorschlag verwerfen?" : "\(bulk.count) Vorschläge verwerfen?",
                                isPresented: $confirmBulk, titleVisibility: .visible) {
                Button("Verwerfen", role: .destructive) {
                    store.dismissAll(bulk)
                    bulk = []
                }
                Button("Abbrechen", role: .cancel) { bulk = [] }
            } message: {
                Text("Gleich danach kannst du es noch widerrufen.")
            }
            .sheet(item: $editing) { s in
                SuggestionEditor(original: s)
                    .environment(store)
            }
            .sheet(isPresented: $showPaste) {
                PasteSheet()
                    .environment(store)
                    .presentationDetents([.medium, .large])
            }
            .overlay(alignment: .bottom) {
                ToastView(edge: .bottom)
            }
        }
    }

    static func count(_ f: SuggestionFilter, in list: [Suggestion]) -> Int {
        list.filter { f.matches($0) }.count
    }
}

/// Compact and decisive: date, title, time and source on the left, check above cross on the right.
struct SuggestionTriageRow: View {
    @Environment(Store.self) private var store
    var suggestion: Suggestion
    var edit: () -> Void
    @State private var accepting = false

    var body: some View {
        let s = suggestion
        HStack(alignment: .center, spacing: 12) {
            DateBadge(date: s.date)
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title)
                    .font(.headline)
                    .lineLimit(3)
                Text(when(s))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(source(s))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                if s.isUncertain {
                    // The flag next to the sentence it comes from, so the title keeps the full width.
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("unsicher")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16), in: .capsule)
                            .fixedSize()
                        if !s.context.isEmpty {
                            Text("„\(s.context)“")
                                .font(.footnote)
                                .italic()
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .onTapGesture(perform: edit)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Öffnet den Vorschlag zum Bearbeiten")
            .accessibilityAction { edit() }

            // One narrow column instead of two buttons side by side leaves the text the width it needs.
            VStack(spacing: 10) {
                Button {
                    accept(s)
                } label: {
                    if accepting {
                        ProgressView()
                    } else {
                        Image(systemName: "checkmark")
                            .font(.body.weight(.bold))
                    }
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .tint(.green)
                .disabled(accepting)
                .accessibilityLabel("Übernehmen")

                Button {
                    store.dismiss(s)
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .tint(.gray)
                .accessibilityLabel("Verwerfen")
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                accept(s)
            } label: {
                Label("Übernehmen", systemImage: "checkmark")
            }
            .tint(.green)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                store.dismiss(s)
            } label: {
                Label("Verwerfen", systemImage: "xmark")
            }
            if !s.from.isEmpty {
                Button {
                    store.muteSender(of: s)
                } label: {
                    Label("Absender stumm", systemImage: "bell.slash")
                }
                .tint(.orange)
            }
        }
        .contextMenu {
            Button {
                accept(s)
            } label: {
                Label("Übernehmen", systemImage: "checkmark")
            }
            Button(action: edit) {
                Label("Bearbeiten", systemImage: "pencil")
            }
            Button(role: .destructive) {
                store.dismiss(s)
            } label: {
                Label("Verwerfen", systemImage: "xmark")
            }
            if !s.from.isEmpty {
                Button {
                    store.muteSender(of: s)
                } label: {
                    Label("Keine Vorschläge mehr von \(MailAddress.parse(s.from).display)", systemImage: "bell.slash")
                }
            }
        }
    }

    private func accept(_ s: Suggestion) {
        guard !accepting else { return }
        accepting = true
        Task {
            await store.accept(s)
            accepting = false
        }
    }

    private func when(_ s: Suggestion) -> String {
        let w = Format.when(date: s.date, start: s.startTime, end: s.endTime, allDay: s.allDay)
        guard let loc = s.location, !loc.isEmpty else { return w }
        return "\(w) · \(loc)"
    }

    private func source(_ s: Suggestion) -> String {
        let sender = s.from.isEmpty ? "" : MailAddress.parse(s.from).display
        return [s.subject.isEmpty ? "" : "„\(HeuristicDigester.cleanSubject(s.subject))“", sender, s.mailbox]
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// Under the planner's week header: the open suggestions in one line, with a way to sort them.
struct SuggestionsBanner: View {
    @Environment(Store.self) private var store

    var body: some View {
        let open = store.openSuggestions
        if !open.isEmpty {
            let uncertain = open.filter(\.isUncertain).count
            Button {
                store.showSuggestions = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "calendar.badge.plus")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .symbolRenderingMode(.hierarchical)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(open.count == 1 ? "1 Terminvorschlag aus deinen Mails" : "\(open.count) Terminvorschläge aus deinen Mails")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(uncertain > 0 ? "\(uncertain) davon unsicher · wischen zum Sortieren" : "Wischen zum Sortieren")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Text("Prüfen")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .combine)
            .accessibilityHint("Öffnet die Vorschläge zum Sortieren")
        }
    }
}
