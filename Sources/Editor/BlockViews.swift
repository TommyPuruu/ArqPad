#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let quadernoBlock = UTType(exportedAs: "com.personal.quaderno.block")
}

/// Dimensioni e caratteri dei blocchi, in base alle opzioni della pagina.
struct BlockMetrics {
    let page: Page

    var bodySize: CGFloat { (page.smallText ? 13 : 14) * TextZoom.current }

    func style(for kind: BlockKind, checked: Bool = false) -> TextStyle {
        let fontStyle = page.fontStyle
        switch kind {
        case .heading1:
            return TextStyle(font: fontStyle.platformFont(size: bodySize * 1.6, weight: .bold), color: Palette.text, lineSpacing: 2)
        case .heading2:
            return TextStyle(font: fontStyle.platformFont(size: bodySize * 1.3, weight: .bold), color: Palette.text, lineSpacing: 2)
        case .heading3:
            return TextStyle(font: fontStyle.platformFont(size: bodySize, weight: .bold), color: Palette.text, lineSpacing: 2)
        case .code:
            return TextStyle(font: .monospacedSystemFont(ofSize: bodySize - 2.5, weight: .regular), color: Palette.text, lineSpacing: 4)
        case .todo where checked:
            return TextStyle(font: fontStyle.platformFont(size: bodySize, weight: .regular), color: Palette.secondaryText, strikethrough: false, lineSpacing: bodySize * 0.32)
        default:
            return TextStyle(font: fontStyle.platformFont(size: bodySize, weight: .regular), color: Palette.text, lineSpacing: bodySize * 0.32)
        }
    }

    func topPadding(for kind: BlockKind) -> CGFloat {
        switch kind {
        case .heading1: 24
        case .heading2: 16
        case .heading3: 10
        default: 1
        }
    }
}

/// Larghezza della colonna a sinistra con i pulsanti "+" e la maniglia.
let blockGutterWidth: CGFloat = 46

struct BlockListView: View {
    let editor: EditorController

    var body: some View {
        let visible = editor.visibleBlocks()
        let markers = editor.listMarkers(for: visible)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.segments(visible), id: \.id) { segment in
                if segment.blocks.count > 1 || segment.blocks.first?.columnGroup != nil {
                    ColumnsView(blocks: segment.blocks, editor: editor, markers: markers)
                        .zIndex(segment.blocks.contains { editor.slash?.blockID == $0.id || editor.mention?.blockID == $0.id } ? 10 : 0)
                } else if let block = segment.blocks.first {
                    BlockRowView(block: block, editor: editor, marker: markers[block.id])
                        .background { ListenHighlight(block: block.id, color: Theme.accent).padding(.leading, blockGutterWidth) }
                        .id(block.id)
                        .zIndex(editor.slash?.blockID == block.id || editor.mention?.blockID == block.id ? 10 : 0)
                    if (block.kind == .toggle || block.isToggleHeading) && !block.isCollapsed && !editor.hasChildren(block) {
                        EmptyToggleHint(block: block, editor: editor)
                    }
                }
            }
        }
    }
}

struct BlockSegment: Identifiable {
    let id: UUID
    var blocks: [Block]
}

extension BlockListView {
    /// Raggruppa i blocchi consecutivi della stessa riga di colonne.
    static func segments(_ visible: [Block]) -> [BlockSegment] {
        var result: [BlockSegment] = []
        for block in visible {
            if let group = block.columnGroup, let last = result.last, last.blocks.first?.columnGroup == group {
                result[result.count - 1].blocks.append(block)
            } else {
                result.append(BlockSegment(id: block.columnGroup ?? block.id, blocks: [block]))
            }
        }
        return result
    }
}

struct EmptyToggleHint: View {
    let block: Block
    let editor: EditorController

    var body: some View {
        Button {
            let child = editor.insertBlock(after: block, kind: .text, indent: block.indent + 1)
            editor.focus(child)
        } label: {
            Text(block.isToggleHeading ? "Titolo a comparsa vuoto. Fai clic o trascina qui dei blocchi." : "Elenco a comparsa vuoto. Fai clic per aggiungere un blocco.")
                .font(.system(size: BlockMetrics(page: editor.page).bodySize - 1))
                .foregroundStyle(Theme.tertiaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.leading, blockGutterWidth + CGFloat(block.indent + 1) * 24 + 24)
    }
}

struct BlockRowView: View {
    @Bindable var block: Block
    let editor: EditorController
    let marker: String?

    @State private var hovering = false
    @State private var rowHeight: CGFloat = 0
    @State private var rowWidth: CGFloat = 0
    @State private var rowFrame: CGRect = .zero

