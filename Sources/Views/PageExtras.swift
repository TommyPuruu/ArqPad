#if os(macOS)
import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Commenti

/// Un commento: sulla pagina (blockID nil) o su un blocco. I commenti con lo stesso blockID formano una discussione.
nonisolated struct PageComment: Codable, Identifiable, Hashable {
    var id = UUID()
    var blockID: UUID?
    var text: String
    var author: String
    var date = Date()
    var resolved = false
}

extension Page {
    var comments: [PageComment] {
        get { commentsData.flatMap { try? JSONDecoder().decode([PageComment].self, from: $0) } ?? [] }
        set { commentsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    func openComments(on blockID: UUID?) -> [PageComment] {
        comments.filter { $0.blockID == blockID && !$0.resolved }
    }

    func addComment(_ text: String, on blockID: UUID?) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        comments.append(PageComment(blockID: blockID, text: clean, author: CommentAuthor.name))
    }

    func deleteComment(_ id: UUID) { comments.removeAll { $0.id == id } }

    /// Risolve (o riapre) tutta la discussione di un blocco o della pagina.
    func setResolved(_ resolved: Bool, blockID: UUID?) {
        comments = comments.map { c in
            var c = c
            if c.blockID == blockID { c.resolved = resolved }
            return c
        }
    }
}

nonisolated enum CommentAuthor {
    static var name: String { UserName.full.isEmpty ? "Tu" : UserName.full }
    static var initial: String { String(name.prefix(1)).uppercased() }
}

/// Discussione come in Notion: commenti con avatar, nome e ora, e in fondo il campo per rispondere.
struct CommentThreadView: View {
    @Bindable var page: Page
    let blockID: UUID?
    var autofocus = false
    var showsResolve = true
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        let thread = page.openComments(on: blockID)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(thread) { comment in
                HStack(alignment: .top, spacing: 8) {
                    Avatar()
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(comment.author).font(.system(size: 13, weight: .semibold))
                            Text(comment.date, format: .relative(presentation: .named))
                                .font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
                            Spacer()
                            if showsResolve, comment.id == thread.first?.id {
                                GhostIconButton(systemName: "checkmark.circle", size: 13, help: "Risolvi") {
                                    page.setResolved(true, blockID: blockID)
                                }
                            }
                            Menu {
                                Button("Copia testo") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(comment.text, forType: .string)
                                }
                                Button("Elimina commento", role: .destructive) { page.deleteComment(comment.id) }
                            } label: {
                                Image(systemName: "ellipsis").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                            }
                            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                        }
                        Text(comment.text).font(.system(size: 14)).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack(alignment: .center, spacing: 8) {
                Avatar()
                TextField(thread.isEmpty ? "Aggiungi un commento…" : "Rispondi…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 14)).lineLimit(1...6)
                    .focused($focused)
                    .onSubmit(send)
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 20))
                        .foregroundStyle(draft.trimmingCharacters(in: .whitespaces).isEmpty ? Theme.tertiaryText : Theme.accent)
                }
                .buttonStyle(.plain).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear { if autofocus { DispatchQueue.main.async { focused = true } } }
    }

    private func send() {
        page.addComment(draft, on: blockID)
        draft = ""
        focused = true
    }
}

private struct Avatar: View {
    var body: some View {
        Text(CommentAuthor.initial)
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(Circle().fill(Color(red: 0.36, green: 0.55, blue: 0.85)))
    }
}

/// Discussioni della pagina sotto il titolo, come in Notion.
struct PageDiscussionView: View {
    @Bindable var page: Page
    @Binding var adding: Bool

    var body: some View {
        if adding || !page.openComments(on: nil).isEmpty {
            CommentThreadView(page: page, blockID: nil, autofocus: adding)
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Divider() }
                .padding(.bottom, 8)
                .onChange(of: page.openComments(on: nil).isEmpty) { _, empty in if empty { adding = false } }
        }
    }
}

/// Pannello "Commenti" della barra in alto: tutte le discussioni, aperte o risolte.
struct CommentsPanel: View {
    @Bindable var page: Page
    let workspace: Workspace
    @State private var showResolved = false

