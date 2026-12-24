#if os(macOS)
import SwiftData
import SwiftUI

struct RootView: View {
    @AppStorage("tutorEnabled") private var tutorOn = false
    @AppStorage("studentMode") private var studentMode = false
    /// Il tutor c'è se è acceso in Impostazioni o se è attiva la modalità studente.
    private var tutorEnabled: Bool { tutorOn || studentMode }
    @Environment(Workspace.self) private var workspace
    @AppStorage("showFolderList") private var showFolderList = true
    @AppStorage("folderViewStyle") private var folderViewStyle = "list"
    @State private var showMore = false
    @State private var showHistory = false
    @State private var showComments = false
    @AppStorage("tutorPanelWidth") private var tutorWidth = 380.0

    var body: some View {
        NavigationSplitView(columnVisibility: sidebarVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 220, ideal: 264, max: 400)
        } detail: {
            GeometryReader { geo in
            let detailWidth = geo.size.width
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if workspace.tabs.count > 1, !workspace.boardOnly { TabBar() }
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                // Come in Note: la riga aperta compare in una colonna a destra, accanto al database.
                PeekColumn()
                if tutorEnabled && workspace.tutorVisible && !workspace.route.isSubject && !workspace.boardOnly {
                    PanelResizeHandle(width: $tutorWidth, range: 300...max(300, detailWidth - 420))
                    // Ogni pagina ha la sua chat; fuori dalle pagine c'è quella generale.
                    // La pagina tiene sempre almeno 420 punti: il pannello si stringe se la finestra è piccola.
                    TutorPanel(tutor: workspace.currentTutor, scope: workspace.currentTutorScope)
                        .frame(width: min(tutorWidth, max(280, detailWidth - 420)))
                        .transition(.move(edge: .trailing))
                }
            }
            .frame(width: detailWidth, height: geo.size.height)
            }
            .background(Theme.background)
            .navigationTitle(barTitle)
            // Dashboard e materia hanno già il titolo grande nella pagina: nella barra sarebbe un doppione.
            .toolbar(removing: titleInPage ? .title : nil)
            .navigationSubtitle(barSubtitle)
            .toolbar { toolbarContent }
            .toolbarVisibility(workspace.boardOnly ? .hidden : .automatic, for: .windowToolbar)
        }
        .focusedSceneValue(\.activeWorkspace, workspace)
        .overlay { PeekOverlay() }
        .overlay(alignment: .bottom) {
            if let toast = workspace.toast {
                Text(toast)
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 16).frame(height: 36)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: workspace.toast)
        .overlay {
            if workspace.isSearchPresented {
                SearchPalette()
                    .transition(.opacity)
            }
        }
    }

    private var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { workspace.sidebarVisible ? .all : .detailOnly },
            set: { workspace.sidebarVisible = $0 != .detailOnly }
        )
    }

    private func listShown(for page: Page) -> Bool {
        folderViewStyle == "list" && showFolderList && !workspace.folderListCollapsed && page.parent?.isFolder == true
    }

    /// Siamo dentro una cartella: si può scegliere elenco o galleria.
    private var folderContext: Bool {
        guard let page = currentPage else { return false }
        return page.isFolder || page.parent?.isFolder == true
    }

    private var currentPage: Page? {
        if case .page(let id) = workspace.route, let page = workspace.page(with: id), !page.isEffectivelyTrashed { return page }
        return nil
    }

    private var titleInPage: Bool { workspace.route == .dashboard || workspace.route.isSubject }

    /// Titolo e sottotitolo come in Note: la cartella e quante pagine contiene, oppure la pagina.
    private var barTitle: String {
        switch workspace.route {
        case .home: return "Home"
        case .library: return "Libreria"
        case .dashboard: return "Dashboard"
        case .subject(let id): return workspace.subjectWith(id)?.name ?? "Materia"
        case .page:
            guard let page = currentPage else { return "ArqPad" }
            if page.isFolder { return page.displayTitle }
            if listShown(for: page), let folder = page.parent { return folder.displayTitle }
            return page.displayTitle
        }
    }

    private var barSubtitle: String {
        guard let page = currentPage else { return "" }
        let folderShown: Page? = page.isFolder ? page : (listShown(for: page) ? page.parent : nil)
        if let folder = folderShown {
            let count = folder.visibleChildren.count
            return count == 1 ? "1 pagina" : "\(count) pagine"
        }
        if page.isDatabase { return "Database" }
        return page.pathAncestors.map(\.displayTitle).joined(separator: " › ").nonEmpty ?? (page.teamspace?.displayTitle ?? "Privato")
    }

    // MARK: Barra strumenti (come Note: gruppi a capsula di vetro)

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { workspace.goBack() } label: { Label("Indietro", systemImage: "chevron.left") }
                .disabled(!workspace.activeTab.canGoBack).help("Indietro (⌘[)")
            Button { workspace.goForward() } label: { Label("Avanti", systemImage: "chevron.right") }
                .disabled(!workspace.activeTab.canGoForward).help("Avanti (⌘])")
        }
        if folderContext {
            ToolbarItemGroup(placement: .navigation) {
                if folderViewStyle == "list", showFolderList, workspace.folderListCollapsed, currentPage?.isFolder == false {
                    Button { withAnimation(.easeOut(duration: 0.2)) { workspace.folderListCollapsed = false } } label: {
                        Label("Mostra l'elenco", systemImage: "sidebar.squares.left")
                    }
                    .help("Mostra l'elenco delle pagine della cartella")
                }
                Picker("Vista", selection: Binding(get: { folderViewStyle }, set: { style in
                    folderViewStyle = style
                    // In galleria si torna alla cartella, come in Note.
                    if style == "gallery", let page = currentPage, !page.isFolder, let folder = page.parent { workspace.open(folder) }
                    if style == "list" { workspace.folderListCollapsed = false }
                })) {
                    Label("Elenco", systemImage: "list.bullet").tag("list")
                    Label("Galleria", systemImage: "square.grid.2x2").tag("gallery")
                }
                .pickerStyle(.segmented)
                .help("Visualizza come elenco o galleria")
            }
        }
        // Senza titolo niente spinge a destra i comandi: lo fa questo spazio.
        if titleInPage { ToolbarSpacer(.flexible) }
        ToolbarItem {
            Button { newPage() } label: { Label("Nuova pagina", systemImage: "square.and.pencil") }
                .help("Nuova pagina (⌘N)")
        }
        ToolbarSpacer(titleInPage ? .fixed : .flexible)
        ToolbarItemGroup {
            if let page = currentPage {
                Button { showComments = true } label: { Label("Commenti", systemImage: "bubble.left") }
                    .help("Commenti")
                    .popover(isPresented: $showComments, arrowEdge: .bottom) { CommentsPanel(page: page, workspace: workspace) }
                Menu {
                    Button("Copia link", systemImage: "link") { workspace.copyLink(page) }
                    Button("Copia contenuto", systemImage: "doc.on.doc") { workspace.copyMarkdown(page) }
                    Divider()
                    ForEach(Workspace.ExportFormat.available(for: page), id: \.self) { format in
                        Button(format.title) { workspace.export(page, as: format) }
                    }
                } label: { Label("Condividi", systemImage: "square.and.arrow.up") }
                    .help("Condividi ed esporta")
                Button { showMore = true } label: { Label("Altro", systemImage: "ellipsis") }
                    .help("Altre azioni della pagina")
                    .popover(isPresented: $showMore, arrowEdge: .bottom) {
                        PageMorePanel(page: page, workspace: workspace, wordCount: page.wordCount) { action in
                            showMore = false
                            if action == .history {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { showHistory = true }
                            }
                        }
                    }
                    .popover(isPresented: $showHistory, arrowEdge: .bottom) {
                        VersionHistoryView(page: page, workspace: workspace) { showHistory = false }
                    }
            }
        }
        if tutorEnabled {
            ToolbarItem {
                Button { workspace.setTutorShown(!workspace.tutorShown) } label: {
                    Label("Tutor", systemImage: "sparkles")
                }
                .help("Tutor di studio (⌃⌘T)")
            }
        }
        // Solo un'icona: apre la ricerca al centro, come ⌘F.
        ToolbarItem {
            Button { workspace.isSearchPresented = true } label: { Label("Cerca", systemImage: "magnifyingglass") }
                .help("Cerca (⌘F)")
        }
    }

    private func newPage() {
        if let page = currentPage, let folder = page.parent, folder.isFolder {
            workspace.createPage(in: folder)
        } else {
            workspace.createPage()
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch workspace.route {
        case .home:
            HomeView()
        case .library:
            LibraryView()
        case .dashboard:
            StudyDashboard()
        case .subject(let id):
            if let subject = workspace.subjectWith(id) {
                SubjectView(subject: subject).id(id)
            } else {
                ContentUnavailableView("Materia non trovata", systemImage: "graduationcap", description: Text("Potrebbe essere stata eliminata."))
            }
        case .page(let id):
            if let page = workspace.page(with: id), !page.isEffectivelyTrashed {
                AnyPageView(page: page, workspace: workspace)
                    // Dopo una sincronizzazione la pagina si riapre con il contenuto arrivato dall'iPad.
                    .id("\(id)-\(workspace.syncGeneration)")
            } else {
                ContentUnavailableView("Pagina non trovata", systemImage: "doc.questionmark", description: Text("Potrebbe essere stata spostata nel cestino."))
            }
        }
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

extension Page {
    var wordCount: Int { (title + " " + plainText).split { $0.isWhitespace || $0.isNewline }.count }
}

// MARK: - Barra delle schede

/// Schede aperte: compaiono sotto la barra strumenti solo quando ce n'è più di una.
struct TabBar: View {
    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(workspace.tabs) { tab in
                TabItem(tab: tab)
            }
            GhostIconButton(systemName: "plus", size: 12, help: "Nuova scheda (⌘T)") { workspace.newTab() }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.divider).frame(height: 0.5) }
    }
}

