import SwiftUI
import TagwerkCore
import UIKit

// MARK: - Card on Heute

/// The Postfach-Resümee on Heute: the headline and how much of it matters. Opens the full digest.
struct DigestCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let digest = store.currentDigest
        Button {
            store.showDigest = true
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                CardHeader("Postfach-Resümee", systemImage: "tray.full.fill") {
                    HStack(spacing: 6) {
                        if store.digestInFlight {
                            ProgressView().controlSize(.small)
                        } else if let digest {
                            Text(Format.moment(digest.createdAt))
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                if let digest {
                    Text(digest.headline)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    DigestCounts(digest: digest)
                } else {
                    Text(store.digestStatus ?? "Liest deine Postfächer …")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .card()
            .contentShape(.rect)
        }
        .buttonStyle(PressableStyle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Öffnet das ganze Resümee")
    }
}

/// "2 wichtig · 5 können warten · 3 Newsletter" as chips; stacked when the text is large.
struct DigestCounts: View {
    var digest: MailDigest

    struct Chip: Identifiable {
        var count: Int
        var label: String
        var tint: Color
        var id: String { label }
    }

    private var chips: [Chip] {
        let later = digest.later.count
        let all = [
            Chip(count: digest.important.count, label: "wichtig", tint: .orange),
            Chip(count: later, label: later == 1 ? "kann warten" : "können warten", tint: .secondary),
            Chip(count: digest.bulk.count, label: "Newsletter", tint: .secondary),
        ]
        return all.filter { $0.count > 0 }
    }

    var body: some View {
        let list = chips
        if list.isEmpty {
            Text("Keine neuen Mails seit \(Format.moment(digest.since)).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    ForEach(list) { CountChip(count: $0.count, label: $0.label, tint: $0.tint) }
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(list) { CountChip(count: $0.count, label: $0.label, tint: $0.tint) }
                }
            }
        }
    }
}

struct CountChip: View {
    var count: Int
    var label: String
    var tint: Color

    var body: some View {
        HStack(spacing: 4) {
            Text(String(count))
                .fontWeight(.bold)
                .monospacedDigit()
            Text(label)
        }
        .font(.subheadline)
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(tint.opacity(0.14), in: .capsule)
        .fixedSize()
    }
}

// MARK: - The whole digest

struct DigestSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var showSuggestions = false
    @State private var showBulk = false

    var body: some View {
        NavigationStack {
            Group {
                if let digest = store.latestDigest {
                    content(digest)
                } else {
                    ContentUnavailableView {
                        Label("Noch kein Resümee", systemImage: "tray")
                    } description: {
                        Text(store.state.settings.digestEnabled
                             ? (store.digestStatus ?? "Das erste Resümee entsteht, sobald die App deine Postfächer gelesen hat.")
                             : "Schalte das Postfach-Resümee in den Einstellungen ein und wähle die Postfächer, die es lesen soll.")
                    } actions: {
                        if store.state.settings.digestEnabled && !store.isDemo {
                            Button("Jetzt zusammenfassen") { Task { await store.prepareDigest() } }
                                .buttonStyle(.bordered)
                                .disabled(store.digestInFlight)
                        }
                    }
                }
            }
            .navigationTitle("Postfach-Resümee")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if store.digestInFlight {
                        ProgressView()
                    } else {
                        Button {
                            Task { await store.prepareDigest() }
                        } label: {
                            Label("Neu zusammenfassen", systemImage: "arrow.clockwise")
                        }
                        .disabled(store.isDemo || !store.state.settings.digestEnabled)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
            .overlay(alignment: .bottom) {
                ToastView(edge: .bottom)
            }
            .sheet(isPresented: $showSuggestions) {
                SuggestionsSheet()
                    .environment(store)
            }
        }
        .onAppear { Notifier.clearDeliveredDigest() }
    }

    private func content(_ d: MailDigest) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(d.headline)
                        .font(.title3.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Seit \(Format.moment(d.since)) · Stand \(Format.moment(d.createdAt))")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    DigestCounts(digest: d)
                    if d.countsByMailbox.count > 1 {
                        Text(d.countsByMailbox.map { "\($0.mailbox) \($0.count)" }.joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }

            if !store.openSuggestions.isEmpty {
                Section {
                    Button {
                        showSuggestions = true
                    } label: {
                        let n = store.openSuggestions.count
                        Label(n == 1 ? "1 Terminvorschlag prüfen" : "\(n) Terminvorschläge prüfen", systemImage: "calendar.badge.plus")
                    }
                }
            }

            if !d.important.isEmpty {
                Section {
                    ForEach(d.important) { DigestRow(item: $0) }
                } header: {
                    Text("Wichtig")
                }
            }
            if !d.later.isEmpty {
                Section {
                    ForEach(d.later) { DigestRow(item: $0) }
                } header: {
                    Text("Kann warten")
                }
            }
            if !d.bulk.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showBulk) {
                        ForEach(d.bulk) { DigestRow(item: $0, compact: true) }
                    } label: {
                        Text(d.bulk.count == 1 ? "1 Newsletter" : "\(d.bulk.count) Newsletter und Werbung")
                    }
                }
            }
            Section {
                Text(disclosure(d))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.insetGrouped)
    }

    /// Generated text is labelled as such, and where the mails went (HIG, Generative AI).
    private func disclosure(_ d: MailDigest) -> String {
        let read = "Tagwerk liest nur und markiert nichts als gelesen."
        if d.provider == HeuristicDigester().name {
            return "Nach Regeln geordnet, ohne KI: Absender, Betreff und die ersten Sätze. \(read)"
        }
        return "Zusammengefasst von \(d.provider). Zusammenfassungen können Fehler enthalten; öffne im Zweifel die Mail. \(read)"
    }
}

struct DigestRow: View {
    @Environment(Store.self) private var store
    @Environment(\.openURL) private var openURL
    var item: DigestItem
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(item.sender)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(Format.moment(item.received))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Text(compact ? item.subject : item.summary)
                .font(.subheadline)
                .foregroundStyle(compact ? Color.secondary : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            if !compact {
                HStack(spacing: 10) {
                    Text(item.mailbox)
                    if item.task { Label("Aufgabe", systemImage: "checklist") }
                    if item.appointment { Label("Termin", systemImage: "calendar") }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                store.addTask(from: item)
            } label: {
                Label("Aufgabe", systemImage: "checklist")
            }
            .tint(.orange)
        }
        .contextMenu {
            Button {
                store.addTask(from: item)
            } label: {
                Label("Als Aufgabe übernehmen", systemImage: "checklist")
            }
            if let url = item.mailURL {
                Button {
                    openURL(url)
                } label: {
                    Label("In Mail öffnen", systemImage: "envelope")
                }
            }
            Button {
                UIPasteboard.general.string = item.subject
            } label: {
                Label("Betreff kopieren", systemImage: "doc.on.doc")
            }
        }
    }
}
