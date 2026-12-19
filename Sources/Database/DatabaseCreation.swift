import Foundation
import SwiftData

// MARK: - Creazione di database

extension Workspace {
    /// Crea un database. Se `inline` la pagina del database è figlia di `parent`.
    @discardableResult
    func createDatabase(in parent: Page?, title: String = "", layout: ViewLayout = .table, open shouldOpen: Bool = false, sampleRows: Bool = true) -> Page {
        let parent = parent ?? currentSpace
        let siblings = parent?.children ?? rootPages()
        let db = Page(title: title, sortIndex: (siblings.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(db)
        db.parent = parent
        fillDatabase(db, layout: layout, sampleRows: sampleRows)
        if let parent { parent.touch() }
        save()
        if shouldOpen {
            pendingTitleFocus = db.id
            open(db)
        }
        return db
    }

    /// Trasforma una pagina vuota in un database a pagina intera (chip "Database" di Notion).
    func convertToDatabase(_ page: Page, layout: ViewLayout) {
        guard !page.isDatabase else { return }
        for block in page.blocks ?? [] where block.text.isEmpty { context.delete(block) }
        fillDatabase(page, layout: layout, sampleRows: true)
        page.touch()
        save()
    }
}