    /// Spazio libero sotto e sopra la riga, nella finestra.
    private var spaceBelow: CGFloat {
        let height = NSApp.keyWindow?.contentLayoutRect.height ?? NSApp.mainWindow?.contentLayoutRect.height ?? 800
        return height - rowFrame.maxY - 12
    }
    private var spaceAbove: CGFloat { rowFrame.minY - 60 }
    private var popupAbove: Bool { spaceBelow < 260 && spaceAbove > spaceBelow }
    private var popupMaxHeight: CGFloat { max(160, min(440, (popupAbove ? spaceAbove : spaceBelow) - 20)) }

    private var metrics: BlockMetrics { BlockMetrics(page: editor.page) }
    private var style: TextStyle {
        var style = metrics.style(for: block.kind, checked: block.isChecked)
        if let text = TextColorOption.parts(block.color).text, !(block.kind == .todo && block.isChecked) {
            style.color = text.text
        }
        if block.kind == .code { style.syntax = block.language }
        return style
    }

    private var blockBackground: Color {
        if let bg = TextColorOption.parts(block.color).background { return Color(bg.background) }
        return .clear
    }
    private var lineBox: CGFloat { style.lineHeight + 6 }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            handles
                .frame(width: blockGutterWidth, height: handleHeight, alignment: .trailing)
                .padding(.top, handleTopOffset)
                .opacity(hovering && editor.draggingBlockID == nil ? 1 : 0.011)
            Color.clear.frame(width: CGFloat(block.indent) * 24, height: 1)
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(blockBackground).padding(.horizontal, -4))
                .overlay {
                    if editor.flashBlockID == block.id {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Theme.accent.opacity(0.28))
                            .padding(.horizontal, -4)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                    if editor.isSelected(block) {
                        // Selezione dei blocchi con la tinta dell'app, come la selezione in Note.
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Theme.accent.opacity(0.22))
                            .padding(.horizontal, -4)
                            .allowsHitTesting(false)
                    }
                }
        }
        .padding(.top, metrics.topPadding(for: block.kind))
        .padding(.bottom, 1)
        .overlay(alignment: .trailing) { MacFormulaChip(block: block, editor: editor) }
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            if inside { editor.hoveredBlockID = block.id } else if editor.hoveredBlockID == block.id { editor.hoveredBlockID = nil }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowHeight = $0 }
        .overlay(alignment: .topTrailing) {
            // Come in Notion: fumetto con il numero di commenti a destra del blocco.
            let count = editor.page.openComments(on: block.id).count
            if count > 0 || editor.commentBlockID == block.id {
                Button { editor.commentBlockID = block.id } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "bubble.left.fill").font(.system(size: 11))
                        if count > 0 { Text("\(count)").font(.system(size: 12)) }
                    }
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 5).frame(height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).hoverBackground()
                .padding(.top, metrics.topPadding(for: block.kind))
                .offset(x: 44)
                .popover(isPresented: Binding(get: { editor.commentBlockID == block.id }, set: { if !$0 { editor.commentBlockID = nil } }), arrowEdge: .trailing) {
                    CommentThreadView(page: editor.page, blockID: block.id, autofocus: true)
                        .padding(12).frame(width: 340)
                }
            }
        }
        .overlay(alignment: editor.dropIndicator?.above == true ? .top : .bottom) {
            if editor.dropIndicator?.blockID == block.id, editor.dropIndicator?.side == false {
                Rectangle()
                    .fill(Theme.accent.opacity(0.6))
                    .frame(height: 3)
                    .padding(.leading, blockGutterWidth + CGFloat(block.indent) * 24)
            }
        }
        .overlay(alignment: .trailing) {
            if editor.dropIndicator?.blockID == block.id, editor.dropIndicator?.side == true {
                Rectangle()
                    .fill(Theme.accent.opacity(0.6))
                    .frame(width: 3)
            }
        }
        .overlay(alignment: popupAbove ? .bottomLeading : .topLeading) {
            // Vicino al fondo della finestra il menu si apre verso l'alto, come in Notion.
            Group {
                if let state = editor.slash, state.blockID == block.id {
                    SlashMenuView(editor: editor, state: state)
                }
                if let state = editor.mention, state.blockID == block.id {
                    MentionMenuView(editor: editor, state: state)
                }
            }
            .environment(\.popupMaxHeight, popupMaxHeight)
            .offset(x: blockGutterWidth + CGFloat(block.indent) * 24, y: popupAbove ? -(rowHeight + 2) : rowHeight + 2)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
        // La posizione nella finestra serve solo mentre il menu "/" o "@" è aperto su questa riga:
        // seguirla sempre ricalcolerebbe ogni riga a ogni fotogramma dello scorrimento.
        .background {
            if editor.slash?.blockID == block.id || editor.mention?.blockID == block.id {
                Color.clear.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { rowFrame = $0 }
            }
        }
        .onDrop(of: [.quadernoBlock], delegate: BlockDropDelegate(block: block, editor: editor, height: rowHeight, width: rowWidth))
    }

    // MARK: Maniglie

    private var handleHeight: CGFloat {
        switch block.kind {
        case .divider: 24
        case .page: 30
        default: lineBox
        }
    }

    private var handleTopOffset: CGFloat {
        switch block.kind {
        case .callout: 14
        case .code: 30
        default: 0
        }
    }

    private var handles: some View {
        HStack(spacing: 0) {
            Button {
                editor.openSlashMenu(below: block)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Theme.tertiaryText)
                    .frame(width: 22, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverBackground()
            .help("Fai clic per aggiungere un blocco sotto")

            GripHandle(
                blockID: block.id,
                makeMenu: { makeMenu() },
                onDragStart: {
                    editor.draggingBlockID = block.id
                    editor.workspace.draggingBlockEditor = editor
                },
                onDragEnd: {
                    editor.draggingBlockID = nil
                    editor.workspace.draggingBlockEditor = nil
                    editor.dropIndicator = nil
                }
            )
            .frame(width: 18, height: 24)
            .popover(isPresented: Binding(
                get: { editor.moveBlockID == block.id },
                set: { if !$0, editor.moveBlockID == block.id { editor.moveBlockID = nil } }
            ), arrowEdge: .leading) {
                PagePicker(workspace: editor.workspace, excluding: editor.page.id) { target in
                    editor.moveBlockID = nil
                    editor.move(block, to: target)
                }
            }
        }
        .padding(.trailing, 2)
    }

    /// Menu del blocco come in Notion: ricerca, tipo, Trasforma in, Colore, azioni, ultima modifica.
    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(MenuSearchItem.make(placeholder: "Cerca azioni…"))
        let header = NSMenuItem(title: block.isToggleHeading ? "Titolo espandibile" : block.kind.title, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if block.kind.isTextual {
            let turnInto = NSMenuItem(title: "Trasforma in", action: nil, keyEquivalent: "")
            turnInto.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
            turnInto.submenu = turnIntoMenu()
            menu.addItem(turnInto)
        }
        if block.kind != .divider && block.kind != .equation && block.kind != .graph && block.kind != .table && !block.kind.isMedia {
            let colorItem = NSMenuItem(title: "Colore", action: nil, keyEquivalent: "")
            colorItem.image = NSImage(systemSymbolName: "paintbrush", accessibilityDescription: nil)
            colorItem.submenu = colorMenu()
            menu.addItem(colorItem)
        }
        menu.addItem(.separator())
        let comment = ClosureMenuItem("Commenta", symbol: "bubble.left", key: "m") { [editor, block] in editor.commentBlockID = block.id }
        comment.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(comment)
        let link = ClosureMenuItem("Copia link al blocco", symbol: "link", key: "l") { [editor, block] in editor.copyLink(to: block) }
        link.keyEquivalentModifierMask = [.command, .control]
        menu.addItem(link)
        menu.addItem(ClosureMenuItem("Duplica", symbol: "plus.square.on.square", key: "d") { [editor, block] in editor.duplicate(block) })
        if block.kind.isTextual || block.kind.isMedia || block.kind == .table || block.kind == .equation || block.kind == .graph {
            menu.addItem(ClosureMenuItem("Copia come blocco sincronizzato", symbol: "arrow.triangle.2.circlepath") { [editor, block] in
                editor.workspace.syncedClipboard = block.id
            })
        }
        if StudyMenu.isEnabled {
            menu.addItem(ClosureMenuItem("Allega alla chat del tutor", symbol: "sparkles") { [editor, block] in
                let selected = editor.isSelected(block) ? editor.selectedBlocks : [block]
                StudyMenu.attach(blocks: selected, from: editor.page)
            })
        }
        let move = ClosureMenuItem("Sposta in", symbol: "arrow.turn.up.right", key: "p") { [editor, block] in editor.moveBlockID = block.id }
        move.keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(move)
        menu.addItem(ClosureMenuItem("Elimina", symbol: "trash") { [editor, block] in editor.delete(block) })
        if block.kind == .page, let id = block.linkedPageID {
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem("Apri in una nuova scheda", symbol: "plus.rectangle.on.rectangle") { [editor] in
                editor.workspace.open(.page(id), newTab: true)
            })
        }
        if block.kind.isMedia && block.hasMedia {
            menu.addItem(.separator())
            let caption = ClosureMenuItem(block.hasCaption ? "Togli didascalia" : "Didascalia", symbol: "text.below.photo") { [editor, block] in
                block.hasCaption.toggle()
                if block.hasCaption { editor.focus(block) }
            }
            menu.addItem(caption)
            menu.addItem(ClosureMenuItem("Sostituisci", symbol: "arrow.2.squarepath") { [editor, block] in
                editor.mediaInputBlockID = block.id
                block.fileData = nil
                block.urlString = nil
                block.bookmarkData = nil
            })
            if block.fileData != nil && block.kind != .bookmark {
                menu.addItem(ClosureMenuItem("Scarica", symbol: "arrow.down.circle") { [block] in
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = block.fileName ?? "file"
                    if panel.runModal() == .OK, let url = panel.url { try? block.fileData?.write(to: url) }
                })
            }
            menu.addItem(ClosureMenuItem(block.fileData != nil && block.kind != .bookmark ? "Apri originale" : "Apri link", symbol: "arrow.up.forward.square") { [block] in
                if let url = (block.kind == .bookmark ? nil : block.localFileURL()) ?? block.url { SafeOpen.open(url) }
            })
            if block.kind == .bookmark, let link = block.urlString {
                menu.addItem(ClosureMenuItem("Copia link", symbol: "link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link, forType: .string)
                })
            }
        }
        if block.kind == .table {
            menu.addItem(.separator())
            let headerRow = ClosureMenuItem("Riga di intestazione", symbol: "rectangle.topthird.inset.filled") { [block] in
                var t = block.table
                t.headerRow.toggle()
                block.table = t
            }
            headerRow.state = block.table.headerRow ? .on : .off
            menu.addItem(headerRow)
            let headerColumn = ClosureMenuItem("Colonna di intestazione", symbol: "rectangle.leadingthird.inset.filled") { [block] in
                var t = block.table
                t.headerColumn.toggle()
                block.table = t
            }
            headerColumn.state = block.table.headerColumn ? .on : .off
            menu.addItem(headerColumn)
            menu.addItem(.separator())
        }
        menu.addItem(.separator())
        for line in lastEditedLines() {
            let info = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            info.isEnabled = false
            info.attributedTitle = NSAttributedString(string: line, attributes: [
                .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.tertiaryLabelColor,
            ])
            menu.addItem(info)
        }
        return menu
    }

    /// Riquadro in fondo al menu: "Ultima modifica", autore, quando, parole e caratteri.
    private func lastEditedLines() -> [String] {
        let date = block.updatedAt
        let time = date.formatted(date: .omitted, time: .shortened)
        let when: String
        if Calendar.current.isDateInToday(date) { when = "Oggi alle \(time)" }
        else if Calendar.current.isDateInYesterday(date) { when = "Ieri alle \(time)" }
        else { when = date.formatted(.dateTime.day().month(.wide).year()) + " alle \(time)" }
        let words = block.text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        let chars = block.text.replacingOccurrences(of: "\u{FFFC}", with: "").count
        var lines = ["Ultima modifica", UserName.full, when]
        if block.kind.isTextual {
            lines.append("\(words) \(words == 1 ? "parola" : "parole"), \(chars) \(chars == 1 ? "carattere" : "caratteri")")
        }
        return lines
    }

    private func colorMenu() -> NSMenu {
        let sub = NSMenu()
        let parts = TextColorOption.parts(block.color)
        let active = parts.text?.id ?? parts.background?.id
        if let last = editor.lastColor, let found = TextColorOption.find(last) {
            let item = ClosureMenuItem("Ultimo: \(found.option.label.lowercased())", symbol: nil, key: "h") { [editor, block] in editor.setColor(found.option.id, for: block) }
            item.keyEquivalentModifierMask = [.command, .shift]
            item.image = Self.swatch(text: found.option.text, background: found.option.background)
            sub.addItem(item)
            sub.addItem(.separator())
        }
        let plain = ClosureMenuItem("Nessun colore", symbol: nil) { [editor, block] in editor.setColor("none", for: block) }
        plain.image = Self.swatch(text: .labelColor, background: nil)
        plain.state = active == nil ? .on : .off
        sub.addItem(plain)
        sub.addItem(.separator())
        for option in TextColorOption.all {
            let item = ClosureMenuItem(option.label, symbol: nil) { [editor, block] in editor.setColor(option.id, for: block) }
            item.image = Self.swatch(text: option.text, background: option.background)
            item.state = active == option.id ? .on : .off
            sub.addItem(item)
        }
        return sub
    }

    static func swatch(text: NSColor?, background: NSColor?) -> NSImage {
        NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let box = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4)
            (background ?? .clear).setFill()
            box.fill()
            NSColor.separatorColor.setStroke()
            box.stroke()
            if let text {
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: text]
                let string = NSAttributedString(string: "A", attributes: attrs)
                let size = string.size()
                string.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            }
            return true
        }
    }

    private func turnIntoMenu() -> NSMenu {
        let sub = NSMenu()
        let order: [BlockKind] = [.text, .heading1, .heading2, .heading3, .bullet, .numbered, .todo, .toggle, .code, .quote, .callout, .equation]
        for kind in order where BlockKind.turnIntoOptions.contains(kind) {
            let item = ClosureMenuItem(kind.title, symbol: kind.symbol) { [editor, block] in
                editor.turn(block, into: kind)
            }
            item.state = kind == block.kind && !block.isToggleHeading ? .on : .off
            sub.addItem(item)
        }
        for (index, level) in [BlockKind.heading1, .heading2, .heading3].enumerated() {
            let toggleItem = ClosureMenuItem("Titolo espandibile \(index + 1)", symbol: "arrowtriangle.right.fill") { [editor, block] in
                editor.turnIntoToggleHeading(block, level: level)
            }
            toggleItem.state = block.isToggleHeading && block.kind == level ? .on : .off
            sub.addItem(toggleItem)
        }
        return sub
    }

    // MARK: Contenuto

    @ViewBuilder
    private var content: some View {
        switch block.kind {
        case .todo:
            HStack(alignment: .top, spacing: 0) {
                Button { block.isChecked.toggle() } label: {
                    CheckboxView(checked: block.isChecked)
                        .frame(width: 26, height: lineBox, alignment: .leading)
                        .padding(.leading, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                editorField
            }
        case .bullet, .numbered:
            HStack(alignment: .top, spacing: 0) {
                Group {
                    if block.kind == .bullet {
                        BulletMarker(depth: block.indent, size: metrics.bodySize * 0.36)
                    } else {
                        Text(marker ?? "1.")
                            .font(.system(size: metrics.bodySize, design: editor.page.fontStyle.design))
                            .foregroundStyle(Theme.text)
                            .monospacedDigit()
                    }
                }
                .frame(minWidth: 24, alignment: .center)
                .frame(height: lineBox)
                .padding(.trailing, 2)
                editorField
            }
        case .toggle:
            HStack(alignment: .top, spacing: 0) {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { block.isCollapsed.toggle() }
                } label: {
                    Image(systemName: "arrowtriangle.right.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.text)
                        .rotationEffect(.degrees(block.isCollapsed ? 0 : 90))
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverBackground()
                .frame(width: 24, height: lineBox)
                editorField
            }
        case .quote:
            HStack(spacing: 0) {
                Capsule().fill(Theme.tertiaryText).frame(width: 3)
                editorField.padding(.leading, 14)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 3)
        case .callout:
            HStack(alignment: .top, spacing: 8) {
                EmojiButton(emoji: block.calloutIcon, size: 20) { block.calloutIcon = $0.isEmpty ? "sf:lightbulb:yellow" : $0 }
                    .frame(height: lineBox)
                editorField
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.calloutBackground))
            .padding(.vertical, 4)
        case .code:
            VStack(alignment: .leading, spacing: 6) {
                CodeLanguageMenu(language: $block.language)
                editorField
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 18)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.codeBackground))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.divider.opacity(0.6), lineWidth: 0.5))
            .padding(.vertical, 4)
        case .divider:
            Rectangle()
                .fill(Theme.divider)
                .frame(height: 1)
                .frame(maxWidth: .infinity)
                .frame(height: 24)
        case .heading1, .heading2, .heading3:
            if block.isToggleHeading {
                HStack(alignment: .top, spacing: 0) {
                    toggleArrow
                    editorField
                }
            } else {
                editorField
            }
        case .page:
            PageLinkView(block: block, editor: editor)
        case .equation:
            EquationBlockView(block: block, editor: editor, fontSize: metrics.bodySize)
        case .graph:
            GraphBlockView(block: block, editor: editor)
        case .table:
            TableBlockView(block: block, editor: editor, metrics: metrics)
        case .image, .video, .audio, .file, .pdf, .bookmark, .embed:
            MediaBlockView(block: block, editor: editor, metrics: metrics)
        case .recording:
            RecordingBlockView(block: block, editor: editor)
        case .drawing:
            // Sul Mac il disegno si guarda; si disegna sull'iPad con la penna.
            DrawingPreview(data: block.fileData, placeholder: "Disegno vuoto: si disegna sull'iPad con Apple Pencil")
                .padding(.vertical, 4)
        case .linkToPage:
            LinkToPageBlockView(block: block, editor: editor)
        case .database:
            if let id = block.linkedPageID, let db = editor.workspace.page(with: id), db.isDatabase, !db.isTrashed {
                InlineDatabaseView(database: db, workspace: editor.workspace)
            } else if block.linkedPageID == nil {
                LinkedDatabasePicker(block: block, editor: editor)
            } else {
                Text("Database non disponibile").font(.system(size: 14)).foregroundStyle(Theme.tertiaryText).frame(height: 32)
            }
        case .toc:
            TableOfContentsView(block: block, editor: editor)
        case .breadcrumb:
            BreadcrumbBlockView(editor: editor)
        case .button:
            ButtonBlockView(block: block, editor: editor)
        case .synced:
            SyncedBlockView(block: block, editor: editor, metrics: metrics)
        default:
            editorField
        }
    }

    private var toggleArrow: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { block.isCollapsed.toggle() }
        } label: {
            Image(systemName: "arrowtriangle.right.fill")
                .font(.system(size: block.kind == .toggle ? 9 : 11))
                .foregroundStyle(Theme.text)
                .rotationEffect(.degrees(block.isCollapsed ? 0 : 90))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverBackground()
        .frame(width: 26, height: lineBox)
    }

    private var editorField: some View {
        EditableText(
            text: block.text,
            style: style,
            placeholder: block.kind.placeholder,
            alwaysShowPlaceholder: [.heading1, .heading2, .heading3].contains(block.kind),
            focusRequest: editor.request(for: .block(block.id)),
            runs: block.runs,
            allowsFormatting: block.kind != .code,
            readOnly: editor.page.isLocked,
            turnIntoTitle: block.kind.title,
            makeTurnIntoMenu: { turnIntoMenu() },
            onChange: { text, runs, caret in editor.textChanged(block, text: text, runs: runs, caret: caret) },
            onCommand: { editor.handle($0, in: block) },
            onFocusChange: { focused in
                if focused {
                    editor.focusedBlockID = block.id
                } else if editor.focusedBlockID == block.id {
                    editor.focusedBlockID = nil
                    let id = block.id
                    // Piccolo ritardo: un clic sul menu "/" non deve chiuderlo prima di essere letto.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        if editor.focusedBlockID != id, editor.slash?.blockID == id { editor.slash = nil }
                    }
                }
            },
            onFocusHandled: { editor.focusHandled($0) },
            equationEditRequest: editor.equationEdit?.blockID == block.id ? editor.equationEdit?.request : nil,
            onEquationEditHandled: { if editor.equationEdit?.blockID == block.id { editor.equationEdit = nil } }
        )
        .padding(.vertical, 3)
    }
}