    var body: some View {
        let all = page.comments.filter { $0.resolved == showResolved }
        let threads = Dictionary(grouping: all, by: { $0.blockID?.uuidString ?? "page" })
            .values.sorted { ($0.first?.date ?? .distantPast) > ($1.first?.date ?? .distantPast) }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Commenti").font(.system(size: 15, weight: .bold))
                Spacer()
                Picker("", selection: $showResolved) {
                    Text("Aperti").tag(false)
                    Text("Risolti").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 10)
            if threads.isEmpty {
                ContentUnavailableView {
                    Label(showResolved ? "Nessun commento risolto" : "Nessun commento", systemImage: "bubble.left.and.bubble.right")
                } description: {
                    if !showResolved { Text("Seleziona un blocco e usa Commenta (⌘⇧M) per iniziarne uno.") }
                }
                .padding(.vertical, 12)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(threads, id: \.first!.id) { thread in
                            threadView(thread)
                        }
                    }
                    .padding(.horizontal, 12).padding(.bottom, 12)
                }
            }
        }
        .frame(width: 360, height: threads.isEmpty ? nil : 440)
    }

    @ViewBuilder
    private func threadView(_ thread: [PageComment]) -> some View {
        let blockID = thread.first?.blockID
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Capsule().fill(Theme.accent).frame(width: 3)
                Text(quote(blockID)).font(.system(size: 12)).foregroundStyle(Theme.secondaryText).lineLimit(2)
                Spacer()
                if showResolved {
                    Button("Riapri") { page.setResolved(false, blockID: blockID) }
                        .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.accent)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
            .onTapGesture {
                if let blockID { workspace.linkTarget = .init(pageID: page.id, blockID: blockID) }
            }
            if showResolved {
                ForEach(thread) { c in
                    Text("\(c.author): \(c.text)").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                }
            } else {
                CommentThreadView(page: page, blockID: blockID)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
    }

    private func quote(_ blockID: UUID?) -> String {
        guard let blockID else { return "Pagina" }
        guard let block = (page.blocks ?? []).first(where: { $0.id == blockID }) else { return "Blocco eliminato" }
        return block.text.isEmpty ? block.kind.title : block.text
    }
}

// MARK: - Backlink

extension Workspace {
    /// Pagine che menzionano questa pagina (@) o la collegano con "Link alla pagina".
    func backlinks(to page: Page) -> [Page] {
        let id = page.id
        let key = Data(id.uuidString.utf8)
        let descriptor = FetchDescriptor<Block>()
        guard let blocks = try? context.fetch(descriptor) else { return [] }
        var seen = Set<UUID>()
        var result: [Page] = []
        for block in blocks {
            guard let owner = block.page, owner.id != id, !owner.isEffectivelyTrashed else { continue }
            let linked = block.linkedPageID == id && block.kind == .linkToPage
            let mentioned = block.formatting.map { $0.range(of: key) != nil } ?? false
            if (linked || mentioned) && seen.insert(owner.id).inserted { result.append(owner) }
        }
        return result.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
    }
}

/// "N backlink" sotto il titolo: un clic mostra le pagine che puntano qui.
struct BacklinksView: View {
    let page: Page
    let workspace: Workspace
    @State private var expanded = false

    var body: some View {
        let links = workspace.backlinks(to: page)
        if !links.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Button { withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() } } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                        Text(links.count == 1 ? "1 backlink" : "\(links.count) backlink").font(.system(size: 14))
                    }
                    .foregroundStyle(Theme.tertiaryText)
                    .padding(.horizontal, 4).frame(height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain).hoverBackground()
                if expanded {
                    ForEach(links) { linked in
                        Button { workspace.open(linked) } label: {
                            HStack(spacing: 6) {
                                IconView(linked.icon).font(.system(size: 14))
                                Text(linked.displayTitle).font(.system(size: 14)).foregroundStyle(Theme.text)
                                    .underline(color: Theme.divider)
                            }
                            .padding(.horizontal, 4).frame(height: 26).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).hoverBackground()
                    }
                }
            }
            .padding(.bottom, 4)
        }
    }
}

// MARK: - Copertina

/// Riempimento della copertina: sfumatura, immagine caricata o immagine da link.
struct CoverFill: View {
    let page: Page
    var position: Double?
    @State private var remote: NSImage?

