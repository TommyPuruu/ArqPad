#if os(macOS)
import Foundation

/// Come il tutor cerca e legge: brani con la fonte precisa, documenti lunghi a tratti (mai tagliati di nascosto) e figure.
extension TutorTools {
    /// Quanto testo al massimo in una risposta: di più il modello lo riceverebbe tagliato.
    private static let page = 36_000
    private static var library: StudyLibrary { .shared }

    // MARK: Ricerca

    static func searchNotes(_ args: [String: Any], _ workspace: Workspace) async -> Output {
        let query = (args["testo"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return Output(text: "Scrivi cosa cercare.", isError: true) }
        let scope: [Page]
        let everywhere: Bool
        switch self.scope(args, workspace, idKey: "dentro_id") {
        case .failure(let problem): return Output(text: problem.text, isError: true)
        case .success(let pages): everywhere = pages == nil; scope = pages ?? self.pages(workspace)
        }
        let (ready, pending) = await library.index(scope, in: workspace, wait: 10)
        let hits = await library.search.search(query, in: Set(ready.keys).filter { everywhere || ready[$0]?.pageID != nil }, limit: 12)
        var out: [String] = []
        for (index, hit) in hits.enumerated() {
            guard let source = ready[hit.source] else { continue }
            let page = source.pageID.flatMap { workspace.page(with: $0) }
            var line = "\(index + 1). "
            if let page { line += "«\(page.displayTitle)» (\(path(page))) · id pagina: \(page.id.uuidString)" } else { line += "File allegato alla chat" }
            if source.kind == .page {
                if !hit.label.isEmpty { line += "\n   sezione: \(hit.label)" }
            } else {
                line += "\n   \(source.name), \(hit.label) · id documento: \(source.id)"
            }
            out.append(line + "\n" + quote(hit.text))
        }
        if out.isEmpty { out.append("Nessun risultato per «\(query)». Prova con sinonimi, termini più generali o in inglese.") }
        if !pending.isEmpty {
            let names = pending.prefix(8).map { "\($0.name) (id: \($0.id))" }.joined(separator: ", ")
            out.append("Attenzione: sto ancora leggendo \(pending.count == 1 ? "1 allegato" : "\(pending.count) allegati"), quindi la ricerca non è completa: \(names)\(pending.count > 8 ? "…" : ""). Se serve, ripeti la ricerca tra poco.")
        }
        return Output(text: out.joined(separator: "\n\n"))
    }

    private struct Problem: Error { var text: String }

    /// Le pagine in cui cercare: nil = tutte.
    private static func scope(_ args: [String: Any], _ workspace: Workspace, idKey: String) -> Result<[Page]?, Problem> {
        if let raw = args[idKey] as? String, !raw.trimmingCharacters(in: .whitespaces).isEmpty {
            guard let root = lookup(raw, workspace) else { return .failure(Problem(text: "Pagina non trovata in questo spazio.")) }
            return .success(tree(root))
        }
        if let name = args["materia"] as? String, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            let found = subjects(name, workspace)
            guard !found.isEmpty else {
                let names = workspace.subjects().map(\.name).joined(separator: ", ")
                return .failure(Problem(text: names.isEmpty ? "Non ci sono materie." : "Materia non trovata. Ci sono: \(names)."))
            }
            var seen = Set<UUID>()
            return .success(found.flatMap(\.pageIDs).compactMap { workspace.page(with: $0) }.filter { !$0.isEffectivelyTrashed }.flatMap(tree).filter { seen.insert($0.id).inserted })
        }
        return .success(nil)
    }

    private static func tree(_ root: Page) -> [Page] {
        var out: [Page] = [], seen = Set<UUID>()
        func walk(_ page: Page) {
            guard !page.isTrashed, !page.isDatabaseTemplate, seen.insert(page.id).inserted else { return }
            out.append(page)
            for child in (page.children ?? []).sorted(by: { $0.sortIndex < $1.sortIndex }) { walk(child) }
        }
        walk(root)
        return out
    }

