#if os(macOS)
import SwiftUI

struct PageView: View {
    @Bindable var page: Page
    let workspace: Workspace
    @State private var editor: EditorController
    /// Altezza della data in cima: l'inchiostro dell'iPad parte da sotto, dove inizia la pagina.
    @State private var inkTop: CGFloat = 0
    @State private var inkBottom: CGFloat = 0
    /// Dove finisce il testo nel foglio.
    @State private var textBottom: CGFloat = 0
    @State private var hoveringHeader = false
    @State private var showIconPicker = false
    @State private var showCoverPicker = false
    @State private var showFind = false
    @State private var showAddIcon = false
    @State private var addingComment = false
    @AppStorage("showFolderList") private var showFolderList = true
    @AppStorage("folderViewStyle") private var folderViewStyle = "list"
    @AppStorage("textZoom") private var zoom = 1.0

    init(page: Page, workspace: Workspace) {
        self.page = page
        self.workspace = workspace
        _editor = State(initialValue: EditorController(page: page, workspace: workspace))
    }

    var body: some View {
        HStack(spacing: 0) {
            if folderViewStyle == "list", showFolderList, !workspace.folderListCollapsed, let folder = page.parent, folder.isFolder {
                FolderListColumn(folder: folder, current: page, workspace: workspace)
            }
            if page.isFolder && folderViewStyle == "list" {
                // Cartella aperta in modalità elenco: come Note, l'elenco e nessuna pagina scelta.
                FolderListColumn(folder: page, current: nil, workspace: workspace)
                ContentUnavailableView("Nessuna pagina selezionata", systemImage: "doc.text",
                                       description: Text("Scegli una pagina dall'elenco o creane una nuova."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if page.isFolder {
                NotesGalleryView(folder: page, workspace: workspace)
            } else if let pdf = page.standalonePDFBlock {
                StandalonePDFView(page: page, block: pdf, workspace: workspace)
            } else {
            GeometryReader { geo in
                // Come in Notion, un database a pagina intera usa tutta la larghezza.
                let layout = ColumnLayout(totalWidth: geo.size.width, fullWidth: page.fullWidth || page.isDatabase)
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if !page.isDatabase && !page.isFolder {
                            // Come in Note: data e ora dell'ultima modifica, centrate in cima.
                            Text(page.updatedAt.formatted(.dateTime.day().month(.wide).year().hour().minute()))
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.tertiaryText)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 12)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { inkTop = $0 }
                        }
                        header(layout: layout)
                        if page.isDatabaseRow, let db = page.database {
                            RowPropertiesView(row: page, database: db, workspace: workspace)
                                .frame(width: layout.contentWidth, alignment: .leading)
                                .padding(.leading, layout.leading)
                        }
                        if page.isDatabase {
                            DatabaseView(database: page, workspace: workspace, inline: false)
                                .padding(.leading, layout.leading)
                                .padding(.trailing, layout.leading)
                                .frame(width: geo.size.width, alignment: .leading)
                        }
                        if page.isFolder {
                            FolderContentsView(folder: page, workspace: workspace)
                                .frame(width: layout.contentWidth, alignment: .leading)
                                .padding(.leading, layout.leading)
                        }
                        if !page.isFolder || page.folderStyle == "page" {
                            BlockListView(editor: editor)
                                .id(zoom)
                                .frame(width: layout.contentWidth + blockGutterWidth, alignment: .leading)
                                .padding(.leading, layout.leading - blockGutterWidth)
                                .allowsHitTesting(!page.isLocked)
                                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("foglio-inchiostro")).maxY } action: { textBottom = $0 }
                                .onChange(of: page.isLocked) { _, locked in
                                    // Bloccando la pagina il cursore esce dal testo.
                                    if locked { NSApp.keyWindow?.makeFirstResponder(nil) }
                                }
                        }
                        Color.clear
                            .frame(height: max(220, geo.size.height * 0.4))
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                            .onTapGesture { editor.clickBelowContent() }
                    }
                    .coordinateSpace(.named("foglio-inchiostro"))
                    .frame(width: geo.size.width, alignment: .leading)
                    .frame(minHeight: max(geo.size.height, page.inkData == nil ? 0 : inkTop + inkBottom + 60), alignment: .top)
                    // Quadretti o righe scelti sull'iPad.
                    .background { PaperBackground(style: PaperStyle(raw: page.paperRaw)) }
                    // Inchiostro scritto con Apple Pencil sull'iPad: qui si guarda soltanto.
                    .overlay(alignment: .topLeading) {
                        if let ink = page.inkData, !page.isDatabase, !page.isFolder {
                            PageInkOverlay(data: ink) { inkBottom = $0 }
                                .offset(x: layout.leading, y: inkTop)
                            InkHitLayer(page: page, color: Theme.accent)
                                .offset(x: layout.leading, y: inkTop)
                            InkListenLayer(page: page, color: Theme.accent)
                                .offset(x: layout.leading, y: inkTop)
                            if !page.isLocked {
                                InkEqualsLayer(data: ink) { editor.offer(textHeight: textBottom - inkTop) }
                                    .offset(x: layout.leading, y: inkTop)
                            }
                        }
                    }
                }
                .scrollIndicators(.automatic)
                // Il cursore non finisce mai sotto la barra di scrittura.
                .safeAreaPadding(.bottom, canWrite ? WriteBarSize.reserved : 0)
                .onChange(of: workspace.linkTarget, initial: true) { _, target in
                    guard let target, target.pageID == page.id, let blockID = target.blockID,
                          editor.block(with: blockID) != nil else { return }
                    // Si aspetta che la pagina sia disposta, poi si scorre e si evidenzia.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(250))
                        editor.scrollTarget = blockID
                        withAnimation(.easeOut(duration: 0.2)) { editor.flashBlockID = blockID }
                        try? await Task.sleep(for: .seconds(1.6))
                        withAnimation(.easeOut(duration: 0.6)) { if editor.flashBlockID == blockID { editor.flashBlockID = nil } }
                    }
                }
                .onChange(of: InkText.shared.target?.page, initial: true) { _, target in
                    guard target == page.id else { return }
                    Task { @MainActor in
                        // Prima la pagina si allunga per contenere l'inchiostro, poi si scorre: al contrario si finiva nel vuoto.
                        for _ in 0..<30 where inkBottom == 0 { try? await Task.sleep(for: .milliseconds(100)) }
                        try? await Task.sleep(for: .milliseconds(300))
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(InkHitLayer.anchor, anchor: .center) }
                    }
                }
                .onChange(of: editor.scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(target, anchor: .top) }
                    editor.scrollTarget = nil
                }
                }
            }
            // Al centro della pagina, non della finestra: accanto può esserci l'elenco della cartella.
            .overlay(alignment: .bottom) {
                // Come in Notion i chip "Inizia con" stanno in fondo alla pagina vuota.
                if isBlankPage {
                    EmptyPageChips(page: page, workspace: workspace).padding(.bottom, WriteBarSize.reserved + 14)
                }
            }
            .overlay(alignment: .bottom) {
                // Il menu dei blocchi e quello delle menzioni si aprono sotto il cursore: la barra non deve coprirli.
                if canWrite {
                    let covered = editor.slash != nil || editor.mention != nil
                    MacWriteBar(page: page, editor: editor, workspace: workspace)
                        .opacity(covered ? 0 : 1).allowsHitTesting(!covered).accessibilityHidden(covered)
                        .animation(.smooth(duration: 0.15), value: covered)
                }
            }
            }
        }
        .background(Theme.background)
        .onChange(of: page.updatedAt, initial: true) { _, _ in editor.noteChange() }
        .overlay(alignment: .trailing) {
            if !page.isDatabase && !page.isFolder {
                PageOutline(editor: editor).padding(.trailing, 12)
            }
        }
        .overlay(alignment: .topTrailing) {
            if workspace.isFindPresented {
                FindInPageBar(editor: editor) { workspace.isFindPresented = false }
                    .padding(.top, 10).padding(.trailing, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottom) {
            // Sopra la barra di scrittura.
            ListenPill(page: page, blockID: editor.focusedBlockID) { (NSApp.keyWindow?.firstResponder as? NSTextView)?.selectedRange().location }
                .padding(.bottom, WriteBarSize.reserved + 6)
        }
        .overlay(alignment: .topTrailing) {
            if showFind { FindBar(editor: editor, isPresented: $showFind).padding(.top, 12).padding(.trailing, 16).transition(.move(edge: .top).combined(with: .opacity)) }
        }
        .background {
            Button("") { showFind = true }.keyboardShortcut("f", modifiers: .command).opacity(0).allowsHitTesting(false)
        }
        .onDisappear {
            autoVersion()
            if workspace.currentEditor === editor { workspace.currentEditor = nil }
        }
        .onAppear {
            workspace.currentEditor = editor
            if workspace.pendingTitleFocus == page.id {
                workspace.pendingTitleFocus = nil
                editor.focusTitle()
            }
        }
    }

    /// Salva una versione se la pagina è cambiata da quando l'ultima è stata salvata (al massimo una ogni 10 minuti).
    private func autoVersion() {
        guard !page.isDatabase, !page.isTrashed else { return }
        if let last = page.lastVersionAt, Date().timeIntervalSince(last) < 600 { return }
        guard page.updatedAt > (page.lastVersionAt ?? .distantPast) else { return }
        page.lastVersionAt = Date()
        workspace.saveVersion(page, note: "Automatica")
    }

    // MARK: Copertina

    // MARK: Icona, pulsanti e titolo

    /// Dove si scrive c'è la barra di scrittura: non nei database, nelle cartelle, nei PDF e nelle pagine bloccate.
    private var canWrite: Bool { !page.isLocked && !page.isDatabase && !page.isFolder && page.standalonePDFBlock == nil }

    /// Pagina appena creata: nessun contenuto, quindi si mostrano i chip "Inizia con" come in Notion.
    private var isBlankPage: Bool {
        guard !page.isDatabase, !page.isDatabaseRow, !page.isLocked, !page.isTeamspace, !page.isFolder, page.inkData == nil else { return false }
        let blocks = page.blocks ?? []
        return blocks.count <= 1 && blocks.allSatisfy { $0.kind == .text && $0.text.isEmpty }
    }

    /// Se la pagina è un argomento di una materia: materia e stato di studio (Da studiare, Studiato…).
    @ViewBuilder
    private var studyStatusRow: some View {
        if UserDefaults.standard.bool(forKey: "studentMode"), !page.isFolder, !page.isDatabase, !page.isDatabaseRow,
           let subject = workspace.subject(containing: page) {
            Button { workspace.open(.subject(subject.id)) } label: {
                HStack(spacing: 5) {
                    Image(systemName: "graduationcap").foregroundStyle(subject.color)
                    Text(subject.name).foregroundStyle(.secondary)
                }
                .font(Look.detail)
                .frame(height: 22).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Apri la materia")
            TopicStatusMenu(page: page, showsTitle: true)
        }
    }

    /// Intestazione senza copertina: icona a sinistra, a destra titolo, tag e descrizione.
    private func header(layout: ColumnLayout) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 12) {
                    if !page.icon.isEmpty { iconTile }
                    titleField
                }
                // Una riga discreta: materia, stato di studio e tag.
                PageDetailsView(page: page, workspace: workspace, showAdd: !page.isLocked) { studyStatusRow }
                .padding(.leading, 3)
                descriptionField.padding(.leading, 3)
            }
            .padding(.top, 22)
            .padding(.bottom, belowHeader)

            HStack(spacing: 2) {
                if page.icon.isEmpty && !page.isLocked {
                    headerButton("face.smiling", "Aggiungi icona") { showIconPicker = true }
                        .popover(isPresented: $showIconPicker, arrowEdge: .bottom) { iconPicker }
                }
                if page.openComments(on: nil).isEmpty && !addingComment {
                    headerButton("bubble.left", "Aggiungi commento") { addingComment = true }
                }
            }
            .frame(height: 26)
            .opacity(hoveringHeader ? 1 : 0.011)

            BacklinksView(page: page, workspace: workspace)
            PageDiscussionView(page: page, adding: $addingComment)
        }
        .frame(width: layout.contentWidth, alignment: .leading)
        .padding(.leading, layout.leading)
        .contentShape(Rectangle())
        .onHover { hoveringHeader = $0 }
    }

    /// Con l'inchiostro dell'iPad il testo resta all'altezza di prima dell'intestazione nuova: i tratti cadono dove cadevano.
    private var belowHeader: CGFloat {
        guard page.inkData != nil else { return 10 }
        let inSubject = UserDefaults.standard.bool(forKey: "studentMode") && !page.isDatabaseRow && workspace.subject(containing: page) != nil
        return inSubject ? 35 : 4
    }

    /// L'icona accanto al titolo: un clic apre il selettore delle icone di Apple.
    private var iconTile: some View {
        Button { showIconPicker = true } label: {
            IconView(page.icon).font(.system(size: 30))
                .frame(minWidth: 36, minHeight: 40)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Cambia icona")
        .accessibilityLabel("Cambia icona")
        .popover(isPresented: $showIconPicker, arrowEdge: .bottom) { iconPicker }
    }

    private var iconPicker: some View {
        IconPicker(onPick: { page.icon = $0 }, onRemove: page.icon.isEmpty ? nil : { page.icon = "" })
    }

    private var titleField: some View {
        EditableText(
            text: page.title,
            style: TextStyle(
                font: page.fontStyle.platformFont(size: (page.smallText ? 24 : 28) * zoom, weight: .bold),
                color: Palette.text,
                lineSpacing: 2
            ),
            placeholder: page.isFolder ? "Nuova cartella" : "Nuova pagina",
            alwaysShowPlaceholder: true,
            focusRequest: editor.request(for: .title),
            readOnly: page.isLocked,
            onChange: { text, _, _ in
                let clean = text.replacingOccurrences(of: "\n", with: " ")
                if page.title != clean { page.title = clean }
                page.touch()
            },
            onCommand: { command in
                switch command {
                case .returnKey, .shiftReturn, .commandReturn:
                    if let first = editor.visibleBlocks().first, first.kind == .text, first.text.isEmpty {
                        editor.focus(first, caret: .start)
                    } else {
                        let block = editor.insertBlock(after: nil, kind: .text, indent: 0)
                        editor.moveBlockToTop(block)
                        editor.focus(block, caret: .start)
                    }
                    return true
                case .down(let last):
                    guard last else { return false }
                    editor.focusFirstBlock(createIfNeeded: false)
                    return true
                case .rightAtEnd:
                    editor.focusFirstBlock(createIfNeeded: false)
                    return true
                case .tab, .shiftTab:
                    return true
                default:
                    return false
                }
            },
            onFocusHandled: { editor.focusHandled($0) }
        )
    }

    private var descriptionField: some View {
        TextField("Aggiungi una descrizione o un #tag", text: Binding(
            get: { page.summary },
            set: { value in
                // "#nome" seguito da uno spazio nella descrizione diventa un tag della pagina.
                var text = value.replacingOccurrences(of: "\n", with: " ")
                let ns = text as NSString
                let matches = Hashtags.regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
                    .filter { m in
                        let end = m.range.location + m.range.length
                        return end < ns.length && ns.substring(with: NSRange(location: end, length: 1)) == " "
                    }
                for m in matches.reversed() {
                    let tag = ns.substring(with: m.range(at: 1)).lowercased()
                    if !page.hashtags.contains(tag) { workspace.addHashtag(tag, to: page) }
                    text = (text as NSString).replacingCharacters(in: NSRange(location: m.range.location, length: m.range.length + 1), with: "")
                }
                page.summary = text
                page.touch()
            }
        ), axis: .vertical)
        .textFieldStyle(.plain)
        .font(.system(size: page.smallText ? 13 : 14))
        .foregroundStyle(Theme.secondaryText)
        .lineLimit(1...4)
        .disabled(page.isLocked)
        .opacity(page.summary.isEmpty && !hoveringHeader ? 0.6 : 1)
    }

    private func headerButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 13))
                Text(title).font(.system(size: 14))
            }
            .foregroundStyle(Theme.tertiaryText)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverBackground()
    }
}