    var body: some View {
        let y = position ?? page.coverPosition
        GeometryReader { geo in
            Group {
                if let preset = CoverPreset(rawValue: page.cover) {
                    Rectangle().fill(preset.gradient)
                } else if let image = image {
                    positioned(image, in: geo.size, y: y)
                } else {
                    Rectangle().fill(Theme.chip)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .clipped()
        }
        .task(id: page.cover) {
            guard page.cover.hasPrefix("url:"), let url = URL(string: String(page.cover.dropFirst(4))) else { remote = nil; return }
            if let data = await SafeNet.data(from: url) { remote = NSImage(data: data) }
        }
    }

    private var image: NSImage? {
        if page.cover == "image", let data = page.coverData { return NSImage(data: data) }
        if page.cover.hasPrefix("url:") { return remote }
        return nil
    }

    /// Riempie lo spazio come scaledToFill, ma con l'altezza visibile scelta da "Riposiziona".
    private func positioned(_ image: NSImage, in size: CGSize, y: Double) -> some View {
        let w = max(image.size.width, 1), h = max(image.size.height, 1)
        let scale = max(size.width / w, size.height / h)
        let dw = w * scale, dh = h * scale
        return Image(nsImage: image).resizable()
            .frame(width: dw, height: dh)
            .offset(x: -(dw - size.width) / 2, y: -(dh - size.height) * y)
    }

    static func hasCover(_ page: Page) -> Bool { !page.cover.isEmpty }
    static func isImage(_ page: Page) -> Bool { page.cover == "image" || page.cover.hasPrefix("url:") }
}

/// Copertina della pagina con "Cambia copertina", "Riposiziona" e "Rimuovi".
struct PageCoverView: View {
    @Bindable var page: Page
    @Binding var hovering: Bool
    @State private var showPicker = false
    @State private var repositioning = false
    @State private var dragStart: Double?
    @State private var livePosition: Double?

    private let height: CGFloat = 260

    var body: some View {
        CoverFill(page: page, position: livePosition)
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .overlay {
                if repositioning {
                    Text("Trascina l'immagine per riposizionarla")
                        .font(.system(size: 12)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(.black.opacity(0.55)))
                }
            }
            .gesture(repositioning ? drag : nil)
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 0) {
                    if repositioning {
                        Button("Salva posizione") {
                            if let livePosition { page.coverPosition = livePosition }
                            livePosition = nil
                            repositioning = false
                        }
                        Divider().frame(height: 14)
                        Button("Annulla") { livePosition = nil; repositioning = false }
                    } else {
                        Button("Cambia copertina") { showPicker = true }
                        if CoverFill.isImage(page) {
                            Divider().frame(height: 14)
                            Button("Riposiziona") { livePosition = page.coverPosition; repositioning = true }
                        }
                        Divider().frame(height: 14)
                        Button("Rimuovi") { removeCover() }
                    }
                }
                .buttonStyle(CoverButtonStyle())
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.popover))
                .padding(12)
                .opacity(hovering || repositioning ? 1 : 0.011)
                .popover(isPresented: $showPicker, arrowEdge: .bottom) {
                    CoverPicker(page: page)
                }
            }
            .onHover { hovering = $0 }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                let start = dragStart ?? livePosition ?? page.coverPosition
                if dragStart == nil { dragStart = start }
                // Trascinare verso il basso mostra la parte alta dell'immagine.
                livePosition = min(1, max(0, start - Double(value.translation.height) / Double(height * 2)))
            }
            .onEnded { _ in dragStart = nil }
    }

    private func removeCover() {
        withAnimation(.easeInOut(duration: 0.3)) {
            page.cover = ""
            page.coverData = nil
            page.coverPosition = 0.5
        }
    }
}

/// Selettore copertina come in Notion: Galleria, Carica, Link.
struct CoverPicker: View {
    @Bindable var page: Page
    @Environment(\.dismiss) private var dismiss
    @State private var tab = "gallery"
    @State private var link = ""
    @State private var dropTargeted = false

    private let columns = Array(repeating: GridItem(.fixed(118), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                tabButton("gallery", "Galleria")
                tabButton("upload", "Carica")
                tabButton("link", "Link")
                Spacer()
                Button("Rimuovi") {
                    page.cover = ""
                    page.coverData = nil
                    dismiss()
                }
                .buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 6).padding(.vertical, 3).hoverBackground()
            }
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)
            Divider()
            switch tab {
            case "upload": upload
            case "link": linkTab
            default: gallery
            }
        }
        .frame(width: 540)
    }

    private func tabButton(_ id: String, _ title: String) -> some View {
        Button { tab = id } label: {
            Text(title).font(.system(size: 13, weight: .medium))
                .foregroundStyle(tab == id ? Theme.text : Theme.secondaryText)
                .padding(.vertical, 4)
                .background(alignment: .bottom) { if tab == id { Rectangle().fill(Theme.text).frame(height: 2).offset(y: 7) } }
        }
        .buttonStyle(.plain)
    }

    private var gallery: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Colori e sfumature")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 12).padding(.top, 10)
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(CoverPreset.allCases) { preset in
                    Button {
                        page.cover = preset.rawValue
                        page.coverData = nil
                        dismiss()
                    } label: {
                        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(preset.gradient).frame(width: 118, height: 64)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
    }

    private var upload: some View {
        VStack(spacing: 10) {
            Button("Carica file") { choose() }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.large).frame(maxWidth: .infinity)
            Text("Le immagini più larghe di 1500 pixel funzionano meglio.")
                .font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
            Text("Oppure trascina qui un'immagine")
                .font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
                .frame(maxWidth: .infinity, minHeight: 60)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(dropTargeted ? Theme.accent : Theme.divider, style: StrokeStyle(lineWidth: 1, dash: [4])))
                .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted) { providers in
                    guard let provider = providers.first else { return false }
                    if provider.canLoadObject(ofClass: NSImage.self) {
                        _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                            guard let image = object as? NSImage, let data = image.tiffRepresentation,
                                  let png = NSBitmapImageRep(data: data)?.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { return }
                            Task { @MainActor in setImage(png) }
                        }
                        return true
                    }
                    return false
                }
        }
        .padding(14)
    }

    private var linkTab: some View {
        VStack(spacing: 10) {
            TextField("Incolla il link dell'immagine…", text: $link).textFieldStyle(.roundedBorder)
                .onSubmit(applyLink)
            Button("Invia") { applyLink() }
                .buttonStyle(.glassProminent).disabled(URL(string: link)?.scheme?.hasPrefix("http") != true)
            Text("Funziona con qualsiasi immagine dal web.")
                .font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
        }
        .padding(14)
    }

    private func applyLink() {
        let clean = link.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: clean), url.scheme?.hasPrefix("http") == true else { return }
        page.cover = "url:" + clean
        page.coverData = nil
        page.coverPosition = 0.5
        dismiss()
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        setImage(data)
    }

    private func setImage(_ data: Data) {
        guard NSImage(data: data) != nil else { return }
        page.coverData = data
        page.cover = "image"
        page.coverPosition = 0.5
        dismiss()
    }
}
#endif