struct TabItem: View {
    let tab: BrowserTab
    @Environment(Workspace.self) private var workspace
    @State private var hovering = false

    private var isActive: Bool { workspace.activeTabID == tab.id }

    var body: some View {
        HStack(spacing: 6) {
            icon
            Text(workspace.title(for: tab.route))
                .font(.system(size: 13))
                .foregroundStyle(isActive ? Theme.text : Theme.secondaryText)
                .lineLimit(1)
            Spacer(minLength: 0)
            if hovering || isActive {
                Button { workspace.closeTab(tab.id) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverBackground()
                .opacity(workspace.tabs.count > 1 || hovering ? 1 : 0)
            }
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 120, maxWidth: 240)
        .frame(height: 26)
        .background(Capsule().fill(isActive ? Theme.selected : (hovering ? Theme.hover : .clear)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { workspace.activeTabID = tab.id }
    }

    @ViewBuilder
    private var icon: some View {
        switch tab.route {
        case .home:
            Image(systemName: "house").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
        case .library:
            Image(systemName: "books.vertical").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
        case .dashboard, .subject:
            Image(systemName: "graduationcap").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
        case .page(let id):
            if let page = workspace.page(with: id) {
                PageGlyph(page: page, size: 12)
            } else {
                Image(systemName: "doc").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
            }
        }
    }
}

// MARK: - Home

struct HomeView: View {
    @Environment(Workspace.self) private var workspace
    @Query(filter: #Predicate<Page> { $0.isTrashed == false }, sort: \Page.updatedAt, order: .reverse) private var pages: [Page]

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let name = UserName.first ?? ""
        let base = switch hour {
        case 5..<13: "Buongiorno"
        case 13..<18: "Buon pomeriggio"
        default: "Buonasera"
        }
        return name.isEmpty ? base : "\(base), \(name)"
    }

    private var recent: [Page] {
        pages.filter { !$0.isEffectivelyTrashed && workspace.isInCurrentSpace($0) }
            .sorted { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }
            .prefix(12)
            .map { $0 }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(greeting)
                        .font(.system(size: 28, weight: .bold))
                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.secondaryText)
                }
                .padding(.top, 36)

                section("Recenti") {
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: 18) {
                            NewPageCard()
                            ForEach(recent, id: \.id) { page in
                                RecentCard(page: page)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .scrollIndicators(.never)
                }

                section("Inizia da un modello") {
                    HStack(spacing: 8) {
                        ForEach(Templates.all.prefix(4), id: \.title) { template in
                            TemplateChip(symbol: template.symbol, title: template.title) { Templates.create(template.apply, in: workspace) }
                        }
                        NativeMenuButton {
                            Templates.all.map { template in
                                .item(template.title, symbol: template.symbol) { Templates.create(template.apply, in: workspace) }
                            }
                        } label: { TemplateChipLabel(symbol: "ellipsis", title: "Altri") }
                        .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.large).fixedSize()
                    }
                }

                // Libreria: tutte le pagine come righe della barra laterale, nello stesso scorrimento della Home.
                HomeLibrary()
            }
            .frame(maxWidth: 900, alignment: .leading)
            .padding(.horizontal, 40)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 30)
        }
        .background(Theme.background)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
            content()
        }
    }
}

