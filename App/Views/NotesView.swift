import SwiftUI
import TagwerkCore
import WebKit

enum NotesRoute: Hashable {
    case folder(String)
    case note(String, heading: String?)
}

struct NotesView: View {
    @Environment(Store.self) private var store
    @Binding var showSettings: Bool
    @State private var path: [NotesRoute] = []
    @State private var query = ""

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if query.trimmingCharacters(in: .whitespaces).count >= 2 {
                    NotesSearchResults(query: query)
                } else {
                    NotesHome(showSettings: $showSettings) { path.append($0) }
                }
            }
            .navigationTitle("Notizen")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "In allen Notizen suchen")
            .navigationDestination(for: NotesRoute.self) { route in
                switch route {
                case .folder(let f): NotesFolderView(folder: f)
                case .note(let p, let h): NoteReader(path: p, heading: h) { path.append($0) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Einstellungen", systemImage: "gearshape")
                    }
                }
            }
        }
        .task {
            store.wiki.loadIfNeeded()
            if let p = UserDefaults.standard.string(forKey: "TWNote"), path.isEmpty { path = [.note(p, heading: nil)] }
            await store.syncWiki()
        }
    }
}

enum NotesRecents {
    static let key = "TWRecentNotes"
    static func list() -> [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }
    static func add(_ path: String) {
        var l = list().filter { $0 != path }
        l.insert(path, at: 0)
        UserDefaults.standard.set(Array(l.prefix(8)), forKey: key)
    }
}

struct NotesFolderIcon {
    static func symbol(_ name: String) -> String {
        let n = WikiText.fold(name)
        let table: [(String, String)] = [
            ("mathe", "function"), ("tmua", "pencil.and.ruler"), ("physik", "atom"), ("chemie", "flask"), ("bio", "leaf"),
            ("geschichte", "building.columns"), ("deutsch", "text.book.closed"), ("philo", "brain"), ("ethik", "scalemass"),
            ("informatik", "cpu"), ("sport", "figure.run"), ("okonom", "chart.line.uptrend.xyaxis"), ("wirtschaft", "chart.line.uptrend.xyaxis"),
            ("youtube", "play.rectangle"), ("kurs", "graduationcap"), ("datalink", "link"), ("meta", "square.grid.2x2"), ("englisch", "globe.europe.africa"),
        ]
        return table.first { n.contains($0.0) }?.1 ?? "folder"
    }
}

struct NotesHome: View {
    @Environment(Store.self) private var store
    @Binding var showSettings: Bool
    let open: (NotesRoute) -> Void

