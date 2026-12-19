#if os(macOS)
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
#if canImport(AppKit)
import AppKit
#endif

struct SidebarView: View {
    @Environment(Workspace.self) private var workspace
    @Query(filter: #Predicate<Page> { $0.isTrashed == false }, sort: \Page.sortIndex) private var pages: [Page]
    @State private var showTrash = false
    @State private var rootDropTargeted = false

    @AppStorage("sidebarFavoritesCollapsed") private var favoritesCollapsed = false
    @AppStorage("sidebarPrivateCollapsed") private var privateCollapsed = false
    @AppStorage("sidebarShowFavorites") private var showFavorites = true
    @AppStorage("studentMode") private var studentMode = false
    @AppStorage("sidebarShowTrash") private var showTrashRow = true
    @AppStorage("sidebarShowTags") private var showTags = true
    @AppStorage("sidebarSort") private var sortMode = "manual"
    @AppStorage("sidebarLimit") private var limit = 0
    @State private var showAllPrivate = false
    private var roots: [Page] {
        // Radice dello spazio aperto: le pagine senza genitore (Privato) o i figli dello spazio.
        let spaceID = workspace.currentSpaceID
        let list = pages.filter { spaceID == nil ? ($0.parent == nil && !$0.isTeamspace) : $0.parent?.id == spaceID }
        switch sortMode {
        case "edited": return list.sorted { $0.updatedAt > $1.updatedAt }
        case "title": return list.sorted { $0.displayTitle.localizedCompare($1.displayTitle) == .orderedAscending }
        default: return list
        }
    }
    private var spaces: [Page] { pages.filter { $0.isTeamspace && $0.parent == nil } }
    @State private var showNewSpace = false
    @State private var showSwitcher = false
    @State private var showShortcuts = false
    @AppStorage("workspaceName") private var workspaceName = ""
    private var favorites: [Page] { pages.filter { $0.isFavorite && !$0.isEffectivelyTrashed && workspace.isInCurrentSpace($0) } }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    SidebarItem(symbol: "house.fill", title: "Home", tint: .orange, isActive: workspace.route == .home) {
                        workspace.open(.home)
                    }
                    if studentMode {
                        SidebarItem(symbol: "graph.2d", title: "Dashboard", tint: Theme.accent, isActive: workspace.route == .dashboard || workspace.route.isSubject) {
                            workspace.open(.dashboard)
                        }
                    }


                    if showFavorites && !favorites.isEmpty {
                        SectionHeader(title: "Preferiti", collapsed: $favoritesCollapsed)
                        if !favoritesCollapsed {
                            ForEach(favorites, id: \.id) { page in
                                PageTreeRow(page: page, depth: 0)
                            }
                        }
                    }

                    SectionHeader(title: workspace.currentSpace?.displayTitle ?? "Privato", onAdd: { workspace.createPage() }, collapsed: $privateCollapsed)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(rootDropTargeted ? Theme.accent.opacity(0.15) : .clear))
                        .onDrop(of: [.plainText], isTargeted: $rootDropTargeted) { _ in
                            if let id = workspace.draggingPageID, let page = workspace.page(with: id) {
                                workspace.move(page, to: nil)
                            }
                            workspace.draggingPageID = nil
                            return true
                        }
                    if !privateCollapsed {
                    let all = roots
                    let shown = limit > 0 && !showAllPrivate ? Array(all.prefix(limit)) : all
                    ForEach(shown, id: \.id) { page in
                        PageTreeRow(page: page, depth: 0)
                    }
                    if limit > 0 && all.count > limit {
                        Button { withAnimation(.easeOut(duration: 0.15)) { showAllPrivate.toggle() } } label: {
                            Text(showAllPrivate ? "Mostra meno" : "Mostra altre \(all.count - limit)")
                                .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                                .padding(.leading, 30).frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
                    }
                    }
                    Menu {
                        NewItemMenu(parent: nil)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus").font(.system(size: 13)).frame(width: 22, height: 22)
                            Text("Aggiungi").font(.system(size: 14, weight: .medium))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Theme.secondaryText)
                        .padding(.leading, 6).frame(height: 30).contentShape(Rectangle())
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).hoverBackground(cornerRadius: 8)

                    if showTrashRow {
                    SidebarItem(symbol: "trash", title: "Eliminati di recente", tint: Theme.accent, count: trashedCount) {
                        showTrash = true
                    }
                    .popover(isPresented: $showTrash, arrowEdge: .trailing) {
                        TrashView().environment(workspace)
                    }
                    }

