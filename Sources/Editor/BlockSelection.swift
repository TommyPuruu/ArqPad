#if os(macOS)
import AppKit
import SwiftUI

/// Selezione di più blocchi (come in Notion: Esc, ⌘A, Maiusc+frecce) e copia/incolla di blocchi.
extension EditorController {

    var hasBlockSelection: Bool { !selectedBlockIDs.isEmpty }

    func isSelected(_ block: Block) -> Bool { selectedBlockIDs.contains(block.id) }

    /// Blocchi selezionati nell'ordine della pagina.
    var selectedBlocks: [Block] { visibleBlocks().filter { selectedBlockIDs.contains($0.id) } }

    func selectBlock(_ block: Block) {
        selectionAnchorID = block.id
        selectionHeadID = block.id
        selectedBlockIDs = [block.id]
        slash = nil
        NSApp.keyWindow?.makeFirstResponder(nil)
        FormatToolbar.shared.hide()
        installSelectionMonitor()
    }

    func selectAllBlocks() {
        let visible = visibleBlocks()
        guard let first = visible.first, let last = visible.last else { return }
        selectionAnchorID = first.id
        selectionHeadID = last.id
        selectedBlockIDs = Set(visible.map(\.id))
        NSApp.keyWindow?.makeFirstResponder(nil)
        FormatToolbar.shared.hide()
        installSelectionMonitor()
    }

    func clearBlockSelection() {
        selectedBlockIDs = []
        selectionAnchorID = nil
        selectionHeadID = nil
        removeSelectionMonitor()
    }

    /// Estende la selezione dall'ancora fino al blocco `head`.
    private func extendSelection(to head: Block) {
        let visible = visibleBlocks()
        guard let anchorID = selectionAnchorID,
              let a = visible.firstIndex(where: { $0.id == anchorID }),
              let h = visible.firstIndex(where: { $0.id == head.id }) else { return }
        selectionHeadID = head.id
        selectedBlockIDs = Set(visible[min(a, h)...max(a, h)].map(\.id))
    }

    private func moveSelection(by delta: Int, extend: Bool) {
        let visible = visibleBlocks()
        guard let headID = selectionHeadID, let index = visible.firstIndex(where: { $0.id == headID }) else { return }
        let target = max(0, min(visible.count - 1, index + delta))
        if extend {
            extendSelection(to: visible[target])
        } else {
            selectionAnchorID = visible[target].id
            selectionHeadID = visible[target].id
            selectedBlockIDs = [visible[target].id]
        }
    }

    // MARK: Tastiera

