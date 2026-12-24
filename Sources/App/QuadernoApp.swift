import AppKit
import SwiftData
import SwiftUI

@main
struct QuadernoApp: App {
    let container: ModelContainer
    @State private var workspace: Workspace
    /// Spazio di lavoro della finestra in primo piano: i comandi del menu agiscono su quella, non sempre sulla principale.
    @FocusedValue(\.activeWorkspace) private var focusedWorkspace
    private var active: Workspace { focusedWorkspace ?? workspace }
    @AppStorage("appearance") private var appearance = "system"
    /// Cambiando il colore del tema le finestre si ridisegnano con il nuovo colore.
    @AppStorage(ThemeColor.key) private var themeColor = ThemeColor.multicolor.rawValue

    init() {
        // Un ripristino scelto in Impostazioni → Backup si applica qui, prima di aprire il database.
        let restoreProblem = SyncConfig.testFolder == nil ? BackupManager.applyPendingRestore() : nil
        let schema = Schema([Page.self, Block.self, StudyItem.self, Subject.self, TutorChat.self])
        // Controllo per lo sviluppo: `Quaderno --verifica-cloudkit` prova lo schema con CloudKit
        // su un database vuoto a parte (non tocca i dati) e scrive l'esito.
        if CommandLine.arguments.contains("--verifica-cloudkit") { CloudSync.verifySchema(schema) }
        let configuration: ModelConfiguration
        if let test = SyncConfig.testFolder {
            // Prove della sincronizzazione: un database a parte, i dati veri non si toccano.
            try? FileManager.default.createDirectory(at: test, withIntermediateDirectories: true)
            configuration = ModelConfiguration("Prova", schema: schema, url: test.appending(path: "Quaderno.store"), cloudKitDatabase: .none)
        } else {
            configuration = ModelConfiguration("Quaderno", schema: schema, cloudKitDatabase: CloudSync.database)
        }
        do {
            container = try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("Impossibile aprire il database: \(error)")
        }
        MenuImages.install()
        TypingSaver.shared.start(container.mainContext)
        let workspace = Workspace(context: container.mainContext)
        Seed.populateIfNeeded(workspace)
#if DEBUG
        DemoStudy.showIfAsked(workspace)
#endif
        StudyMenu.workspace = workspace
        SyncServer.shared.start(workspace)
        // Prima volta con la modalità studente: resta attiva per chi usava già il tutor.
        if UserDefaults.standard.object(forKey: "studentMode") == nil {
            UserDefaults.standard.set(UserDefaults.standard.bool(forKey: "tutorEnabled"), forKey: "studentMode")
        }
        _workspace = State(initialValue: workspace)
        if let restoreProblem {
            Task { @MainActor in
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Ripristino non riuscito"
                alert.informativeText = restoreProblem
                alert.runModal()
            }
        }
    }

