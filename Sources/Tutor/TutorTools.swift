#if os(macOS)
import Foundation
import PDFKit
import SwiftData

/// Strumenti che il tutor può usare sugli appunti. Vedono solo lo spazio aperto, come il resto dell'app.
@MainActor
enum TutorTools {
    static let definitions: [[String: Any]] = [
        tool("pagina_aperta",
             "La pagina che l'utente ha aperto in questo momento in ArqPad (id e titolo). Usala quando chiede di 'questa pagina' o 'questi appunti'.",
             [:], required: []),
        tool("cerca_appunti",
             "Cerca negli appunti per parole nel titolo o nel testo. Restituisce fino a 20 pagine con id, titolo, percorso ed estratto.",
             ["testo": ["type": "string", "description": "Parole da cercare"]], required: ["testo"]),
        tool("elenca_pagine",
             "Elenca tutte le pagine dello spazio aperto, con cartelle e sottopagine rientrate, e il loro id.",
             [:], required: []),
        tool("leggi_pagina",
             "Legge il contenuto completo di una pagina in Markdown.",
             ["id": ["type": "string", "description": "id della pagina (da cerca_appunti, elenca_pagine o pagina_aperta)"]], required: ["id"]),
        tool("crea_pagina",
             "Crea una nuova pagina negli appunti (per esempio un riassunto, un quiz, delle flashcard o un piano di studio). Usala solo se l'utente lo chiede o lo approva.",
             ["titolo": ["type": "string"],
              "contenuto": ["type": "string", "description": "Contenuto in Markdown: titoli #, elenchi -, liste da fare - [ ], citazioni >, codice ```"],
              "dentro_id": ["type": "string", "description": "Facoltativo: id della pagina o cartella in cui crearla"]],
             required: ["titolo", "contenuto"]),
    ]

    private static func tool(_ name: String, _ description: String, _ properties: [String: Any], required: [String]) -> [String: Any] {
        ["name": name, "description": description,
         "inputSchema": ["type": "object", "properties": properties, "required": required]]
    }

    /// Nome da mostrare nella chat mentre lo strumento lavora.
    static func label(_ name: String) -> String {
        switch name.replacingOccurrences(of: "mcp__quaderno__", with: "") {
        case "pagina_aperta": "Guardo la pagina aperta"
        case "cerca_appunti": "Cerco negli appunti"
        case "elenca_pagine": "Guardo l'elenco delle pagine"
        case "leggi_pagina": "Leggo una pagina"
        case "crea_pagina": "Creo una pagina"
        default: name
        }
    }

