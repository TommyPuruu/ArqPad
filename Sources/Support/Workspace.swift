import Foundation
#if os(macOS)
import AppKit
#endif
import SwiftData
import SwiftUI

enum Route: Hashable {
    case home
    case library
    case dashboard
    case subject(UUID)
    case page(UUID)
    var isSubject: Bool { if case .subject = self { true } else { false } }
}

struct BrowserTab: Identifiable, Hashable {
    let id = UUID()
    var history: [Route] = [.home]
    var position: Int = 0

    var route: Route { history[position] }
    var canGoBack: Bool { position > 0 }
    var canGoForward: Bool { position < history.count - 1 }

    mutating func push(_ route: Route) {
        guard route != self.route else { return }
        history = Array(history.prefix(position + 1))
        history.append(route)
        position = history.count - 1
    }
}

/// Stato condiviso dell'app: schede, navigazione e operazioni sulle pagine.
@Observable
final class Workspace {
    let context: ModelContext

    var tabs: [BrowserTab] = [BrowserTab()]
    /// Cresce dopo ogni sincronizzazione che ha cambiato pagine: la pagina aperta si ridisegna con il contenuto nuovo.
    var syncGeneration = 0
    var activeTabID: UUID
    var isSearchPresented = false
    /// Tutor delle materie (uno per materia), tenuti vivi anche cambiando pagina.
    @ObservationIgnored var subjectTutors: [UUID: TutorController] = [:]
    /// Materiali di studio che Claude sta preparando.
    var generatingMaterials: Set<UUID> = []
    /// Appunti che il tutor sta scrivendo (id → a che punto è).
    var notesJobs: [UUID: String] = [:]
    /// Breve messaggio in basso nella finestra.
    var toast: String?
    @ObservationIgnored private var toastWork: DispatchWorkItem?
    func showToast(_ text: String) {
        toast = text
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }
    /// Pannello del tutor a destra (Impostazioni → Tutor).
    var tutorVisible = false
    /// Chat accanto alla pagina della materia: si ricorda se l'hai nascosta.
    var subjectTutorVisible = UserDefaults.standard.object(forKey: "subjectTutorVisible") as? Bool ?? true {
        didSet { UserDefaults.standard.set(subjectTutorVisible, forKey: "subjectTutorVisible") }
    }
    /// Mostra o nasconde il tutor accanto alla pagina aperta. Nella materia il pannello di sistema
    /// ha già la sua animazione: aggiungerne un'altra la rende a scatti.
    func setTutorShown(_ shown: Bool) {
        if route.isSubject { subjectTutorVisible = shown }
        else { withAnimation(.smooth(duration: 0.25)) { tutorVisible = shown } }
    }
    /// Il pannello del tutor della pagina aperta: nella materia la sua chat, altrove quello a destra.
    var tutorShown: Bool {
        get { route.isSubject ? subjectTutorVisible : tutorVisible }
        set { if route.isSubject { subjectTutorVisible = newValue } else { tutorVisible = newValue } }
    }
    /// Chat del tutor per pagina e quella generale (chiave → conversazione), salvate in TutorChat.
    @ObservationIgnored var chatTutors: [String: TutorController] = [:]
    /// Barra "Trova nella pagina" (⌘F).
    var isFindPresented = false
    /// Schede chiuse, per riaprirle con ⌘⇧T.
    var closedTabs: [BrowserTab] = []
    /// Blocco copiato con "Copia come blocco sincronizzato".
    var syncedClipboard: UUID?
    var isTrashPresented = false
    /// Spazio aperto: nil = Privato. Ogni spazio è un elenco di pagine a sé: si vede e si collega solo quello.
    var currentSpaceID: UUID? = UUID(uuidString: UserDefaults.standard.string(forKey: "currentSpaceID") ?? "") {
        didSet { UserDefaults.standard.set(currentSpaceID?.uuidString ?? "", forKey: "currentSpaceID") }
    }
    var sidebarVisible = true
    /// "Solo tela": la tela a schermo intero, senza barre né pulsanti.
    private(set) var boardOnly = false
    @ObservationIgnored private var beforeBoardOnly: (sidebar: Bool, fullScreen: Bool, window: NSWindow?) = (true, false, nil)
    @ObservationIgnored private var fullScreenExit: NSObjectProtocol?

