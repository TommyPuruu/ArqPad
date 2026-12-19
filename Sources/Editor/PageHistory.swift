#if os(macOS)
import AppKit
import SwiftData

/// Stato di un blocco, per annullare e ripristinare le modifiche della pagina.
struct BlockState: Equatable {
    var id: UUID
    var kindRaw, text, calloutIcon, language, transcriptLanguage, pdfPagesRaw: String
    var isChecked, isCollapsed, isToggleHeading, hasCaption, transcriptEnabled: Bool
    var indent, columnIndex: Int
    var sortIndex, mediaWidth: Double
    var linkedPageID, columnGroup: UUID?
    var formatting, tableData, bookmarkData, transcriptData: Data?
    var fileData: Data?
    var color, fileName, urlString: String?

    init(_ b: Block) {
        id = b.id; kindRaw = b.kindRaw; text = b.text; calloutIcon = b.calloutIcon; language = b.language
        transcriptLanguage = b.transcriptLanguage; pdfPagesRaw = b.pdfPagesRaw
        isChecked = b.isChecked; isCollapsed = b.isCollapsed; isToggleHeading = b.isToggleHeading
        hasCaption = b.hasCaption; transcriptEnabled = b.transcriptEnabled
        indent = b.indent; columnIndex = b.columnIndex; sortIndex = b.sortIndex; mediaWidth = b.mediaWidth
        linkedPageID = b.linkedPageID; columnGroup = b.columnGroup
        formatting = b.formatting; tableData = b.tableData; bookmarkData = b.bookmarkData; transcriptData = b.transcriptData
        fileData = b.fileData; color = b.color; fileName = b.fileName; urlString = b.urlString
    }

    /// Il contenuto dei file non si confronta byte per byte: bastano nome e dimensione.
    static func == (l: BlockState, r: BlockState) -> Bool {
        l.id == r.id && l.kindRaw == r.kindRaw && l.text == r.text && l.calloutIcon == r.calloutIcon && l.language == r.language
            && l.transcriptLanguage == r.transcriptLanguage && l.pdfPagesRaw == r.pdfPagesRaw
            && l.isChecked == r.isChecked && l.isCollapsed == r.isCollapsed && l.isToggleHeading == r.isToggleHeading
            && l.hasCaption == r.hasCaption && l.transcriptEnabled == r.transcriptEnabled
            && l.indent == r.indent && l.columnIndex == r.columnIndex && l.sortIndex == r.sortIndex && l.mediaWidth == r.mediaWidth
            && l.linkedPageID == r.linkedPageID && l.columnGroup == r.columnGroup
            && l.formatting == r.formatting && l.tableData == r.tableData && l.bookmarkData == r.bookmarkData
            && l.transcriptData == r.transcriptData && l.color == r.color && l.fileName == r.fileName && l.urlString == r.urlString
            && l.fileData?.count == r.fileData?.count
    }

    func apply(to b: Block) {
        if b.kindRaw != kindRaw { b.kindRaw = kindRaw }
        if b.text != text { b.text = text }
        if b.calloutIcon != calloutIcon { b.calloutIcon = calloutIcon }
        if b.language != language { b.language = language }
        if b.transcriptLanguage != transcriptLanguage { b.transcriptLanguage = transcriptLanguage }
        if b.pdfPagesRaw != pdfPagesRaw { b.pdfPagesRaw = pdfPagesRaw }
        if b.isChecked != isChecked { b.isChecked = isChecked }
        if b.isCollapsed != isCollapsed { b.isCollapsed = isCollapsed }
        if b.isToggleHeading != isToggleHeading { b.isToggleHeading = isToggleHeading }
        if b.hasCaption != hasCaption { b.hasCaption = hasCaption }
        if b.transcriptEnabled != transcriptEnabled { b.transcriptEnabled = transcriptEnabled }
        if b.indent != indent { b.indent = indent }
        if b.columnIndex != columnIndex { b.columnIndex = columnIndex }
        if b.sortIndex != sortIndex { b.sortIndex = sortIndex }
        if b.mediaWidth != mediaWidth { b.mediaWidth = mediaWidth }
        if b.linkedPageID != linkedPageID { b.linkedPageID = linkedPageID }
        if b.columnGroup != columnGroup { b.columnGroup = columnGroup }
        if b.formatting != formatting { b.formatting = formatting }
        if b.tableData != tableData { b.tableData = tableData }
        if b.bookmarkData != bookmarkData { b.bookmarkData = bookmarkData }
        if b.transcriptData != transcriptData { b.transcriptData = transcriptData }
        if b.fileData?.count != fileData?.count || b.fileName != fileName { b.fileData = fileData }
        if b.color != color { b.color = color }
        if b.fileName != fileName { b.fileName = fileName }
        if b.urlString != urlString { b.urlString = urlString }
    }
}

