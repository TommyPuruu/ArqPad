#if os(macOS)
import SwiftUI
import AppKit

// MARK: - Pulsante

struct ButtonBlockView: View {
    @Bindable var block: Block
    let editor: EditorController
    @State private var editing = false

    var body: some View {
        let config = block.buttonConfig
        HStack(spacing: 6) {
            Button { run(config) } label: {
                Label(block.text.isEmpty ? "Pulsante" : block.text, systemImage: config.action.symbol)
            }
            .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.large)
            .help(config.action.title)
            Button { editing = true } label: {
                Image(systemName: "gearshape").font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).hoverBackground(cornerRadius: 6).help("Modifica il pulsante")
            .popover(isPresented: $editing, arrowEdge: .bottom) {
                ButtonSetupPanel(block: block, workspace: editor.workspace)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .onAppear {
            if editor.buttonSetupBlockID == block.id {
                editor.buttonSetupBlockID = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { editing = true }
            }
        }
    }

    private func run(_ config: ButtonConfig) {
        let workspace = editor.workspace
        switch config.action {
        case .insert:
            guard !config.value.isEmpty else { editing = true; return }
            let anchor = editor.insertBlock(after: lastBlockBelow(), kind: .text)
            editor.pasteLines(config.value, into: anchor, at: 0)
        case .addToDatabase:
            guard let id = config.target, let db = workspace.page(with: id), db.isDatabase else { editing = true; return }
            let controller = DatabaseController(database: db, workspace: workspace)
            _ = controller.addRow(open: true)
        case .openPage:
            guard let id = config.target, let page = workspace.page(with: id), !page.isEffectivelyTrashed else { editing = true; return }
            workspace.open(page)
        case .openURL:
            var link = config.value.trimmingCharacters(in: .whitespaces)
            guard !link.isEmpty else { editing = true; return }
            if !link.contains("://") { link = "https://" + link }
            if let url = URL(string: link) {
                if url.scheme == "quaderno" { workspace.handle(url: url) } else { SafeOpen.open(url) }
            }
        }
    }

    /// Il contenuto inserito va sotto il pulsante e sotto quanto già inserito prima, come in Notion.
    private func lastBlockBelow() -> Block {
        let visible = editor.visibleBlocks()
        guard let index = visible.firstIndex(where: { $0.id == block.id }) else { return block }
        var last = block
        for next in visible[(index + 1)...] {
            if next.kind == .text && next.text.isEmpty { break }
            if next.kind == .button { break }
            last = next
        }
        return last
    }
}

struct ButtonSetupPanel: View {
    @Bindable var block: Block
    let workspace: Workspace