    private static func quote(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: true).map { "   > " + $0 }.joined(separator: "\n")
    }

    // MARK: Indice

    static func outline(_ args: [String: Any], _ workspace: Workspace) async -> Output {
        let list: [Page]
        switch scope(args, workspace, idKey: "id") {
        case .failure(let problem): return Output(text: problem.text, isError: true)
        case .success(nil): return Output(text: "Indica una materia o l'id di una pagina.", isError: true)
        case .success(let pages?): list = pages
        }
        let (_, pending) = await library.index(list, in: workspace, wait: 20)
        var out: [String] = []
        var length = 0
        for (n, page) in list.enumerated() {
            var lines = ["## \(page.displayTitle)\(page.isFolder ? " [cartella]" : page.isDatabase ? " [database]" : "") · id: \(page.id.uuidString)" + (page.isFolder || page.isDatabase || page.isDatabaseRow ? "" : " · \(page.topicStatus.title)")]
            for source in library.sources(of: page) {
                if source.kind == .page {
                    let labels = (await library.document(for: source, in: workspace, wait: 1))?.sections.map(\.label).filter { !$0.isEmpty && $0 != page.displayTitle } ?? []
                    lines += labels.prefix(30).map { "- " + $0.replacingOccurrences(of: page.displayTitle + " › ", with: "") }
                } else {
                    let document = pending.contains { $0.id == source.id } ? nil : await library.document(for: source, in: workspace, wait: 1)
                    lines.append("- \(source.name) · id documento: \(source.id) · " + (document.map(size) ?? "ancora in lettura"))
                    lines += (document?.outline ?? []).prefix(40).map { String(repeating: "  ", count: $0.level + 1) + "- \($0.title) (pag. \($0.section + 1))" }
                }
            }
            let text = lines.joined(separator: "\n")
            length += text.count
            if length > Self.page {
                out.append("[…mancano \(list.count - n) pagine: chiedi l'indice di una cartella alla volta. Le prossime: " + list[n...].prefix(60).map { "\($0.displayTitle) (\($0.id.uuidString))" }.joined(separator: ", ") + "]")
                break
            }
            out.append(text)
        }
        return Output(text: out.isEmpty ? "Non ci sono pagine." : out.joined(separator: "\n\n"))
    }

    private static func size(_ document: StudyDocument) -> String {
        guard !document.isEmpty else { return "nessun testo riconosciuto, si può solo guardare" }
        var text = document.sections.count == 1 ? "1 parte" : "\(document.sections.count) parti (da \(document.sections.first?.label ?? "") a \(document.sections.last?.label ?? ""))"
        if document.scannedCount > 0 { text += ", testo riconosciuto da immagini" }
        return text
    }

    // MARK: Lettura

    static func readPage(_ args: [String: Any], _ workspace: Workspace) async -> Output {
        guard let page = lookup(args["id"], workspace) else { return Output(text: "Pagina non trovata in questo spazio.", isError: true) }
        let parts = StudyReader.parts(library.pageText(page, workspace), size: Self.page).map(\.text)
        let wanted = max(1, number(args["parte"]) ?? 1)
        guard wanted == 1 || wanted <= parts.count else { return Output(text: "La pagina ha solo \(max(1, parts.count)) parti.", isError: true) }
        var text = "titolo: \(page.displayTitle)\npercorso: \(path(page))"
        if parts.count > 1 { text += "\nparte \(wanted) di \(parts.count)" + (wanted < parts.count ? ": per il seguito richiama leggi_pagina con parte \(wanted + 1)" : "") }
        text += "\n\n" + (parts.isEmpty ? "(la pagina non ha testo)" : parts[wanted - 1])
        guard wanted == 1 else { return Output(text: text) }

        var room = Self.page - text.count
        var attached: [String] = []
        for source in library.sources(of: page) where source.kind != .page {
            // La trascrizione è già nel testo della pagina: qui serve solo l'id per leggerla con i minuti.
            let document = await library.document(for: source, in: workspace, wait: 12)
            var line = "- \(source.name) · id documento: \(source.id) · " + (document.map(size) ?? "ancora in lettura, riprova tra poco")
            if source.kind != .recording, let document, !document.isEmpty {
                let body = written(document, 0..<document.sections.count)
                if body.count <= min(8000, room) {
                    line += "\n" + body
                    room -= body.count
                } else {
                    line += " · leggilo con leggi_documento"
                    line += document.outline.prefix(30).map { "\n" + String(repeating: "  ", count: $0.level + 1) + "- \($0.title) (pag. \($0.section + 1))" }.joined()
                }
            }
            attached.append(line)
        }
        if !attached.isEmpty { text += "\n\nAllegati:\n" + attached.joined(separator: "\n") }
        if page.isDatabase {
            let rows = (page.children ?? []).filter { $0.isDatabaseRow && !$0.isTrashed }.prefix(300).map { "- \($0.displayTitle) · id: \($0.id.uuidString)" }
            text += "\n\nPagine delle righe:\n" + rows.joined(separator: "\n")
        }
        let children = page.visibleChildren.filter { !$0.isDatabaseRow }
        if !children.isEmpty { text += "\n\nSottopagine:\n" + children.map { "- \($0.displayTitle) · id: \($0.id.uuidString)" }.joined(separator: "\n") }
        return Output(text: text)
    }

    static func readDocument(_ args: [String: Any], _ workspace: Workspace) async -> Output {
        let raw = args["id"] as? String ?? ""
        guard let source = library.source(raw, in: workspace) else {
            return Output(text: "Documento non trovato. Se era un file allegato alla chat in un altro momento, chiedi all'utente di allegarlo di nuovo.", isError: true)
        }
        if source.kind == .page { return await readPage(args, workspace) }
        guard let document = await library.document(for: source, in: workspace, wait: 45) else {
            return Output(text: "\(source.name): è una scansione lunga e sto ancora riconoscendo il testo. Richiama questo strumento tra poco, oppure usa guarda per una pagina precisa.")
        }
        guard !document.isEmpty else {
            return Output(text: "\(source.name): non c'è testo da leggere. Se è una figura usa guarda.")
        }
        let count = document.sections.count
        let first = max(1, number(args["da"]) ?? 1), last = min(count, max(first, number(args["a"]) ?? count))
        guard first <= count else { return Output(text: "Il documento arriva fino a \(count) (\(document.sections[count - 1].label)).", isError: true) }
        // Quante parti intere ci stanno; almeno una, anche se lunghissima.
        var end = first, length = 0
        while end <= last {
            length += document.sections[end - 1].text.count + 30
            if length > Self.page, end > first { break }
            end += 1
        }
        let range = (first - 1)..<(end - 1)
        var text = "\(source.name) · parti \(first)–\(end - 1) di \(count)"
        if document.sections[range].contains(where: \.scanned) { text += " · testo riconosciuto da immagini: può avere errori, soprattutto nelle formule. Nel dubbio usa guarda" }
        text += "\n\n" + String(written(document, range).prefix(Self.page * 2))
        if end <= last { text += "\n\n[Continua: richiama leggi_documento con da = \(end)\(last < count ? " e a = \(last)" : "")]" }
        return Output(text: text)
    }

    private static func written(_ document: StudyDocument, _ range: Range<Int>) -> String {
        range.map { "--- \(document.sections[$0].label) ---\n" + (document.sections[$0].text.isEmpty ? "(nessun testo: forse una figura)" : document.sections[$0].text) }.joined(separator: "\n")
    }

    static func look(_ args: [String: Any], _ workspace: Workspace) async -> Output {
        guard let source = library.source(args["id"] as? String ?? "", in: workspace), case .media(let kind) = source.kind, kind != .file else {
            return Output(text: "Si possono guardare solo PDF, immagini e scrittura a mano: serve l'id del documento.", isError: true)
        }
        let page = max(1, number(args["pagina"]) ?? 1)
        guard let data = library.data(of: source, in: workspace), let image = await StudyReader.preview(data, kind: kind, section: page - 1) else {
            return Output(text: "Non riesco a mostrare questa pagina: controlla che il numero sia giusto.", isError: true)
        }
        return Output(text: "\(source.name)" + (kind == .image ? "" : ", \(kind == .pdf ? "pag." : "parte") \(page)"), image: image)
    }

    private static func number(_ value: Any?) -> Int? {
        if let n = value as? Int { return n }
        if let n = value as? Double, n.isFinite, abs(n) < 1e9 { return Int(n) }
        return (value as? String).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// Che cosa sta facendo il tutor, da mostrare nella chat: "Leggo «Dispensa.pdf», da pag. 12".
    static func activity(_ name: String, _ args: [String: Any], _ workspace: Workspace) -> String? {
        switch name {
        case "cerca_appunti":
            return (args["testo"] as? String).map { "Cerco «\($0.count > 60 ? String($0.prefix(60)) + "…" : $0)»" }
        case "indice":
            return (args["materia"] as? String).map { "Guardo l'indice di \($0)" }
        case "leggi_pagina":
            return lookup(args["id"], workspace).map { "Leggo «\($0.displayTitle)»" }
        case "leggi_documento", "guarda":
            guard let source = library.source(args["id"] as? String ?? "", in: workspace) else { return nil }
            let from = number(args[name == "guarda" ? "pagina" : "da"]).map { ", \(name == "guarda" ? "" : "da ")pag. \($0)" } ?? ""
            return (name == "guarda" ? "Guardo " : "Leggo ") + "«\(source.title)»" + (source.kind == .media(.pdf) ? from : "")
        default: return nil
        }
    }
}
#endif
