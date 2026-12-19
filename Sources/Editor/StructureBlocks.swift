#if os(macOS)
import AppKit
import SwiftUI

// MARK: - Indice

struct TableOfContentsView: View {
    let block: Block
    let editor: EditorController

    var body: some View {
        let headings = editor.visibleBlocks().filter { [.heading1, .heading2, .heading3].contains($0.kind) }
        VStack(alignment: .leading, spacing: 0) {
            if headings.isEmpty {
                Text("Aggiungi dei titoli per creare un indice.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.tertiaryText)
                    .padding(.vertical, 4)
            }
            ForEach(headings, id: \.id) { heading in
                TOCRow(heading: heading, color: TextColorOption.find(block.color)) {
                    editor.scroll(to: heading)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct TOCRow: View {
    let heading: Block
    let color: (option: TextColorOption, isBackground: Bool)?
    let action: () -> Void
    @State private var hovering = false

    private var level: Int {
        switch heading.kind {
        case .heading2: 1
        case .heading3: 2
        default: 0
        }
    }

    var body: some View {
        Button(action: action) {
            Text(heading.text.replacingOccurrences(of: "\u{FFFC}", with: "").isEmpty ? "Senza titolo" : heading.text.replacingOccurrences(of: "\u{FFFC}", with: ""))
                .font(.system(size: 14))
                .foregroundStyle(color.map { $0.isBackground ? Theme.secondaryText : Color($0.option.text) } ?? Theme.secondaryText)
                .underline(true, color: Theme.divider)
                .lineLimit(1)
                .padding(.leading, CGFloat(level) * 24 + 2)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? Theme.hover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Briciole di pane

struct BreadcrumbBlockView: View {
    let editor: EditorController

    var body: some View {
        let path = editor.page.ancestors + [editor.page]
        HStack(spacing: 4) {
            ForEach(Array(path.enumerated()), id: \.element.id) { index, page in
                if index > 0 {
                    Text("/").foregroundStyle(Theme.tertiaryText)
                }
                Button {
                    editor.workspace.open(page)
                } label: {
                    HStack(spacing: 4) {
                        if !page.icon.isEmpty { IconView(page.icon) }
                        Text(page.displayTitle).lineLimit(1)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .hoverBackground()
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 14))
        .foregroundStyle(Theme.secondaryText)
        .frame(minHeight: 30)
    }
}

// MARK: - Link alla pagina

struct LinkToPageBlockView: View {
    @Bindable var block: Block
    let editor: EditorController

    var body: some View {
        Group {
            if block.linkedPageID != nil {
                PageLinkView(block: block, editor: editor, showsArrow: true)
            } else {
                Button {
                    editor.pagePickerBlockID = block.id
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.right.square")
                        Text("Scegli una pagina da collegare")
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.chip))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .popover(isPresented: Binding(
            get: { editor.pagePickerBlockID == block.id },
            set: { if !$0, editor.pagePickerBlockID == block.id { editor.pagePickerBlockID = nil } }
        ), arrowEdge: .bottom) {
            PagePicker(workspace: editor.workspace, excluding: editor.page.id) { page in
                block.linkedPageID = page.id
                editor.pagePickerBlockID = nil
                editor.page.touch()
            }
        }
    }
}

struct PagePicker: View {
    let workspace: Workspace
    let excluding: UUID?
    let onPick: (Page) -> Void

    @State private var query = ""
    @State private var selection = 0
    @FocusState private var focused: Bool

    private var results: [Page] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        return workspace.allPages()
            .filter { !$0.isEffectivelyTrashed && $0.id != excluding }
            .filter { q.isEmpty || $0.displayTitle.lowercased().contains(q) }
            .sorted { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }
            .prefix(12)
            .map { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Cerca una pagina…", text: $query)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { if results.indices.contains(selection) { onPick(results[selection]) } }
                .onKeyPress(.downArrow) { selection = min(results.count - 1, selection + 1); return .handled }
                .onKeyPress(.upArrow) { selection = max(0, selection - 1); return .handled }
            ForEach(Array(results.enumerated()), id: \.element.id) { index, page in
                Button { onPick(page) } label: {
                    HStack(spacing: 8) {
                        IconView(page.icon).frame(width: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(page.displayTitle).lineLimit(1)
                            if let parent = page.parent {
                                Text(parent.displayTitle).font(.system(size: 11)).foregroundStyle(Theme.tertiaryText).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 6)
                    .frame(minHeight: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(index == selection ? Theme.hover : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { if $0 { selection = index } }
            }
        }
        .padding(10)
        .frame(width: 340)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true } }
        .onChange(of: query) { _, _ in selection = 0 }
    }
}

// MARK: - Colonne

/// Un gruppo di blocchi affiancati: ogni colonna è una pila di righe.
struct ColumnsView: View {
    let blocks: [Block]
    let editor: EditorController
    let markers: [UUID: String]

    var body: some View {
        let columns = Dictionary(grouping: blocks, by: \.columnIndex).sorted { $0.key < $1.key }
        HStack(alignment: .top, spacing: 0) {
            ForEach(columns, id: \.key) { _, members in
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(members, id: \.id) { block in
                        BlockRowView(block: block, editor: editor, marker: markers[block.id])
                            .id(block.id)
                            .zIndex(editor.slash?.blockID == block.id || editor.mention?.blockID == block.id ? 10 : 0)
                        if (block.kind == .toggle || block.isToggleHeading) && !block.isCollapsed && !editor.hasChildren(block) {
                            EmptyToggleHint(block: block, editor: editor)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .zIndex(members.contains { editor.slash?.blockID == $0.id || editor.mention?.blockID == $0.id } ? 10 : 0)
            }
        }
    }
}
#endif