    /// Entra ed esce rimettendo la barra laterale e la finestra com'erano. Uscire dallo schermo intero riporta anche i comandi.
    func setBoardOnly(_ on: Bool) {
        guard on != boardOnly else { return }
        if on {
            let window = NSApp.keyWindow ?? NSApp.mainWindow
                ?? NSApp.orderedWindows.first { $0.isVisible && $0.canBecomeMain && $0.styleMask.contains(.resizable) }
            beforeBoardOnly = (sidebarVisible, window?.styleMask.contains(.fullScreen) ?? false, window)
            boardOnly = true
            sidebarVisible = false
            if let window, !beforeBoardOnly.fullScreen {
                fullScreenExit = NotificationCenter.default.addObserver(forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.setBoardOnly(false) }
                }
                window.toggleFullScreen(nil)
            }
        } else {
            // Prima si smette di ascoltare: uscire dallo schermo intero non deve richiamare questa funzione.
            let listening = fullScreenExit
            if let listening { NotificationCenter.default.removeObserver(listening) }
            fullScreenExit = nil
            boardOnly = false
            sidebarVisible = beforeBoardOnly.sidebar
            if listening != nil, let window = beforeBoardOnly.window, window.styleMask.contains(.fullScreen) {
                DispatchQueue.main.async { if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) } }
            }
        }
    }
    var sidebarWidth: CGFloat = 260
    /// Editor della pagina aperta: la barra strumenti lo usa per formattare.
    weak var currentEditor: EditorController?
    /// Tela infinita aperta: Annulla e Ripristina agiscono su di lei.
    weak var currentBoard: BoardModel?
    /// Testo scritto nel campo Cerca della barra strumenti, da passare alla ricerca.
    var searchSeed = ""
    /// Tag scelto nella barra laterale: la ricerca si apre già filtrata.
    var searchTagSeed: String?
    var searchColorSeed: ColorTag?
    /// Pagina appena creata: l'editor mette il fuoco sul titolo.
    var pendingTitleFocus: UUID?
    /// Pagina trascinata nella barra laterale.
    var draggingPageID: UUID?
    /// Elenco della cartella chiuso per ora con il suo pulsante: la preferenza "showFolderList" resta com'è.
    var folderListCollapsed = false
    /// Editor da cui si sta trascinando un blocco: se il blocco cade su una pagina della barra laterale ci viene spostato.
    @ObservationIgnored weak var draggingBlockEditor: EditorController?

    /// Sposta (o con ⌥ copia) in fondo a `page` il blocco che si sta trascinando. Falso se non c'è un blocco in viaggio.
    @discardableResult
    func dropDraggedBlock(on page: Page) -> Bool {
        guard let editor = draggingBlockEditor, let id = editor.draggingBlockID, let block = editor.block(with: id) else { return false }
        draggingBlockEditor = nil
        guard editor.page.id != page.id, !page.isDatabase else { return true }
        if NSEvent.modifierFlags.contains(.option), let copy = editor.duplicate([block]).first {
            editor.move(copy, to: page)
            toast = "Blocco copiato in «\(page.displayTitle)»"
        } else {
            editor.move(block, to: page)
            toast = "Blocco spostato in «\(page.displayTitle)»"
        }
        return true
    }
    /// Riga di database aperta in anteprima (laterale o al centro).
    var peek: Peek?
    /// Destinazione dell'ultimo link quaderno:// aperto (blocco da evidenziare, vista da mostrare).
    var linkTarget: LinkTarget?

    struct LinkTarget: Equatable {
        let id = UUID()
        var pageID: UUID
        var blockID: UUID?
        var viewID: String?
    }

    struct Peek: Equatable {
        var pageID: UUID
        var centered: Bool
    }

    init(context: ModelContext, secondary: Bool = false) {
        self.context = context
        let first = BrowserTab()
        tabs = [first]
        activeTabID = first.id
        // Le finestre in più non sostituiscono i collegamenti della finestra principale.
        guard !secondary else { return }
        #if os(macOS)
        MentionResolver.pageInfo = { [weak self] id in
            guard let page = self?.page(with: id), !page.isEffectivelyTrashed else { return nil }
            return (PageIcon.plain(page.icon), page.displayTitle)
        }
        MentionResolver.openPage = { [weak self] id in
            guard let self, let page = self.page(with: id) else { return }
            self.open(page)
        }
        #endif
    }

    // MARK: - Schede e cronologia

    var activeTabIndex: Int { tabs.firstIndex { $0.id == activeTabID } ?? 0 }
    var activeTab: BrowserTab { tabs[activeTabIndex] }
    var route: Route { activeTab.route }

    var currentPageID: UUID? {
        if case .page(let id) = route { return id }
        return nil
    }

    func open(_ route: Route, newTab: Bool = false) {
        if newTab {
            var tab = BrowserTab()
            tab.history = [route]
            tabs.append(tab)
            activeTabID = tab.id
        } else {
            tabs[activeTabIndex].push(route)
        }
        if case .page(let id) = route, let page = page(with: id) {
            page.lastOpenedAt = Date()
        }
    }

    /// Apre un link interno: quaderno://page/<id>, con #<blocco> o ?view=<vista>.
    @discardableResult
    func handle(url: URL) -> Bool {
        // Dai widget: la materia dell'esame o la Dashboard.
        if url.scheme == "quaderno", url.host == "studio" { open(.dashboard); return true }
        if url.scheme == "quaderno", url.host == "materia" {
            let id = url.pathComponents.dropFirst().first.flatMap(UUID.init(uuidString:))
            if let id, subjectWith(id) != nil { open(.subject(id)) } else { open(.dashboard) }
            return true
        }
        guard url.scheme == "quaderno", url.host == "page",
              let raw = url.pathComponents.dropFirst().first, let id = UUID(uuidString: raw) else { return false }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let blockID = url.fragment.flatMap(UUID.init(uuidString:))
        let viewID = components?.queryItems?.first { $0.name == "view" }?.value
        var target = page(with: id)
        // Un blocco spostato altrove: si segue il blocco.
        if let blockID, let block = blockWith(blockID), let owner = block.page { target = owner }
        guard let target, !target.isEffectivelyTrashed else {
            NSSound.beep()
            return false
        }
        peek = nil
        if currentPageID != target.id { open(target) }
        linkTarget = LinkTarget(pageID: target.id, blockID: blockID, viewID: viewID)
        return true
    }

    /// Quello che è arrivato da "Condividi → ArqPad" diventa pagine nella materia scelta.
    func collectShared() {
        ShareInbox.collect(context, page: { page(with: $0) }) { createPage(in: $0, open: false, addLink: false) }
    }

    func blockWith(_ id: UUID) -> Block? {
        var descriptor = FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    func open(_ page: Page, newTab: Bool = false) { open(.page(page.id), newTab: newTab) }

    func goBack() {
        guard activeTab.canGoBack else { return }
        tabs[activeTabIndex].position -= 1
    }

    func goForward() {
        guard activeTab.canGoForward else { return }
        tabs[activeTabIndex].position += 1
    }

    func newTab() { open(.home, newTab: true) }

    func closeTab(_ id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        if tabs.count == 1 {
            tabs[0] = BrowserTab()
            activeTabID = tabs[0].id
            return
        }
        closedTabs.append(tabs[index])
        if closedTabs.count > 20 { closedTabs.removeFirst() }
        tabs.remove(at: index)
        if activeTabID == id {
            activeTabID = tabs[min(index, tabs.count - 1)].id
        }
    }

    func closeActiveTab() { closeTab(activeTabID) }

    /// Riapre l'ultima scheda chiusa (⌘⇧T), con la sua cronologia.
    func reopenClosedTab() {
        guard let tab = closedTabs.popLast() else { NSSound.beep(); return }
        tabs.append(tab)
        activeTabID = tab.id
    }

    /// Va alla pagina che contiene quella aperta (⌘⇧U).
    func goUp() {
        guard let id = currentPageID, let page = page(with: id), let parent = page.parent, !parent.isEffectivelyTrashed, !parent.isTeamspace else {
            NSSound.beep(); return
        }
        open(parent)
    }

    /// Crea le pagine dei modelli ricorrenti arrivati a scadenza, in tutti i database.
    func runRecurringTemplates() {
        for db in allPagesEverywhere() where db.isDatabase && !db.isEffectivelyTrashed && !(db.schema?.recurring.isEmpty ?? true) {
            DatabaseController(database: db, workspace: self).runRecurring()
        }
    }

    /// Come in Notion e Note: le pagine nel cestino da più di 30 giorni vengono eliminate.
    func purgeOldTrash() {
        let limit = Date().addingTimeInterval(-30 * 24 * 3600)
        var removed = false
        for page in allPagesEverywhere() where page.isTrashed {
            if let date = page.trashedAt, date < limit {
                context.delete(page)
                removed = true
            }
        }
        if removed { save() }
    }

    func title(for route: Route) -> String {
        switch route {
        case .home: "Home"
        case .library: "Libreria"
        case .dashboard: "Dashboard"
        case .subject(let id): subjectWith(id)?.name ?? "Materia"
        case .page(let id): page(with: id)?.displayTitle ?? "Pagina"
        }
    }

    // MARK: - Lettura

    func didSync() {
        syncGeneration += 1
    }

    func page(with id: UUID) -> Page? {
        var descriptor = FetchDescriptor<Page>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Pagine dello spazio aperto (lo spazio stesso escluso).
    func allPages() -> [Page] {
        allPagesEverywhere().filter { isInCurrentSpace($0) }
    }

    /// Tutte le pagine di tutti gli spazi: solo per la manutenzione (cestino, modelli ricorrenti).
    func allPagesEverywhere() -> [Page] {
        (try? context.fetch(FetchDescriptor<Page>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))) ?? []
    }

    func isInCurrentSpace(_ page: Page) -> Bool {
        !page.isTeamspace && page.teamspace?.id == currentSpaceID
    }

    var currentSpace: Page? { currentSpaceID.flatMap { page(with: $0) } }

    /// Apre un altro spazio: le schede ripartono dalla Home.
    func switchSpace(to space: Page?) {
        guard space?.id != currentSpaceID else { return }
        currentSpaceID = space?.id
        let first = BrowserTab()
        tabs = [first]
        activeTabID = first.id
        closedTabs = []
        peek = nil
        isSearchPresented = false
    }

    /// Pagine radice private (i teamspace non ne fanno parte).
    func rootPages() -> [Page] {
        if let space = currentSpace { return space.visibleChildren }
        return allPages().filter { $0.parent == nil && !$0.isTrashed }.sorted { $0.sortIndex < $1.sortIndex }
    }

    func teamspaces() -> [Page] {
        allPagesEverywhere().filter { $0.isTeamspace && !$0.isTrashed }.sorted { $0.sortIndex < $1.sortIndex }
    }

    @discardableResult
    func createTeamspace(name: String, icon: String = "") -> Page {
        let next = (teamspaces().map(\.sortIndex).max() ?? -1) + 1
        let space = Page(title: name, icon: icon.isEmpty ? "sf:house:gray" : icon, sortIndex: next)
        space.isTeamspace = true
        space.isExpanded = true
        context.insert(space)
        let block = Block(kind: .text, sortIndex: 0)
        context.insert(block)
        block.page = space
        save()
        return space
    }

    // MARK: - Operazioni sulle pagine

    /// Nuova cartella: "simple" ha solo il nome (come nel Finder), "page" ha anche titolo e contenuto.
    @discardableResult
    func createFolder(in parent: Page? = nil, style: String = "simple", open shouldOpen: Bool = true) -> Page {
        let parent = parent ?? currentSpace
        let siblings = parent?.children ?? rootPages()
        let folder = Page(title: "", parent: nil, sortIndex: (siblings.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(folder)
        folder.isFolder = true
        folder.folderStyle = style
        folder.isExpanded = true
        folder.parent = parent
        if let parent { parent.isExpanded = true; if addsLink(parent) { appendLinkBlock(for: folder, in: parent) }; parent.touch() }
        if style == "page" {
            let block = Block(kind: .text, sortIndex: 0)
            context.insert(block)
            block.page = folder
        }
        if shouldOpen { pendingTitleFocus = folder.id; open(folder) }
        save()
        return folder
    }

    /// Le cartelle e gli spazi non hanno un blocco "link" per ogni pagina contenuta.
    private func addsLink(_ parent: Page) -> Bool { !parent.isFolder && !parent.isTeamspace }

    @discardableResult
    func createPage(in parent: Page? = nil, title: String = "", open shouldOpen: Bool = true, addLink: Bool = true) -> Page {
        // Senza genitore la pagina va nella radice dello spazio aperto.
        let parent = parent ?? currentSpace
        let siblings = parent?.children ?? rootPages()
        let next = (siblings.map(\.sortIndex).max() ?? -1) + 1
        let page = Page(title: title, parent: nil, sortIndex: next)
        context.insert(page)
        page.parent = parent
        if let parent {
            parent.isExpanded = true
            if addLink && addsLink(parent) { appendLinkBlock(for: page, in: parent) }
            parent.touch()
        }
        // Una pagina nuova parte con un blocco di testo vuoto.
        let block = Block(kind: .text, sortIndex: 0)
        context.insert(block)
        block.page = page
        if shouldOpen {
            pendingTitleFocus = page.id
            open(page)
        }
        save()
        return page
    }

    private func appendLinkBlock(for page: Page, in parent: Page) {
        // In una cartella gli elementi si vedono nella griglia, non come blocchi.
        if parent.isFolder { return }
        let alreadyLinked = (parent.blocks ?? []).contains { $0.linkedPageID == page.id }
        guard !alreadyLinked else { return }
        let next = (parent.blocks?.map(\.sortIndex).max() ?? -1) + 1
        let link = Block(kind: .page, sortIndex: next)
        link.linkedPageID = page.id
        context.insert(link)
        link.page = parent
    }

    private func removeLinkBlocks(for page: Page) {
        guard let parent = page.parent else { return }
        for block in parent.blocks ?? [] where block.linkedPageID == page.id {
            context.delete(block)
        }
    }

    func trash(_ page: Page) {
        page.isTrashed = true
        page.isFavorite = false
        page.trashedAt = Date()
        removeLinkBlocks(for: page)
        // Se stiamo guardando la pagina (o una sua sottopagina) torniamo alla home.
        if let current = currentPageID, let currentPage = self.page(with: current),
           currentPage.id == page.id || currentPage.isDescendant(of: page) {
            open(.home)
        }
        save()
    }

    /// Conferma nativa prima di spostare lo spazio nel Cestino.
    func confirmDeleteSpace(_ space: Page) {
        let count = (space.children ?? []).filter { !$0.isTrashed }.count
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Eliminare lo spazio \"\(space.displayTitle)\"?"
        alert.informativeText = (count == 0 ? "Lo spazio è vuoto." : count == 1 ? "Contiene 1 pagina, che andrà nel Cestino con lo spazio." : "Contiene \(count) pagine, che andranno nel Cestino con lo spazio.")
            + " Potrai ripristinarlo dal Cestino entro 30 giorni."
        alert.addButton(withTitle: "Elimina spazio").hasDestructiveAction = true
        alert.addButton(withTitle: "Annulla")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        deleteSpace(space)
    }

    /// Elimina uno spazio: va nel Cestino con tutte le sue pagine e si può ripristinare.
    func deleteSpace(_ space: Page) {
        guard space.isTeamspace else { return }
        if currentSpaceID == space.id { switchSpace(to: nil) }
        trash(space)
        showToast("Spazio \"\(space.displayTitle)\" spostato nel Cestino")
    }

    func restore(_ page: Page) {
        page.isTrashed = false
        page.trashedAt = nil
        if let parent = page.parent {
            if parent.isEffectivelyTrashed {
                page.parent = nil
            } else {
                appendLinkBlock(for: page, in: parent)
            }
        }
        save()
    }

    func deletePermanently(_ page: Page) {
        removeLinkBlocks(for: page)
        context.delete(page)
        save()
    }

    func emptyTrash() {
        for page in allPages() where page.isTrashed {
            context.delete(page)
        }
        save()
    }

    /// Pagina nuova a tela infinita (foglietti, forme, frecce, immagini e inchiostro dell'iPad).
    func createBoard(in parent: Page? = nil) {
        let page = createPage(in: parent, open: false)
        page.becomeBoard(in: context)
        save()
        open(page)
    }

    @discardableResult
    func duplicate(_ page: Page) -> Page {
        let copy = Page(title: page.title.isEmpty ? "" : page.title + " (copia)", icon: page.icon, sortIndex: page.sortIndex + 0.5)
        context.insert(copy)
        copy.parent = page.parent
        page.copyContent(to: copy, in: context)
        if let parent = page.parent { appendLinkBlock(for: copy, in: parent) }
        renumberSiblings(of: copy)
        save()
        return copy
    }

    /// Sposta una pagina sotto un nuovo genitore (nil = radice).
    func move(_ page: Page, to newParent: Page?) {
        if let newParent {
            guard newParent.id != page.id, !newParent.isDescendant(of: page) else { return }
        }
        // "Privato" nella barra laterale è la radice dello spazio aperto.
        let newParent = newParent ?? currentSpace
        guard page.parent?.id != newParent?.id else { return }
        removeLinkBlocks(for: page)
        page.parent = newParent
        let siblings = newParent?.visibleChildren ?? rootPages()
        page.sortIndex = (siblings.filter { $0.id != page.id }.map(\.sortIndex).max() ?? -1) + 1
        if let newParent {
            newParent.isExpanded = true
            if addsLink(newParent) { appendLinkBlock(for: page, in: newParent) }
        }
        save()
    }

    /// Riordina: mette `page` subito prima di `target` (stesso genitore di target).
    func reorder(_ page: Page, before target: Page) {
        guard page.id != target.id, !target.isDescendant(of: page) else { return }
        if page.parent?.id != target.parent?.id {
            move(page, to: target.parent)
        }
        var siblings = (target.parent?.visibleChildren ?? rootPages()).filter { $0.id != page.id }
        let index = siblings.firstIndex { $0.id == target.id } ?? siblings.count
        siblings.insert(page, at: index)
        for (i, p) in siblings.enumerated() { p.sortIndex = Double(i) }
        save()
    }

    private func renumberSiblings(of page: Page) {
        let siblings = (page.parent?.visibleChildren ?? rootPages())
        for (i, p) in siblings.enumerated() { p.sortIndex = Double(i) }
    }

    /// Sposta una pagina (con le sottopagine) in un altro spazio: da qui non si vede più.
    func moveToSpace(_ page: Page, _ space: Page?) {
        guard !page.isTeamspace, page.teamspace?.id != space?.id else { return }
        removeLinkBlocks(for: page)
        let siblings = space?.visibleChildren ?? allPagesEverywhere().filter { $0.parent == nil && !$0.isTeamspace && !$0.isTrashed }
        page.sortIndex = (siblings.map(\.sortIndex).max() ?? -1) + 1
        page.parent = space
        save()
        if space?.id != currentSpaceID, route == .page(page.id) { open(.home) }
    }

    func toggleFavorite(_ page: Page) {
        page.isFavorite.toggle()
        save()
    }

    func save() {
        try? context.save()
    }
}

extension Workspace: DatabaseHost {
    func openRow(_ row: Page, mode: String) {
        if mode == "full" { open(row) } else { peek = Peek(pageID: row.id, centered: mode == "center") }
    }
}