struct PageState: Equatable {
    var title: String
    var blocks: [BlockState]
}

/// Cronologia delle modifiche di una pagina: ⌘Z annulla anche blocchi eliminati, spostati o trasformati.
@MainActor
final class PageHistory {
    private(set) var undoStack: [PageState] = []
    private(set) var redoStack: [PageState] = []
    var current: PageState?
    var restoring = false
    private var pending: DispatchWorkItem?

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Registra lo stato attuale come nuovo passo (se è cambiato).
    func record(_ state: PageState) {
        guard !restoring else { return }
        guard let current else { self.current = state; return }
        guard state != current else { return }
        undoStack.append(current)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        self.current = state
    }

    /// Le modifiche ravvicinate (come le lettere di una parola) diventano un passo solo.
    func schedule(_ capture: @escaping () -> PageState) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.record(capture()) } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    func flush(_ capture: () -> PageState) {
        pending?.cancel()
        pending = nil
        record(capture())
    }

    func popUndo() -> PageState? {
        guard let previous = undoStack.popLast(), let current else { return nil }
        redoStack.append(current)
        self.current = previous
        return previous
    }

    func popRedo() -> PageState? {
        guard let next = redoStack.popLast(), let current else { return nil }
        undoStack.append(current)
        self.current = next
        return next
    }
}

extension EditorController {
    func captureState() -> PageState {
        PageState(title: page.title, blocks: (page.blocks ?? []).map(BlockState.init).sorted { $0.sortIndex < $1.sortIndex })
    }

    /// Da chiamare a ogni modifica della pagina.
    func noteChange() {
        if history.current == nil { history.current = captureState(); return }
        history.schedule { [weak self] in self?.captureState() ?? PageState(title: "", blocks: []) }
    }

    func undoChange() {
        history.flush(captureState)
        guard let state = history.popUndo() else { NSSound.beep(); return }
        restore(state)
    }

    func redoChange() {
        history.flush(captureState)
        guard let state = history.popRedo() else { NSSound.beep(); return }
        restore(state)
    }

    private func restore(_ state: PageState) {
        history.restoring = true
        clearBlockSelection()
        slash = nil
        NSApp.keyWindow?.makeFirstResponder(nil)
        if page.title != state.title { page.title = state.title }
        var existing = Dictionary((page.blocks ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for s in state.blocks {
            let block: Block
            if let found = existing.removeValue(forKey: s.id) {
                block = found
            } else {
                block = Block()
                block.id = s.id
                workspace.context.insert(block)
                block.page = page
            }
            s.apply(to: block)
            // Una sottopagina eliminata insieme al suo blocco torna indietro.
            if s.kindRaw == BlockKind.page.rawValue, let id = s.linkedPageID, let sub = workspace.page(with: id), sub.isTrashed {
                sub.isTrashed = false
                sub.trashedAt = nil
            }
        }
        for (_, block) in existing { workspace.context.delete(block) }
        page.touch()
        workspace.save()
        DispatchQueue.main.async { [weak self] in self?.history.restoring = false }
    }
}
#endif