#if os(macOS)
// MARK: - Cartelle

/// Contenuto di una cartella come nel Finder: icone o elenco, con "Nuovo" e trascinamento dentro.
struct FolderContentsView: View {
    @Bindable var folder: Page
    let workspace: Workspace
    @AppStorage("folderListMode") private var listMode = false
    @State private var dropTargeted = false

    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 120), spacing: 12)]

    var body: some View {
        let items = folder.visibleChildren
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(items.count == 1 ? "1 elemento" : "\(items.count) elementi")
                    .font(.system(size: 13)).foregroundStyle(Theme.tertiaryText)
                Spacer()
                Picker("", selection: $listMode) {
                    Image(systemName: "square.grid.2x2").tag(false)
                    Image(systemName: "list.bullet").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Toggle("Contenuto", isOn: Binding(get: { folder.folderStyle == "page" }, set: { on in
                    folder.folderStyle = on ? "page" : "simple"
                    if on, (folder.blocks ?? []).isEmpty {
                        let block = Block(kind: .text, sortIndex: 0)
                        workspace.context.insert(block)
                        block.page = folder
                    }
                }))
                .toggleStyle(.button).controlSize(.small).help("Mostra anche testo e blocchi nella cartella")
                Menu { NewItemMenu(parent: folder) } label: { Label("Nuovo", systemImage: "plus") }
                    .menuStyle(.button).controlSize(.small).fixedSize()
            }
            if items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "folder").font(.system(size: 30)).foregroundStyle(Theme.tertiaryText)
                    Text("Cartella vuota").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                    Text("Crea un elemento con Nuovo o trascina qui le pagine dalla barra laterale.")
                        .font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 30)
            } else if listMode {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        Button { workspace.open(item) } label: {
                            HStack(spacing: 8) {
                                PageGlyph(page: item, size: 15).frame(width: 22)
                                Text(item.displayTitle).font(.system(size: 14)).foregroundStyle(Theme.text).lineLimit(1)
                                TagDots(page: item)
                                Spacer()
                                Text(item.updatedAt, format: .dateTime.day().month().year().hour().minute())
                                    .font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
                            }
                            .padding(.horizontal, 6).frame(height: 32).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).hoverBackground()
                        .contextMenu { itemMenu(item) }
                        Divider()
                    }
                }
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(items) { item in
                        Button { workspace.open(item) } label: {
                            VStack(spacing: 6) {
                                PageGlyph(page: item, size: 38)
                                    .frame(width: 64, height: 56)
                                Text(item.displayTitle).font(.system(size: 12)).foregroundStyle(Theme.text)
                                    .lineLimit(2).multilineTextAlignment(.center)
                                TagDots(page: item)
                            }
                            .frame(width: 104).padding(.vertical, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
                        .contextMenu { itemMenu(item) }
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(dropTargeted ? Theme.accent.opacity(0.10) : .clear))
        .onDrop(of: [.plainText], isTargeted: $dropTargeted) { _ in
            if let id = workspace.draggingPageID, id != folder.id, let dragged = workspace.page(with: id) {
                workspace.move(dragged, to: folder)
            }
            workspace.draggingPageID = nil
            return true
        }
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private func itemMenu(_ item: Page) -> some View {
        Button("Apri in un'altra scheda") { workspace.open(item, newTab: true) }
        TagMenu(pages: [item])
        Button("Sposta fuori dalla cartella") { workspace.move(item, to: folder.parent) }
        Button("Sposta nel cestino", role: .destructive) { workspace.trash(item) }
    }
}
#endif