    /// Tema dell'app su NSApp: con "Automatico" torna davvero a seguire il sistema
    /// (preferredColorScheme(nil) non annulla un tema chiaro o scuro scelto prima).
    static func applyAppearance(_ value: String) {
        switch value {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    var body: some Scene {
        Window("ArqPad", id: "main") {
            RootView()
                .environment(workspace)
                .modelContainer(container)
                .tint(Theme.accent)
                .id(themeColor)
                .frame(minWidth: 760, minHeight: 480)
                .onAppear { Self.applyAppearance(appearance) }
                .onChange(of: appearance) { _, value in Self.applyAppearance(value) }
                // Link quaderno:// da fuori (Safari, Note…) e da quelli cliccati nel testo.
                .onOpenURL { workspace.handle(url: $0) }
                .task {
                    workspace.mergeDuplicates()
                    workspace.purgeOldTrash()
                    workspace.runRecurringTemplates()
                    // Backup automatico: uno al giorno mentre l'app è aperta…
                    while !Task.isCancelled {
                        await BackupManager.shared.runAutomaticInBackground(workspace)
                        try? await Task.sleep(for: .seconds(3600))
                    }
                }
                // Condividi e widget: si raccoglie tornando in ArqPad, si aggiorna lasciandolo. Non mentre si scrive.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in workspace.collectShared() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in ShareInbox.publish(workspace.context) }
                // …e alla chiusura, se l'ultimo ha più di 6 ore.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    BackupManager.shared.runAutomaticIfNeeded(workspace, minimumInterval: 6 * 3600)
                }
        }
        .handlesExternalEvents(matching: ["quaderno"])
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nuova pagina") { active.createPage() }
                    .keyboardShortcut("n")
                Button("Nuova tela infinita") { active.createBoard() }
                    .keyboardShortcut("n", modifiers: [.command, .option])
                Button("Nuova scheda") { active.newTab() }
                    .keyboardShortcut("t")
                Button("Chiudi scheda") { active.closeActiveTab() }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
                NewWindowButton(pageID: active.currentPageID)
                Button("Riapri scheda chiusa") { active.reopenClosedTab() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
                    .disabled(active.closedTabs.isEmpty)
                Divider()
                Button("Importa…") {
                    active.importFiles(into: active.currentPageID.flatMap { active.page(with: $0) })
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])
                Button("Importa Excel o CSV come tabella…") {
                    active.importFiles(into: active.currentPageID.flatMap { active.page(with: $0) }, spreadsheetAsTable: true)
                }
                .disabled(active.currentPageID == nil)
            }
            // Annulla e ripristina agiscono su tutta la pagina: anche blocchi eliminati, spostati o trasformati.
            CommandGroup(replacing: .undoRedo) {
                Button("Annulla") { EditCommands.undo(active) }
                    .keyboardShortcut("z")
                Button("Ripristina") { EditCommands.redo(active) }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            CommandGroup(after: .pasteboard) {
                Divider()
                Button("Elimina blocco") { EditCommands.deleteBlock(active) }
                    .keyboardShortcut(.delete, modifiers: .command)
                Button("Trova nella pagina…") { active.isFindPresented = true }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                    .disabled(active.currentPageID == nil)
            }
            CommandGroup(after: .sidebar) {
                Button("Ingrandisci il testo") { TextZoom.change(1) }
                    .keyboardShortcut("+")
                Button("Riduci il testo") { TextZoom.change(-1) }
                    .keyboardShortcut("-")
                Button("Dimensione reale") { TextZoom.change(0) }
                    .keyboardShortcut("0")
                Divider()
                Button("Cambia tema chiaro/scuro") {
                    let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                    appearance = dark ? "light" : "dark"
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            }
            CommandMenu("Vai") {
                Button("Cerca…") { active.isSearchPresented.toggle() }
                    .keyboardShortcut("f")
                Button("Vai a una pagina…") { active.isSearchPresented.toggle() }
                    .keyboardShortcut("k")
                Divider()
                Button("Indietro") { active.goBack() }
                    .keyboardShortcut("[")
                Button("Avanti") { active.goForward() }
                    .keyboardShortcut("]")
                Button("Home") { active.open(.home) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Menu("Spazio") {
                    Button("Spazio personale") { active.switchSpace(to: nil) }
                        .keyboardShortcut("0", modifiers: [.control, .shift])
                    let spaces = active.teamspaces()
                    ForEach(Array(spaces.prefix(9).enumerated()), id: \.element.id) { index, space in
                        Button(space.displayTitle) { active.switchSpace(to: space) }
                            .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [.control, .shift])
                    }
                    Divider()
                    Button("Elimina questo spazio…") { if let space = active.currentSpace { active.confirmDeleteSpace(space) } }
                        .disabled(active.currentSpace == nil)
                }
                Button(active.tutorShown ? "Nascondi il tutor" : "Mostra il tutor") { active.setTutorShown(!active.tutorShown) }
                    .keyboardShortcut("t", modifiers: [.command, .control])
                    .disabled(!UserDefaults.standard.bool(forKey: "tutorEnabled") && !UserDefaults.standard.bool(forKey: "studentMode"))
                Button("Su di un livello") { active.goUp() }
                    .keyboardShortcut("u", modifiers: [.command, .shift])
                    .disabled(active.currentPageID.flatMap { active.page(with: $0)?.parent }.map { $0.isTeamspace } ?? true)
                Button("Copia link alla pagina") {
                    if let id = active.currentPageID, let page = active.page(with: id) { active.copyLink(page) }
                }
                .keyboardShortcut("l")
                .disabled(active.currentPageID == nil)
                Divider()
                Toggle("Mostra l'elenco della cartella", isOn: Binding(
                    get: { UserDefaults.standard.object(forKey: "showFolderList") as? Bool ?? true },
                    set: { UserDefaults.standard.set($0, forKey: "showFolderList"); active.folderListCollapsed = false }
                ))
                .keyboardShortcut("l", modifiers: [.command, .option])
                Button(active.sidebarVisible ? "Nascondi barra laterale" : "Mostra barra laterale") {
                    withAnimation(.easeOut(duration: 0.2)) { active.sidebarVisible.toggle() }
                }
                .keyboardShortcut("\\")
            }
        }

        // Finestre in più (⌘⇧N): ognuna con le sue schede, sugli stessi dati.
        WindowGroup("ArqPad", id: "extra", for: UUID.self) { $pageID in
            ExtraWindow(pageID: pageID, container: container)
                .tint(Theme.accent)
                .id(themeColor)
                .frame(minWidth: 760, minHeight: 480)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1100, height: 760)

        Settings {
            SettingsView()
                .tint(Theme.accent)
                .id(themeColor)
                .environment(workspace)
        }
        .windowResizability(.contentMinSize)
    }
}

#if os(macOS)
import AppKit

/// macOS 27 nasconde le icone nei menu contestuali; come in Notion le vogliamo vedere.
/// Anche i menu creati da SwiftUI passano di qui quando si aprono.
final class MenuImages: NSObject {
    private static let shared = MenuImages()