/// Larghezza della colonna di testo, centrata come nei classici editor a blocchi.
struct ColumnLayout {
    let totalWidth: CGFloat
    let fullWidth: Bool

    var sidePadding: CGFloat { totalWidth < 760 ? 56 : 96 }
    var contentWidth: CGFloat {
        let available = max(200, totalWidth - sidePadding * 2)
        return fullWidth ? available : min(708, available)
    }
    var leading: CGFloat { max(blockGutterWidth, (totalWidth - contentWidth) / 2) }
}

struct CoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(configuration.isPressed ? Theme.hover : .clear)
            .contentShape(Rectangle())
    }
}

// MARK: - Barra superiore della pagina

struct PageTopBar: View {
    @Bindable var page: Page
    let workspace: Workspace
    @State private var showHistory = false
    @State private var showMore = false
    @State private var showComments = false

    var body: some View {
        HStack(spacing: 2) {
            breadcrumb
            spaceLabel
            Spacer(minLength: 12)
            GhostIconButton(systemName: page.openComments(on: nil).isEmpty && !page.comments.contains(where: { !$0.resolved }) ? "bubble.left" : "bubble.left.fill", size: 14, help: "Commenti") { showComments = true }
                .popover(isPresented: $showComments, arrowEdge: .bottom) { CommentsPanel(page: page, workspace: workspace) }
            GhostIconButton(systemName: "link", size: 14, help: "Copia link") { workspace.copyLink(page) }
            GhostIconButton(systemName: page.isFavorite ? "star.fill" : "star", size: 14, help: page.isFavorite ? "Rimuovi dai preferiti" : "Aggiungi ai preferiti") {
                workspace.toggleFavorite(page)
            }
            .foregroundStyle(page.isFavorite ? Color.yellow : Theme.secondaryText)
            if page.isLocked {
                Image(systemName: "lock.fill").font(.system(size: 12)).foregroundStyle(Theme.tertiaryText).help("Pagina bloccata")
            }
            moreMenu
                .popover(isPresented: $showHistory, arrowEdge: .bottom) {
                    VersionHistoryView(page: page, workspace: workspace) { showHistory = false }
                }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .background(Theme.background)
    }

    /// Dopo il percorso, come in Notion: "🔒 Privato" oppure il teamspace.
    @ViewBuilder
    private var spaceLabel: some View {
        if !page.isTeamspace {
            HStack(spacing: 4) {
                if let space = page.teamspace {
                    IconView(space.icon.isEmpty ? "sf:house:gray" : space.icon).font(.system(size: 11))
                    Text(space.displayTitle)
                } else {
                    Image(systemName: "lock.fill").font(.system(size: 10))
                    Text("Privato")
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(Theme.tertiaryText)
            .padding(.horizontal, 6)
            .lineLimit(1)
        }
    }

    private var breadcrumb: some View {
        let trail = page.pathAncestors + [page]
        return HStack(spacing: 0) {
            ForEach(Array(trail.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Text("/")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.tertiaryText)
                        .padding(.horizontal, 2)
                }
                Button { workspace.open(item) } label: {
                    HStack(spacing: 5) {
                        if !item.icon.isEmpty { IconView(item.icon).font(.system(size: 14)) }
                        Text(item.displayTitle)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverBackground()
            }
        }
    }

    /// Pulsante "…": apre il pannello della pagina come in Notion.
    private var moreMenu: some View {
        Button { showMore = true } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverBackground()
        .help("Stile, esportazione e altro")
        .popover(isPresented: $showMore, arrowEdge: .bottom) {
            PageMorePanel(page: page, workspace: workspace, wordCount: wordCount) { action in
                showMore = false
                if action == .history {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { showHistory = true }
                }
            }
        }
    }

    private var wordCount: Int {
        (page.title + " " + page.plainText).split { $0.isWhitespace || $0.isNewline }.count
    }
}
/// Pannello "…" della pagina, con la stessa disposizione di Notion.
struct PageMorePanel: View {
    enum Action { case close, history }

    @Bindable var page: Page
    let workspace: Workspace
    let wordCount: Int
    let done: (Action) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Stile: tre riquadri "Ag".
            HStack(spacing: 4) {
                ForEach(PageFontStyle.allCases) { style in
                    Button { page.fontStyle = style } label: {
                        VStack(spacing: 2) {
                            Text("Ag").font(.system(size: 24, design: style.design))
                                .foregroundStyle(page.fontStyle == style ? Theme.accent : Theme.text)
                            Text(style.label).font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                        }
                        .frame(maxWidth: .infinity).frame(height: 62)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(page.fontStyle == style ? Theme.selected : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hoverBackground(cornerRadius: 10)
                }
            }
            .padding(6)
            Divider()
            section {
                row("text.magnifyingglass", "Trova nella pagina", "⌥⌘F") { workspace.isFindPresented = true }
                row("link", "Copia link") { workspace.copyLink(page) }
                row("doc.on.doc", "Copia contenuto della pagina") { workspace.copyMarkdown(page) }
                row("plus.square.on.square", "Duplica", "⌘D") { workspace.open(workspace.duplicate(page)) }
                if !page.isTeamspace {
                    Menu {
                        SpaceMoveMenu(page: page)
                    } label: { rowLabel("arrow.turn.up.right", "Sposta in un altro spazio", "") }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).hoverBackground(cornerRadius: 8)
                }
                row("trash", "Sposta nel cestino") { workspace.trash(page) }
            }
            Divider()
            section {
                toggleRow("textformat.size.smaller", "Testo piccolo", $page.smallText)
                toggleRow("arrow.left.and.right", "Larghezza intera", $page.fullWidth)
                toggleRow("lock", "Blocca pagina", $page.isLocked)
                row(page.isFavorite ? "star.slash" : "star", page.isFavorite ? "Rimuovi dai preferiti" : "Aggiungi ai preferiti") { workspace.toggleFavorite(page) }
            }
            Divider()
            section {
                row("arrow.uturn.backward", "Annulla", "⌘Z") { NSApp.sendAction(Selector(("undo:")), to: nil, from: nil) }
            }
            Divider()
            section {
                Menu {
                    Button("File… (PDF, immagini, Excel, Markdown, audio)") { done(.close); workspace.importFiles(into: page) }
                    Button("Excel o CSV come tabella in questa pagina") { done(.close); workspace.importFiles(into: page, spreadsheetAsTable: true) }
                } label: { rowLabel("square.and.arrow.down", "Importa", nil) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).hoverBackground(cornerRadius: 8)
                Menu {
                    ForEach(Workspace.ExportFormat.available(for: page), id: \.self) { format in
                        Button(format.title) { done(.close); workspace.export(page, as: format) }
                    }
                } label: { rowLabel("square.and.arrow.up", "Esporta", nil) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).hoverBackground(cornerRadius: 8)
            }
            Divider()
            section {
                Button { done(.history) } label: { rowLabel("clock.arrow.circlepath", "Cronologia versioni", nil) }
                    .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
                row("arrow.up.right", "Apri in una nuova scheda") { workspace.open(page, newTab: true) }
            }
            Divider()
            VStack(alignment: .leading, spacing: 2) {
                Text("Conteggio parole: \(wordCount)")
                Text("Ultima modifica di \(UserName.full)")
                Text(lastEdited)
            }
            .font(.system(size: 12))
            .foregroundStyle(Theme.tertiaryText)
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
        .frame(width: 270)
    }

    private var lastEdited: String {
        let date = page.updatedAt
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return "Oggi alle \(time)" }
        if Calendar.current.isDateInYesterday(date) { return "Ieri alle \(time)" }
        return date.formatted(.dateTime.day().month(.wide).year()) + " alle \(time)"
    }

    private func section<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }.padding(.horizontal, 6).padding(.vertical, 6)
    }

    private func rowLabel(_ symbol: String, _ title: String, _ shortcut: String?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Theme.secondaryText).frame(width: 20)
            Text(title).font(.system(size: 13)).foregroundStyle(Theme.text)
            Spacer(minLength: 8)
            if let shortcut { Text(shortcut).font(.system(size: 12)).foregroundStyle(Theme.tertiaryText) }
        }
        .padding(.horizontal, 8).frame(height: 28).contentShape(Rectangle())
    }

    private func row(_ symbol: String, _ title: String, _ shortcut: String? = nil, action: @escaping () -> Void) -> some View {
        Button { action(); done(.close) } label: { rowLabel(symbol, title, shortcut) }
            .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
    }

    private func toggleRow(_ symbol: String, _ title: String, _ isOn: Binding<Bool>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Theme.secondaryText).frame(width: 20)
            Text(title).font(.system(size: 14)).foregroundStyle(Theme.text)
            Spacer()
            Toggle("", isOn: isOn).toggleStyle(.switch).controlSize(.mini).labelsHidden()
        }
        .padding(.horizontal, 8).frame(height: 28)
    }
}