/// Libreria della Home: righe come quelle della barra laterale, con filtro e ordinamento.
struct HomeLibrary: View {
    @Environment(Workspace.self) private var workspace
    @Query(filter: #Predicate<Page> { $0.isTrashed == false }, sort: \Page.updatedAt, order: .reverse) private var pages: [Page]
    @State private var filter = ""
    @AppStorage("homeLibrarySort") private var sort = "edited"
    @State private var showAll = false

    private var items: [Page] {
        let list = pages.filter {
            !$0.isEffectivelyTrashed && workspace.isInCurrentSpace($0) && !$0.isDatabaseRow && !$0.isDatabaseTemplate
                && (filter.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(filter))
        }
        switch sort {
        case "title": return list.sorted { $0.displayTitle.localizedCompare($1.displayTitle) == .orderedAscending }
        case "created": return list.sorted { $0.createdAt > $1.createdAt }
        default: return list
        }
    }

    var body: some View {
        let items = self.items
        let shown = showAll || !filter.isEmpty ? items : Array(items.prefix(15))
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Libreria").font(.system(size: 17, weight: .semibold))
                Text(items.count == 1 ? "1 elemento" : "\(items.count) elementi")
                    .font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                Spacer()
                NativeMenuButton {
                    [("edited", "Ultima modifica"), ("created", "Data di creazione"), ("title", "Nome")].map { key, name in
                        .item(name, checked: sort == key) { sort = key }
                    }
                } label: {
                    Label(sort == "created" ? "Data di creazione" : sort == "title" ? "Nome" : "Ultima modifica", systemImage: "arrow.up.arrow.down")
                }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                .controlSize(.large).fixedSize()
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] }
                LibraryFilterField(filter: $filter)
                    .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] }
            }
            VStack(spacing: 0) {
                ForEach(shown, id: \.id) { page in
                    HomeLibraryRow(page: page)
                }
                if items.isEmpty {
                    Text("Nessuna pagina").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 60)
                }
                if items.count > shown.count || (showAll && items.count > 15 && filter.isEmpty) {
                    Button { withAnimation(.easeOut(duration: 0.15)) { showAll.toggle() } } label: {
                        Text(showAll ? "Mostra meno" : "Mostra altre \(items.count - shown.count)")
                            .font(.system(size: 13)).foregroundStyle(Theme.accent)
                            .padding(.leading, 8).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
                }
            }
        }
    }
}