    static func install() {
        NotificationCenter.default.removeObserver(shared)
        NotificationCenter.default.addObserver(shared, selector: #selector(menuOpened(_:)), name: NSMenu.didBeginTrackingNotification, object: nil)
    }

    @objc private func menuOpened(_ note: Notification) {
        (note.object as? NSMenu)?.showItemImages()
    }
}
#endif

/// Voce di menu "Nuova finestra": apre la pagina corrente in un'altra finestra.
struct NewWindowButton: View {
    let pageID: UUID?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Nuova finestra") { openWindow(id: "extra", value: pageID ?? UUID()) }
            .keyboardShortcut("n", modifiers: [.command, .shift])
    }
}

/// Finestra in più: stessa interfaccia, con un proprio spazio di lavoro (schede e cronologia).
extension FocusedValues {
    /// Lo spazio di lavoro della finestra attiva (principale o aperta con ⌘⇧N).
    @Entry var activeWorkspace: Workspace?
}

struct ExtraWindow: View {
    let pageID: UUID?
    let container: ModelContainer
    @State private var workspace: Workspace?

    var body: some View {
        Group {
            if let workspace {
                RootView().environment(workspace)
            } else {
                Color.clear
            }
        }
        .modelContainer(container)
        .onAppear {
            guard workspace == nil else { return }
            let w = Workspace(context: container.mainContext, secondary: true)
            if let pageID, let page = w.page(with: pageID) { w.open(page) }
            workspace = w
        }
    }
}

/// Comandi di Modifica che sanno distinguere il testo di un campo dai blocchi della pagina.
@MainActor
enum EditCommands {
    private static var responder: NSResponder? { NSApp.keyWindow?.firstResponder }

    /// Un campo di testo che non è un blocco (ricerca, rinomina, pannelli) usa il suo annulla.
    private static var plainTextView: NSTextView? {
        guard let tv = responder as? NSTextView, !(tv is BlockNSTextView) else { return nil }
        return tv
    }

    static func undo(_ workspace: Workspace) {
        if let tv = plainTextView { tv.undoManager?.undo(); return }
        if let board = workspace.currentBoard { board.endEditing(); board.undoManager.undo(); return }
        if let editor = workspace.currentEditor { editor.undoChange(); return }
        NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
    }

    static func redo(_ workspace: Workspace) {
        if let tv = plainTextView { tv.undoManager?.redo(); return }
        if let board = workspace.currentBoard { board.undoManager.redo(); return }
        if let editor = workspace.currentEditor { editor.redoChange(); return }
        NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
    }

    /// ⌘⌫: nel testo cancella fino a inizio riga; su una riga vuota o su un blocco
    /// non di testo sotto il puntatore (audio, immagine, PDF…) elimina il blocco.
    static func deleteBlock(_ workspace: Workspace) {
        if let board = workspace.currentBoard, plainTextView == nil { board.delete(); return }
        let editor = workspace.currentEditor
        if let editor, editor.hasBlockSelection { editor.deleteSelectedBlocks(); return }
        if let tv = responder as? NSTextView {
            if tv is BlockNSTextView, tv.string.isEmpty, let editor, let id = editor.focusedBlockID, let block = editor.block(with: id) {
                let visible = editor.visibleBlocks()
                let previous = visible.firstIndex(where: { $0.id == id }).flatMap { $0 > 0 ? visible[$0 - 1] : nil }
                editor.delete(block)
                if let previous, previous.kind.isTextual { editor.focus(previous, caret: .end) }
            } else {
                tv.deleteToBeginningOfLine(nil)
            }
            return
        }
        if let editor, let id = editor.hoveredBlockID, let block = editor.block(with: id) {
            editor.delete(block)
            return
        }
        NSSound.beep()
    }
}
