import SwiftUI

extension EditorController {
    /// Cosa si può fare con una formula scritta a mano sull'iPad (qui la si vede e si clicca il suo uguale).
    func offer(textHeight: CGFloat) -> GraphOfferActions {
        GraphOfferActions(add: { [self] in show($0, in: graphBlock(textHeight)) },
                          extend: blocks.last { $0.kind == .graph && !$0.text.isEmpty }.map { block in { [self] text in
                              var document = GraphDocument(text: block.text, data: block.tableData)
                              document.add(text)
                              finish(document, in: block)
                          } },
                          edit: { [self] strokes in
                              graphStrokes = strokes
                              editingGraphBlockID = graphBlock(textHeight).id
                          })
    }

    /// Il grafico di una funzione scritta con la tastiera, subito sotto la riga.
    func addGraph(_ text: String, after block: Block) { show(text, in: insertBlock(after: block, kind: .graph)) }

    private func graphBlock(_ textHeight: CGFloat) -> Block {
        var last = blocks.last
        if let gap = InkSpace.lines(ink: page.inkData, textHeight: textHeight) {
            if let block = last, block.kind == .text, block.text.isEmpty { block.text = gap } else { last = insertBlock(after: last, text: gap) }
        }
        let block = insertBlock(after: last, kind: .graph, indent: 0)
        block.columnGroup = nil
        block.columnIndex = 0
        return block
    }

    private func show(_ text: String, in block: Block) {
        block.text = text
        Task { finish(await .made(text, size: CGSize(width: 640, height: 320)), in: block) }
    }

    private func finish(_ document: GraphDocument, in block: Block) {
        guard !block.isDeleted, block.page != nil else { return }
        block.show(document)
        page.touch()
        workspace.save()
        scrollTarget = block.id
    }
}

/// Accanto alla riga in cui si scrive, se è una funzione.
struct MacFormulaChip: View {
    let block: Block
    let editor: EditorController

    var body: some View {
        if editor.focusedBlockID == block.id, editor.slash == nil, editor.mention == nil, !editor.page.isLocked, block.kind.isTextual, block.kind != .code, let formula = GraphTyped.formula(in: block.text), !block.isFollowed(byGraphOf: formula) {
            GraphChip { editor.addGraph(formula, after: block) }
        }
    }
}