                    if showTags { SidebarTagsSection() }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)

            // In basso: spazio di lavoro (con Impostazioni) e aiuto. Home e cestino sono già in alto.
            HStack(spacing: 2) {
                workspaceRow
                Menu {
                    Button("Scorciatoie da tastiera") { showShortcuts = true }
                    Button("Guida a Markdown e comandi /") { showShortcuts = true }
                } label: {
                    Image(systemName: "questionmark.circle").font(.system(size: 14)).foregroundStyle(Theme.secondaryText)
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().hoverBackground().help("Aiuto")
                .popover(isPresented: $showShortcuts, arrowEdge: .top) { ShortcutsHelp() }
            }
            .padding(.leading, 8).padding(.trailing, 10).padding(.bottom, 8).padding(.top, 4)
        }
        .toolbar {
            ToolbarItem {
                Button { workspace.createFolder() } label: { Label("Nuova cartella", systemImage: "folder.badge.plus") }
                    .help("Nuova cartella")
            }
        }
    }

    private var trashedCount: Int {
        let descriptor = FetchDescriptor<Page>(predicate: #Predicate { $0.isTrashed == true })
        return ((try? workspace.context.fetch(descriptor)) ?? []).filter { workspace.isInCurrentSpace($0) }.count
    }

    private var topStrip: some View {
        HStack(spacing: 2) {
            Spacer()
            GhostIconButton(systemName: "sidebar.left", size: 15, help: "Chiudi barra laterale (⌘\\)") {
                withAnimation(.easeOut(duration: 0.2)) { workspace.sidebarVisible = false }
            }
            GhostIconButton(systemName: "square.and.pencil", size: 15, help: "Nuova pagina (⌘N)") {
                workspace.createPage()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(WindowDragArea())
    }

    private var searchField: some View {
        Button { workspace.isSearchPresented = true } label: {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12))
                Text("Cerca").font(.system(size: 14))
                Spacer()
                Text("⌘F")
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.chip))
            }
            .foregroundStyle(Theme.tertiaryText)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.divider))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var personalName: String { workspaceName.isEmpty ? "Quaderno di \(userName)" : workspaceName }
    private var displayName: String { workspace.currentSpace?.displayTitle ?? personalName }

    private var workspaceRow: some View {
        Button { showSwitcher = true } label: {
            HStack(spacing: 7) {
                if let space = workspace.currentSpace {
                    IconView(space.icon.isEmpty ? "sf:house:gray" : space.icon)
                        .font(.system(size: 12))
                        .frame(width: 20, height: 20)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.chip))
                } else {
                    Text(String(displayName.prefix(1)).uppercased())
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 20, height: 20)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.chip))
                }
                Text(displayName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1).truncationMode(.tail)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.tertiaryText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverBackground(cornerRadius: 6)
        .popover(isPresented: $showSwitcher, arrowEdge: .top) {
            WorkspaceSwitcher(name: $workspaceName, defaultName: "Quaderno di \(userName)", spaces: spaces,
                              onNewTeamspace: { showSwitcher = false; showNewSpace = true }) { showSwitcher = false }
                .environment(workspace)
        }
        .popover(isPresented: $showNewSpace, arrowEdge: .top) {
            NewTeamspacePanel { name, icon in
                let space = workspace.createTeamspace(name: name, icon: icon)
                workspace.switchSpace(to: space)
                showNewSpace = false
            }
        }
    }

    private var userName: String {
        UserName.first ?? "te"
    }
}

struct SectionHeader: View {
    let title: String
    var onAdd: (() -> Void)?
    /// Come le sezioni della barra laterale di Note: un clic sul titolo le comprime.
    var collapsed: Binding<Bool>?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { collapsed?.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondaryText)
                    if collapsed != nil, hovering || collapsed?.wrappedValue == true {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.tertiaryText)
                            .rotationEffect(.degrees(collapsed?.wrappedValue == true ? 0 : 90))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(collapsed == nil)
            .help(collapsed?.wrappedValue == true ? "Mostra la sezione" : "Comprimi la sezione")
            Spacer()
            if let onAdd, hovering {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverBackground()
                .help("Aggiungi una pagina")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
        .padding(.top, 12)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct SidebarItemLabel: View {
    let symbol: String
    let title: String
    var tint: Color = Theme.secondaryText
    var count: Int? = nil
    var isActive = false
    var dimmed = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 22, height: 22)
                .foregroundStyle(tint)
            Text(title)
                .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                .foregroundStyle(dimmed ? Theme.secondaryText : Theme.text)
            Spacer()
            if let count, count > 0 {
                Text("\(count)").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(.leading, 8).padding(.trailing, 10)
        .frame(height: 32)
        .contentShape(Rectangle())
    }
}

struct SidebarItem: View {
    let symbol: String
    let title: String
    var tint: Color = Theme.secondaryText
    var count: Int? = nil
    var isActive = false
    var dimmed = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SidebarItemLabel(symbol: symbol, title: title, tint: tint, count: count, isActive: isActive, dimmed: dimmed)
        }
        .buttonStyle(.plain)
        .hoverBackground(cornerRadius: 8, isActive: isActive)
    }
}

