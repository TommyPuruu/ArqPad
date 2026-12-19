#if os(macOS)
import AppKit
import SwiftData
import SwiftUI

// MARK: - Ricerca (⌘K)

struct SearchPalette: View {
    @Environment(Workspace.self) private var workspace
    @State private var query = ""
    @State private var selection = 0
    @State private var focus: FocusRequest? = FocusRequest(target: .search)
    // Filtri e ordinamento
    @State private var tagFilter: Set<String> = []
    @State private var colorFilter: Set<ColorTag> = []
    @State private var createdRange = DateRange.any
    @State private var editedRange = DateRange.any
    @AppStorage("searchSort") private var sort = SearchSort.edited.rawValue
    @AppStorage("searchAscending") private var ascending = false
    // Selezione multipla
    @State private var selecting = false
    @State private var picked: Set<UUID> = []
    @State private var confirmTrash = false

    enum SearchSort: String, CaseIterable {
        case relevance, title, created, edited
        var name: String {
            switch self {
            case .relevance: "Pertinenza"
            case .title: "Titolo"
            case .created: "Data di creazione"
            case .edited: "Data di modifica"
            }
        }
    }

    enum DateRange: String, CaseIterable {
        case any, today, week, month, year
        var name: String {
            switch self {
            case .any: "Qualsiasi data"
            case .today: "Oggi"
            case .week: "Ultimi 7 giorni"
            case .month: "Ultimi 30 giorni"
            case .year: "Ultimo anno"
            }
        }
        func contains(_ date: Date) -> Bool {
            let cal = Calendar.current
            switch self {
            case .any: return true
            case .today: return cal.isDateInToday(date)
            case .week: return date > Date().addingTimeInterval(-7 * 86400)
            case .month: return date > Date().addingTimeInterval(-30 * 86400)
            case .year: return date > Date().addingTimeInterval(-365 * 86400)
            }
        }
    }

    private var hasFilters: Bool { !tagFilter.isEmpty || !colorFilter.isEmpty || createdRange != .any || editedRange != .any }

    private var results: [Page] {
        var pages = workspace.allPages().filter { !$0.isEffectivelyTrashed && !$0.isTeamspace }
        var q = query.trimmingCharacters(in: .whitespaces)
        // "#tag" nella ricerca filtra per tag, come in Note.
        var typedTags = Set<String>()
        for word in q.split(separator: " ") where word.hasPrefix("#") && word.count > 1 {
            typedTags.insert(String(word.dropFirst()).lowercased())
        }
        if !typedTags.isEmpty {
            q = q.split(separator: " ").filter { !$0.hasPrefix("#") }.joined(separator: " ")
        }
        let wantedTags = tagFilter.union(typedTags)
        if !wantedTags.isEmpty {
            pages = pages.filter { page in
                let tags = Set(page.hashtags)
                return wantedTags.allSatisfy { wanted in tags.contains { $0.hasPrefix(wanted) } }
            }
        }
        if !colorFilter.isEmpty { pages = pages.filter { !colorFilter.isDisjoint(with: $0.colorTags) } }
        if createdRange != .any { pages = pages.filter { createdRange.contains($0.createdAt) } }
        if editedRange != .any { pages = pages.filter { editedRange.contains($0.updatedAt) } }

        var titleHit = Set<UUID>()
        if !q.isEmpty {
            pages = pages.filter { page in
                if page.displayTitle.localizedCaseInsensitiveContains(q) { titleHit.insert(page.id); return true }
                return page.plainText.localizedCaseInsensitiveContains(q)
            }
        }
        let mode = SearchSort(rawValue: sort) ?? .edited
        let sorted: [Page]
        switch mode {
        case .relevance:
            sorted = pages.sorted { a, b in
                let ta = titleHit.contains(a.id), tb = titleHit.contains(b.id)
                if ta != tb { return ta }
                return (a.lastOpenedAt ?? a.updatedAt) > (b.lastOpenedAt ?? b.updatedAt)
            }
            return sorted
        case .title:
            sorted = pages.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
            return ascending ? sorted : sorted.reversed()
        case .created:
            sorted = pages.sorted { $0.createdAt < $1.createdAt }
            return ascending ? sorted : sorted.reversed()
        case .edited:
            sorted = pages.sorted { $0.updatedAt < $1.updatedAt }
            return ascending ? sorted : sorted.reversed()
        }
    }

