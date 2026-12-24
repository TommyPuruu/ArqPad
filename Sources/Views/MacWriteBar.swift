#if os(macOS)
import SwiftUI

/// La barra di scrittura sul Mac: gli stessi comandi che stavano nella barra in alto, in fondo alla pagina come sull'iPad.
struct MacWriteBar: View {
    let page: Page
    let editor: EditorController
    let workspace: Workspace
    @State private var showFormat = false
    @State private var format = FormatState()

    var body: some View {
        WriteBarShell(showPanel: showFormat) {
            WriteFormatPanel(state: format, actions: FormatActions(
                kind: { applyStyle($0); refreshSoon() },
                toggle: { path in inText { $0.toggle(Self.key(path)) } },
                color: { id in inText { $0.setColor(id ?? "none") } }
            ))
        } tools: {
            WriteBarButton(title: "Formato", symbol: "textformat", isOn: showFormat) {
                refresh()
                withAnimation(.smooth(duration: 0.22)) { showFormat.toggle() }
            }
            WriteBarButton(title: "Elenco di controllo", symbol: "checklist") { applyStyle(focusedKind == .todo ? .text : .todo) }
            WriteBarButton(title: "Tabella", symbol: "tablecells") { insert(.table) }
            WriteBarRule()
            // Tutto quello che si inserisce con "/" si trova anche qui, con un clic.
            NativeMenuButton { attachMenu } label: { WriteBarIcon(symbol: "paperclip") }
                .buttonStyle(.plain)
                .help("Inserisci immagini, video, mappe, file e altro").accessibilityLabel("Allega")
            WriteBarButton(title: "Registra audio", symbol: "waveform") { insert(.recording) }
            WriteBarButton(title: "Inserisci un blocco (/)", symbol: "plus") { openInsertMenu() }
        } side: {}
        .onReceive(NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)) { note in
            // Il pannello segue il cursore solo mentre è aperto.
            guard showFormat, note.object is BlockNSTextView else { return }
            refreshSoon()
        }
        .onChange(of: editor.focusedBlockID) { if showFormat { refreshSoon() } }
        .onExitCommand { withAnimation(.smooth(duration: 0.22)) { showFormat = false } }
    }

    // MARK: Testo attivo

    private var textView: BlockNSTextView? {
        guard editor.focusedBlockID != nil else { return nil }
        let windows = [NSApp.keyWindow, NSApp.mainWindow].compactMap { $0 } + NSApp.windows
        return windows.lazy.compactMap { $0.firstResponder as? BlockNSTextView }.first
    }

    private var focusedKind: BlockKind? { editor.focusedBlockID.flatMap { editor.block(with: $0) }?.kind }

    private func refresh() {
        let new = FormatState(kind: focusedKind, inline: textView?.selectionFormat)
        if new != format { format = new }
    }

    /// Dopo un cambio l'editor aggiorna prima il testo e il cursore.
    private func refreshSoon() { DispatchQueue.main.async { refresh() } }

    private func inText(_ change: (BlockNSTextView) -> Void) {
        guard let textView else { return }
        change(textView)
        refreshSoon()
    }

    private static func key(_ path: WritableKeyPath<InlineFormat, Bool>) -> InlineFormatKey {
        switch path {
        case \.bold: .bold
        case \.italic: .italic
        case \.underline: .underline
        default: .strike
        }
    }

    // MARK: Blocchi

    /// Blocco su cui agire: quello con il cursore, altrimenti l'ultimo della pagina.
    private var targetBlock: Block? {
        if let id = editor.focusedBlockID, let block = editor.block(with: id) { return block }
        return editor.visibleBlocks().last
    }

    private func applyStyle(_ kind: BlockKind) {
        if let block = targetBlock, block.kind.isTextual {
            editor.turn(block, into: kind)
        } else {
            editor.focus(editor.insertBlock(after: targetBlock, kind: kind))
        }
    }

    private func insert(_ kind: BlockKind) {
        let anchor = targetBlock
        let block: Block
        if let anchor, anchor.kind.isTextual, anchor.text.isEmpty { block = anchor } else { block = editor.insertBlock(after: anchor, kind: .text) }
        editor.convert(block, to: kind)
    }

    private func openInsertMenu() {
        showFormat = false
        editor.openSlashMenu(below: targetBlock ?? editor.insertBlock(after: nil, kind: .text))
    }

    private var attachMenu: [MenuEntry] {
        [
            .header("Media"),
            .item("Immagine", symbol: "photo") { insert(.image) },
            .item("Video", symbol: "play.rectangle") { insert(.video) },
            .item("Audio", symbol: "speaker.wave.2") { insert(.audio) },
            .item("Registrazione", symbol: "waveform") { insert(.recording) },
            .item("Mappa", symbol: "map") { insert(.map) },
            .separator,
            .header("File"),
            .item("PDF", symbol: "doc.richtext") { insert(.pdf) },
            .item("File", symbol: "paperclip") { insert(.file) },
            .item("Importa file…", symbol: "square.and.arrow.down") { workspace.importFiles(into: page) },
            .item("Tabella da Excel o CSV…", symbol: "tablecells") { workspace.importFiles(into: page, spreadsheetAsTable: true) },
            .separator,
            .header("Web"),
            .item("Segnalibro", symbol: "bookmark") { insert(.bookmark) },
            .item("Pagina web", symbol: "globe") { insert(.embed) },
            .separator,
            .header("Altro"),
            .item("Equazione", symbol: "function") { insert(.equation) },
            .item("Grafico di funzioni", symbol: BlockKind.graph.symbol) { insert(.graph) },
            .item("Codice", symbol: "chevron.left.forwardslash.chevron.right") { insert(.code) },
            .item("Database", symbol: "tablecells.badge.ellipsis") { insert(.database) },
            .item("Indice", symbol: "list.bullet.indent") { insert(.toc) },
            .item("Pulsante", symbol: "button.horizontal.top.press") { insert(.button) },
            .item("Blocco sincronizzato", symbol: "arrow.triangle.2.circlepath") { insert(.synced) },
        ]
    }
}
#endif