struct PageTreeRow: View {
    @Bindable var page: Page
    let depth: Int
    @Environment(Workspace.self) private var workspace
    @State private var hovering = false
    @State private var dropTargeted = false
    @State private var renaming = false
    @State private var newTitle = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            row
            if page.isExpanded {
                let children = page.visibleChildren
                if children.isEmpty {
                    Text("Nessuna pagina all'interno")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.tertiaryText)
                        .padding(.leading, CGFloat(depth + 1) * 16 + 34)
                        .frame(height: 26)
                } else {
                    ForEach(children, id: \.id) { child in
                        PageTreeRow(page: child, depth: depth + 1)
                    }
                }
            }
        }
    }

    private var isSelected: Bool {
        if workspace.currentPageID == page.id { return true }
        // Con la colonna elenco attiva, la cartella resta selezionata come in Note.
        guard UserDefaults.standard.object(forKey: "showFolderList") as? Bool ?? true, !workspace.folderListCollapsed, page.isFolder,
              let id = workspace.currentPageID, let current = workspace.page(with: id) else { return false }
        return current.parent?.id == page.id
    }

    private var hasChildren: Bool { !page.visibleChildren.isEmpty }

    private var row: some View {
        HStack(spacing: 4) {
            // Freccia sempre visibile per chi ha pagine dentro, come le cartelle di Note.
            Button {
                withAnimation(.easeOut(duration: 0.15)) { page.isExpanded.toggle() }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.secondaryText)
                    .rotationEffect(.degrees(page.isExpanded ? 90 : 0))
                    .frame(width: 14, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(hasChildren || hovering ? 1 : 0)

            PageGlyph(page: page, size: 15)
                .frame(width: 22, height: 22)

            Text(page.displayTitle)
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .padding(.leading, 2)
            TagDots(page: page)
            Spacer(minLength: 0)
            if !hovering, page.isFolder {
                Text("\(page.visibleChildren.count)")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                    .padding(.trailing, 6)
            }

            if hovering {
                Menu { menuItems } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .hoverBackground()
                .help("Elimina, duplica e altro…")

                Menu { NewItemMenu(parent: page) } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                } primaryAction: {
                    workspace.createPage(in: page)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .hoverBackground()
                .help("Aggiungi una pagina all'interno (clic) o una cartella/database (tieni premuto)")
            }
        }
        .padding(.leading, CGFloat(depth) * 16 + 2)
        .padding(.trailing, 4)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(dropTargeted ? Theme.accent.opacity(0.18) : (isSelected ? Theme.selected : (hovering ? Theme.hover : .clear)))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            let newTab = NSEvent.modifierFlags.contains(.command)
            let listMode = (UserDefaults.standard.string(forKey: "folderViewStyle") ?? "list") == "list"
                && (UserDefaults.standard.object(forKey: "showFolderList") as? Bool ?? true)
            if page.isFolder, listMode, let recent = page.visibleChildren.max(by: { $0.updatedAt < $1.updatedAt }) {
                // Come in Note: la cartella mostra l'elenco e apre la pagina più recente.
                workspace.folderListCollapsed = false
                workspace.open(recent, newTab: newTab)
            } else {
                workspace.open(page, newTab: newTab)
            }
        }
        .contextMenu { menuItems }
        .popover(isPresented: $renaming, arrowEdge: .trailing) {
            HStack(spacing: 6) {
                IconView(page.icon).font(.system(size: 15))
                TextField("Senza titolo", text: $newTitle)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                    .onSubmit { page.title = newTitle; page.touch(); renaming = false }
            }
            .padding(10)
        }
        .onDrag {
            workspace.draggingPageID = page.id
            return NSItemProvider(object: page.id.uuidString as NSString)
        }
        .onDrop(of: [.plainText, .quadernoBlock], isTargeted: $dropTargeted) { _ in
            // Un blocco trascinato dall'editor finisce in fondo a questa pagina (con ⌥ ne va una copia).
            if workspace.dropDraggedBlock(on: page) { return true }
            if let id = workspace.draggingPageID, id != page.id, let dragged = workspace.page(with: id) {
                workspace.move(dragged, to: page)
            }
            workspace.draggingPageID = nil
            return true
        }
    }

    /// Menu della pagina come in Notion.
    @ViewBuilder
    private var menuItems: some View {
        Section("Pagina") {
            Button(page.isFavorite ? "Rimuovi dai Preferiti" : "Aggiungi ai Preferiti", systemImage: page.isFavorite ? "star.slash" : "star") { workspace.toggleFavorite(page) }
        }
        Section {
            Menu("Nuovo all'interno", systemImage: "plus") { NewItemMenu(parent: page) }
            TagMenu(pages: [page])
            Button("Copia link", systemImage: "link") { workspace.copyLink(page) }
            Button("Duplica", systemImage: "plus.square.on.square") { workspace.duplicate(page) }
            Button("Rinomina", systemImage: "pencil") { newTitle = page.title; renaming = true }
            Menu("Sposta in", systemImage: "arrow.turn.up.right") {
                if page.parent != nil && page.parent?.isTeamspace != true {
                    Button("Livello principale") { workspace.move(page, to: nil) }
                    Divider()
                }
                SpaceMoveMenu(page: page)
            }
            Button("Sposta nel cestino", systemImage: "trash", role: .destructive) { workspace.trash(page) }
        }
        Section {
            Button("Apri in un'altra scheda", systemImage: "arrow.up.right") { workspace.open(page, newTab: true) }
            Button("Apri in anteprima laterale", systemImage: "sidebar.right") { workspace.peek = .init(pageID: page.id, centered: false) }
        }
        Section {
            Text("Ultima modifica")
            Text(UserName.full)
            Text(lastEdited)
        }
    }

    private var lastEdited: String {
        let date = page.updatedAt
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return "Oggi alle \(time)" }
        if Calendar.current.isDateInYesterday(date) { return "Ieri alle \(time)" }
        return date.formatted(.dateTime.day().month(.wide).year()) + " alle \(time)"
    }
}