    var body: some View {
        let results = self.results
        palette(results)
            .onAppear {
                // Quello che si è scritto nel campo Cerca o il tag scelto nella barra laterale.
                if !workspace.searchSeed.isEmpty { query = workspace.searchSeed; workspace.searchSeed = "" }
                if let tag = workspace.searchTagSeed { tagFilter = [tag]; workspace.searchTagSeed = nil }
            }
    }

    private func palette(_ results: [Page]) -> some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.12)
                .ignoresSafeArea()
                .onTapGesture { close() }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.secondaryText)
                    EditableText(
                        text: query,
                        style: TextStyle(font: .systemFont(ofSize: 20), color: Palette.text, lineSpacing: 0),
                        placeholder: "Cerca, #tag o vai a una pagina…",
                        alwaysShowPlaceholder: true,
                        singleLine: true,
                        focusRequest: focus,
                        onChange: { text, _, _ in
                            query = text.replacingOccurrences(of: "\n", with: "")
                            selection = 0
                        },
                        onCommand: { command in
                            switch command {
                            case .up:
                                selection = max(0, selection - 1)
                                return true
                            case .down:
                                selection = min(max(results.count - 1, 0), selection + 1)
                                return true
                            case .returnKey, .commandReturn:
                                if results.indices.contains(selection) {
                                    let newTab: Bool = if case .commandReturn = command { true } else { false }
                                    activate(results[selection], newTab: newTab)
                                }
                                return true
                            case .escape:
                                close()
                                return true
                            case .tab, .shiftTab, .shiftReturn:
                                return true
                            default:
                                return false
                            }
                        },
                        onFocusHandled: { _ in focus = nil }
                    )
                    Button(selecting ? "Fine" : "Seleziona") {
                        selecting.toggle()
                        if !selecting { picked = [] }
                    }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.small)
                    .help("Seleziona più pagine per assegnare tag o eliminarle")
                }
                .padding(.horizontal, 20)
                .frame(height: 60)

                filterBar
                    .padding(.bottom, 4)

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            Text(resultsTitle(results.count))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.secondaryText)
                                .padding(.horizontal, 12)
                                .padding(.top, 6)
                                .padding(.bottom, 4)
                            if results.isEmpty {
                                Text("Nessun risultato")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Theme.secondaryText)
                                    .padding(10)
                            }
                            ForEach(Array(results.enumerated()), id: \.element.id) { index, page in
                                HStack(spacing: 6) {
                                    if selecting {
                                        Image(systemName: picked.contains(page.id) ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 16))
                                            .foregroundStyle(picked.contains(page.id) ? Theme.accent : Theme.tertiaryText)
                                            .padding(.leading, 6)
                                    }
                                    SearchResultRow(page: page, query: query, selected: index == selection)
                                }
                                .id(page.id)
                                .contentShape(Rectangle())
                                .onHover { if $0 { selection = index } }
                                .onTapGesture { activate(page, newTab: NSEvent.modifierFlags.contains(.command)) }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                    }
                    .scrollIndicators(.never)
                    .frame(maxHeight: 420)
                    .onChange(of: selection) { _, value in
                        let list = results
                        if list.indices.contains(value) { proxy.scrollTo(list[value].id) }
                    }
                }

                Divider().opacity(0.5)
                if selecting {
                    HStack(spacing: 10) {
                        Text(picked.count == 1 ? "1 selezionata" : "\(picked.count) selezionate")
                            .font(.system(size: 12, weight: .medium))
                        Button(picked.count == results.count && !results.isEmpty ? "Deseleziona tutto" : "Seleziona tutto") {
                            if picked.count == results.count { picked = [] } else { picked = Set(results.map(\.id)) }
                        }
                        .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.accent)
                        Spacer()
                        Menu { TagMenuItems(pages: pickedPages) } label: { Label("Tag", systemImage: "tag") }
                            .menuStyle(.button).controlSize(.small).fixedSize().disabled(picked.isEmpty)
                        Button(role: .destructive) { confirmTrash = true } label: { Label("Sposta nel cestino", systemImage: "trash") }
                            .controlSize(.small).disabled(picked.isEmpty)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                } else {
                    HStack(spacing: 16) {
                        keyHint(["↑", "↓"], "Scegli")
                        keyHint(["↩"], "Apri")
                        keyHint(["⌘", "↩"], "Apri in una nuova scheda")
                        Spacer()
                        keyHint(["esc"], "Chiudi")
                    }
                    .padding(.horizontal, 20)
                    .frame(height: 36)
                }
            }
            .frame(width: 660)
            .fixedSize(horizontal: false, vertical: true)
            // Vetro di macOS 26, come Spotlight e i pannelli di sistema.
            .glassEffect(.regular, in: .rect(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 40, y: 18)
            .padding(.top, 64)
        }
        .confirmationDialog(picked.count == 1 ? "Spostare 1 pagina nel cestino?" : "Spostare \(picked.count) pagine nel cestino?", isPresented: $confirmTrash) {
            Button("Sposta nel cestino", role: .destructive) {
                for page in pickedPages { workspace.trash(page) }
                picked = []
            }
        } message: {
            Text("Potrai ripristinarle dal Cestino.")
        }
    }

    private var pickedPages: [Page] { workspace.allPages().filter { picked.contains($0.id) } }

    private func resultsTitle(_ count: Int) -> String {
        let base = query.isEmpty && !hasFilters ? "Tutte le pagine" : "Risultati"
        return "\(base) · \(count)"
    }

    // MARK: Barra dei filtri

    private var filterBar: some View {
        let tags = workspace.allHashtags()
        return ScrollView(.horizontal) {
            HStack(spacing: 6) {
                NativeMenuButton {
                    var entries: [MenuEntry] = SearchSort.allCases.map { option in
                        .item(option.name, checked: sort == option.rawValue) { sort = option.rawValue }
                    }
                    if sort != SearchSort.relevance.rawValue {
                        entries += [.separator,
                                    .item("Crescente", checked: ascending) { ascending = true },
                                    .item("Decrescente", checked: !ascending) { ascending = false }]
                    }
                    return entries
                } label: {
                    filterLabel("arrow.up.arrow.down", (SearchSort(rawValue: sort) ?? .edited).name + (sort == SearchSort.relevance.rawValue ? "" : (ascending ? " ↑" : " ↓")), active: false)
                }
.buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).fixedSize()

                NativeMenuButton {
                    var entries: [MenuEntry] = tags.isEmpty ? [.note("Nessun #tag: scrivi #parola in una pagina")] : []
                    for item in tags {
                        let tag = item.tag
                        entries.append(.item("#\(tag)  (\(item.count))", checked: tagFilter.contains(tag)) {
                            if tagFilter.contains(tag) { tagFilter.remove(tag) } else { tagFilter.insert(tag) }
                        })
                    }
                    if !tagFilter.isEmpty { entries += [.separator, .item("Rimuovi filtro tag") { tagFilter = [] }] }
                    return entries
                } label: {
                    filterLabel("number", tagFilter.isEmpty ? "Tag" : tagFilter.sorted().map { "#" + $0 }.joined(separator: " "), active: !tagFilter.isEmpty)
                }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint((tagFilter.isEmpty ? nil : Theme.accent)).fixedSize()

                dateMenu("Creata", "calendar.badge.plus", $createdRange)
                dateMenu("Modificata", "clock", $editedRange)

                if hasFilters {
                    Button("Azzera") {
                        tagFilter = []; colorFilter = []; createdRange = .any; editedRange = .any
                    }
                    .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.accent).padding(.leading, 4)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 6)
        }
        .scrollIndicators(.never)
    }

    private func dateMenu(_ title: String, _ symbol: String, _ range: Binding<DateRange>) -> some View {
        NativeMenuButton {
            DateRange.allCases.map { option in
                .item(option.name, checked: range.wrappedValue == option) { range.wrappedValue = option }
            }
        } label: {
            filterLabel(symbol, range.wrappedValue == .any ? title : "\(title): \(range.wrappedValue.name.lowercased())", active: range.wrappedValue != .any)
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule).tint((range.wrappedValue == .any ? nil : Theme.accent)).fixedSize()
    }

    /// Etichetta di un filtro: il menu è un pulsante in vetro di sistema, nel colore del tema quando è attivo.
    private func filterLabel(_ symbol: String, _ title: String, active: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 11, weight: .medium))
            Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).opacity(0.7)
        }
    }

    private func keyHint(_ keys: [String], _ title: String) -> some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 5).frame(minWidth: 18, minHeight: 18)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.chip))
            }
            Text(title).font(.system(size: 11))
        }
        .foregroundStyle(Theme.secondaryText)
    }

    private func activate(_ page: Page, newTab: Bool) {
        if selecting {
            if picked.contains(page.id) { picked.remove(page.id) } else { picked.insert(page.id) }
        } else {
            open(page, newTab: newTab)
        }
    }

    private func open(_ page: Page, newTab: Bool) {
        workspace.open(page, newTab: newTab)
        close()
    }

    private func close() {
        workspace.isSearchPresented = false
    }
}