struct HomeLibraryRow: View {
    let page: Page
    @Environment(Workspace.self) private var workspace

    private var location: String {
        let path = page.pathAncestors.map(\.displayTitle).joined(separator: " › ")
        return path.isEmpty ? (page.teamspace?.displayTitle ?? "Privato") : path
    }

    var body: some View {
        Button { workspace.open(page) } label: {
            HStack(spacing: 8) {
                PageGlyph(page: page, size: 15).frame(width: 22, height: 22)
                Text(page.displayTitle).font(.system(size: 13)).foregroundStyle(Theme.text).lineLimit(1)
                Text(location).font(.system(size: 12)).foregroundStyle(Theme.tertiaryText).lineLimit(1)
                Spacer(minLength: 12)
                Text(page.updatedAt.formatted(.relative(presentation: .named)))
                    .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
            }
            .padding(.leading, 8).padding(.trailing, 10)
            .frame(height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverBackground(cornerRadius: 8)
        .contextMenu {
            Button("Apri") { workspace.open(page) }
            Button("Apri in una nuova scheda") { workspace.open(page, newTab: true) }
            Divider()
            Button("Sposta nel cestino", role: .destructive) { workspace.trash(page) }
        }
    }
}

/// Scheda recente: la stessa anteprima della galleria di una cartella, come in Note.
struct RecentCard: View {
    let page: Page
    @Environment(Workspace.self) private var workspace

    var body: some View {
        GalleryCard(page: page) { workspace.open(page) }
            .frame(width: 160)
    }
}

struct NewPageCard: View {
    @Environment(Workspace.self) private var workspace

    var body: some View {
        Button { workspace.createPage() } label: {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Theme.divider, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    Image(systemName: "square.and.pencil").font(.system(size: 24))
                        .foregroundStyle(Theme.accent)
                }
                .frame(height: 150)
                Text("Nuova pagina").font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .frame(width: 160)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct TemplateChip: View {
    let symbol: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { TemplateChipLabel(symbol: symbol, title: title) }
            .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.large)
    }
}

struct TemplateChipLabel: View {
    let symbol: String
    let title: String

    var body: some View {
        Label(title, systemImage: symbol)
    }
}

// MARK: - Libreria

/// Libreria: tutte le pagine in una tabella di macOS, ordinabile per colonna, doppio clic per aprire.
struct LibraryView: View {
    @State private var filter = ""
    @State private var count = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Libreria").font(.system(size: 26, weight: .bold))
                Text(count == 1 ? "1 elemento" : "\(count) elementi")
                    .font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                Spacer()
                LibraryFilterField(filter: $filter)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 12)

            LibraryTable(filter: filter, count: $count)
        }
        .background(Theme.background)
    }
}