struct BulletMarker: View {
    let depth: Int
    let size: CGFloat

    var body: some View {
        switch depth % 3 {
        case 1: Circle().strokeBorder(Theme.text, lineWidth: 1.2).frame(width: size, height: size)
        case 2: Rectangle().fill(Theme.text).frame(width: size * 0.85, height: size * 0.85)
        default: Circle().fill(Theme.text).frame(width: size, height: size)
        }
    }
}

/// Cerchio dell'elenco di controllo, come in Note.
struct CheckboxView: View {
    let checked: Bool

    var body: some View {
        ZStack {
            if checked {
                Circle().fill(Theme.accent)
                Image(systemName: "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.background)
            } else {
                Circle().strokeBorder(Theme.tertiaryText, lineWidth: 1.5)
            }
        }
        .frame(width: 17, height: 17)
        .animation(.easeOut(duration: 0.12), value: checked)
    }
}

struct PageLinkView: View {
    let block: Block
    let editor: EditorController
    var showsArrow = false
    @State private var hovering = false

    var body: some View {
        let linked = block.linkedPageID.flatMap { editor.workspace.page(with: $0) }
        Button {
            if let linked { editor.workspace.open(linked) }
        } label: {
            HStack(spacing: 6) {
                if let linked {
                    PageGlyph(page: linked, size: 15)
                } else {
                    Image(systemName: "doc").font(.system(size: 15)).foregroundStyle(Theme.secondaryText)
                }
                if showsArrow {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.secondaryText)
                        .offset(x: -6, y: 5)
                        .padding(.trailing, -8)
                }
                Text(linked?.displayTitle ?? "Pagina eliminata")
                    .font(.system(size: BlockMetrics(page: editor.page).bodySize, weight: .medium, design: editor.page.fontStyle.design))
                    .foregroundStyle(Theme.text)
                    .underline(true, color: Theme.divider)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2)
            .frame(height: 30)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? Theme.hover : .clear))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct CodeLanguageMenu: View {
    @Binding var language: String
    static let languages = SyntaxHighlighter.languages

    var body: some View {
        Menu {
            ForEach(Self.languages, id: \.self) { lang in
                Button(lang) { language = lang == "Testo semplice" ? "" : lang }
            }
        } label: {
            HStack(spacing: 3) {
                Text(language.isEmpty ? "Testo semplice" : language)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondaryText)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct BlockDropDelegate: DropDelegate {
    let block: Block
    let editor: EditorController
    let height: CGFloat
    var width: CGFloat = 0

    func validateDrop(info: DropInfo) -> Bool { editor.draggingBlockID != nil }

    /// Con ⌥ premuto il blocco viene duplicato invece che spostato, come in Notion.
    private var copying: Bool { NSEvent.modifierFlags.contains(.option) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let indicator = DropIndicator(blockID: block.id, above: info.location.y < height / 2, side: width > 0 && info.location.x > width * 0.82)
        if editor.dropIndicator != indicator { editor.dropIndicator = indicator }
        return DropProposal(operation: copying ? .copy : .move)
    }

    func dropExited(info: DropInfo) {
        if editor.dropIndicator?.blockID == block.id { editor.dropIndicator = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        defer {
            editor.dropIndicator = nil
            editor.draggingBlockID = nil
        }
        guard var id = editor.draggingBlockID else { return false }
        if copying, let original = editor.block(with: id), let copy = editor.duplicate([original]).first {
            id = copy.id
        }
        if width > 0 && info.location.x > width * 0.82 {
            editor.moveBlockBeside(id: id, target: block)
        } else {
            editor.moveBlock(id: id, relativeTo: block, above: info.location.y < height / 2)
        }
        return true
    }
}

// MARK: - Menu "/"

extension EnvironmentValues {
    /// Altezza massima dei menu che compaiono mentre si scrive.
    @Entry var popupMaxHeight: CGFloat = 340
}

struct SlashMenuView: View {
    let editor: EditorController
    let state: SlashState
    @Environment(\.popupMaxHeight) private var maxHeight

    var body: some View {
        let sections = editor.slashSections(for: state.query)
        let items = sections.flatMap(\.kinds)
        VStack(alignment: .leading, spacing: 0) {
            if items.isEmpty {
                Text("Nessun risultato")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(12)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(sections.enumerated()), id: \.offset) { sectionIndex, section in
                                let offset = sections.prefix(sectionIndex).reduce(0) { $0 + $1.kinds.count }
                                if !section.title.isEmpty {
                                    Text(section.title)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Theme.secondaryText)
                                        .padding(.horizontal, 10)
                                        .padding(.top, sectionIndex > 0 ? 10 : 4)
                                        .padding(.bottom, 3)
                                }
                                ForEach(Array(section.kinds.enumerated()), id: \.offset) { i, kind in
                                    let index = offset + i
                                    SlashMenuRow(kind: kind, selected: index == state.selection)
                                        .id("slash-row-\(index)")
                                        .onHover { inside in
                                            if inside, editor.slash?.selection != index { editor.slash?.selection = index }
                                        }
                                        .onTapGesture { editor.applySlash(kind) }
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.top, 6)
                        .padding(.bottom, 26)
                    }
                    .scrollIndicators(.visible)
                    .frame(maxHeight: maxHeight)
                    .wheelScrollFix()
                    .mask {
                        // Sfumatura in basso: fa capire che la lista continua sotto.
                        VStack(spacing: 0) {
                            Color.black
                            LinearGradient(colors: [.black, .black.opacity(0.15)], startPoint: .top, endPoint: .bottom).frame(height: 28)
                        }
                    }
                    .onChange(of: state.selection) { _, newValue in
                        if items.indices.contains(newValue) { proxy.scrollTo("slash-row-\(newValue)") }
                    }
                }
            }
        }
        .frame(width: 300)
        .fixedSize(horizontal: false, vertical: true)
        .glassPanel(cornerRadius: 16)
    }
}

struct SlashMenuRow: View {
    let kind: BlockKind
    let selected: Bool

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let option = kind.colorOption {
                    Text("A").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(nsColor: option.text))
                        .frame(width: 20, height: 20)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(nsColor: option.highlight)))
                } else if let badge = kind.badge {
                    Text(badge).font(.system(size: 11, weight: .semibold))
                } else {
                    Image(systemName: kind.symbol).font(.system(size: 13))
                }
            }
            .foregroundStyle(Theme.secondaryText)
            .frame(width: 22, height: 22)
            Text(kind.title)
                .font(.system(size: 14))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            if !kind.shortcutHint.isEmpty {
                Text(kind.shortcutHint)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 30)
        .menuRowBackground(selected)
        .contentShape(Rectangle())
    }
}
#endif