/// Area trasparente che permette di trascinare la finestra (la barra del titolo è nascosta).
struct WindowDragArea: View {
    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
    }
}
#endif

#if os(macOS)
// MARK: - Teamspace

struct TeamspaceSection: View {
    @Bindable var space: Page
    @Environment(Workspace.self) private var workspace
    @State private var hovering = false
    @State private var targeted = false
    @State private var renaming = false
    @State private var newName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Button { withAnimation(.easeOut(duration: 0.12)) { space.isExpanded.toggle() } } label: {
                    IconView(space.icon.isEmpty ? "sf:house:gray" : space.icon).font(.system(size: 15)).frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                Button { workspace.open(space) } label: {
                    Text(space.displayTitle).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if hovering {
                    Menu {
                        Button("Rinomina…") { newName = space.title; renaming = true }
                        Button("Nuova pagina") { workspace.createPage(in: space) }
                        Divider()
                        Button("Elimina teamspace", role: .destructive) { workspace.trash(space) }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 12)).foregroundStyle(Theme.secondaryText).frame(width: 20, height: 20)
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    Button { workspace.createPage(in: space) } label: {
                        Image(systemName: "plus").font(.system(size: 12)).foregroundStyle(Theme.secondaryText).frame(width: 20, height: 20)
                    }
                    .buttonStyle(.plain).help("Aggiungi una pagina al teamspace")
                }
            }
            .padding(.horizontal, 6).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(targeted ? Theme.accent.opacity(0.15) : (hovering ? Theme.hover : .clear)))
            .onHover { hovering = $0 }
            .onDrop(of: [.plainText], isTargeted: $targeted) { _ in
                if let id = workspace.draggingPageID, let page = workspace.page(with: id) { workspace.moveToSpace(page, space) }
                workspace.draggingPageID = nil
                return true
            }
            .popover(isPresented: $renaming, arrowEdge: .trailing) {
                TextField("Nome", text: $newName).textFieldStyle(.roundedBorder).frame(width: 200).padding(10)
                    .onSubmit { space.title = newName; renaming = false }
            }
            if space.isExpanded {
                let children = (space.children ?? []).filter { !$0.isTrashed }.sorted { $0.sortIndex < $1.sortIndex }
                if children.isEmpty {
                    Text("Nessuna pagina").font(.system(size: 13)).foregroundStyle(Theme.tertiaryText)
                        .padding(.leading, 32).frame(height: 26, alignment: .leading)
                }
                ForEach(children, id: \.id) { PageTreeRow(page: $0, depth: 0) }
            }
        }
    }
}

