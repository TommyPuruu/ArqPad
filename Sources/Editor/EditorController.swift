import Foundation
import SwiftData
#if os(macOS)
import AppKit
#endif
import SwiftUI

struct SlashState: Equatable {
    var blockID: UUID
    var location: Int
    var query: String = ""
    var selection: Int = 0
}

struct DropIndicator: Equatable {
    var blockID: UUID
    var above: Bool
    /// Rilascio sul lato destro: crea una colonna.
    var side = false
}

/// Logica dell'editor a blocchi di una pagina: inserimento, unione, rientri, menu "/".
@Observable
final class EditorController {
    let page: Page
    let workspace: Workspace

    var focusRequest: FocusRequest?
    var focusedBlockID: UUID?
    var slash: SlashState?
    var mention: MentionState?
    var draggingBlockID: UUID?
    var dropIndicator: DropIndicator?
    /// Blocchi selezionati come blocchi interi (non come testo).
    var selectedBlockIDs: Set<UUID> = []
    var selectionAnchorID: UUID?
    var selectionHeadID: UUID?
    @ObservationIgnored var selectionMonitor: Any?
    /// Blocco multimediale con il riquadro "Carica / Incorpora link" aperto.
    var mediaInputBlockID: UUID?
    /// Blocco "Link alla pagina" con la scelta della pagina aperta.
    var pagePickerBlockID: UUID?
    /// Blocco di cui si sta scegliendo la pagina di destinazione ("Sposta in").
    var moveBlockID: UUID?
    var scrollTarget: UUID?
    /// Blocco raggiunto da un link: resta evidenziato per un attimo, come in Notion.
    var flashBlockID: UUID?
    /// Pulsante appena inserito: si apre subito la configurazione.
    var buttonSetupBlockID: UUID?
    /// Blocco con la discussione aperta (Commenta ⌘⇧M).
    var commentBlockID: UUID?
    /// Blocco equazione con il riquadro di modifica aperto.
    var editingEquationBlockID: UUID?
    var editingGraphBlockID: UUID?
    /// Scrittura a mano da leggere appena si apre l'editor del grafico.
    @ObservationIgnored var graphStrokes: [[CGPoint]] = []
    /// Equazione in linea appena inserita da aprire in modifica.
    var equationEdit: (blockID: UUID, request: EquationEditRequest)?
    /// Cronologia per ⌘Z / ⌘⇧Z di tutta la pagina.
    @ObservationIgnored let history = PageHistory()
    /// Blocco sotto il puntatore: ⌘⌫ elimina un blocco non di testo (audio, immagine…).
    @ObservationIgnored var hoveredBlockID: UUID?

    init(page: Page, workspace: Workspace) {
        self.page = page
        self.workspace = workspace
    }

    private var context: ModelContext { workspace.context }
    var blocks: [Block] { page.sortedBlocks }

    // MARK: - Struttura

    /// Blocchi da mostrare, nascondendo il contenuto degli elenchi a comparsa chiusi.
    func visibleBlocks() -> [Block] {
        var result: [Block] = []
        var hideDeeperThan: Int?
        for block in blocks {
            if let level = hideDeeperThan {
                if block.indent > level { continue }
                hideDeeperThan = nil
            }
            result.append(block)
            if (block.kind == .toggle || block.isToggleHeading) && block.isCollapsed { hideDeeperThan = block.indent }
        }
        return result
    }

    /// Indicatori degli elenchi (numeri e puntini) che dipendono dalla posizione.
    func listMarkers(for visible: [Block]) -> [UUID: String] {
        var markers: [UUID: String] = [:]
        var counters: [Int: Int] = [:]
        for block in visible {
            counters = counters.filter { $0.key <= block.indent }
            switch block.kind {
            case .numbered:
                let n = (counters[block.indent] ?? 0) + 1
                counters[block.indent] = n
                markers[block.id] = Self.numberMarker(n, depth: block.indent)
            case .bullet:
                counters[block.indent] = nil
                markers[block.id] = ["•", "◦", "▪"][block.indent % 3]
            default:
                counters[block.indent] = nil
            }
        }
        return markers
    }

    private static func numberMarker(_ n: Int, depth: Int) -> String {
        switch depth % 3 {
        case 1:
            var value = n - 1
            var letters = ""
            repeat {
                letters = String(UnicodeScalar(97 + value % 26)!) + letters
                value = value / 26 - 1
            } while value >= 0
            return letters + "."
        case 2:
            return roman(n).lowercased() + "."
        default:
            return "\(n)."
        }
    }