    var body: some View {
        let wiki = store.wiki
        let top = wiki.children(of: "")
        let recents = NotesRecents.list().compactMap { wiki.note($0) }
        let exams = ExamNotes.upcoming(store.upcomingExams(days: 28), wiki: wiki)
        List {
            // The sync line only when there is something to say; the time of the last copy is in the settings.
            if wiki.syncing || wiki.status != nil || wiki.isEmpty {
                Section {
                    NotesStatusRow()
                }
            }
            if wiki.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("Noch keine Notizen", systemImage: "books.vertical")
                    } description: {
                        Text(store.isConnected
                             ? "Sobald Tagwerk Bridge 1.2 in Obsidian läuft, kommt dein Wiki hierher und ist danach auch offline lesbar."
                             : "Verbinde zuerst den Vault in den Einstellungen.")
                    } actions: {
                        if !store.isConnected { Button("Einstellungen") { showSettings = true } }
                    }
                }
            }
            if !exams.isEmpty {
                Section {
                    NotesExamsCard(items: exams, today: store.today, open: open)
                }
            }
            if !recents.isEmpty {
                Section {
                    NotesRecentStrip(notes: Array(recents.prefix(8)), open: open)
                        .listRowInsets(EdgeInsets(top: 14, leading: 0, bottom: 14, trailing: 0))
                }
            }
            if !top.folders.isEmpty {
                Section {
                    NotesAreaGrid(folders: top.folders, total: wiki.notes.count, open: open)
                }
            }
            if !top.notes.isEmpty {
                Section("Notizen") {
                    ForEach(top.notes) { n in
                        NavigationLink(value: NotesRoute.note(n.path, heading: nil)) { NoteRow(note: n, showFolder: false) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await store.syncWiki(force: false) }
    }
}

/// An upcoming exam with the notes of the vault that fit it.
struct ExamNotes: Identifiable {
    var exam: PlannerEntry
    var notes: [WikiNote]
    var id: String { exam.id }

    /// The next exams that have notes: first those whose title or folder names a topic of the exam
    /// ("Klausur: Elektrochemie", "Integralrechnung, Kurvenscharen"), then the rest of the subject's area.
    @MainActor
    static func upcoming(_ exams: [PlannerEntry], wiki: WikiStore, limit: Int = 3) -> [ExamNotes] {
        guard !wiki.isEmpty else { return [] }
        let areas = wiki.children(of: "").folders
        var seen = Set<String>()
        var out: [ExamNotes] = []
        for e in exams {
            let subject = Self.subject(e).map(WikiText.fold) ?? ""
            let key = e.date + "|" + subject
            guard !seen.contains(key) else { continue }
            seen.insert(key)
            let notes = matches(e, subject: subject, areas: areas, wiki: wiki)
            if !notes.isEmpty { out.append(ExamNotes(exam: e, notes: notes)) }
            if out.count == limit { break }
        }
        return out
    }

    /// "Chemie": from the timetable, the vault's school subject or the title.
    static func subject(_ e: PlannerEntry) -> String? {
        if let s = e.period?.subjectLong, !s.isEmpty { return s }
        if let s = e.appointment?.subject, !s.isEmpty { return s }
        let t = e.title.replacingOccurrences(of: "Klausur", with: "").trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : t
    }

    /// "Klausur: Elektrochemie" gives ["Elektrochemie"], "Integralrechnung, Kurvenscharen" both words.
    static func topics(_ info: String?) -> [String] {
        guard var text = info, !text.isEmpty else { return [] }
        if let colon = text.firstIndex(of: ":"), !text[..<colon].contains(" ") {
            text = String(text[text.index(after: colon)...])
        }
        return text.replacingOccurrences(of: " und ", with: ",")
            .components(separatedBy: CharacterSet(charactersIn: ",;/\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 4 }
    }

    @MainActor
    private static func matches(_ e: PlannerEntry, subject: String, areas: [WikiFolder], wiki: WikiStore) -> [WikiNote] {
        let topics = Self.topics(e.info).map(WikiText.fold)
        // The subject's area: a top folder whose name and the subject contain each other ("Mathe", "Mathematik").
        var mine: [String] = []
        if subject.count >= 3 {
            for f in areas {
                let name = WikiText.fold(f.name)
                if name.contains(subject) || (name.count >= 4 && subject.contains(name)) { mine.append(f.path + "/") }
            }
        }
        let candidates: [WikiNote]
        if !mine.isEmpty {
            candidates = wiki.notes.filter { n in mine.contains { n.path.hasPrefix($0) } }
        } else if !topics.isEmpty {
            candidates = wiki.notes
        } else {
            candidates = []
        }
        func fits(_ n: WikiNote) -> Bool {
            guard !topics.isEmpty else { return false }
            let title = WikiText.fold(n.title)
            let path = WikiText.fold(n.path)
            return topics.contains { t in path.contains(t) || (title.count >= 5 && t.contains(title)) }
        }
        let byTitle: (WikiNote, WikiNote) -> Bool = { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let topical = candidates.filter(fits).sorted(by: byTitle)
        let rest = mine.isEmpty ? [] : candidates.filter { !fits($0) }.sorted(by: byTitle)
        return Array((topical + rest).prefix(4))
    }
}

/// The next exams with the notes to learn from, one tap away.
struct NotesExamsCard: View {
    let items: [ExamNotes]
    let today: String
    let open: (NotesRoute) -> Void
    @ScaledMetric(relativeTo: .title3) private var dateWidth: CGFloat = 40

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader("Für deine Klausuren", systemImage: "pencil.and.list.clipboard")
            ForEach(items) { item in
                if item.id != items.first?.id { Divider().opacity(0.4) }
                exam(item)
            }
        }
        .padding(.vertical, 4)
    }

    private func exam(_ item: ExamNotes) -> some View {
        let e = item.exam
        let tint = PlannerStyle.color(e)
        let weekday = PlannerStyle.weekdayShort[Planner.weekday(e.date) - 1] + "."
        let day = String(Int(e.date.suffix(2)) ?? 0)
        return HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text(weekday)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(tint)
                Text(day)
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
            }
            .frame(width: dateWidth)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Format.dayTitle(e.date))
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(e.title)
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 6)
                    Text(PlannerStyle.countdown(to: e.date, today: today))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(tint)
                }
                .accessibilityElement(children: .combine)
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(item.notes) { n in
                        Button {
                            open(.note(n.path, heading: nil))
                        } label: {
                            Text(n.title)
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.14), in: .capsule)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityHint("Öffnet die Notiz.")
                    }
                }
            }
        }
    }
}