struct SearchResultRow: View {
    let page: Page
    let query: String
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            PageGlyph(page: page, size: 16)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.chip))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(page.displayTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    ForEach(page.hashtags.prefix(3), id: \.self) { tag in
                        Text("#" + tag)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(nsColor: Palette.hashtag))
                    }
                }
                if let snippet {
                    Text(snippet)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if !page.pathAncestors.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "folder").font(.system(size: 10))
                    Text(page.pathAncestors.map(\.displayTitle).joined(separator: " › ")).lineLimit(1)
                }
                .font(.system(size: 11))
                .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? Theme.accent.opacity(0.28) : .clear))
        .contentShape(Rectangle())
    }

    /// Frase in cui compare la parola cercata, con la parola in grassetto e le formule come "…".
    private var snippet: AttributedString? {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, !page.displayTitle.localizedCaseInsensitiveContains(q),
              let block = page.sortedBlocks.first(where: { $0.text.localizedCaseInsensitiveContains(q) }) else { return nil }
        var text = block.text.replacingOccurrences(of: "\u{FFFC}", with: "…")
            .replacingOccurrences(of: "\n", with: " ")
        if let range = text.range(of: q, options: .caseInsensitive), text.distance(from: text.startIndex, to: range.lowerBound) > 40 {
            let start = text.index(range.lowerBound, offsetBy: -30)
            text = "…" + text[start...]
        }
        var result = AttributedString(text)
        if let range = result.range(of: q, options: .caseInsensitive) {
            result[range].font = .system(size: 12, weight: .semibold)
            result[range].foregroundColor = Theme.text
        }
        return result
    }
}