struct NewTeamspacePanel: View {
    let onCreate: (String, String) -> Void
    @State private var name = ""
    @State private var icon = "sf:house:gray"
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nuovo spazio").font(.system(size: 14, weight: .semibold))
            Text("Un teamspace raggruppa le pagine di un'area (lavoro, studio, progetti…).")
                .font(.system(size: 12)).foregroundStyle(Theme.tertiaryText).fixedSize(horizontal: false, vertical: true)
            HStack {
                IconView(icon).font(.system(size: 18)).frame(width: 44)
                TextField("Nome del teamspace", text: $name).textFieldStyle(.roundedBorder).focused($focused)
                    .onSubmit(create)
            }
            Button("Crea teamspace", action: create).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(12).frame(width: 300)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true } }
    }

    private func create() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        guard !clean.isEmpty else { return }
        onCreate(clean, String(icon.prefix(2)))
    }
}

/// Selettore dello spazio di lavoro (in basso a sinistra).
/// Menu dello spazio di lavoro, come in Notion: intestazione, Impostazioni, teamspace.
struct WorkspaceSwitcher: View {
    @Binding var name: String
    let defaultName: String
    let spaces: [Page]
    var onNewTeamspace: () -> Void = {}
    let close: () -> Void
    @Environment(Workspace.self) private var workspace
    @State private var draft = ""
    @State private var renaming = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(String((draft.isEmpty ? defaultName : draft).prefix(1)).uppercased())
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(LinearGradient(colors: [Color(nsColor: .systemGray), Color(nsColor: .darkGray)], startPoint: .top, endPoint: .bottom)))
                VStack(alignment: .leading, spacing: 1) {
                    if renaming {
                        TextField(defaultName, text: $draft)
                            .textFieldStyle(.roundedBorder).font(.system(size: 13, weight: .medium))
                            .focused($nameFocused)
                            .onSubmit { commitRename() }
                            .onExitCommand { draft = name; renaming = false }
                            .onAppear { DispatchQueue.main.async { nameFocused = true } }
                    } else {
                        Text(draft.isEmpty ? defaultName : draft).font(.system(size: 14, weight: .medium)).lineLimit(1)
                    }
                    Text(workspace.currentSpace.map { "Spazio aperto: \($0.displayTitle)" } ?? "Personale · solo su questo Mac").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            Divider()
            VStack(alignment: .leading, spacing: 1) {
                SettingsLink { menuLabel("gearshape", "Impostazioni") }
                    .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
                    .simultaneousGesture(TapGesture().onEnded { close() })
                Button {
                    if renaming { commitRename() } else {
                        if draft.isEmpty { draft = defaultName }
                        renaming = true
                    }
                } label: { menuLabel(renaming ? "checkmark" : "pencil", renaming ? "Salva il nome" : "Rinomina lo spazio personale") }
                    .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
                Button { onNewTeamspace() } label: { menuLabel("plus.rectangle.on.rectangle", "Nuovo spazio") }
                    .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
            }
            .padding(6)
            Divider()
            VStack(alignment: .leading, spacing: 1) {
                Text("Spazi").font(.system(size: 12)).foregroundStyle(Theme.tertiaryText).padding(.horizontal, 8).padding(.vertical, 4)
                spaceRow(nil, title: draft.isEmpty ? defaultName : draft, count: personalCount)
                ForEach(spaces, id: \.id) { space in
                    spaceRow(space, title: space.displayTitle, count: (space.children ?? []).filter { !$0.isTrashed }.count)
                        .contextMenu {
                            Button("Elimina spazio…", systemImage: "trash", role: .destructive) { confirmDelete(space) }
                        }
                }
            }
            .padding(6)
        }
        .frame(width: 300)
        .onAppear { draft = name }
        .onDisappear { if renaming { commitRename() } }
    }

    /// Salva il nome; vuoto o uguale a quello predefinito torna al nome predefinito.
    private func commitRename() {
        let clean = draft.trimmingCharacters(in: .whitespaces)
        name = clean == defaultName ? "" : clean
        draft = name
        renaming = false
    }

    private func confirmDelete(_ space: Page) {
        close()
        workspace.confirmDeleteSpace(space)
    }

    private var personalCount: Int {
        workspace.allPagesEverywhere().filter { $0.parent == nil && !$0.isTeamspace && !$0.isTrashed && !$0.isDatabaseRow }.count
    }

    /// Riga di uno spazio: un clic lo apre, il segno indica quello aperto.
    private func spaceRow(_ space: Page?, title: String, count: Int) -> some View {
        let current = workspace.currentSpaceID == space?.id
        return Button { workspace.switchSpace(to: space); close() } label: {
            HStack(spacing: 8) {
                if let space {
                    IconView(space.icon.isEmpty ? "sf:house:gray" : space.icon).frame(width: 20)
                } else {
                    Image(systemName: "person.crop.circle").foregroundStyle(Theme.secondaryText).frame(width: 20)
                }
                Text(title).lineLimit(1)
                Spacer()
                Text("\(count)").foregroundStyle(Theme.tertiaryText)
                Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accent).opacity(current ? 1 : 0)
            }
            .font(.system(size: 14)).padding(.horizontal, 8).frame(height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
    }

    private func menuLabel(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Theme.secondaryText).frame(width: 20)
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
            Spacer()
        }
        .padding(.horizontal, 8).frame(height: 28).contentShape(Rectangle())
    }
}