    static func run(_ name: String, _ args: [String: Any], workspace: Workspace) -> (text: String, isError: Bool) {
        switch name {
        case "pagina_aperta":
            guard let id = workspace.currentPageID, let page = workspace.page(with: id), workspace.isInCurrentSpace(page) else {
                return ("Nessuna pagina aperta: l'utente è nella Home.", false)
            }
            return ("id: \(page.id.uuidString)\ntitolo: \(page.displayTitle)\npercorso: \(path(page))", false)

        case "cerca_appunti":
            let query = (args["testo"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else { return ("Scrivi cosa cercare.", true) }
            let words = query.lowercased().split(separator: " ").map(String.init)
            var hits: [(Page, Int, String)] = []
            for page in pages(workspace) {
                let title = page.displayTitle.lowercased()
                let body = page.sortedBlocks.map(\.text).joined(separator: "\n")
                let lower = body.lowercased()
                var score = 0
                for w in words {
                    if title.contains(w) { score += 5 }
                    if lower.contains(w) { score += 1 }
                }
                guard score > 0 else { continue }
                hits.append((page, score, snippet(body, around: words.first ?? "")))
            }
            hits.sort { $0.1 > $1.1 }
            if hits.isEmpty { return ("Nessuna pagina trovata per \"\(query)\".", false) }
            let lines = hits.prefix(20).map { "- id: \($0.0.id.uuidString) · \($0.0.displayTitle) (\(path($0.0)))\n  \($0.2)" }
            return (lines.joined(separator: "\n"), false)

        case "elenca_pagine":
            var out: [String] = []
            func walk(_ list: [Page], _ depth: Int) {
                for page in list where !page.isDatabaseRow && !page.isDatabaseTemplate {
                    guard out.count < 400 else { return }
                    let kind = page.isFolder ? " [cartella]" : page.isDatabase ? " [database]" : ""
                    out.append(String(repeating: "  ", count: depth) + "- \(page.displayTitle)\(kind) · id: \(page.id.uuidString)")
                    walk(page.visibleChildren, depth + 1)
                }
            }
            walk(workspace.rootPages(), 0)
            return (out.isEmpty ? "Lo spazio non ha pagine." : out.joined(separator: "\n"), false)

        case "leggi_pagina":
            guard let page = lookup(args["id"], workspace) else { return ("Pagina non trovata in questo spazio.", true) }
            var text = workspace.markdown(of: page)
            if page.isDatabase {
                let rows = (page.children ?? []).filter { $0.isDatabaseRow && !$0.isTrashed }.map { "- \($0.displayTitle) · id: \($0.id.uuidString)" }
                text += "\n\nRighe del database:\n" + rows.joined(separator: "\n")
            }
            // Testo dei PDF allegati (es. dispense o simulazioni d'esame del professore).
            for block in page.sortedBlocks where block.kind == .pdf {
                guard let data = block.fileData, let document = PDFDocument(data: data),
                      let pdfText = document.string?.trimmingCharacters(in: .whitespacesAndNewlines), !pdfText.isEmpty else { continue }
                text += "\n\nTesto del PDF «\(block.fileName ?? "documento")» (\(document.pageCount) pagine):\n" + String(pdfText.prefix(30_000))
            }
            let children = page.visibleChildren.filter { !$0.isDatabaseRow }
            if !children.isEmpty {
                text += "\n\nSottopagine:\n" + children.map { "- \($0.displayTitle) · id: \($0.id.uuidString)" }.joined(separator: "\n")
            }
            if text.count > 60_000 { text = String(text.prefix(60_000)) + "\n\n[…pagina troncata]" }
            return ("titolo: \(page.displayTitle)\npercorso: \(path(page))\n\n" + text, false)

        case "crea_pagina":
            let title = args["titolo"] as? String ?? ""
            let content = args["contenuto"] as? String ?? ""
            let parent = lookup(args["dentro_id"], workspace)
            let page = workspace.createPage(in: parent, title: title, open: false, addLink: parent != nil)
            var lines = EditorController.parseMarkdown(content)
            if let first = lines.first, first.kind == .heading1, first.text == title { lines.removeFirst() }
            for b in page.blocks ?? [] { workspace.context.delete(b) }
            for (i, line) in lines.enumerated() {
                let b = Block(kind: line.kind, text: line.text, indent: line.indent, sortIndex: Double(i))
                b.isChecked = line.checked
                b.language = line.language
                workspace.context.insert(b)
                b.page = page
            }
            if lines.isEmpty {
                let b = Block(kind: .text, sortIndex: 0)
                workspace.context.insert(b)
                b.page = page
            }
            page.touch()
            workspace.save()
            return ("Pagina creata: \(page.displayTitle) · id: \(page.id.uuidString)", false)

        default:
            return ("Strumento sconosciuto: \(name)", true)
        }
    }

    private static func pages(_ workspace: Workspace) -> [Page] {
        workspace.allPages().filter { !$0.isEffectivelyTrashed && !$0.isDatabaseTemplate }
    }

    private static func lookup(_ value: Any?, _ workspace: Workspace) -> Page? {
        guard let string = value as? String, let id = UUID(uuidString: string.trimmingCharacters(in: .whitespaces)),
              let page = workspace.page(with: id), workspace.isInCurrentSpace(page), !page.isEffectivelyTrashed else { return nil }
        return page
    }

    private static func path(_ page: Page) -> String {
        let trail = page.pathAncestors.map(\.displayTitle)
        return ([page.teamspace?.displayTitle ?? "Personale"] + trail).joined(separator: " › ")
    }

    private static func snippet(_ text: String, around word: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        guard let range = flat.range(of: word, options: .caseInsensitive) else { return String(flat.prefix(160)) }
        let start = flat.index(range.lowerBound, offsetBy: -60, limitedBy: flat.startIndex) ?? flat.startIndex
        let end = flat.index(range.upperBound, offsetBy: 100, limitedBy: flat.endIndex) ?? flat.endIndex
        return "…" + flat[start..<end] + "…"
    }
}
#endif