    private static func roman(_ number: Int) -> String {
        let table: [(Int, String)] = [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"),
                                      (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")]
        var n = number
        var result = ""
        for (value, letter) in table {
            while n >= value { result += letter; n -= value }
        }
        return result
    }

    /// Il blocco e tutti i blocchi annidati sotto di lui.
    func subtree(of block: Block, in ordered: [Block]? = nil) -> [Block] {
        let ordered = ordered ?? blocks
        guard let index = ordered.firstIndex(where: { $0.id == block.id }) else { return [block] }
        var result = [block]
        for next in ordered[(index + 1)...] {
            if next.indent > block.indent { result.append(next) } else { break }
        }
        return result
    }

    func hasChildren(_ block: Block) -> Bool { subtree(of: block).count > 1 }

    private func renumber(_ ordered: [Block]) {
        for (i, b) in ordered.enumerated() where b.sortIndex != Double(i) {
            b.sortIndex = Double(i)
        }
        normalizeColumns(ordered)
        page.touch()
    }

    /// Le colonne rimaste vuote spariscono; un gruppo con una sola colonna torna normale.
    func normalizeColumns(_ ordered: [Block]? = nil) {
        let ordered = ordered ?? blocks
        var groups: [UUID: [Block]] = [:]
        for b in ordered { if let g = b.columnGroup { groups[g, default: []].append(b) } }
        for (_, members) in groups {
            let indices = Array(Set(members.map(\.columnIndex))).sorted()
            if indices.count < 2 {
                for b in members { b.columnGroup = nil; b.columnIndex = 0 }
            } else {
                for b in members { b.columnIndex = indices.firstIndex(of: b.columnIndex) ?? 0 }
            }
        }
    }

    /// Crea `count` colonne vuote dopo il blocco.
    func insertColumns(_ count: Int, replacing block: Block) {
        let first: Block = block.kind.isTextual && block.text.isEmpty ? block : insertBlock(after: block, indent: 0)
        first.kind = .text
        first.indent = 0
        var created = [first]
        for _ in 1..<count {
            created.append(insertBlock(after: created.last!, kind: .text, indent: 0))
        }
        let after = insertBlock(after: created.last!, kind: .text, indent: 0)
        // Il gruppo si assegna alla fine: prima ogni colonna avrebbe un solo blocco e verrebbe sciolta.
        let group = UUID()
        for (index, b) in created.enumerated() {
            b.columnGroup = group
            b.columnIndex = index
        }
        after.columnGroup = nil
        after.columnIndex = 0
        renumber(blocks)
        focus(first, caret: .start)
    }

    /// Trascinamento a lato di un blocco: il blocco trascinato diventa una nuova colonna.
    func moveBlockBeside(id: UUID, target: Block) {
        guard let dragged = block(with: id), dragged.id != target.id else { return }
        var ordered = blocks
        let moving = subtree(of: dragged, in: ordered)
        guard !moving.contains(where: { $0.id == target.id }) else { return }
        let movingIDs = Set(moving.map(\.id))
        ordered.removeAll { movingIDs.contains($0.id) }
        let group: UUID
        let newIndex: Int
        let insertAfter: Block
        if let existing = target.columnGroup {
            group = existing
            newIndex = target.columnIndex + 1
            for b in ordered where b.columnGroup == group && b.columnIndex >= newIndex { b.columnIndex += 1 }
            insertAfter = ordered.last(where: { $0.columnGroup == group && $0.columnIndex == target.columnIndex }) ?? target
        } else {
            group = UUID()
            newIndex = 1
            let targetTree = subtree(of: target, in: ordered)
            for b in targetTree { b.columnGroup = group; b.columnIndex = 0 }
            insertAfter = targetTree.last ?? target
        }
        let delta = -dragged.indent
        for b in moving {
            b.indent = max(0, b.indent + delta)
            b.columnGroup = group
            b.columnIndex = newIndex
        }
        guard let position = ordered.firstIndex(where: { $0.id == insertAfter.id }) else { return }
        ordered.insert(contentsOf: moving, at: position + 1)
        // L'ordine dentro il gruppo deve restare per colonna.
        let groupBlocks = ordered.filter { $0.columnGroup == group }
        if let start = ordered.firstIndex(where: { $0.columnGroup == group }) {
            let sorted = groupBlocks.enumerated().sorted { ($0.element.columnIndex, $0.offset) < ($1.element.columnIndex, $1.offset) }.map(\.element)
            ordered.removeAll { $0.columnGroup == group }
            ordered.insert(contentsOf: sorted, at: min(start, ordered.count))
        }
        renumber(ordered)
    }

    /// Blocco da mostrare in cima (indice): la pagina ci scorre.
    func scroll(to block: Block) {
        scrollTarget = block.id
    }

    func block(with id: UUID) -> Block? {
        (page.blocks ?? []).first { $0.id == id }
    }

    // MARK: - Inserimento ed eliminazione

    @discardableResult
    func insertBlock(after anchor: Block?, kind: BlockKind = .text, text: String = "", indent: Int? = nil) -> Block {
        var ordered = blocks
        var insertIndex = ordered.count
        if let anchor, let index = ordered.firstIndex(where: { $0.id == anchor.id }) {
            insertIndex = index + 1
            if (anchor.kind == .toggle || anchor.isToggleHeading) && anchor.isCollapsed {
                insertIndex = index + subtree(of: anchor, in: ordered).count
            }
        }
        let block = Block(kind: kind, text: text, indent: indent ?? anchor?.indent ?? 0)
        context.insert(block)
        block.page = page
        block.columnGroup = anchor?.columnGroup
        block.columnIndex = anchor?.columnIndex ?? 0
        ordered.insert(block, at: insertIndex)
        renumber(ordered)
        return block
    }

    @discardableResult
    func insertBlock(before anchor: Block, kind: BlockKind = .text) -> Block {
        var ordered = blocks
        let index = ordered.firstIndex { $0.id == anchor.id } ?? 0
        let block = Block(kind: kind, indent: anchor.indent)
        context.insert(block)
        block.page = page
        block.columnGroup = anchor.columnGroup
        block.columnIndex = anchor.columnIndex
        ordered.insert(block, at: index)
        renumber(ordered)
        return block
    }

    func moveBlockToTop(_ block: Block) {
        var ordered = blocks.filter { $0.id != block.id }
        ordered.insert(block, at: 0)
        renumber(ordered)
    }

    func delete(_ block: Block, includingChildren: Bool = true) {
        let targets = includingChildren ? subtree(of: block) : [block]
        if !includingChildren {
            // I figli salgono di un livello per non restare "orfani".
            for child in subtree(of: block).dropFirst() { child.indent = max(0, child.indent - 1) }
        }
        for b in targets {
            if b.kind == .page, let id = b.linkedPageID, let sub = workspace.page(with: id) {
                sub.isTrashed = true
                sub.trashedAt = Date()
            }
            if slash?.blockID == b.id { slash = nil }
            context.delete(b)
        }
        page.touch()
    }

    /// Sposta il blocco (con i blocchi rientrati sotto) in fondo a un'altra pagina.
    func move(_ block: Block, to target: Page) {
        let group = subtree(of: block)
        let base = block.indent
        var index = (target.blocks ?? []).map(\.sortIndex).max() ?? -1
        for b in group {
            index += 1
            b.page = target
            b.sortIndex = index
            b.indent -= base
            b.columnGroup = nil
            b.updatedAt = Date()
        }
        target.touch()
        page.touch()
    }

    /// Copia un link che apre la pagina e scorre fino al blocco.
    func copyLink(to block: Block) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("quaderno://page/\(page.id.uuidString)#\(block.id.uuidString)", forType: .string)
    }

    func duplicate(_ block: Block) {
        duplicate([block])
    }

    /// Duplica i blocchi (con i loro figli) mettendo le copie subito dopo l'ultimo. Restituisce le copie in ordine.
    @discardableResult
    func duplicate(_ roots: [Block]) -> [Block] {
        var copies: [Block] = []
        var group: [Block] = []
        for root in roots where !group.contains(where: { $0.id == root.id }) {
            group.append(contentsOf: subtree(of: root))
        }
        guard var anchor = group.last else { return [] }
        for original in group where original.kind != .page {
            let copy = insertBlock(after: anchor, kind: original.kind, text: original.text, indent: original.indent)
            copy.isChecked = original.isChecked
            copy.isCollapsed = original.isCollapsed
            copy.calloutIcon = original.calloutIcon
            copy.language = original.language
            copy.formatting = original.formatting
            copy.color = original.color
            copy.isToggleHeading = original.isToggleHeading
            copy.tableData = original.tableData
            copy.columnGroup = original.columnGroup
            copy.columnIndex = original.columnIndex
            copy.fileData = original.fileData
            copy.fileName = original.fileName
            copy.urlString = original.urlString
            copy.mediaWidth = original.mediaWidth
            copy.hasCaption = original.hasCaption
            copy.bookmarkData = original.bookmarkData
            copy.linkedPageID = original.kind == .linkToPage ? original.linkedPageID : nil
            anchor = copy
            copies.append(copy)
        }
        return copies
    }

    /// Crea un blocco per ogni file (immagine, video, audio, PDF o file generico).
    func insertFiles(_ urls: [URL], after block: Block) {
        var anchor = block
        for (index, url) in urls.enumerated() {
            let target = index == 0 && block.kind.isTextual && block.text.isEmpty ? block : insertBlock(after: anchor)
            target.kind = MediaKindInfo.kind(for: url)
            target.text = ""
            target.runs = []
            target.loadFile(from: url)
            anchor = target
        }
        let next = insertBlock(after: anchor)
        focus(next, caret: .start)
        page.touch()
    }

    // MARK: - Azioni sul blocco

    /// Ultimo colore usato (per ⌘⇧H).
    var lastColor: String?

    func setColor(_ color: String?, for block: Block) {
        // Un colore semplice ("green") colora testo e sfondo insieme; "none" toglie il colore.
        if color == "none" {
            block.color = nil
        } else if let color, !color.hasPrefix("bg_"), !color.hasSuffix(":none") {
            block.color = TextColorOption.unified(color)
        } else {
            block.color = TextColorOption.combine(block.color, color)
        }
        block.updatedAt = Date()
        if let color, color != "none", !color.hasSuffix(":none") { lastColor = color }
        page.touch()
    }

    func moveUp(_ block: Block) {
        let visible = visibleBlocks()
        guard let index = visible.firstIndex(where: { $0.id == block.id }), index > 0 else { return }
        // Sale sopra il blocco precedente allo stesso livello (o al suo genitore).
        var target = visible[index - 1]
        if let sibling = visible[..<index].last(where: { $0.indent <= block.indent }) { target = sibling }
        moveBlock(id: block.id, relativeTo: target, above: true)
        focus(block)
    }

    func moveDown(_ block: Block) {
        let ordered = blocks
        guard let index = ordered.firstIndex(where: { $0.id == block.id }) else { return }
        let after = index + subtree(of: block).count
        guard after < ordered.count else { return }
        moveBlock(id: block.id, relativeTo: ordered[after], above: false)
        focus(block)
    }

    func turn(_ block: Block, into kind: BlockKind) {
        switch kind {
        case .page:
            let sub = workspace.createPage(in: page, title: block.text, open: false, addLink: false)
            block.kind = .page
            block.text = ""
            block.runs = []
            block.linkedPageID = sub.id
            workspace.save()
        case .equation:
            block.text = block.text.replacingOccurrences(of: "\u{FFFC}", with: "")
            block.runs = []
            block.kind = .equation
            editingEquationBlockID = block.id
        case .graph:
            // Un'equazione diventa il suo grafico; ogni riga una formula.
            let text = block.text.replacingOccurrences(of: "\u{FFFC}", with: "")
            block.text = block.kind == .equation ? text.replacingOccurrences(of: "\n", with: " ") : text
            block.runs = []
            block.kind = .graph
            editingGraphBlockID = block.id
        default:
            block.kind = kind
            block.isToggleHeading = false
            if kind == .code { block.runs = [] }
            focus(block)
        }
        page.touch()
    }

    func turnIntoToggleHeading(_ block: Block, level: BlockKind) {
        block.kind = level
        block.isToggleHeading = true
        focus(block)
        page.touch()
    }

    var collapsibleBlocks: [Block] {
        blocks.filter { $0.kind == .toggle || $0.isToggleHeading }
    }

    func toggleAll() {
        let all = collapsibleBlocks
        let collapse = all.contains { !$0.isCollapsed }
        withAnimation(.easeOut(duration: 0.15)) {
            for b in all { b.isCollapsed = collapse }
        }
    }

    private func handleShortcut(_ shortcut: BlockShortcut, in block: Block) -> Bool {
        switch shortcut {
        case .duplicate: duplicate(block)
        case .moveUp: moveUp(block)
        case .moveDown: moveDown(block)
        case .turnInto(let kind): turn(block, into: kind)
        case .toggleAll: toggleAll()
        case .lastColor:
            guard let lastColor else { return true }
            setColor(block.color == TextColorOption.combine(block.color, lastColor) && block.color?.contains(lastColor) == true ? nil : lastColor, for: block)
        }
        return true
    }

    // MARK: - Fuoco

    func focus(_ block: Block, caret: Caret = .end) {
        focusRequest = FocusRequest(target: .block(block.id), caret: caret)
    }

    func focusTitle(caret: Caret = .end) {
        focusRequest = FocusRequest(target: .title, caret: caret)
    }

    func focusHandled(_ request: FocusRequest) {
        if focusRequest?.nonce == request.nonce { focusRequest = nil }
    }

    func request(for target: FocusTarget) -> FocusRequest? {
        guard let request = focusRequest, request.target == target else { return nil }
        return request
    }

    @discardableResult
    func focusPrevious(from block: Block, caret: Caret = .end) -> Bool {
        let visible = visibleBlocks()
        guard let index = visible.firstIndex(where: { $0.id == block.id }) else { return false }
        if let previous = visible[..<index].last(where: { $0.kind.isTextual || $0.kind == .table }) {
            if previous.kind == .table {
                let table = previous.table
                focusRequest = FocusRequest(target: .cell(previous.id, row: max(0, table.rows.count - 1), column: 0), caret: caret)
            } else {
                focus(previous, caret: caret)
            }
        } else {
            focusTitle()
        }
        return true
    }

    @discardableResult
    func focusNext(from block: Block, caret: Caret = .start) -> Bool {
        let visible = visibleBlocks()
        guard let index = visible.firstIndex(where: { $0.id == block.id }) else { return false }
        if let next = visible[(index + 1)...].first(where: { $0.kind.isTextual || $0.kind == .table }) {
            if next.kind == .table {
                focusRequest = FocusRequest(target: .cell(next.id, row: 0, column: 0), caret: caret)
            } else {
                focus(next, caret: caret)
            }
            return true
        }
        return false
    }

    /// Dal titolo: Invio o freccia giù portano al primo blocco (creandolo se serve).
    func focusFirstBlock(createIfNeeded: Bool) {
        if let first = visibleBlocks().first(where: { $0.kind.isTextual }) {
            focus(first, caret: .start)
        } else if createIfNeeded {
            let block = insertBlock(after: nil)
            focus(block, caret: .start)
        }
    }

    /// Clic nello spazio vuoto sotto i blocchi.
    func clickBelowContent() {
        if let last = blocks.last, last.kind.isTextual, last.text.isEmpty, last.indent == 0, last.columnGroup == nil {
            focus(last)
        } else {
            let block = insertBlock(after: blocks.last, kind: .text, indent: 0)
            block.columnGroup = nil
            block.columnIndex = 0
            focus(block)
        }
    }

    // MARK: - Comandi da tastiera

    func handle(_ command: TextCommand, in block: Block) -> Bool {
        if page.isLocked {
            // Pagina bloccata: solo spostarsi tra i blocchi.
            switch command {
            case .up, .down, .leftAtStart, .rightAtEnd, .escape: break
            default: return true
            }
        }
        if slash?.blockID == block.id, handleSlashCommand(command) { return true }
        if mention?.blockID == block.id, handleMentionCommand(command) { return true }
        switch command {
        case .returnKey(let caret):
            if block.kind == .code {
                return false // nel codice Invio va a capo
            }
            handleReturn(in: block, caret: caret)
            return true
        case .commandReturn:
            if block.kind == .todo {
                block.isChecked.toggle()
            } else if block.kind == .toggle || block.isToggleHeading {
                block.isCollapsed.toggle()
            } else {
                let next = insertBlock(after: block)
                focus(next, caret: .start)
            }
            return true
        case .shiftReturn:
            return false
        case .deleteAtStart:
            handleDeleteAtStart(in: block)
            return true
        case .up(let firstLine):
            return firstLine ? focusPrevious(from: block) : false
        case .down(let lastLine):
            return lastLine ? focusNext(from: block) : false
        case .leftAtStart:
            return focusPrevious(from: block, caret: .end)
        case .rightAtEnd:
            return focusNext(from: block, caret: .start)
        case .tab:
            if block.kind == .code { return false }
            indent(block)
            return true
        case .shiftTab:
            outdent(block)
            return true
        case .escape:
            selectBlock(block)
            return true
        case .selectBlock:
            selectBlock(block)
            return true
        case .paste(let string, let caret):
            if block.kind == .code { return false }
            pasteLines(string, into: block, at: caret)
            return true
        case .pasteFiles(let urls):
            insertFiles(urls, after: block)
            return true
        case .pasteImage(let data):
            let target = block.kind.isTextual && block.text.isEmpty ? block : insertBlock(after: block)
            target.kind = .image
            target.text = ""
            target.runs = []
            target.fileData = data
            target.fileName = "immagine.png"
            let next = insertBlock(after: target)
            focus(next, caret: .start)
            page.touch()
            return true
        case .shortcut(let shortcut):
            return handleShortcut(shortcut, in: block)
        }
    }

    private func handleReturn(in block: Block, caret: Int) {
        let text = block.text as NSString
        let caret = min(max(caret, 0), text.length)

        // Invio su un elemento di elenco vuoto: esce dall'elenco.
        if block.kind.continuesOnReturn && text.length == 0 {
            if block.indent > 0 { outdent(block) } else { block.kind = .text }
            focus(block, caret: .start)
            return
        }

        // Invio a inizio riga: inserisce un blocco vuoto sopra.
        if caret == 0 && text.length > 0 {
            insertBlock(before: block, kind: block.kind.continuesOnReturn ? block.kind : .text)
            focus(block, caret: .start)
            return
        }

        let before = text.substring(to: caret)
        let after = text.substring(from: caret)
        let runs = block.runs
        block.text = before
        block.runs = runs.clipped(to: NSRange(location: 0, length: caret))

        var kind: BlockKind = block.kind.continuesOnReturn ? block.kind : .text
        var indent = block.indent
        if (block.kind == .toggle || block.isToggleHeading) && !block.isCollapsed {
            kind = .text
            indent = block.indent + 1
        }
        let next = insertBlock(after: block, kind: kind, text: after, indent: indent)
        next.runs = runs.clipped(to: NSRange(location: caret, length: text.length - caret))
        focus(next, caret: .start)
    }

    private func handleDeleteAtStart(in block: Block) {
        if block.kind != .text && block.kind.isTextual {
            block.kind = .text
            block.isToggleHeading = false
            focus(block, caret: .start)
            return
        }
        if block.indent > 0 {
            outdent(block)
            focus(block, caret: .start)
            return
        }
        let visible = visibleBlocks()
        guard let index = visible.firstIndex(where: { $0.id == block.id }) else { return }
        if index == 0 {
            if block.text.isEmpty && visible.count > 1 { delete(block, includingChildren: false) }
            focusTitle()
            return
        }
        let previous = visible[index - 1]
        if previous.kind == .divider {
            delete(previous)
            focus(block, caret: .start)
            return
        }
        if !previous.kind.isTextual {
            if block.text.isEmpty {
                focusPrevious(from: previous)
                delete(block, includingChildren: false)
            }
            return
        }
        let previousLength = (previous.text as NSString).length
        let mergedRuns = previous.runs + block.runs.shifted(by: previousLength)
        previous.text += block.text
        previous.runs = mergedRuns
        delete(block, includingChildren: false)
        focus(previous, caret: .offset(previousLength))
    }

    func indent(_ block: Block) {
        let ordered = blocks
        guard let index = ordered.firstIndex(where: { $0.id == block.id }), index > 0 else { return }
        let previous = ordered[index - 1]
        guard block.indent < previous.indent + 1, block.indent < 8 else { return }
        for b in subtree(of: block, in: ordered) { b.indent += 1 }
        page.touch()
    }

    func outdent(_ block: Block) {
        guard block.indent > 0 else { return }
        for b in subtree(of: block) { b.indent -= 1 }
        page.touch()
    }

    // MARK: - Testo e scorciatoie Markdown

    func textChanged(_ block: Block, text: String, runs: [InlineRun], caret: Int) {
        if block.text != text { block.text = text; block.updatedAt = Date() }
        block.runs = runs
        page.touch()

        if block.kind == .text || block.kind == .bullet || block.kind == .numbered || block.kind == .todo,
           applyMarkdownShortcut(block, caret: caret) {
            return
        }
        updateSlash(for: block, text: text, caret: caret)
        if slash == nil || slash?.blockID != block.id {
            updateMention(for: block, text: text, caret: caret)
        }
    }

    private static let shortcuts: [(String, BlockKind)] = [
        ("### ", .heading3), ("## ", .heading2), ("# ", .heading1),
        ("[] ", .todo), ("[ ] ", .todo), ("[x] ", .todo),
        ("- ", .bullet), ("* ", .bullet), ("+ ", .bullet),
        ("1. ", .numbered), ("1) ", .numbered), ("a. ", .numbered), ("i. ", .numbered),
        ("> ", .toggle), ("\" ", .quote), ("| ", .quote),
    ]

    private func applyMarkdownShortcut(_ block: Block, caret: Int) -> Bool {
        let text = block.text
        if block.kind == .text && text == "---" {
            block.kind = .divider
            block.text = ""
            block.runs = []
            let next = insertBlock(after: block, kind: .text)
            focus(next, caret: .start)
            return true
        }
        if block.kind == .text && text.hasPrefix("```") && caret == 3 {
            let runs = block.runs
            block.kind = .code
            block.text = String(text.dropFirst(3))
            block.runs = runs.removing(NSRange(location: 0, length: 3))
            focus(block, caret: .start)
            return true
        }
        for (prefix, kind) in Self.shortcuts {
            guard text.hasPrefix(prefix), caret == (prefix as NSString).length else { continue }
            // Dentro un elenco si accettano solo le conversioni verso un altro tipo di blocco.
            if block.kind != .text && block.kind == kind { continue }
            if block.kind != .text && ![.todo, .bullet, .numbered].contains(kind) { continue }
            let runs = block.runs
            block.kind = kind
            block.isChecked = prefix == "[x] "
            block.text = String(text.dropFirst(prefix.count))
            block.runs = runs.removing(NSRange(location: 0, length: (prefix as NSString).length))
            focus(block, caret: .start)
            return true
        }
        return false
    }

    // MARK: - Menu "/"

    /// Voci del menu "/" raggruppate come in Notion; con una ricerca, un unico gruppo di risultati.
    func slashSections(for query: String) -> [(title: String, kinds: [BlockKind])] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            let recent = recentSlashKinds
            return (recent.isEmpty ? [] : [("Suggerimenti", recent)]) + BlockKind.slashSections
        }
        // "/trasforma" o "/turn": i tipi in cui trasformare il blocco.
        if "trasforma".hasPrefix(q) && q.count >= 3 || "turn".hasPrefix(q) && q.count >= 3 {
            return [("Trasforma in", BlockKind.turnIntoOptions)]
        }
        let all = BlockKind.slashSections.flatMap(\.kinds) + BlockKind.colorKinds
        // Prima i nomi che iniziano con la ricerca, poi gli altri che la contengono, come in Notion.
        let matches = all.filter { kind in
            kind.title.lowercased().contains(q) || kind.keywords.contains { $0.hasPrefix(q) }
        }
        let sorted = matches.filter { $0.title.lowercased().hasPrefix(q) } + matches.filter { !$0.title.lowercased().hasPrefix(q) }
        return sorted.isEmpty ? [] : [("", sorted)]
    }

    func slashItems(for query: String) -> [BlockKind] {
        slashSections(for: query).flatMap(\.kinds)
    }

    /// Ultimi blocchi inseriti con "/" (sezione "Suggerimenti").
    var recentSlashKinds: [BlockKind] {
        (UserDefaults.standard.stringArray(forKey: "recentSlashKinds") ?? []).compactMap(BlockKind.init(rawValue:))
    }

    private func rememberSlash(_ kind: BlockKind) {
        var list = UserDefaults.standard.stringArray(forKey: "recentSlashKinds") ?? []
        guard kind.colorID == nil else { return }
        list.removeAll { $0 == kind.rawValue }
        list.insert(kind.rawValue, at: 0)
        UserDefaults.standard.set(Array(list.prefix(4)), forKey: "recentSlashKinds")
    }

    private func updateSlash(for block: Block, text: String, caret: Int) {
        let ns = text as NSString
        if var state = slash, state.blockID == block.id {
            guard caret > state.location, state.location < ns.length,
                  ns.character(at: state.location) == UInt16(UInt8(ascii: "/")) else {
                slash = nil
                return
            }
            let query = ns.substring(with: NSRange(location: state.location + 1, length: caret - state.location - 1))
            if query.contains("\n") || query.hasPrefix(" ") || (slashItems(for: query).isEmpty && query.count > 6) {
                slash = nil
                return
            }
            if query != state.query {
                state.query = query
                state.selection = 0
            }
            slash = state
            return
        }
        // Apertura: "/" digitato a inizio blocco o dopo uno spazio.
        guard caret > 0, caret <= ns.length, ns.character(at: caret - 1) == UInt16(UInt8(ascii: "/")) else { return }
        if caret >= 2 {
            let before = ns.substring(with: NSRange(location: caret - 2, length: 1))
            guard before == " " || before == "\n" else { return }
        }
        guard block.kind != .code else { return }
        slash = SlashState(blockID: block.id, location: caret - 1)
    }

    private func handleSlashCommand(_ command: TextCommand) -> Bool {
        guard var state = slash else { return false }
        let items = slashItems(for: state.query)
        switch command {
        case .up:
            guard !items.isEmpty else { return true }
            state.selection = (state.selection - 1 + items.count) % items.count
            slash = state
            return true
        case .down:
            guard !items.isEmpty else { return true }
            state.selection = (state.selection + 1) % items.count
            slash = state
            return true
        case .returnKey, .tab:
            if items.indices.contains(state.selection) {
                applySlash(items[state.selection])
            } else {
                slash = nil
            }
            return true
        case .escape:
            slash = nil
            return true
        default:
            return false
        }
    }

    /// Apre il menu "/" da pulsante "+" accanto a un blocco.
    func openSlashMenu(below block: Block) {
        let target: Block
        if block.kind.isTextual && block.text.isEmpty {
            target = block
            target.text = "/"
        } else {
            target = insertBlock(after: block, kind: .text, text: "/")
        }
        slash = SlashState(blockID: target.id, location: 0)
        focus(target, caret: .end)
    }

    func applySlash(_ kind: BlockKind) {
        guard let state = slash, let block = block(with: state.blockID) else { return }
        slash = nil
        rememberSlash(kind)
        let ns = block.text as NSString
        let length = min(1 + (state.query as NSString).length, ns.length - state.location)
        if length > 0, state.location < ns.length {
            let removed = NSRange(location: state.location, length: length)
            let runs = block.runs
            block.text = ns.replacingCharacters(in: removed, with: "")
            block.runs = runs.removing(removed)
        }
        if let color = kind.colorID {
            setColor(color, for: block)
            focus(block, caret: .offset(min(state.location, (block.text as NSString).length)))
            return
        }
        if kind == .inlineEquation {
            insertInlineEquation(in: block, at: min(state.location, (block.text as NSString).length))
            return
        }
        convert(block, to: kind, cursorAt: state.location)
    }

    func insertInlineEquation(in block: Block, at location: Int) {
        if !block.kind.isTextual || block.kind == .code { block.kind = .text }
        let runs = block.runs
        var format = InlineFormat()
        format.equation = ""
        block.text = (block.text as NSString).replacingCharacters(in: NSRange(location: location, length: 0), with: "\u{FFFC}")
        block.runs = runs.inserting([InlineRun(location: 0, length: 1, format: format)], at: location, length: 1)
        focus(block, caret: .offset(location + 1))
        equationEdit = (block.id, EquationEditRequest(location: location))
        page.touch()
    }

    /// Converte (o inserisce sotto, se il blocco ha già del testo) un blocco del tipo richiesto.
    func convert(_ block: Block, to kind: BlockKind, cursorAt location: Int? = nil) {
        let isEmpty = block.text.isEmpty
        switch kind {
        case .divider:
            let divider: Block
            if isEmpty {
                block.kind = .divider
                divider = block
            } else {
                divider = insertBlock(after: block, kind: .divider)
            }
            let next = insertBlock(after: divider, kind: .text)
            focus(next, caret: .start)
        case .image, .video, .audio, .file, .pdf, .bookmark, .embed:
            let target: Block = isEmpty ? block : insertBlock(after: block)
            target.kind = kind
            target.text = ""
            target.runs = []
            let next = insertBlock(after: target)
            _ = next
            mediaInputBlockID = target.id
            NSApp.keyWindow?.makeFirstResponder(nil)
        case .linkedView:
            let target: Block = isEmpty ? block : insertBlock(after: block)
            target.kind = .database
            target.text = ""
            target.runs = []
            target.linkedPageID = nil
            _ = insertBlock(after: target)
            NSApp.keyWindow?.makeFirstResponder(nil)
        case .button, .synced:
            let target: Block = isEmpty ? block : insertBlock(after: block)
            target.kind = kind
            target.text = ""
            target.runs = []
            if kind == .synced, let source = workspace.syncedClipboard { target.urlString = "block:" + source.uuidString }
            if kind == .button { buttonSetupBlockID = target.id }
            _ = insertBlock(after: target)
            NSApp.keyWindow?.makeFirstResponder(nil)
        case .map:
            let target: Block = isEmpty ? block : insertBlock(after: block)
            target.kind = .embed
            target.language = "map"
            target.text = ""
            target.runs = []
            _ = insertBlock(after: target)
            mediaInputBlockID = target.id
            NSApp.keyWindow?.makeFirstResponder(nil)
        case .columns2, .columns3:
            insertColumns(kind == .columns2 ? 2 : 3, replacing: block)
        case .toc, .breadcrumb:
            let target: Block = isEmpty ? block : insertBlock(after: block)
            target.kind = kind
            target.text = ""
            target.runs = []
            let next = insertBlock(after: target)
            focus(next, caret: .start)
        case .database, .databaseFull, .boardView, .galleryView, .listView, .calendarView, .timelineView, .chartView:
            let target: Block = isEmpty ? block : insertBlock(after: block)
            let db = workspace.createDatabase(in: page, layout: kind.databaseLayout)
            target.text = ""
            target.runs = []
            target.linkedPageID = db.id
            // "Pagina intera": nel testo compare solo il link alla pagina del database.
            target.kind = kind == .databaseFull ? .page : .database
            if kind == .databaseFull { db.parent = page }
            let next = insertBlock(after: target)
            focus(next, caret: .start)
        case .linkToPage:
            let target: Block = isEmpty ? block : insertBlock(after: block)
            target.kind = .linkToPage
            target.text = ""
            target.runs = []
            pagePickerBlockID = target.id
            NSApp.keyWindow?.makeFirstResponder(nil)
        case .table:
            let target: Block = isEmpty ? block : insertBlock(after: block)
            target.kind = .table
            target.text = ""
            target.runs = []
            target.table = SimpleTable()
            focusRequest = FocusRequest(target: .cell(target.id, row: 0, column: 0), caret: .start)
        case .equation:
            let target: Block = isEmpty ? block : insertBlock(after: block)
            target.kind = .equation
            target.text = ""
            target.runs = []
            editingEquationBlockID = target.id
        case .graph:
            let target: Block = isEmpty ? block : insertBlock(after: block)
            target.kind = .graph
            target.text = ""
            target.runs = []
            target.tableData = nil
            _ = insertBlock(after: target)
            NSApp.keyWindow?.makeFirstResponder(nil)
            editingGraphBlockID = target.id
        case .page:
            let sub = workspace.createPage(in: page, open: false, addLink: false)
            let link: Block = isEmpty ? block : insertBlock(after: block)
            link.kind = .page
            link.text = ""
            link.linkedPageID = sub.id
            workspace.save()
            workspace.pendingTitleFocus = sub.id
            workspace.open(sub)
        default:
            if isEmpty || block.kind == kind {
                block.kind = kind
                focus(block, caret: location.map { .offset($0) } ?? .end)
            } else {
                let next = insertBlock(after: block, kind: kind)
                focus(next, caret: .start)
            }
        }
        page.touch()
    }

    // MARK: - Trascinamento

    func moveBlock(id: UUID, relativeTo target: Block, above: Bool) {
        guard let dragged = block(with: id), dragged.id != target.id else { return }
        var ordered = blocks
        let group = subtree(of: dragged, in: ordered)
        guard !group.contains(where: { $0.id == target.id }) else { return }
        let groupIDs = Set(group.map(\.id))
        ordered.removeAll { groupIDs.contains($0.id) }
        guard let targetIndex = ordered.firstIndex(where: { $0.id == target.id }) else { return }
        let insertIndex = above ? targetIndex : targetIndex + subtree(of: target, in: ordered).count
        let delta = target.indent - dragged.indent
        for b in group {
            b.indent = max(0, b.indent + delta)
            b.columnGroup = target.columnGroup
            b.columnIndex = target.columnIndex
        }
        ordered.insert(contentsOf: group, at: insertIndex)
        renumber(ordered)
    }
}
