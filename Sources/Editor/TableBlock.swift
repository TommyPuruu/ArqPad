#if os(macOS)
import AppKit
import SwiftUI

/// Tabella semplice di Notion: celle di testo con bordi, intestazioni e "+" per aggiungere righe e colonne.
struct TableBlockView: View {
    @Bindable var block: Block
    let editor: EditorController
    let metrics: BlockMetrics

    @State private var hovering = false

    private var table: SimpleTable { block.table }

    var body: some View {
        let table = self.table
        let columns = max(1, table.columnCount)
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(0..<table.rows.count, id: \.self) { row in
                        GridRow {
                            ForEach(0..<columns, id: \.self) { column in
                                let span = table.span(row: row, column: column)
                                if span > 0 {
                                    cell(row: row, column: column, table: table)
                                        .gridCellColumns(span)
                                }
                            }
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                // Come le tabelle di Note: angoli arrotondati e linee sottili.
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.divider, lineWidth: 0.5))
                addButton(systemImage: "plus", help: "Aggiungi una riga") {
                    var t = block.table
                    t.insertRow(at: t.rows.count)
                    block.table = t
                    editor.focusRequest = FocusRequest(target: .cell(block.id, row: t.rows.count - 1, column: 0), caret: .start)
                }
                .frame(height: 18)
            }
            addButton(systemImage: "plus", help: "Aggiungi una colonna") {
                var t = block.table
                t.insertColumn(at: t.columnCount)
                block.table = t
                editor.focusRequest = FocusRequest(target: .cell(block.id, row: 0, column: t.columnCount - 1), caret: .start)
            }
            .frame(width: 18)
            .padding(.bottom, 18)
        }
        .padding(.vertical, 4)
        .onHover { hovering = $0 }
    }

    private func addButton(systemImage: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.tertiaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Capsule().fill(Theme.chip))
                .padding(2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .opacity(hovering ? 1 : 0.011)
    }

    private func isHeader(row: Int, column: Int, table: SimpleTable) -> Bool {
        (table.headerRow && row == 0) || (table.headerColumn && column == 0)
    }

    @ViewBuilder
    private func cell(row: Int, column: Int, table: SimpleTable) -> some View {
        let header = isHeader(row: row, column: column, table: table)
        let style = cellStyle(header: header)
        let id = block.id
        EditableText(
            text: table[row, column],
            style: style,
            placeholder: "",
            focusRequest: editor.request(for: .cell(id, row: row, column: column)),
            runs: [],
            allowsFormatting: false,
            onChange: { text, _, _ in
                var t = block.table
                guard t[row, column] != text else { return }
                t[row, column] = text
                block.table = t
                editor.page.touch()
            },
            onCommand: { command in handle(command, row: row, column: column) },
            onFocusChange: { focused in
                if focused { editor.focusedBlockID = id }
            },
            onFocusHandled: { editor.focusHandled($0) },
            contextMenuItems: { cellMenuItems(row: row, column: column) }
        )
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(minWidth: 120, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(cellBackground(row: row, column: column, table: table, header: header))
        .overlay(Rectangle().strokeBorder(Theme.divider.opacity(0.7), lineWidth: 0.5))
    }

    private func cellBackground(row: Int, column: Int, table: SimpleTable, header: Bool) -> Color {
        if let id = table.color(row: row, column: column), let option = TextColorOption.all.first(where: { $0.id == id }) {
            return Color(nsColor: option.highlight)
        }
        return header ? Color(nsColor: .quaternarySystemFill) : .clear
    }

    private func cellStyle(header: Bool) -> TextStyle {
        var style = metrics.style(for: .text, checked: false)
        style.font = NSFont.systemFont(ofSize: style.font.pointSize * 0.875, weight: header ? .semibold : .regular)
        return style
    }

    private func focusCell(row: Int, column: Int, caret: Caret = .end) {
        editor.focusRequest = FocusRequest(target: .cell(block.id, row: row, column: column), caret: caret)
    }

    private func handle(_ command: TextCommand, row: Int, column: Int) -> Bool {
        let table = block.table
        let columns = table.columnCount
        let rows = table.rows.count
        switch command {
        case .tab, .rightAtEnd:
            if column + 1 < columns {
                focusCell(row: row, column: column + 1, caret: .start)
            } else if row + 1 < rows {
                focusCell(row: row + 1, column: 0, caret: .start)
            } else if case .tab = command {
                var t = table
                t.insertRow(at: rows)
                block.table = t
                focusCell(row: rows, column: 0, caret: .start)
            } else {
                return editor.focusNext(from: block, caret: .start)
            }
            return true
        case .shiftTab, .leftAtStart:
            if column > 0 {
                focusCell(row: row, column: column - 1)
            } else if row > 0 {
                focusCell(row: row - 1, column: columns - 1)
            } else {
                return editor.focusPrevious(from: block)
            }
            return true
        case .returnKey:
            if row + 1 < rows {
                focusCell(row: row + 1, column: column, caret: .end)
            } else {
                exitBelow()
            }
            return true
        case .commandReturn:
            exitBelow()
            return true
        case .up(let firstLine):
            guard firstLine else { return false }
            if row > 0 { focusCell(row: row - 1, column: column) } else { return editor.focusPrevious(from: block) }
            return true
        case .down(let lastLine):
            guard lastLine else { return false }
            if row + 1 < rows { focusCell(row: row + 1, column: column) } else { return editor.focusNext(from: block, caret: .start) }
            return true
        case .deleteAtStart:
            return true
        case .escape, .selectBlock:
            editor.selectBlock(block)
            return true
        case .shortcut(let shortcut):
            switch shortcut {
            case .duplicate, .moveUp, .moveDown, .toggleAll:
                return editor.handle(command, in: block)
            default:
                return true
            }
        case .shiftReturn, .paste, .pasteFiles, .pasteImage:
            return false
        }
    }

    private func exitBelow() {
        if !editor.focusNext(from: block, caret: .start) {
            let next = editor.insertBlock(after: block)
            editor.focus(next, caret: .start)
        }
    }

    private func cellMenuItems(row: Int, column: Int) -> [NSMenuItem] {
        func change(_ body: @escaping @MainActor @Sendable (inout SimpleTable) -> Void) -> @MainActor @Sendable () -> Void {
            { [block, editor] in
                var t = block.table
                body(&t)
                block.table = t
                editor.page.touch()
            }
        }
        let table = block.table
        func colorMenu(_ title: String, symbol: String, current: String?, apply: @escaping @MainActor @Sendable (inout SimpleTable, String?) -> Void) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            let sub = NSMenu()
            let none = ClosureMenuItem("Nessun colore", handler: change { apply(&$0, nil) })
            none.image = BlockRowView.swatch(text: nil, background: nil)
            none.state = current == nil ? .on : .off
            sub.addItem(none)
            sub.addItem(.separator())
            for option in TextColorOption.all {
                let id = option.id
                let entry = ClosureMenuItem(option.label, handler: change { apply(&$0, id) })
                entry.image = BlockRowView.swatch(text: nil, background: option.highlight)
                entry.state = current == id ? .on : .off
                sub.addItem(entry)
            }
            item.submenu = sub
            return item
        }
        let current = table.color(row: row, column: column)
        var merge: [NSMenuItem] = []
        if table.canMergeRight(row: row, column: column) {
            merge.append(ClosureMenuItem("Unisci con la cella a destra", symbol: "arrow.right.to.line.compact", handler: change { $0.mergeRight(row: row, column: column) }))
        }
        if table.span(row: row, column: column) > 1 {
            merge.append(ClosureMenuItem("Dividi cella", symbol: "rectangle.split.2x1", handler: change { $0.split(row: row, column: column) }))
        }
        return [
            colorMenu("Colore cella", symbol: "paintpalette", current: current) { $0.setColor($1, row: row, column: column) },
            colorMenu("Colore riga", symbol: "paintbrush", current: current) { $0.setRowColor($1, row: row) },
            colorMenu("Colore colonna", symbol: "paintbrush.pointed", current: current) { $0.setColumnColor($1, column: column) },
        ] + (merge.isEmpty ? [] : [.separator()] + merge) + [
            .separator(),
            ClosureMenuItem("Inserisci riga sopra", symbol: "arrow.up", handler: change { $0.insertRow(at: row) }),
            ClosureMenuItem("Inserisci riga sotto", symbol: "arrow.down", handler: change { $0.insertRow(at: row + 1) }),
            ClosureMenuItem("Inserisci colonna a sinistra", symbol: "arrow.left", handler: change { $0.insertColumn(at: column) }),
            ClosureMenuItem("Inserisci colonna a destra", symbol: "arrow.right", handler: change { $0.insertColumn(at: column + 1) }),
            .separator(),
            ClosureMenuItem("Elimina riga", symbol: "trash", handler: change { $0.removeRow(at: row) }),
            ClosureMenuItem("Elimina colonna", symbol: "trash", handler: change { $0.removeColumn(at: column) }),
            ClosureMenuItem("Svuota cella", symbol: "eraser", handler: change { $0[row, column] = "" }),
        ]
    }
}
#endif