/// Chip in fondo a una pagina vuota, come la barra "Inizia con" di Notion.
struct EmptyPageChips: View {
    let page: Page
    let workspace: Workspace

    var body: some View {
        VStack(spacing: 10) {
            Text("Inizia con").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondaryText)
            HStack(spacing: 8) {
                NativeMenuButton {
                    ViewLayout.allCases.map { layout in
                        .item(layout.name, symbol: layout.symbol) { workspace.convertToDatabase(page, layout: layout) }
                    }
                } label: { Label("Database", systemImage: "tablecells") }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.large).fixedSize()
                NativeMenuButton {
                    Templates.all.map { template in
                        .item(template.title, symbol: template.symbol) { template.apply(page, workspace) }
                    }
                } label: { Label("Modelli", systemImage: "square.on.square") }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.large).fixedSize()
                NativeMenuButton {
                    [.item("File (PDF, immagini, Excel, Markdown, Evernote, audio)", symbol: "doc") { workspace.importFiles(into: page) },
                     .item("Excel o CSV come tabella", symbol: "tablecells") { workspace.importFiles(into: page, spreadsheetAsTable: true) }]
                } label: { Label("Importa", systemImage: "square.and.arrow.down") }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.large).fixedSize()
                NativeMenuButton {
                    [
                        .item("Bacheca", symbol: "rectangle.split.3x1") { workspace.convertToDatabase(page, layout: .board) },
                        .item("Calendario", symbol: "calendar") { workspace.convertToDatabase(page, layout: .calendar) },
                        .item("Galleria", symbol: "square.grid.2x2") { workspace.convertToDatabase(page, layout: .gallery) },
                        .item("Elenco", symbol: "list.bullet") { workspace.convertToDatabase(page, layout: .list) },
                        .item("Timeline", symbol: "chart.bar.xaxis") { workspace.convertToDatabase(page, layout: .timeline) },
                    ]
                } label: {
                    Image(systemName: "ellipsis").frame(width: 18, height: 18)
                }
                .buttonStyle(.glass).buttonBorderShape(.circle).tint(nil).controlSize(.large).fixedSize()
            }
            .labelStyle(.titleAndIcon)
        }
    }
}

