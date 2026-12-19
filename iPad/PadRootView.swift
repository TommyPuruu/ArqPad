import SwiftData
import SwiftUI

/// Struttura dell'app su iPad: barra laterale con le pagine, contenuto a destra.
struct PadRootView: View {
    @Environment(PadStore.self) private var store
    private var pages: [Page] { store.livePages }
    @State private var search = ""
    @State private var newName = ""
    @AppStorage("padTheme") private var theme = PadTheme.auto.rawValue

    var body: some View {
        @Bindable var store = store
        NavigationSplitView(columnVisibility: Binding(
            get: { store.sidebarHidden ? .detailOnly : .all },
            set: { store.sidebarHidden = $0 == .detailOnly }
        )) {
            sidebar
                // Niente nome dell'app in alto: solo il nome del teamspace, se se ne è aperto uno.
                .navigationTitle(store.currentSpace?.displayTitle ?? "")
                .searchable(text: $search, placement: .sidebar, prompt: "Cerca per titolo")
                .toolbar { sidebarToolbar }
                // Il pulsante per lo schermo intero sta nella barra della pagina, come in Note.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            NavigationStack(path: $store.path) {
                detailRoot
                    .navigationDestination(for: UUID.self) { id in
                        PadPageScreen(id: id).id("\(id)-\(store.syncGeneration)")
                    }
            }
        }
        // Anche in verticale la barra laterale sta accanto alla pagina: prima le si metteva sopra e la tagliava.
        .navigationSplitViewStyle(.balanced)
        .onChange(of: store.route) { store.path = [] }
        .sheet(isPresented: Binding(get: { store.showSync }, set: { store.showSync = $0 })) {
            PadSyncSheet()
                // Nei fogli il giallo di Note: interruttori e Fatto.
                .tint(PadAccent.color)
        }
        .sheet(isPresented: Binding(get: { store.showPenSettings }, set: { store.showPenSettings = $0 })) {
            PadPenSettingsSheet()
                // Nei fogli il giallo di Note: interruttori e Fatto.
                .tint(PadAccent.color)
        }
        .sheet(isPresented: Binding(get: { store.showBarSettings }, set: { store.showBarSettings = $0 })) {
            PadBarSettingsSheet()
                // Nei fogli il giallo di Note: interruttori e Fatto.
                .tint(PadAccent.color)
        }
        .sheet(isPresented: Binding(get: { store.showSettings }, set: { store.showSettings = $0 })) {
            PadSettingsView().tint(PadAccent.color)
        }
        .sheet(isPresented: Binding(get: { store.iconPickerFor != nil }, set: { if !$0 { store.iconPickerFor = nil } })) {
            if let id = store.iconPickerFor, let page = store.page(with: id) { PadIconPicker(page: page).tint(PadAccent.color) }
        }
        .sheet(isPresented: Binding(get: { store.coverPickerFor != nil }, set: { if !$0 { store.coverPickerFor = nil } })) {
            if let id = store.coverPickerFor, let page = store.page(with: id) { PadCoverPicker(page: page).tint(PadAccent.color) }
        }
        .sheet(isPresented: Binding(get: { store.movePickerFor != nil }, set: { if !$0 { store.movePickerFor = nil } })) {
            if let id = store.movePickerFor, let page = store.page(with: id) { PadMovePicker(page: page).tint(PadAccent.color) }
        }
        .alert("Rinomina", isPresented: Binding(get: { store.renameFor != nil }, set: { if !$0 { store.renameFor = nil } })) {
            TextField("Titolo", text: $newName)
            Button("Annulla", role: .cancel) { store.renameFor = nil }
            Button("Rinomina") {
                if let id = store.renameFor, let page = store.page(with: id) {
                    page.title = newName
                    page.touch()
                    store.save()
                }
                store.renameFor = nil
            }
        }
        .onChange(of: store.renameFor) { _, id in
            newName = id.flatMap { store.page(with: $0)?.title } ?? ""
        }
        .preferredColorScheme(PadTheme(rawValue: theme)?.scheme)
        #if DEBUG
        // Prove nel simulatore: "-abbina-automatico" abbina il primo Mac trovato, "-sincronizza" sincronizza all'avvio.
        .task {
            let args = ProcessInfo.processInfo.arguments
            let sync = PadSync.shared
            if args.contains("-dimentica-mac") { sync.forget() }
            if args.contains("-abbina-automatico"), !sync.isPaired {
                store.showSync = true
                for _ in 0..<50 where sync.found.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
                if let mac = sync.found.first { await sync.pair(with: mac) }
            }
            if args.contains("-sincronizza"), sync.isPaired {
                store.showSync = true
                await sync.sync(store)
            }
        }
        #endif
        // Disegno con Apple Pencil a tutto schermo, come gli schizzi di Note.
        .fullScreenCover(isPresented: Binding(get: { store.drawingEdit != nil }, set: { if !$0 { store.drawingEdit = nil } })) {
            if let id = store.drawingEdit, let block = store.block(with: id) {
                PadDrawingEditor(block: block)
            }
        }
        // Riga di database aperta in anteprima, come l'anteprima del Mac.
        .sheet(item: $store.peek) { peek in
            NavigationStack {
                PadPageScreen(id: peek.id)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { store.peek = nil } label: { Label("Chiudi", systemImage: "xmark") }
                        }
                        ToolbarItem(placement: .navigation) {
                            Button {
                                store.peek = nil
                                if let page = store.page(with: peek.id) { store.open(page) }
                            } label: {
                                Label("Apri come pagina intera", systemImage: "arrow.up.left.and.arrow.down.right")
                            }
                        }
                    }
            }
            .presentationSizing(.page)
        }
    }

    // MARK: Barra laterale

    private var roots: [Page] {
        if let spaceID = store.currentSpaceID {
            return pages.filter { $0.parent?.id == spaceID }
        }
        return pages.filter { $0.parent == nil && !$0.isTeamspace }
    }

    /// Righe visibili dell'albero, solo dei rami aperti.
    private func treeRows(_ pages: [Page], depth: Int = 0) -> [(page: Page, depth: Int)] {
        var rows: [(page: Page, depth: Int)] = []
        for page in pages {
            rows.append((page, depth))
            if page.isExpanded, depth < 8 { rows += treeRows(page.visibleChildren, depth: depth + 1) }
        }
        return rows
    }

    private var favorites: [Page] { pages.filter { $0.isFavorite && !$0.isEffectivelyTrashed } }

    private var sidebar: some View {
        @Bindable var store = store
        return List(selection: $store.route) {
            if search.isEmpty {
                Label("Home", systemImage: "house").tag(PadRoute.home)
                Label("Studio", systemImage: "graduationcap").tag(PadRoute.study)
                if !favorites.isEmpty {
                    Section("Preferiti") {
                        ForEach(favorites) { page in
                            PadPageLabel(page: page).tag(PadRoute.page(page.id))
                                .contextMenu { PadPageActions(page: page, inSidebar: true) }
                        }
                    }
                }
                Section(store.currentSpace == nil ? "Privato" : "Pagine") {
                    // Tocco sulla riga = apre la pagina, freccia = mostra le sottopagine.
                    ForEach(treeRows(roots), id: \.page.id) { row in
                        PadTreeRow(page: row.page, depth: row.depth)
                            .tag(PadRoute.page(row.page.id))
                            // Tenendo premuto: le azioni della pagina, come il menu della barra laterale del Mac.
                            .contextMenu { PadPageActions(page: row.page, inSidebar: true) }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { store.trash(row.page) } label: { Label("Cestino", systemImage: "trash") }
                                Button { store.movePickerFor = row.page.id } label: { Label("Sposta", systemImage: "arrow.turn.up.right") }
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    row.page.isFavorite.toggle()
                                    store.save()
                                } label: { Label("Preferiti", systemImage: row.page.isFavorite ? "star.slash" : "star") }
                                .tint(PadAccent.color)
                            }
                    }
                    Button {
                        let page = store.createPage(in: nil, rootPages: roots)
                        store.route = .page(page.id)
                    } label: {
                        Label("Nuova pagina", systemImage: "plus")
                    }
                    .foregroundStyle(.secondary)
                    PadNewBoardButton(parent: nil, title: "Nuova tela infinita").foregroundStyle(.secondary)
                }
                Section {
                    Label("Eliminati di recente", systemImage: "trash").tag(PadRoute.trash)
                }
            } else {
                let found = pages.filter { !$0.isTeamspace && $0.displayTitle.localizedCaseInsensitiveContains(search) }
                if found.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else {
                    ForEach(found.prefix(100)) { page in
                        PadPageLabel(page: page, showPath: true).tag(PadRoute.page(page.id))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        // Selezione gialla come in Note.
        .tint(PadAccent.color)
    }

    @ToolbarContentBuilder
    private var sidebarToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Picker("Spazio", selection: Binding(get: { store.currentSpaceID }, set: { id in
                    store.switchSpace(to: id.flatMap { store.page(with: $0) })
                })) {
                    Label("Spazio personale", systemImage: "person.crop.circle").tag(UUID?.none)
                    ForEach(store.teamspaces()) { space in
                        Label(space.displayTitle, systemImage: PadIcon.symbol(space.icon) ?? "house").tag(Optional(space.id))
                    }
                }
            } label: {
                Label("Spazi", systemImage: "square.stack")
                    .foregroundStyle(Color(.label))
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { store.showSettings = true } label: {
                Label("Impostazioni", systemImage: "gearshape")
                    .foregroundStyle(Color(.label))
            }
            .keyboardShortcut(",", modifiers: .command)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { store.showSync = true } label: {
                Label("Sincronizza con il Mac", systemImage: PadSync.shared.isWorking ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath")
                    .foregroundStyle(Color(.label))
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            // Un tocco: pagina nuova. Tenendo premuto: anche la tela infinita.
            Menu {
                Button {
                    let page = store.createPage(in: nil, rootPages: roots)
                    store.route = .page(page.id)
                } label: { Label("Pagina", systemImage: "doc") }
                PadNewBoardButton(parent: nil)
            } label: {
                Label("Nuova pagina", systemImage: "square.and.pencil")
                    .foregroundStyle(Color(.label))
            } primaryAction: {
                let page = store.createPage(in: nil, rootPages: roots)
                store.route = .page(page.id)
            }
            .keyboardShortcut("n", modifiers: .command)
        }
    }

    // MARK: Contenuto

    @ViewBuilder
    private var detailRoot: some View {
        switch store.route {
        case .page(let id)?: PadPageScreen(id: id).id("\(id)-\(store.syncGeneration)")
        case .trash?: PadTrashView().toolbar { showSidebarButton }
        case .study?: PadStudyView().toolbar { showSidebarButton }
        case .subject(let id)?: PadSubjectView(id: id).id("\(id)-\(store.syncGeneration)").toolbar { showSidebarButton }
        default: PadHomeView().toolbar { showSidebarButton }
        }
    }

    @ToolbarContentBuilder
    private var showSidebarButton: some ToolbarContent {
        if store.sidebarHidden {
            ToolbarItem(placement: .topBarLeading) {
                Button { withAnimation(.snappy) { store.sidebarHidden = false } } label: {
                    Label("Mostra la barra laterale", systemImage: "sidebar.left")
                }
            }
        }
    }
}

/// Riga dell'albero: rientro per il livello, freccia per aprire le sottopagine.
struct PadTreeRow: View {
    @Bindable var page: Page
    let depth: Int

    var body: some View {
        HStack(spacing: 4) {
            if page.visibleChildren.isEmpty {
                Color.clear.frame(width: 24, height: 24)
            } else {
                Button {
                    withAnimation(.snappy) { page.isExpanded.toggle() }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .rotationEffect(.degrees(page.isExpanded ? 90 : 0))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityLabel(page.isExpanded ? "Chiudi" : "Apri sottopagine")
            }
            PadPageLabel(page: page)
        }
        .padding(.leading, CGFloat(depth) * 16)
    }
}

struct PadPageLabel: View {
    let page: Page
    var showPath = false

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(page.displayTitle).lineLimit(1)
                if showPath, !page.pathAncestors.isEmpty {
                    Text(page.pathAncestors.map(\.displayTitle).joined(separator: " / "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        } icon: {
            PadIcon(icon: page.icon, fallback: page.isFolder ? "folder" : page.isDatabase ? "tablecells" : "doc.text")
        }
    }
}

/// Icona di una pagina: le icone Apple ("sf:nome:colore") come sul Mac.
struct PadIcon: View {
    let icon: String
    var fallback = "doc.text"

    static func symbol(_ icon: String) -> String? {
        guard icon.hasPrefix("sf:") else { return nil }
        return icon.dropFirst(3).split(separator: ":").first.map(String.init)
    }

    var body: some View {
        if icon.hasPrefix("sf:") {
            let parts = icon.dropFirst(3).split(separator: ":").map(String.init)
            Image(systemName: parts.first ?? fallback)
                .foregroundStyle(TextColorOption.color(parts.count > 1 ? parts[1] : "gray"))
        } else if icon.hasPrefix("img:"), let image = PadIconImages.image(for: icon) {
            Image(uiImage: image).resizable().scaledToFit().frame(width: 22, height: 22).clipShape(.rect(cornerRadius: 4))
        } else if icon.isEmpty {
            Image(systemName: fallback).foregroundStyle(.secondary)
        } else {
            Text(icon)
        }
    }
}

/// Icone a immagine delle pagine, decodificate una volta sola (la barra laterale si ridisegna spesso).
@MainActor
enum PadIconImages {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 200
        return cache
    }()

    static func image(for icon: String) -> UIImage? {
        let key = icon as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let data = Data(base64Encoded: String(icon.dropFirst(4))), let image = UIImage(data: data) else { return nil }
        // Ridotta alla dimensione in cui si vede (22 pt), così occupa poca memoria.
        let size = CGSize(width: 66, height: 66)
        let small = image.preparingThumbnail(of: size) ?? image
        cache.setObject(small, forKey: key)
        return small
    }
}
