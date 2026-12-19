import Foundation
import SwiftData

extension Page {
    /// Copia in `copy` tutto il contenuto della pagina: testo, formattazione, file, tabelle, colonne, inchiostro, sfondo,
    /// copertina e proprietà. Non copia le sottopagine, i commenti e la cronologia, che restano alla pagina di partenza.
    /// È una sola per Mac e iPad: prima ognuno copiava solo una parte, e il resto andava perso.
    func copyContent(to copy: Page, in context: ModelContext) {
        copy.cover = cover
        copy.coverData = coverData
        copy.coverPosition = coverPosition
        copy.inkData = inkData
        copy.paperRaw = paperRaw
        copy.isFolder = isFolder
        copy.folderStyle = folderStyle
        copy.colorTagsRaw = colorTagsRaw
        copy.summary = summary
        copy.fontStyleRaw = fontStyleRaw
        copy.smallText = smallText
        copy.fullWidth = fullWidth
        copy.databaseData = databaseData
        copy.propertiesData = propertiesData
        copy.studyStatus = studyStatus

        let source = sortedBlocks.filter { $0.kind != .page }
        let ids = Dictionary(source.map { ($0.id, UUID()) }, uniquingKeysWith: { a, _ in a })
        var groups: [UUID: UUID] = [:]
        for block in source {
            let b = Block(kind: block.kind, text: block.text, indent: block.indent, sortIndex: block.sortIndex)
            b.id = ids[block.id] ?? UUID()
            // Anche un tipo che questa versione non conosce resta com'è.
            b.kindRaw = block.kindRaw
            b.isChecked = block.isChecked
            b.isCollapsed = block.isCollapsed
            b.calloutIcon = block.calloutIcon
            b.language = block.language
            b.linkedPageID = block.linkedPageID
            b.formatting = block.formatting
            b.color = block.color
            b.isToggleHeading = block.isToggleHeading
            b.tableData = block.tableData
            b.fileData = block.fileData
            b.fileName = block.fileName
            b.urlString = block.urlString
            b.mediaWidth = block.mediaWidth
            b.hasCaption = block.hasCaption
            b.bookmarkData = block.bookmarkData
            if let group = block.columnGroup {
                let new = groups[group] ?? UUID()
                groups[group] = new
                b.columnGroup = new
            }
            b.columnIndex = block.columnIndex
            b.transcriptData = block.transcriptData
            b.transcriptEnabled = block.transcriptEnabled
            b.transcriptLanguage = block.transcriptLanguage
            b.pdfPagesRaw = block.pdfPagesRaw
            // Nella tela infinita le frecce uniscono elementi della copia, non quelli di partenza.
            if isBoard, let data = block.tableData, var item = try? JSONDecoder().decode(BoardItem.self, from: data), item.shape == .link {
                item.from = item.from.flatMap { ids[$0] }
                item.to = item.to.flatMap { ids[$0] }
                b.tableData = try? JSONEncoder().encode(item)
            }
            context.insert(b)
            b.page = copy
        }
    }
}
