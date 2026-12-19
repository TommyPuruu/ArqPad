import Foundation
import SwiftData

/// Ciò che il motore dei database chiede all'app (Mac o iPad): trovare, salvare e aprire pagine.
/// Così la stessa logica di filtri, ordinamenti, gruppi e formule vale su entrambi.
@MainActor
protocol DatabaseHost: AnyObject {
    var context: ModelContext { get }
    func page(with id: UUID) -> Page?
    func save()
    func trash(_ page: Page)
    func allPages() -> [Page]
    /// "full" a pagina intera, "side" di lato, "center" al centro (sull'iPad "side" e "center" sono un foglio).
    func openRow(_ row: Page, mode: String)
}

extension DatabaseHost {
    /// Schema iniziale e tre righe vuote, come un database nuovo di Notion (uguale su Mac e iPad).
    func fillDatabase(_ db: Page, layout: ViewLayout, sampleRows: Bool) {
        var schema = DatabaseSchema.starter(layout: layout)
        // Tre righe vuote, come un database nuovo di Notion.
        if sampleRows {
            for i in 0..<3 {
                let row = Page(title: "", sortIndex: Double(i))
                context.insert(row)
                row.parent = db
                row.rowNumber = schema.nextRowNumber
                schema.nextRowNumber += 1
                if layout == .board, let status = schema.properties.first(where: { $0.type == .status }) {
                    row.propertyValues = [status.id: PropertyValue(options: [status.options[min(i, status.options.count - 1)].id])]
                }
                if layout == .calendar || layout == .timeline, let date = schema.properties.first(where: { $0.type == .date }) {
                    let start = Calendar.current.date(byAdding: .day, value: i * 3, to: Calendar.current.startOfDay(for: Date()))!
                    row.propertyValues = [date.id: PropertyValue(date: start, end: layout == .timeline ? Calendar.current.date(byAdding: .day, value: 2, to: start) : nil)]
                }
                let block = Block(kind: .text, sortIndex: 0)
                context.insert(block)
                block.page = row
            }
        }
        db.schema = schema
    }
}