// MARK: - Cestino

struct TrashView: View {
    @Environment(Workspace.self) private var workspace
    @Query(filter: #Predicate<Page> { $0.isTrashed == true }, sort: \Page.updatedAt, order: .reverse) private var allTrashed: [Page]
    /// Il cestino dello spazio aperto, più gli spazi eliminati (visibili da ogni spazio).
    private var trashed: [Page] { allTrashed.filter { $0.isTeamspace || workspace.isInCurrentSpace($0) } }
    @State private var filter = ""
    @State private var pageToDelete: Page?
    @State private var confirmEmpty = false
    @State private var selecting = false
    @State private var picked: Set<UUID> = []
    @State private var confirmDeletePicked = false

    private var visible: [Page] {
        trashed.filter { filter.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Eliminati di recente").font(.system(size: 15, weight: .bold))
                Spacer()
                Button(selecting ? "Fine" : "Seleziona") { selecting.toggle(); picked = [] }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.small).disabled(trashed.isEmpty)
            }
            .padding(.horizontal, 16).padding(.top, 14)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
                TextField("Cerca nel cestino", text: $filter).textFieldStyle(.plain)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(Color(nsColor: .quaternarySystemFill)))
            .padding(.horizontal, 12).padding(.vertical, 10)
            if visible.isEmpty {
                ContentUnavailableView(trashed.isEmpty ? "Il cestino è vuoto" : "Nessun risultato",
                                       systemImage: trashed.isEmpty ? "trash" : "magnifyingglass")
                    .frame(minHeight: 160)
            } else {
                ScrollView {
                    VStack(spacing: 1) {
                        ForEach(visible, id: \.id) { page in
                            HStack(spacing: 8) {
                                if selecting {
                                    Image(systemName: picked.contains(page.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(picked.contains(page.id) ? Theme.accent : Theme.tertiaryText)
                                }
                                PageGlyph(page: page)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(page.displayTitle).font(.system(size: 14)).lineLimit(1)
                                    if let parent = page.parent {
                                        Text(parent.displayTitle).font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                                    }
                                }
                                Spacer()
                                GhostIconButton(systemName: "arrow.uturn.backward", size: 13, help: "Ripristina") {
                                    workspace.restore(page)
                                }
                                GhostIconButton(systemName: "trash", size: 13, help: "Elimina definitivamente") {
                                    pageToDelete = page
                                }
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 40)
                            .menuRowBackground(picked.contains(page.id))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                guard selecting else { return }
                                if picked.contains(page.id) { picked.remove(page.id) } else { picked.insert(page.id) }
                            }
                            .hoverBackground(cornerRadius: 8)
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 320)
            }
            Divider()
            HStack {
                if selecting {
                    Text(picked.count == 1 ? "1 selezionata" : "\(picked.count) selezionate").font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button("Ripristina") {
                        for page in trashed where picked.contains(page.id) { workspace.restore(page) }
                        picked = []
                    }
                    .disabled(picked.isEmpty)
                    Button("Elimina", role: .destructive) { confirmDeletePicked = true }
                        .disabled(picked.isEmpty)
                } else {
                    Text("Le pagine nel cestino restano finché non le elimini.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiaryText)
                    Spacer()
                    Button("Svuota", role: .destructive) { confirmEmpty = true }
                        .disabled(trashed.isEmpty)
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .frame(width: 400)
        .confirmationDialog("Eliminare definitivamente questa pagina?", isPresented: Binding(get: { pageToDelete != nil }, set: { if !$0 { pageToDelete = nil } })) {
            Button("Elimina definitivamente", role: .destructive) {
                if let page = pageToDelete { workspace.deletePermanently(page) }
                pageToDelete = nil
            }
        } message: {
            Text("Non potrai recuperarla.")
        }
        .confirmationDialog(picked.count == 1 ? "Eliminare definitivamente 1 pagina?" : "Eliminare definitivamente \(picked.count) pagine?", isPresented: $confirmDeletePicked) {
            Button("Elimina definitivamente", role: .destructive) {
                for page in trashed where picked.contains(page.id) { workspace.deletePermanently(page) }
                picked = []
            }
        } message: {
            Text("Non potrai recuperarle.")
        }
        .confirmationDialog("Svuotare il cestino?", isPresented: $confirmEmpty) {
            Button("Elimina tutto definitivamente", role: .destructive) { workspace.emptyTrash() }
        } message: {
            Text("Tutte le pagine nel cestino verranno eliminate per sempre.")
        }
    }
}

// MARK: - Impostazioni

/// Impostazioni nello stile di macOS: modulo raggruppato, come le impostazioni di Note.
struct SettingsView: View {
    @AppStorage("sidebarShowFavorites") private var sidebarShowFavorites = true
    @AppStorage("sidebarShowTrash") private var sidebarShowTrash = true
    @AppStorage("sidebarShowTags") private var sidebarShowTags = true
    @AppStorage("sidebarSort") private var sidebarSort = "manual"
    @AppStorage("sidebarLimit") private var sidebarLimit = 0
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("folderViewStyle") private var folderViewStyle = "list"
    @AppStorage("showFolderList") private var showFolderList = true
    @AppStorage("workspaceName") private var workspaceName = ""
    @AppStorage("studentMode") private var studentMode = false
    @AppStorage(ThemeColor.key) private var themeColor = ThemeColor.multicolor.rawValue

    var body: some View {
        Form {
            Section("Aspetto") {
                Picker("Tema", selection: $appearance) {
                    Text("Automatico").tag("system")
                    Text("Chiaro").tag("light")
                    Text("Scuro").tag("dark")
                }
                .pickerStyle(.segmented)
                LabeledContent("Colore") {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(ThemeColor.allCases) { color in
                            ThemeColorSwatch(color: color, selected: themeColor == color.rawValue) { themeColor = color.rawValue }
                        }
                    }
                }
            }
            Section {
                Toggle("Modalità studente", isOn: $studentMode)
            } header: {
                Text("Studio")
            } footer: {
                Text("Mostra la Dashboard nella barra laterale, le materie con il loro avanzamento, lo stato degli argomenti nelle pagine e i materiali di studio (flashcard, quiz, esercizi…). I materiali li prepara il tutor qui sotto.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if studentMode { NotesPipelineSettings() }
            Section("Cartelle") {
                Picker("Mostra le pagine come", selection: $folderViewStyle) {
                    Label("Elenco", systemImage: "list.bullet").tag("list")
                    Label("Galleria", systemImage: "square.grid.2x2").tag("gallery")
                }
                Toggle("Mostra l'elenco accanto alla pagina aperta", isOn: $showFolderList)
            }
            Section("Barra laterale") {
                Toggle("Preferiti", isOn: $sidebarShowFavorites)
                Toggle("Eliminati di recente", isOn: $sidebarShowTrash)
                Toggle("Tag", isOn: $sidebarShowTags)
                Picker("Ordina le pagine", selection: $sidebarSort) {
                    Text("A mano (trascinando)").tag("manual")
                    Text("Ultima modifica").tag("edited")
                    Text("Nome").tag("title")
                }
                Picker("Mostra in Privato", selection: $sidebarLimit) {
                    Text("Tutte le pagine").tag(0)
                    Text("5 pagine").tag(5)
                    Text("10 pagine").tag(10)
                    Text("20 pagine").tag(20)
                }
            }
            TutorSettingsSection()
            SyncSettingsSection()
            BackupSettingsSection()
            Section("Spazio di lavoro") {
                TextField("Nome", text: $workspaceName, prompt: Text("Quaderno di \(UserName.first ?? "te")"))
            }
        }
        .formStyle(.grouped)
        // Più alta che larga, come le impostazioni di sistema; si può ridimensionare.
        .frame(minWidth: 440, idealWidth: 500, maxWidth: .infinity, minHeight: 520, idealHeight: 760, maxHeight: .infinity)
        .background(ResizableWindow())
    }
}

/// Pallino del colore come in Impostazioni di Sistema, con il nome sotto quello scelto.
private struct ThemeColorSwatch: View {
    let color: ThemeColor
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    if color == .multicolor {
                        Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .pink, .red], center: .center))
                    } else {
                        Circle().fill(Color(color.nsColor))
                    }
                }
                .frame(width: 20, height: 20)
                .overlay(Circle().strokeBorder(.black.opacity(0.12)))
                .padding(3)
                .overlay(Circle().strokeBorder(selected ? Color(color.nsColor) : .clear, lineWidth: 2))
                Text(color.name).font(.system(size: 10)).foregroundStyle(.secondary)
                    .opacity(selected ? 1 : 0)
                    .fixedSize()
                    .frame(width: 26)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(color.name)
        .accessibilityLabel(color.name)
    }
}