struct LibraryFilterField: View {
    @Binding var filter: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal.decrease").foregroundStyle(Theme.secondaryText)
            ClickOnlyTextField(placeholder: "Filtra per titolo", text: $filter)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 12)
        .frame(width: 220, height: 28)
        .glassEffect(.regular, in: .capsule)
    }
}

/// Campo di testo che prende il cursore solo con un clic: macOS non lo sceglie da solo
/// all'apertura della finestra (non fa parte del giro dei tasti).
struct ClickOnlyTextField: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String

    final class Field: NSTextField {
        override var canBecomeKeyView: Bool { false }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { text.wrappedValue = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                text.wrappedValue = ""
                (control as? NSTextField)?.stringValue = ""
                control.window?.makeFirstResponder(nil)
                return true
            }
            return false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 13)
        field.placeholderString = placeholder
        field.lineBreakMode = .byTruncatingTail
        field.cell?.usesSingleLineMode = true
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.text = $text
        if field.stringValue != text { field.stringValue = text }
    }
}

/// Tabella della Libreria: tutte le pagine, ordinabile per colonna, doppio clic per aprire.
/// Si usa nella vista Libreria e in fondo alla Home.
struct LibraryTable: View {
    var filter: String
    @Binding var count: Int
    var compact = false
    @Environment(Workspace.self) private var workspace
    @Query(filter: #Predicate<Page> { $0.isTrashed == false }, sort: \Page.updatedAt, order: .reverse) private var pages: [Page]
    @State private var selection: Set<UUID> = []
    @State private var sortOrder = [KeyPathComparator(\LibraryItem.updated, order: .reverse)]

    nonisolated struct LibraryItem: Identifiable, @unchecked Sendable {
        let id: UUID
        let page: Page
        let title: String
        let location: String
        let kind: String
        let updated: Date
        let created: Date
    }

    private var items: [LibraryItem] {
        pages
            .filter { !$0.isEffectivelyTrashed && workspace.isInCurrentSpace($0) && !$0.isDatabaseRow && !$0.isDatabaseTemplate }
            .filter { filter.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(filter) }
            .map { page in
                let path = page.pathAncestors.map(\.displayTitle).joined(separator: " › ")
                let kind = page.isFolder ? "Cartella" : page.isDatabase ? "Database" : page.isTeamspace ? "Teamspace" : "Pagina"
                return LibraryItem(id: page.id, page: page, title: page.displayTitle, location: path.isEmpty ? (page.teamspace?.displayTitle ?? "Privato") : path,
                                   kind: kind, updated: page.updatedAt, created: page.createdAt)
            }
            .sorted(using: sortOrder)
    }

    var body: some View {
        let items = self.items
        Table(items, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("Nome", value: \.title) { item in
                HStack(spacing: 8) {
                    PageGlyph(page: item.page, size: 14).frame(width: 18)
                    Text(item.title).lineLimit(1)
                }
            }
            .width(min: 200, ideal: 320)
            TableColumn("Tipo", value: \.kind) { item in
                Text(item.kind).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 90, max: 120)
            TableColumn("Posizione", value: \.location) { item in
                Text(item.location).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 120, ideal: 220)
            TableColumn("Ultima modifica", value: \.updated) { item in
                Text(item.updated.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
            }
            .width(min: 120, ideal: 150)
            TableColumn("Creata", value: \.created) { item in
                Text(item.created.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(.secondary)
            }
            .width(min: 90, ideal: 110)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .scrollContentBackground(compact ? .hidden : .automatic)
        .contextMenu(forSelectionType: UUID.self) { ids in
            Button("Apri") { open(ids) }
            Button("Apri in una nuova scheda") {
                for id in ids { if let page = workspace.page(with: id) { workspace.open(page, newTab: true) } }
            }
            Divider()
            Button("Sposta nel cestino", role: .destructive) {
                for id in ids { if let page = workspace.page(with: id) { workspace.trash(page) } }
            }
        } primaryAction: { ids in
            open(ids)
        }
        .onChange(of: items.count, initial: true) { _, n in count = n }
    }

    private func open(_ ids: Set<UUID>) {
        if let id = ids.first, let page = workspace.page(with: id) { workspace.open(page) }
    }
}
#endif
