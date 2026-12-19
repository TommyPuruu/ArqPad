import Foundation
import SwiftData

extension PadStore {
    /// Pagina nuova con ogni comando del menu + appena inserito, in ordine e con i titoli delle sezioni.
    /// Si crea solo avviando l'app con "-nuova-pagina-comandi" (dal Mac, con Xcode): non tocca le altre pagine.
    func createCommandsPage() {
        let roots = (try? context.fetch(FetchDescriptor<Page>(predicate: #Predicate { $0.parent == nil }))) ?? []
        let page = Page(title: "Tutti i comandi (nuova)", sortIndex: (roots.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(page)
        page.icon = "sf:square.grid.2x2:blue"
        page.isFavorite = true

        var index = 0.0
        @discardableResult
        func add(_ kind: BlockKind, _ text: String = "", indent: Int = 0, _ configure: (Block) -> Void = { _ in }) -> Block {
            let block = Block(kind: kind, text: text, indent: indent, sortIndex: index)
            index += 1
            context.insert(block)
            block.page = page
            configure(block)
            return block
        }
        func columns(_ count: Int) {
            let group = UUID()
            for column in 0..<count {
                add(.text, "Colonna \(column + 1)") { $0.columnGroup = group; $0.columnIndex = column }
            }
        }

        add(.callout, "Ogni comando del menu +, appena inserito e pronto da provare.") {
            $0.calloutIcon = "sf:info.circle:blue"; $0.color = "bg_blue"
        }
        add(.toc)

        add(.heading1, "Testo")
        add(.text, "Testo")
        add(.heading1, "Titolo 1")
        add(.heading2, "Titolo 2")
        add(.heading3, "Titolo 3")
        add(.heading2, "Titolo a comparsa") { $0.isToggleHeading = true }
        add(.text, "Testo dentro il titolo a comparsa", indent: 1)

        add(.heading1, "Elenchi")
        add(.todo, "To-do list")
        add(.bullet, "Elenco puntato")
        add(.numbered, "Elenco numerato")
        add(.toggle, "Lista espandibile")
        add(.text, "Testo dentro la lista espandibile", indent: 1)

        add(.heading1, "Blocchi")
        add(.quote, "Citazione")
        add(.callout, "In evidenza")
        add(.divider)
        add(.code, "print(\"Ciao\")") { $0.language = "Swift" }
        add(.equation, "E = mc^2")
        add(.table) { $0.table = SimpleTable() }
        columns(2)
        add(.text)
        columns(3)

        add(.heading1, "Penna")
        add(.drawing)

        add(.heading1, "File e contenuti")
        for kind in [BlockKind.image, .video, .audio, .file, .pdf, .recording, .bookmark, .embed] { add(kind) }
        add(.embed) { $0.language = "map" }

        add(.heading1, "Pagine e database")
        let child = Page(title: "Sottopagina", sortIndex: 0)
        context.insert(child)
        child.parent = page
        let childText = Block(kind: .text, sortIndex: 0)
        context.insert(childText)
        childText.page = child
        add(.page) { $0.linkedPageID = child.id }
        add(.linkToPage)
        add(.breadcrumb)
        add(.button)
        let database = Page(title: "", sortIndex: 1)
        context.insert(database)
        database.parent = page
        fillDatabase(database, layout: BlockKind.database.databaseLayout, sampleRows: true)
        add(.database) { $0.linkedPageID = database.id }
        add(.text)

        save()
        route = .page(page.id)
    }
}