// MARK: - Blocco equazione

struct EquationBlockView: View {
    @Bindable var block: Block
    let editor: EditorController
    let fontSize: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @State private var result: MathRenderer.Result?
    @State private var hovering = false

    private var tex: String { Typst.tex(block.text.trimmingCharacters(in: .whitespacesAndNewlines)) }

    private var renderKey: MathRenderer.Key {
        let appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        return MathRenderer.Key(tex: tex, display: true, fontSize: fontSize, colorHex: MathRenderer.hex(Palette.text, appearance: appearance))
    }

    private var isEditing: Binding<Bool> {
        Binding(
            get: { editor.editingEquationBlockID == block.id },
            set: { if !$0, editor.editingEquationBlockID == block.id { editor.editingEquationBlockID = nil } }
        )
    }

    var body: some View {
        Group {
            if tex.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "x.squareroot")
                        .font(.system(size: 15))
                    Text("Aggiungi un'equazione TeX")
                        .font(.system(size: fontSize * 0.9))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.chip))
            } else if let result, result.error == nil {
                Image(nsImage: result.image)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(hovering || isEditing.wrappedValue ? Theme.chip : Color.clear))
            } else if let result {
                VStack(spacing: 4) {
                    Image(nsImage: result.image)
                    Text("Errore: \(result.error ?? "")")
                        .font(.system(size: 11))
                        .foregroundStyle(.red)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            } else {
                Text(tex)
                    .font(.system(size: fontSize * 0.85, design: .monospaced))
                    .foregroundStyle(Theme.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { editor.editingEquationBlockID = block.id }
        .padding(.vertical, 3)
        .popover(isPresented: isEditing, arrowEdge: .bottom) {
            BlockEquationEditor(tex: $block.text) {
                editor.editingEquationBlockID = nil
            }
        }
        .task(id: renderKey) {
            guard !tex.isEmpty else { result = nil; return }
            let key = renderKey
            if let cached = MathRenderer.shared.cached(key) {
                result = cached
                return
            }
            MathRenderer.shared.render(key) { rendered in
                if key == renderKey { result = rendered }
            }
        }
    }
}

/// Grafico nella pagina del Mac: un clic apre l'editor.
struct GraphBlockView: View {
    @Bindable var block: Block
    let editor: EditorController

    var body: some View {
        GraphBlockContent(text: block.text, data: block.tableData)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .onTapGesture { editor.editingGraphBlockID = block.id }
            #if DEBUG
            // Prova: "-grafico-apri" mostra subito l'editor.
            .task { if CommandLine.arguments.contains("-grafico-apri") { try? await Task.sleep(for: .seconds(2)); editor.editingGraphBlockID = block.id } }
            #endif
            .accessibilityElement(children: .combine)
            .accessibilityAction { editor.editingGraphBlockID = block.id }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Apre l'editor del grafico")
            .sheet(isPresented: Binding(get: { editor.editingGraphBlockID == block.id }, set: { if !$0, editor.editingGraphBlockID == block.id { editor.editingGraphBlockID = nil; editor.graphStrokes = [] } })) {
                NavigationStack {
                    GraphEditor(document: GraphDocument(text: block.text, data: block.tableData), strokes: editor.graphStrokes) { document in
                        block.show(document)
                        editor.page.touch()
                        editor.graphStrokes = []
                        editor.editingGraphBlockID = nil
                    } onClose: { editor.graphStrokes = []; editor.editingGraphBlockID = nil }
                }
                .frame(minWidth: 820, idealWidth: 1060, minHeight: 560, idealHeight: 700)
            }
    }
}

struct BlockEquationEditor: View {
    @Binding var tex: String
    let onDone: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextEditor(text: $tex)
                .font(.system(size: 13, design: .monospaced))
                .scrollContentBackground(.hidden)
                .focused($focused)
                .frame(width: 400, height: 90)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.chip))
            HStack {
                Link("Come si scrive (Typst)", destination: URL(string: "https://typst.app/docs/reference/math/")!)
                    .help("Va bene anche il LaTeX")
                    .font(.system(size: 11))
                Spacer()
                Button("Fatto ⌘↵", action: onDone)
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(10)
        .onAppear { focused = true }
    }
}
