import Foundation

extension Block {
    /// Il grafico di questa formula c'è già, subito sotto.
    func isFollowed(byGraphOf text: String) -> Bool {
        guard let list = page?.sortedBlocks, let i = list.firstIndex(where: { $0.id == id }), i + 1 < list.count else { return false }
        return list[i + 1].kind == .graph && list[i + 1].text.split(separator: "\n").contains { $0 == text }
    }

    /// Salva il grafico nel blocco.
    func show(_ document: GraphDocument) {
        kind = .graph
        text = document.text
        tableData = document.items.isEmpty ? nil : try? JSONEncoder().encode(document)
        updatedAt = Date()
    }
}