    var body: some View {
        let binding = Binding(get: { block.buttonConfig }, set: { block.buttonConfig = $0; block.page?.touch() })
        VStack(alignment: .leading, spacing: 12) {
            Text("Pulsante").font(.system(size: 15, weight: .bold))
            PanelGroup {
                HStack {
                    Text("Nome").font(.system(size: 13))
                    TextField("Pulsante", text: $block.text).textFieldStyle(.plain).multilineTextAlignment(.trailing)
                }
                .padding(.horizontal, 12).frame(height: 36)
                PanelDivider()
                Picker("Quando fai clic", selection: binding.action) {
                    ForEach(ButtonConfig.Action.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                .font(.system(size: 13))
                .padding(.horizontal, 12).frame(height: 36)
            }
            switch binding.wrappedValue.action {
            case .insert:
                Text("Blocchi da inserire (Markdown: \"- [ ]\" attività, \"#\" titolo, \"-\" elenco)")
                    .font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                TextEditor(text: binding.value)
                    .font(.system(size: 13, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(6).frame(height: 110)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
            case .openURL:
                TextField("https://…", text: binding.value).textFieldStyle(.roundedBorder)
            case .addToDatabase, .openPage:
                let databases = binding.wrappedValue.action == .addToDatabase
                let pages = workspace.allPages()
                    .filter { !$0.isEffectivelyTrashed && !$0.isDatabaseRow && (databases ? $0.isDatabase : true) }
                    .sorted { $0.displayTitle.localizedCompare($1.displayTitle) == .orderedAscending }
                Picker(databases ? "Database" : "Pagina", selection: binding.target) {
                    Text("Scegli…").tag(UUID?.none)
                    ForEach(pages, id: \.id) { page in Text(page.displayTitle).tag(UUID?.some(page.id)) }
                }
                .font(.system(size: 13))
            }
        }
        .padding(14)
        .frame(width: 340)
    }
}

// MARK: - Blocco sincronizzato

struct SyncedBlockView: View {
    @Bindable var block: Block
    let editor: EditorController
    let metrics: BlockMetrics
    @State private var hovering = false

    private var source: Block? {
        guard let raw = block.urlString, raw.hasPrefix("block:"), let id = UUID(uuidString: String(raw.dropFirst(6))) else { return nil }
        return editor.workspace.blockWith(id)
    }

    var body: some View {
        Group {
            if let source, let page = source.page, !page.isEffectivelyTrashed {
                VStack(alignment: .leading, spacing: 4) {
                    content(source)
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 10))
                        Text("Sincronizzato con \(page.displayTitle)").font(.system(size: 11))
                        Spacer()
                        Button("Apri l'originale") {
                            if let url = URL(string: "quaderno://page/\(page.id.uuidString)#\(source.id.uuidString)") { editor.workspace.handle(url: url) }
                        }
                        .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.accent)
                    }
                    .foregroundStyle(Theme.tertiaryText)
                    .opacity(hovering ? 1 : 0.6)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.orange.opacity(hovering ? 0.8 : 0.45), lineWidth: 1.5))
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(block.urlString == nil ? "Blocco sincronizzato vuoto" : "Il blocco originale non c'è più")
                            .font(.system(size: 13, weight: .medium))
                        Text("Dal menu ⋮⋮ di un blocco scegli \"Copia come blocco sincronizzato\", poi torna qui.")
                            .font(.system(size: 11))
                    }
                    Spacer()
                    if let id = editor.workspace.syncedClipboard {
                        Button("Incolla il blocco copiato") { block.urlString = "block:" + id.uuidString; editor.page.touch() }
                            .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                    }
                }
                .foregroundStyle(Theme.secondaryText)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
            }
        }
        .onHover { hovering = $0 }
    }

    @ViewBuilder private func content(_ source: Block) -> some View {
        let style = metrics.style(for: source.kind, checked: source.isChecked)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            switch source.kind {
            case .todo:
                Button { source.isChecked.toggle(); source.page?.touch() } label: {
                    Image(systemName: source.isChecked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(source.isChecked ? Theme.accent : Theme.secondaryText)
                }
                .buttonStyle(.plain)
            case .bullet: Text("•")
            case .numbered: Text("1.")
            default: EmptyView()
            }
            if source.kind.isTextual {
                // Si scrive direttamente qui: il testo cambia nell'originale e in tutte le copie.
                EditableText(
                    text: source.text,
                    style: style,
                    placeholder: "Scrivi…",
                    runs: source.runs,
                    allowsFormatting: true,
                    readOnly: editor.page.isLocked || (source.page?.isLocked ?? false),
                    onChange: { text, runs, _ in
                        guard source.text != text || source.runs != runs else { return }
                        source.text = text
                        source.runs = runs
                        source.updatedAt = Date()
                        source.page?.touch()
                        editor.page.touch()
                    },
                    onCommand: { command in
                        switch command {
                        case .returnKey, .tab, .shiftTab, .deleteAtStart: return true
                        case .escape, .selectBlock: editor.selectBlock(block); return true
                        default: return false
                        }
                    }
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Label(source.kind.title, systemImage: source.kind.symbol)
                    .font(.system(size: metrics.bodySize)).foregroundStyle(Theme.text)
            }
        }
        .font(Font(style.font))
    }
}

// MARK: - Vista collegata

/// Scelta del database da mostrare in una vista collegata.
struct LinkedDatabasePicker: View {
    @Bindable var block: Block
    let editor: EditorController
    @State private var query = ""

    var body: some View {
        let databases = editor.workspace.allPages()
            .filter { $0.isDatabase && !$0.isEffectivelyTrashed && $0.id != editor.page.id }
            .filter { query.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(query) }
            .sorted { $0.updatedAt > $1.updatedAt }
        VStack(alignment: .leading, spacing: 8) {
            Label("Vista collegata: scegli un database", systemImage: "arrow.up.right.square")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.secondaryText)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.tertiaryText)
                TextField("Cerca un database", text: $query).textFieldStyle(.plain)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10).frame(height: 28)
            .background(Capsule().fill(Color(nsColor: .quaternarySystemFill)))
            if databases.isEmpty {
                Text("Nessun database trovato.").font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
            }
            ForEach(databases.prefix(8), id: \.id) { db in
                Button {
                    block.linkedPageID = db.id
                    editor.page.touch()
                } label: {
                    HStack(spacing: 8) {
                        if db.icon.isEmpty { Image(systemName: "tablecells").foregroundStyle(Theme.secondaryText) } else { IconView(db.icon) }
                        Text(db.displayTitle).foregroundStyle(Theme.text)
                        Spacer()
                        Text("\(db.databaseRows.count) pagine").font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                    }
                    .font(.system(size: 13))
                    .padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain).hoverBackground(cornerRadius: 8)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
    }
}
#endif