/// The last notes as tiles to swipe through.
struct NotesRecentStrip: View {
    let notes: [WikiNote]
    let open: (NotesRoute) -> Void
    @ScaledMetric(relativeTo: .subheadline) private var tileWidth: CGFloat = 138

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader("Zuletzt geöffnet", systemImage: "clock.arrow.circlepath")
                .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(notes) { n in
                        let area = n.path.split(separator: "/").first.map(String.init) ?? ""
                        Button {
                            open(.note(n.path, heading: nil))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Image(systemName: NotesFolderIcon.symbol(area))
                                    .font(.title3)
                                    .foregroundStyle(Color.accentColor)
                                Text(n.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2, reservesSpace: true)
                                Text(n.folder.isEmpty ? "Wiki" : (n.folder as NSString).lastPathComponent)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: tileWidth, alignment: .leading)
                            .padding(12)
                            .background(Color(uiColor: .tertiarySystemFill), in: .rect(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 20)
            }
        }
    }
}

/// The top folders of the wiki as tiles, two per row.
struct NotesAreaGrid: View {
    let folders: [WikiFolder]
    let total: Int
    let open: (NotesRoute) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2)
        VStack(alignment: .leading, spacing: 12) {
            CardHeader("Bereiche", systemImage: "books.vertical.fill") {
                Text(verbatim: "\(total) offline")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(folders) { f in
                    Button {
                        open(.folder(f.path))
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: NotesFolderIcon.symbol(f.name))
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(f.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                Text(f.count == 1 ? "1 Notiz" : "\(f.count) Notizen")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.accentColor.opacity(0.1), in: .rect(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// A note opened from elsewhere in the app (planner, exams) in its own sheet; links inside it keep working.
struct NoteSheet: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let path: String
    @State private var stack: [NotesRoute] = []

    var body: some View {
        NavigationStack(path: $stack) {
            NoteReader(path: path, heading: nil) { stack.append($0) }
                .navigationDestination(for: NotesRoute.self) { route in
                    switch route {
                    case .folder(let f): NotesFolderView(folder: f)
                    case .note(let p, let h): NoteReader(path: p, heading: h) { stack.append($0) }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Fertig") { dismiss() }
                    }
                }
        }
        .task { store.wiki.loadIfNeeded() }
    }
}

struct NotesStatusRow: View {
    @Environment(Store.self) private var store

    var body: some View {
        let wiki = store.wiki
        HStack(spacing: 12) {
            Image(systemName: wiki.syncing ? "arrow.triangle.2.circlepath" : "books.vertical.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .symbolEffect(.rotate, isActive: wiki.syncing)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(wiki.isEmpty ? "Wiki" : "\(wiki.notes.count) Notizen offline")
                    .font(.subheadline.weight(.semibold))
                Group {
                    if wiki.syncing {
                        Text("Lade Notizen vom PC … \(Int(wiki.progress * 100)) %")
                    } else if let s = wiki.status {
                        Text(s)
                    } else if let g = wiki.generatedAt {
                        Text("Stand vom PC: \(Format.relative(g))")
                    } else {
                        Text("Noch kein Stand vom PC")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct NoteRow: View {
    let note: WikiNote
    var showFolder: Bool
    var snippet: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(note.title)
                .font(.body)
                .lineLimit(2)
            if showFolder && !note.folder.isEmpty {
                Text(note.folder.replacingOccurrences(of: "/", with: " › "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let snippet {
                Text(snippet)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, 2)
    }
}

struct NotesSearchResults: View {
    @Environment(Store.self) private var store
    let query: String

    var body: some View {
        let hits = store.wiki.search(query)
        List {
            if !store.wiki.searchReady {
                Text("Volltext wird vorbereitet, bis dahin nur Titel.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(hits) { h in
                NavigationLink(value: NotesRoute.note(h.note.path, heading: nil)) {
                    NoteRow(note: h.note, showFolder: true, snippet: h.snippet)
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if hits.isEmpty { ContentUnavailableView.search(text: query) }
        }
    }
}

struct NotesFolderView: View {
    @Environment(Store.self) private var store
    let folder: String

    var body: some View {
        let c = store.wiki.children(of: folder)
        List {
            if !c.folders.isEmpty {
                Section {
                    ForEach(c.folders) { f in
                        NavigationLink(value: NotesRoute.folder(f.path)) {
                            Label {
                                LabeledContent(f.name, value: "\(f.count)")
                            } icon: {
                                Image(systemName: "folder").foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
            Section {
                ForEach(c.notes) { n in
                    NavigationLink(value: NotesRoute.note(n.path, heading: nil)) { NoteRow(note: n, showFolder: false) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle((folder as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct NoteReader: View {
    @Environment(Store.self) private var store
    let path: String
    let heading: String?
    let push: (NotesRoute) -> Void
    @State private var web: WKWebView?
    @State private var shared: SharedFile?
    @State private var exporting = false

    var body: some View {
        let wiki = store.wiki
        let title = WikiText.title(path)
        let raw = wiki.markdown(path)
        let parts = WikiText.split(raw ?? "")
        let payload = NotePayload(md: parts.body, path: path, title: title, folder: WikiText.folder(path).replacingOccurrences(of: "/", with: " › "),
                                  tags: WikiText.tags(parts.frontmatter), heading: heading)
        Group {
            if raw == nil {
                ContentUnavailableView("Notiz nicht gefunden", systemImage: "doc.questionmark",
                                       description: Text("Sie wurde in Obsidian verschoben oder gelöscht."))
            } else {
                NoteWebView(payload: payload, lookup: { target, from in
                    guard let p = wiki.resolver.resolve(target, from: from.isEmpty ? path : from) else { return nil }
                    return wiki.data(p)
                }, onOpen: open, onReady: { w in Task { @MainActor in web = w } })
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .background(Color(uiColor: .systemBackground))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        exportPDF(title: title)
                    } label: {
                        Label("Als PDF teilen", systemImage: "doc.richtext")
                    }
                    .disabled(web == nil)
                    Button {
                        if let raw, let url = NoteExport.markdown(raw, title: title) { shared = SharedFile(url: url) }
                    } label: {
                        Label("Als Markdown teilen", systemImage: "doc.plaintext")
                    }
                } label: {
                    if exporting { ProgressView() } else { Label("Teilen", systemImage: "square.and.arrow.up") }
                }
            }
        }
        .sheet(item: $shared) { f in
            ShareSheet(items: [f.url])
                .presentationDetents([.medium, .large])
        }
        .onAppear { NotesRecents.add(path) }
    }

    private func open(_ target: String) {
        let heading = target.firstIndex(of: "#").map { String(target[target.index(after: $0)...]) }
        guard let p = store.wiki.resolver.resolve(target, from: path) else {
            store.flash("„\(target)“ ist nicht im Wiki")
            return
        }
        if p.lowercased().hasSuffix(".md") { push(.note(p, heading: heading)) }
    }

    private func exportPDF(title: String) {
        guard let web, !exporting else { return }
        exporting = true
        Task { @MainActor in
            if let url = await NoteExport.pdf(from: web, title: title) { shared = SharedFile(url: url) }
            exporting = false
        }
    }
}