/// Barra "Trova nella pagina" (⌥⌘F): cerca nel testo dei blocchi, Invio e frecce per passare da un risultato all'altro.
struct FindInPageBar: View {
    let editor: EditorController
    let close: () -> Void
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    private var matches: [Block] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return editor.page.sortedBlocks.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        let found = matches
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondaryText)
            TextField("Trova nella pagina", text: $query)
                .textFieldStyle(.plain).frame(width: 180).focused($focused)
                .onSubmit { step(1) }
                .onChange(of: query) { _, _ in index = 0; reveal() }
            if !query.isEmpty {
                Text(found.isEmpty ? "Nessun risultato" : "\(index + 1) di \(found.count)")
                    .font(.system(size: 11)).foregroundStyle(Theme.secondaryText).monospacedDigit()
            }
            Button { step(-1) } label: { Image(systemName: "chevron.up") }.disabled(found.isEmpty).help("Precedente")
            Button { step(1) } label: { Image(systemName: "chevron.down") }.disabled(found.isEmpty).help("Successivo")
            Button { close() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.tertiaryText) }
                .help("Chiudi (Esc)")
        }
        .buttonStyle(.plain)
        .font(.system(size: 13))
        .padding(.horizontal, 12).frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .onAppear { DispatchQueue.main.async { focused = true } }
        .onDisappear { editor.flashBlockID = nil }
        .onExitCommand { close() }
    }

    private func step(_ delta: Int) {
        let count = matches.count
        guard count > 0 else { return }
        index = (index + delta + count) % count
        reveal()
    }

    private func reveal() {
        let found = matches
        guard found.indices.contains(index) else { return }
        let id = found[index].id
        editor.scrollTarget = id
        withAnimation(.easeOut(duration: 0.15)) { editor.flashBlockID = id }
    }
}