/// Impostazioni → Backup: cartella, frequenza, backup manuale e ripristino.
struct BackupSettingsSection: View {
    @Environment(Workspace.self) private var workspace
    @State private var backup = BackupManager.shared
    @State private var restoreCandidate: URL?
    @State private var message: String?

    var body: some View {
        Section {
            LabeledContent("Cartella") {
                HStack {
                    Text(backup.folderPath.map { URL(filePath: $0).lastPathComponent } ?? "Nessuna")
                        .foregroundStyle(backup.folderPath == nil ? .secondary : .primary)
                        .lineLimit(1).truncationMode(.middle)
                        .help(backup.folderPath ?? "")
                    Button("Scegli…") { chooseFolder() }
                }
            }
            Toggle("Backup automatico ogni giorno", isOn: Binding(get: { backup.automatic }, set: { backup.automatic = $0 }))
                .disabled(backup.folderPath == nil)
            Picker("Copie da tenere", selection: Binding(get: { backup.keep }, set: { backup.keep = $0 })) {
                ForEach([3, 5, 10, 20, 30], id: \.self) { Text("\($0)").tag($0) }
            }
            .disabled(backup.folderPath == nil)
            LabeledContent("Ultimo backup") {
                Text(backup.lastBackup.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Mai")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button(backup.isRunning ? "Backup in corso…" : "Fai un backup ora") {
                    if let url = backup.backupNow(workspace) { message = "Backup salvato in \(url.lastPathComponent)." }
                }
                .disabled(backup.folderPath == nil || backup.isRunning)
                Menu("Ripristina…") {
                    let list = backup.backups()
                    ForEach(list, id: \.self) { url in
                        Button(url.lastPathComponent.replacingOccurrences(of: "Quaderno ", with: "")) { restoreCandidate = url }
                    }
                    if list.isEmpty { Text("Nessun backup in questa cartella") }
                    Divider()
                    Button("Scegli un altro backup…") { chooseBackup() }
                }
                .fixedSize()
                Spacer()
                if let path = backup.folderPath {
                    Button("Mostra nel Finder") { NSWorkspace.shared.open(URL(filePath: path)) }
                }
            }
            if let error = backup.lastError {
                Text(error).font(.callout).foregroundStyle(.red)
            } else if let message {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("Ogni backup contiene tutto il contenuto e le pagine in Markdown. Va bene anche un disco esterno.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .confirmationDialog("Ripristinare il backup del \(restoreCandidate?.lastPathComponent.replacingOccurrences(of: "Quaderno ", with: "") ?? "")?",
                            isPresented: Binding(get: { restoreCandidate != nil }, set: { if !$0 { restoreCandidate = nil } })) {
            Button("Ripristina e riavvia", role: .destructive) {
                if let url = restoreCandidate { backup.scheduleRestore(from: url) }
            }
        } message: {
            Text("ArqPad si riavvia con il contenuto del backup. Il contenuto attuale non va perso: viene messo nella cartella dei backup come \"Prima del ripristino\".")
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Usa questa cartella"
        panel.message = "Scegli dove salvare i backup di ArqPad (anche su un disco esterno)."
        if panel.runModal() == .OK, let url = panel.url { backup.folderPath = url.path; backup.lastError = nil }
    }

    private func chooseBackup() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Ripristina"
        panel.message = "Scegli la cartella di un backup di ArqPad (contiene Quaderno.store)."
        if panel.runModal() == .OK, let url = panel.url {
            if FileManager.default.fileExists(atPath: url.appending(path: "Quaderno.store").path) {
                restoreCandidate = url
            } else {
                backup.lastError = "Questa cartella non contiene un backup di ArqPad."
            }
        }
    }
}

/// Impostazioni → Tutor AI.
struct TutorSettingsSection: View {
    @AppStorage("tutorEnabled") private var enabled = false
    @AppStorage("tutorClaudePath") private var customPath = ""
    @State private var found: String?

    var body: some View {
        Section {
            Toggle("Mostra il tutor", isOn: $enabled)
            LabeledContent("Claude Code") {
                if let found {
                    Label("Trovato", systemImage: "checkmark.circle.fill").foregroundStyle(.green).help(found)
                } else {
                    Label("Non installato", systemImage: "xmark.circle").foregroundStyle(.secondary)
                }
            }
            TextField("Percorso di Claude Code (facoltativo)", text: $customPath, prompt: Text("automatico"))
                .onSubmit { found = TutorController.claudePath() }
        } header: {
            Text("Tutor AI")
        } footer: {
            Text("Il tutor usa il tuo abbonamento Claude tramite Claude Code: installalo e fai l'accesso una volta dal Terminale con il comando claude. Legge solo gli appunti dello spazio aperto e non ha accesso agli altri file del Mac.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .onAppear { found = TutorController.claudePath() }
        .onChange(of: customPath) { _, _ in found = TutorController.claudePath() }
    }
}

/// Rende ridimensionabile la finestra che la contiene (la finestra Impostazioni di SwiftUI nasce fissa).
struct ResizableWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.styleMask.insert(.resizable)
            window.minSize = NSSize(width: 440, height: 520)
            if window.frame.height < 700 {
                var frame = window.frame
                let height: CGFloat = 760
                frame.origin.y -= height - frame.height
                frame.size = NSSize(width: 500, height: height)
                window.setFrame(frame, display: true)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
#endif