/// Elenco delle scorciatoie (pulsante "?" in basso nella barra laterale).
struct ShortcutsHelp: View {
    private let items: [(String, String)] = [
        ("⌘N", "Nuova pagina"), ("⌘F / ⌘K", "Cerca"), ("⌥⌘F", "Trova nella pagina"), ("⌘\\", "Mostra/nascondi barra laterale"),
        ("⌘B / ⌘I / ⌘U", "Grassetto, corsivo, sottolineato"), ("⌘⇧S", "Barrato"), ("⌘E", "Codice in linea"),
        ("⌘⇧E", "Equazione"), ("⌘⇧H", "Ultimo colore usato"), ("/", "Comandi blocco"), ("@", "Menziona pagina o data"),
        ("# ", "Titolo 1"), ("- ", "Elenco puntato"), ("1. ", "Elenco numerato"), ("[] ", "Da fare"), ("> ", "Interruttore"),
        ("\"", "Citazione"), ("```", "Codice"), ("---", "Separatore"), ("$$", "Blocco equazione"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Scorciatoie da tastiera e Markdown").font(.system(size: 13, weight: .semibold)).padding(.bottom, 4)
            ForEach(items, id: \.1) { key, label in
                HStack {
                    Text(label).font(.system(size: 13))
                    Spacer(minLength: 16)
                    Text(key).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.secondaryText)
                }
            }
        }
        .padding(14).frame(width: 320)
    }
}
#endif

#if os(macOS)
/// Voci "Nuova pagina / Nuova cartella / Nuovo database", nella barra laterale e nelle cartelle.
struct NewItemMenu: View {
    let parent: Page?
    @Environment(Workspace.self) private var workspace

    var body: some View {
        Button("Pagina", systemImage: "doc") { workspace.createPage(in: parent) }
        Button("Tela infinita", systemImage: "scribble.variable") { workspace.createBoard(in: parent) }
        Button("Cartella", systemImage: "folder") { workspace.createFolder(in: parent, style: "simple") }
        Button("Cartella con pagina", systemImage: "folder.badge.plus") { workspace.createFolder(in: parent, style: "page") }
        Button("Database", systemImage: "cylinder.split.1x2") { workspace.createDatabase(in: parent, open: true, sampleRows: false) }
    }
}
/// "Sposta in un altro spazio": l'unico modo di passare una pagina da uno spazio all'altro.
struct SpaceMoveMenu: View {
    let page: Page
    @Environment(Workspace.self) private var workspace
    @AppStorage("workspaceName") private var workspaceName = ""

    var body: some View {
        Section("Un altro spazio") {
            if workspace.currentSpaceID != nil {
                Button(workspaceName.isEmpty ? "Spazio personale" : workspaceName) { workspace.moveToSpace(page, nil) }
            }
            ForEach(workspace.teamspaces().filter { $0.id != workspace.currentSpaceID }, id: \.id) { space in
                Button(space.displayTitle) { workspace.moveToSpace(page, space) }
            }
        }
    }
}
#endif