/// Zoom del testo delle pagine (⌘+ / ⌘− / ⌘0).
enum TextZoom {
    static let steps: [Double] = [0.8, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0]
    static var current: CGFloat {
        let value = UserDefaults.standard.double(forKey: "textZoom")
        return value == 0 ? 1 : CGFloat(value)
    }
    static func change(_ delta: Int) {
        let now = Double(current)
        let index = steps.firstIndex { $0 >= now - 0.001 } ?? 2
        let next = delta == 0 ? 1.0 : steps[max(0, min(steps.count - 1, index + delta))]
        UserDefaults.standard.set(next, forKey: "textZoom")
    }
}

/// Indice laterale come in Notion: trattini a destra, passandoci sopra compaiono i titoli.
struct PageOutline: View {
    let editor: EditorController
    @State private var expanded = false

    var body: some View {
        let headings = editor.page.sortedBlocks.filter { [.heading1, .heading2, .heading3].contains($0.kind) && !$0.text.isEmpty }
        if headings.count >= 2 {
            VStack(alignment: .trailing, spacing: expanded ? 2 : 8) {
                ForEach(headings, id: \.id) { heading in
                    let level = heading.kind == .heading1 ? 0 : heading.kind == .heading2 ? 1 : 2
                    Button {
                        editor.scrollTarget = heading.id
                        withAnimation(.easeOut(duration: 0.2)) { editor.flashBlockID = heading.id }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                            withAnimation { if editor.flashBlockID == heading.id { editor.flashBlockID = nil } }
                        }
                    } label: {
                        if expanded {
                            Text(heading.text)
                                .font(.system(size: 12, weight: level == 0 ? .semibold : .regular))
                                .foregroundStyle(level == 0 ? Theme.text : Theme.secondaryText)
                                .lineLimit(1)
                                .padding(.leading, CGFloat(level) * 12)
                                .frame(width: 220, alignment: .leading)
                                .padding(.horizontal, 8).frame(height: 24)
                                .contentShape(Rectangle())
                        } else {
                            Capsule().fill(Theme.tertiaryText.opacity(0.6))
                                .frame(width: CGFloat(16 - level * 4), height: 2)
                                .frame(width: 20, alignment: .trailing)
                        }
                    }
                    .buttonStyle(.plain)
                    .hoverBackground(cornerRadius: 6)
                }
            }
            .padding(expanded ? 8 : 6)
            .background {
                if expanded {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial)
                        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                }
            }
            .onHover { inside in withAnimation(.easeOut(duration: 0.15)) { expanded = inside } }
        }
    }
}
#endif