    private func installSelectionMonitor() {
        guard selectionMonitor == nil else { return }
        selectionMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
            nonisolated(unsafe) let event = event
            let consumed: Bool = MainActor.assumeIsolated {
                guard let self else { return false }
                if event.type == .leftMouseDown {
                    self.clearBlockSelection()
                    return false
                }
                return self.handleSelectionKey(event)
            }
            return consumed ? nil : event
        }
    }

    private func removeSelectionMonitor() {
        if let selectionMonitor { NSEvent.removeMonitor(selectionMonitor) }
        selectionMonitor = nil
    }

    private func handleSelectionKey(_ event: NSEvent) -> Bool {
        guard hasBlockSelection else { return false }
        // Le finestre secondarie (menu, ricerca) gestiscono i propri tasti.
        if let window = event.window, window.isSheet || window is NSPanel { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let selected = selectedBlocks
        if let shortcut = BlockShortcut(event: event) {
            switch shortcut {
            case .duplicate:
                duplicate(selected)
            case .moveUp:
                for block in selected { moveUp(block) }
                NSApp.keyWindow?.makeFirstResponder(nil)
            case .moveDown:
                for block in selected.reversed() { moveDown(block) }
                NSApp.keyWindow?.makeFirstResponder(nil)
            case .turnInto(let kind):
                for block in selected where block.kind.isTextual { turn(block, into: kind) }
                NSApp.keyWindow?.makeFirstResponder(nil)
            case .toggleAll:
                toggleAll()
            case .lastColor:
                if let lastColor { for block in selected { setColor(lastColor, for: block) } }
            }
            return true
        }
        switch (flags, event.keyCode) {
        case ([], 53): // Esc
            clearBlockSelection()
        case ([], 126), ([.option], 126): moveSelection(by: -1, extend: false)
        case ([], 125), ([.option], 125): moveSelection(by: 1, extend: false)
        case ([.shift], 126): moveSelection(by: -1, extend: true)
        case ([.shift], 125): moveSelection(by: 1, extend: true)
        case ([], 51), ([], 117), ([.command], 51): // Backspace, Canc, ⌘⌫
            deleteSelectedBlocks()
        case ([], 36), ([], 76): // Invio: torna a scrivere nel blocco
            if let first = selected.first {
                clearBlockSelection()
                if first.kind.isTextual { focus(first, caret: .end) }
                else if first.kind == .equation { editingEquationBlockID = first.id }
                else if first.kind == .graph { editingGraphBlockID = first.id }
                else if first.kind == .page, let id = first.linkedPageID { workspace.open(.page(id)) }
            }
        case ([], 48): // Tab
            for block in selected where !selected.contains(where: { $0.id != block.id && subtree(of: $0).contains { $0.id == block.id } }) {
                indent(block)
            }
        case ([.shift], 48):
            for block in selected where !selected.contains(where: { $0.id != block.id && subtree(of: $0).contains { $0.id == block.id } }) {
                outdent(block)
            }
        default:
            switch (flags, event.charactersIgnoringModifiers?.lowercased() ?? "") {
            case ([.command], "a"): selectAllBlocks()
            case ([.command], "c"): copySelectedBlocks()
            case ([.command], "x"):
                copySelectedBlocks()
                deleteSelectedBlocks()
            default:
                return false
            }
        }
        return true
    }

    func deleteSelectedBlocks() {
        let selected = selectedBlocks
        guard let first = selected.first else { return }
        let visible = visibleBlocks()
        let previous = visible.firstIndex(where: { $0.id == first.id }).flatMap { $0 > 0 ? visible[$0 - 1] : nil }
        clearBlockSelection()
        for block in selected {
            // Un figlio di un blocco già eliminato se ne va con lui.
            guard block.page != nil else { continue }
            delete(block, includingChildren: true)
        }
        if let previous, previous.page != nil, previous.kind.isTextual {
            focus(previous, caret: .end)
        } else if blocks.isEmpty {
            let empty = insertBlock(after: nil)
            focus(empty)
        }
        page.touch()
    }

    // MARK: Copia e incolla

    /// Copia i blocchi come Markdown (come fa Notion quando si incolla in un'altra app).
    func copySelectedBlocks() {
        let markdown = Self.markdown(for: selectedBlocks, workspace: workspace)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(markdown, forType: .string)
    }

    static func markdown(for blocks: [Block], workspace: Workspace) -> String {
        var lines: [String] = []
        var number = 0
        for block in blocks {
            let pad = String(repeating: "    ", count: block.indent)
            let text = block.plainWithFormulas { workspace.page(with: $0)?.displayTitle }
            if block.kind == .numbered { number += 1 } else { number = 0 }
            switch block.kind {
            case .heading1: lines.append("# " + text)
            case .heading2: lines.append("## " + text)
            case .heading3: lines.append("### " + text)
            case .todo: lines.append(pad + (block.isChecked ? "- [x] " : "- [ ] ") + text)
            case .bullet: lines.append(pad + "- " + text)
            case .numbered: lines.append(pad + "\(number). " + text)
            case .toggle: lines.append(pad + "- " + text)
            case .quote: lines.append("> " + text)
            case .callout: lines.append("> " + block.calloutIcon + " " + text)
            case .divider: lines.append("---")
            case .code: lines.append("```" + block.language + "\n" + text + "\n```")
            case .equation: lines.append("$$\n" + Typst.tex(block.text) + "\n$$")
            case .graph: lines.append("```grafico\n" + text + "\n```")
            case .drawing:
                lines.append(pad + "[Disegno]")
            case .recording:
                lines.append(pad + "Registrazione: " + (block.text.isEmpty ? "Registrazione" : block.text))
                if !block.transcript.isEmpty { lines.append(pad + "> " + block.transcriptText) }
            case .image:
                lines.append("![" + (block.fileName ?? "") + "](" + (block.urlString ?? block.fileName ?? "") + ")")
            case .video, .audio, .file, .pdf, .bookmark, .embed:
                lines.append(pad + "[" + (block.bookmark?.title ?? block.fileName ?? block.urlString ?? block.kind.title) + "](" + (block.urlString ?? "") + ")")
            case .table:
                let table = block.table
                for (index, row) in table.rows.enumerated() {
                    lines.append("| " + row.map(StudyParser.escapedCell).joined(separator: " | ") + " |")
                    if index == 0 { lines.append("|" + String(repeating: " --- |", count: max(1, row.count))) }
                }
            case .page:
                let title = block.linkedPageID.flatMap { workspace.page(with: $0)?.displayTitle } ?? "Pagina"
                lines.append(pad + "[" + title + "]")
            default: lines.append(pad + text)
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Incolla testo su più righe: ogni riga diventa un blocco, riconoscendo il Markdown.
    func pasteLines(_ string: String, into block: Block, at caret: Int) {
        let parsed = Self.parseMarkdown(string)
        guard let first = parsed.first else { return }
        let ns = block.text as NSString
        let safeCaret = min(caret, ns.length)
        let tail = ns.substring(from: safeCaret)
        let tailRuns = block.runs.clipped(to: NSRange(location: safeCaret, length: ns.length - safeCaret))
        let headRuns = block.runs.clipped(to: NSRange(location: 0, length: safeCaret))
        block.text = ns.substring(to: safeCaret) + first.text
        block.runs = headRuns
        if block.text == first.text, block.kind == .text { block.kind = first.kind; block.isChecked = first.checked; block.language = first.language }
        var anchor = block
        for item in parsed.dropFirst() {
            let next = insertBlock(after: anchor, kind: item.kind, text: item.text, indent: block.indent + item.indent)
            next.isChecked = item.checked
            next.language = item.language
            anchor = next
        }
        let caretInLast = (anchor.text as NSString).length
        if !tail.isEmpty {
            let lastRuns = anchor.runs
            anchor.text += tail
            anchor.runs = lastRuns + tailRuns.shifted(by: caretInLast)
        }
        focus(anchor, caret: .offset(caretInLast))
        page.touch()
    }

    typealias ParsedLine = MarkdownLines.ParsedLine

    static func parseMarkdown(_ string: String) -> [ParsedLine] { MarkdownLines.parse(string) }
}
#endif
