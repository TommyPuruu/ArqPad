import SwiftUI

/// Grafico da aprire nell'editor; `strokes`: scrittura a mano presa dalla pagina.
struct PadGraphEdit: Identifiable, Equatable {
    var blockID: UUID
    var strokes: [[CGPoint]] = []
    var id: UUID { blockID }
}

/// Grafico nella pagina: un tocco apre l'editor a tutto schermo.
struct PadGraphBlock: View {
    @Environment(PadStore.self) private var store
    let block: Block
    let locked: Bool

    var body: some View {
        GraphBlockContent(text: block.text, data: block.tableData)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture { if !locked { store.graphEdit = PadGraphEdit(blockID: block.id) } }
            .accessibilityElement(children: .combine)
            .accessibilityAction { if !locked { store.graphEdit = PadGraphEdit(blockID: block.id) } }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(locked ? "" : "Apre l'editor del grafico")
    }
}

struct PadGraphScreen: View {
    @Environment(PadStore.self) private var store
    let block: Block
    let strokes: [[CGPoint]]

    var body: some View {
        NavigationStack {
            GraphEditor(document: GraphDocument(text: block.text, data: block.tableData), strokes: strokes) { document in
                if document.items.isEmpty { discard(); return }
                block.show(document)
                block.page.map(store.touch)
                store.save()
                store.graphEdit = nil
            } onClose: {
                if block.text.isEmpty { discard() } else { store.graphEdit = nil }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Come i disegni: un grafico lasciato vuoto non resta nella pagina.
    private func discard() {
        store.graphEdit = nil
        store.delete(block)
    }
}

extension PadStore {
    /// Mette un grafico in fondo alla pagina con la scrittura da leggere.
    func makeGraph(from strokes: [[CGPoint]], in page: Page) {
        guard !strokes.isEmpty, !page.isLocked else { return }
        graphEdit = PadGraphEdit(blockID: graphBlock(in: page).id, strokes: strokes)
    }

    /// Un blocco grafico vuoto in fondo, sotto la scrittura a mano: altrimenti ci finirebbe dietro.
    private func graphBlock(in page: Page) -> Block {
        focus(nil)
        var last = page.sortedBlocks.last
        if let gap = InkSpace.lines(ink: page.inkData, textHeight: textHeight) {
            if let block = last, block.kind == .text, block.text.isEmpty { block.text = gap } else { last = insertBlock(after: last, in: page, text: gap) }
        }
        let target: Block
        if let last, last.kind == .text, last.text.isEmpty { target = last } else { target = insertBlock(after: last, in: page, kind: .graph) }
        target.columnGroup = nil
        target.columnIndex = 0
        target.kind = .graph
        target.text = ""
        target.tableData = nil
        return target
    }

    /// Cosa si può fare con una formula scritta a mano nella pagina.
    func offer(in page: Page) -> GraphOfferActions {
        GraphOfferActions(add: { [self] text in
            show(text, in: graphBlock(in: page))
        }, extend: page.sortedBlocks.last { $0.kind == .graph && !$0.text.isEmpty }.map { block in { [self] text in
            var document = GraphDocument(text: block.text, data: block.tableData)
            document.add(text)
            finish(document, in: block)
        } }, edit: { [self] in makeGraph(from: $0, in: page) })
    }

    /// Il grafico di una funzione scritta con la tastiera, subito sotto la riga.
    func addGraph(_ text: String, after block: Block) {
        guard let page = block.page, !page.isLocked else { return }
        show(text, in: insertBlock(after: block, in: page, kind: .graph))
    }

    private func show(_ text: String, in block: Block) {
        block.text = text
        Task { finish(await .made(text, size: CGSize(width: 600, height: 320)), in: block) }
    }

    private func finish(_ document: GraphDocument, in block: Block) {
        guard !block.isDeleted, let page = block.page else { return }
        block.show(document)
        touch(page)
        save()
        scrollTarget = block.id
    }
}

/// Accanto alla riga in cui si scrive, se è una funzione.
struct PadFormulaChip: View {
    @Environment(PadStore.self) private var store
    let block: Block

    var body: some View {
        if store.focusedBlock == block.id, store.slash == nil, store.mention == nil, block.kind.isTextual, block.kind != .code, let formula = GraphTyped.formula(in: block.text), !block.isFollowed(byGraphOf: formula) {
            GraphChip { withAnimation(.snappy) { store.addGraph(formula, after: block) } }
        }
    }
}
