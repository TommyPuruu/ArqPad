#if os(macOS)
import AppKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import WebKit

// MARK: - Importazione

extension Workspace {
    /// Importa file di ogni tipo:
    /// PDF → file a parte, immagini e altri file → dentro la pagina, Markdown/testo → pagine,
    /// Excel/CSV → database (oppure tabella, con `spreadsheetAsTable`).
    func importFiles(into page: Page?, spreadsheetAsTable: Bool = false) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = spreadsheetAsTable ? "Scegli un file Excel o CSV da inserire come tabella" : "Scegli i file da importare"
        if spreadsheetAsTable {
            panel.allowedContentTypes = Spreadsheet.types
        }
        guard panel.runModal() == .OK else { return }
        var lastOpened: Page?
        for url in panel.urls {
            let type = UTType(filenameExtension: url.pathExtension.lowercased()) ?? .data
            if Spreadsheet.types.contains(where: { type.conforms(to: $0) }) || ["csv", "xlsx", "tsv"].contains(url.pathExtension.lowercased()) {
                guard let rows = Spreadsheet.read(url), !rows.isEmpty else {
                    alert("Impossibile leggere “\(url.lastPathComponent)”", "Sono supportati i file Excel (.xlsx) e CSV. I vecchi file .xls vanno prima salvati come .xlsx.")
                    continue
                }
                if spreadsheetAsTable, let page {
                    appendTable(rows, to: page)
                } else {
                    lastOpened = importDatabase(rows, title: url.deletingPathExtension().lastPathComponent)
                }
            } else if url.pathExtension.lowercased() == "enex" {
                lastOpened = importEvernote(url) ?? lastOpened
            } else if type.conforms(to: .pdf) {
                if let page, askAttachPDF(url.lastPathComponent) {
                    appendFile(url, kind: .pdf, to: page)
                } else {
                    lastOpened = importAsOwnPage(url, kind: .pdf)
                }
            } else if type.conforms(to: .image) {
                if let page { appendFile(url, kind: .image, to: page) } else { lastOpened = importAsOwnPage(url, kind: .image) }
            } else if type.conforms(to: .text) || ["md", "markdown", "txt"].contains(url.pathExtension.lowercased()) {
                lastOpened = importMarkdownFile(url)
            } else {
                // Un audio in una pagina diventa una registrazione, con la sua trascrizione.
                let kind: BlockKind = type.conforms(to: .audio) ? (page != nil ? .recording : .audio) : (type.conforms(to: .movie) ? .video : .file)
                if let page { appendFile(url, kind: kind, to: page) } else { lastOpened = importAsOwnPage(url, kind: kind) }
            }
        }
        save()
        if let lastOpened { open(lastOpened) }
    }

    /// true = allegato nella pagina aperta, false = file PDF a parte.
    private func askAttachPDF(_ name: String) -> Bool {
        let a = NSAlert()
        a.messageText = "Come vuoi importare “\(name)”?"
        a.informativeText = "Puoi allegarlo a questa pagina, tra i tuoi appunti, oppure crearne un file PDF a parte. In entrambi i casi si sfoglia una pagina alla volta e puoi scegliere quali pagine mostrare."
        a.addButton(withTitle: "Allega a questa pagina")
        a.addButton(withTitle: "Crea un file a parte")
        return a.runModal() == .alertFirstButtonReturn
    }

    func alert(_ title: String, _ message: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = message
        a.runModal()
    }

    /// Il file diventa una pagina a sé (come un PDF nel Finder).
    private func importAsOwnPage(_ url: URL, kind: BlockKind) -> Page {
        let page = createPage(title: url.deletingPathExtension().lastPathComponent, open: false, addLink: false)
        page.icon = kind == .pdf ? "sf:doc.richtext:red" : ""
        for b in page.blocks ?? [] { context.delete(b) }
        let block = Block(kind: kind, sortIndex: 0)
        context.insert(block)
        block.loadFile(from: url)
        block.page = page
        let after = Block(kind: .text, sortIndex: 1)
        context.insert(after)
        after.page = page
        return page
    }

    private func appendFile(_ url: URL, kind: BlockKind, to page: Page) {
        let next = (page.blocks?.map(\.sortIndex).max() ?? -1) + 1
        // Si sostituisce l'ultimo blocco se è un testo vuoto.
        if let last = page.sortedBlocks.last, last.kind == .text, last.text.isEmpty {
            last.kind = kind
            last.loadFile(from: url)
        } else {
            let block = Block(kind: kind, sortIndex: next)
            context.insert(block)
            block.loadFile(from: url)
            block.page = page
        }
        page.touch()
    }

    private func appendTable(_ rows: [[String]], to page: Page) {
        let width = rows.map(\.count).max() ?? 1
        var table = SimpleTable()
        table.rows = rows.map { $0 + Array(repeating: "", count: width - $0.count) }
        table.headerRow = true
        let block = Block(kind: .table, sortIndex: (page.blocks?.map(\.sortIndex).max() ?? -1) + 1)
        block.table = table
        context.insert(block)
        block.page = page
        page.touch()
    }

    /// Foglio di calcolo → database: la prima riga sono i nomi delle colonne, i tipi si indovinano dai valori.
    private func importDatabase(_ rows: [[String]], title: String) -> Page {
        let page = createPage(title: title, open: false, addLink: false)
        let b = DatabaseBuilder(self, into: page, title: title, icon: "")
        let header = rows[0]
        let body = Array(rows.dropFirst())
        let width = max(header.count, body.map(\.count).max() ?? 0)
        func column(_ i: Int) -> [String] { body.map { i < $0.count ? $0[i].trimmingCharacters(in: .whitespaces) : "" } }
        if !header.isEmpty, !header[0].isEmpty { b.schema.properties[0].name = header[0] }
        var props: [Int: PropertyDef] = [:]
        for i in 1..<max(width, 1) {
            let name = i < header.count && !header[i].isEmpty ? header[i] : "Colonna \(i + 1)"
            let values = column(i).filter { !$0.isEmpty }
            let type = Spreadsheet.guessType(values)
            if type == .select || type == .multiSelect {
                let names = Array(Set(values)).sorted()
                let colors = ["blue", "green", "orange", "purple", "pink", "yellow", "red", "brown", "gray"]
                props[i] = b.prop(name, type, names.enumerated().map { ($0.element, colors[$0.offset % colors.count]) })
            } else {
                props[i] = b.prop(name, type)
            }
        }
        b.view("Tabella", .table)
        for row in body {
            var values: [PropertyDef: PropertyValue] = [:]
            for (i, p) in props {
                let raw = i < row.count ? row[i].trimmingCharacters(in: .whitespaces) : ""
                guard !raw.isEmpty else { continue }
                switch p.type {
                case .number: values[p] = PropertyValue(number: Spreadsheet.number(raw))
                case .date: values[p] = PropertyValue(date: Spreadsheet.date(raw))
                case .checkbox: values[p] = PropertyValue(bool: Spreadsheet.bool(raw))
                case .select: values[p] = b.option(p, raw)
                default: values[p] = PropertyValue(text: raw)
                }
            }
            b.row(row.first ?? "", values)
        }
        b.finish()
        return page
    }

    /// Esportazione di Evernote (.enex) → una cartella con una pagina per nota.
    @discardableResult
    func importEvernote(_ url: URL) -> Page? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let notes = EvernoteParser.parse(data)
        guard !notes.isEmpty else {
            alert("Nessuna nota in “\(url.lastPathComponent)”", "Il file non sembra un'esportazione di Evernote (.enex).")
            return nil
        }
        let folder = createPage(title: url.deletingPathExtension().lastPathComponent, open: false, addLink: false)
        folder.isFolder = true
        folder.icon = ""
        for b in folder.blocks ?? [] { context.delete(b) }
        var first: Page?
        for note in notes {
            let page = createPage(in: folder, title: note.title, open: false, addLink: false)
            for b in page.blocks ?? [] { context.delete(b) }
            let lines = EditorController.parseMarkdown(EvernoteParser.markdown(fromENML: note.content))
            for (i, line) in lines.enumerated() {
                let b = Block(kind: line.kind, text: line.text, indent: line.indent, sortIndex: Double(i))
                b.isChecked = line.checked
                b.language = line.language
                context.insert(b)
                b.page = page
            }
            if lines.isEmpty {
                let b = Block(kind: .text, sortIndex: 0)
                context.insert(b)
                b.page = page
            }
            if let created = note.created { page.createdAt = created }
            if let updated = note.updated { page.updatedAt = updated }
            first = first ?? page
        }
        toast = notes.count == 1 ? "Importata 1 nota da Evernote" : "Importate \(notes.count) note da Evernote"
        return first ?? folder
    }

    /// Markdown o testo → pagina.
    @discardableResult
    func importMarkdownFile(_ url: URL) -> Page? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var lines = EditorController.parseMarkdown(text)
        var title = url.deletingPathExtension().lastPathComponent
        if let first = lines.first, first.kind == .heading1 { title = first.text; lines.removeFirst() }
        let page = createPage(title: title, open: false, addLink: false)
        for b in page.blocks ?? [] { context.delete(b) }
        for (i, line) in lines.enumerated() {
            let b = Block(kind: line.kind, text: line.text, indent: line.indent, sortIndex: Double(i))
            b.isChecked = line.checked
            b.language = line.language
            context.insert(b)
            b.page = page
        }
        if lines.isEmpty {
            let b = Block(kind: .text, sortIndex: 0)
            context.insert(b)
            b.page = page
        }
        return page
    }
}

// MARK: - Evernote (.enex)

/// Legge un'esportazione di Evernote: titolo, contenuto ENML e date di ogni nota.
nonisolated final class EvernoteParser: NSObject, XMLParserDelegate {
    struct Note { var title = ""; var content = ""; var created: Date?; var updated: Date? }

    private var notes: [Note] = []
    private var current: Note?
    private var text = ""

    static func parse(_ data: Data) -> [Note] {
        let delegate = EvernoteParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        parser.parse()
        return delegate.notes
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        if name == "note" { current = Note() }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard current != nil else { return }
        switch name {
        case "title": current?.title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case "content": current?.content = text
        case "created": current?.created = Self.date(text)
        case "updated": current?.updated = Self.date(text)
        case "note": if let note = current { notes.append(note) }; current = nil
        default: break
        }
    }

    /// Date di Evernote: 20240131T101500Z.
    private static func date(_ s: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return f.date(from: s.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// ENML (XHTML) → Markdown: titoli, elenchi, caselle, citazioni, codice, grassetto e corsivo.
    static func markdown(fromENML enml: String) -> String {
        var s = enml
        func re(_ pattern: String, _ template: String) {
            s = s.replacingOccurrences(of: pattern, with: template, options: [.regularExpression, .caseInsensitive])
        }
        re("<\\?xml[^>]*>", "")
        re("<!DOCTYPE[^>]*>", "")
        re("<en-todo[^>]*checked=\"true\"[^>]*/?>", "\n- [x] ")
        re("<en-todo[^>]*/?>", "\n- [ ] ")
        re("<en-media[^>]*/?>", "")
        re("<h1[^>]*>", "\n# "); re("<h2[^>]*>", "\n## "); re("<h3[^>]*>", "\n### ")
        re("<h[4-6][^>]*>", "\n### ")
        re("<li[^>]*>", "\n- ")
        re("<blockquote[^>]*>", "\n> ")
        re("<pre[^>]*>", "\n```\n"); re("</pre>", "\n```\n")
        re("<(b|strong)>", "**"); re("</(b|strong)>", "**")
        re("<(i|em)>", "*"); re("</(i|em)>", "*")
        re("<br\\s*/?>", "\n")
        re("<hr[^>]*/?>", "\n---\n")
        re("</(div|p|h[1-6]|li|blockquote|tr)>", "\n")
        re("<(div|p|tr)[^>]*>", "\n")
        re("<td[^>]*>", " ")
        re("<[^>]+>", "")
        for (entity, char) in [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&")] {
            s = s.replacingOccurrences(of: entity, with: char)
        }
        re("[ \\t]+\n", "\n")
        re("\n{2,}", "\n")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Fogli di calcolo (CSV e Excel .xlsx)

enum Spreadsheet {
    static var types: [UTType] {
        [.commaSeparatedText, .tabSeparatedText, UTType(filenameExtension: "xlsx") ?? .data, UTType(filenameExtension: "csv") ?? .commaSeparatedText]
    }

    static func read(_ url: URL) -> [[String]]? {
        let ext = url.pathExtension.lowercased()
        if ext == "xlsx" { return readXLSX(url) }
        guard let data = try? Data(contentsOf: url) else { return nil }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        return parseCSV(text, separator: ext == "tsv" ? "\t" : nil)
    }

    /// CSV con virgolette; il separatore (virgola, punto e virgola o tab) si riconosce dalla prima riga.
    static func parseCSV(_ text: String, separator: Character? = nil) -> [[String]] {
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r" }
        let sep: Character = separator ?? ([";", "\t", ","].max { a, b in firstLine.filter { $0 == a }.count < firstLine.filter { $0 == b }.count } ?? ",")
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var chars = Array(text)
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" { field.append("\""); i += 1 } else { quoted = false }
                } else { field.append(c) }
            } else if c == "\"" {
                quoted = true
            } else if c == sep {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r" {
                if c == "\r", i + 1 < chars.count, chars[i + 1] == "\n" { i += 1 }
                row.append(field); field = ""
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
            } else {
                field.append(c)
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    /// Primo foglio di un file .xlsx (è uno zip di XML).
    static func readXLSX(_ url: URL) -> [[String]]? {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("quaderno-xlsx-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-q", "-o", url.path, "-d", tmp.path]
        do { try unzip.run(); unzip.waitUntilExit() } catch { return nil }
        guard unzip.terminationStatus == 0 else { return nil }
        var shared: [String] = []
        if let data = try? Data(contentsOf: tmp.appendingPathComponent("xl/sharedStrings.xml")) {
            shared = SharedStringsParser.parse(data)
        }
        let sheets = tmp.appendingPathComponent("xl/worksheets")
        let first = (try? FileManager.default.contentsOfDirectory(atPath: sheets.path))?
            .filter { $0.hasSuffix(".xml") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.first
        guard let first, let data = try? Data(contentsOf: sheets.appendingPathComponent(first)) else { return nil }
        return SheetParser.parse(data, shared: shared)
    }

    static func number(_ s: String) -> Double? {
        let clean = s.replacingOccurrences(of: "€", with: "").replacingOccurrences(of: "%", with: "").replacingOccurrences(of: " ", with: "")
        if let d = Double(clean) { return d }
        // Formato italiano: 1.234,56
        return Double(clean.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
    }

    static func date(_ s: String) -> Date? {
        for format in ["yyyy-MM-dd", "dd/MM/yyyy", "d/M/yyyy", "yyyy-MM-dd'T'HH:mm:ss", "dd.MM.yyyy", "dd-MM-yyyy"] {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    static func bool(_ s: String) -> Bool? {
        switch s.lowercased() {
        case "true", "vero", "sì", "si", "yes", "x", "✓", "1": true
        case "false", "falso", "no", "0", "": false
        default: nil
        }
    }

    static func guessType(_ values: [String]) -> PropertyType {
        guard !values.isEmpty else { return .text }
        if values.allSatisfy({ ["true", "false", "vero", "falso", "sì", "si", "no", "yes"].contains($0.lowercased()) }) { return .checkbox }
        if values.allSatisfy({ number($0) != nil }) { return .number }
        if values.allSatisfy({ date($0) != nil }) { return .date }
        if values.allSatisfy({ $0.hasPrefix("http://") || $0.hasPrefix("https://") }) { return .url }
        let distinct = Set(values)
        if distinct.count <= 8, values.count >= distinct.count * 2, values.allSatisfy({ $0.count <= 30 }) { return .select }
        return .text
    }

    // MARK: Esportazione

    static func csv(_ rows: [[String]]) -> String {
        rows.map { row in
            row.map { cell in
                cell.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == ";" }) ? "\"" + cell.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : cell
            }.joined(separator: ",")
        }.joined(separator: "\n")
    }

    /// Scrive un vero file Excel .xlsx (un foglio, celle di testo o numero).
    static func writeXLSX(_ rows: [[String]], sheetName: String, to url: URL) -> Bool {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
        }
        func col(_ i: Int) -> String {
            var n = i + 1, s = ""
            while n > 0 { let r = (n - 1) % 26; s = String(UnicodeScalar(65 + r)!) + s; n = (n - 1) / 26 }
            return s
        }
        var sheet = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><worksheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\"><sheetData>"
        for (r, row) in rows.enumerated() {
            sheet += "<row r=\"\(r + 1)\">"
            for (c, cell) in row.enumerated() where !cell.isEmpty {
                let ref = "\(col(c))\(r + 1)"
                if r > 0, let n = Double(cell) {
                    sheet += "<c r=\"\(ref)\"><v>\(n)</v></c>"
                } else if r > 0, cell == "TRUE" || cell == "FALSE" {
                    sheet += "<c r=\"\(ref)\" t=\"b\"><v>\(cell == "TRUE" ? 1 : 0)</v></c>"
                } else {
                    sheet += "<c r=\"\(ref)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(esc(cell))</t></is></c>"
                }
            }
            sheet += "</row>"
        }
        sheet += "</sheetData></worksheet>"
        let name = esc(String(sheetName.prefix(31)).replacingOccurrences(of: "/", with: "-"))
        let files: [String: String] = [
            "[Content_Types].xml": "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/worksheets/sheet1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/></Types>",
            "_rels/.rels": "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>",
            "xl/workbook.xml": "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><workbook xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\"><sheets><sheet name=\"\(name.isEmpty ? "Foglio1" : name)\" sheetId=\"1\" r:id=\"rId1\"/></sheets></workbook>",
            "xl/_rels/workbook.xml.rels": "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?><Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet1.xml\"/></Relationships>",
            "xl/worksheets/sheet1.xml": sheet,
        ]
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("quaderno-xlsx-out-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        for (path, content) in files {
            let file = tmp.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? content.write(to: file, atomically: true, encoding: .utf8)
        }
        let out = tmp.appendingPathComponent("out.xlsx")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = tmp
        zip.arguments = ["-q", "-X", "-r", "out.xlsx", "[Content_Types].xml", "_rels", "xl"]
        do { try zip.run(); zip.waitUntilExit() } catch { return false }
        guard zip.terminationStatus == 0 else { return false }
        try? FileManager.default.removeItem(at: url)
        return (try? FileManager.default.copyItem(at: out, to: url)) != nil
    }
}

/// Testi condivisi di un .xlsx (xl/sharedStrings.xml).
private final class SharedStringsParser: NSObject, XMLParserDelegate {
    var strings: [String] = []
    private var current = ""
    private var inText = false

    static func parse(_ data: Data) -> [String] {
        let p = SharedStringsParser()
        let parser = XMLParser(data: data)
        parser.delegate = p
        parser.parse()
        return p.strings
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        if name == "si" { current = "" }
        if name == "t" { inText = true }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { if inText { current += string } }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "t" { inText = false }
        if name == "si" { strings.append(current) }
    }
}

/// Celle di un foglio .xlsx (xl/worksheets/sheetN.xml).
private final class SheetParser: NSObject, XMLParserDelegate {
    var shared: [String] = []
    var cells: [(row: Int, col: Int, value: String)] = []
    private var ref = ""
    private var type = ""
    private var value = ""
    private var capture = false

    static func parse(_ data: Data, shared: [String]) -> [[String]] {
        let p = SheetParser()
        p.shared = shared
        let parser = XMLParser(data: data)
        parser.delegate = p
        parser.parse()
        guard !p.cells.isEmpty else { return [] }
        let maxRow = p.cells.map(\.row).max() ?? 0
        let maxCol = p.cells.map(\.col).max() ?? 0
        var grid = Array(repeating: Array(repeating: "", count: maxCol + 1), count: maxRow + 1)
        for c in p.cells { grid[c.row][c.col] = c.value }
        // Si tolgono le righe vuote in fondo.
        while let last = grid.last, last.allSatisfy(\.isEmpty) { grid.removeLast() }
        return grid
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch name {
        case "c":
            ref = attributes["r"] ?? ""
            type = attributes["t"] ?? ""
            value = ""
        case "v", "t":
            capture = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { if capture { value += string } }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "v" || name == "t" { capture = false }
        guard name == "c" else { return }
        let letters = ref.prefix { $0.isLetter }
        let digits = ref.drop { $0.isLetter }
        guard let row = Int(digits) else { return }
        let col = letters.uppercased().unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1
        var text = value
        switch type {
        case "s": text = Int(value).flatMap { shared.indices.contains($0) ? shared[$0] : nil } ?? ""
        case "b": text = value == "1" ? "TRUE" : "FALSE"
        default:
            // I numeri interi non devono diventare "3.0".
            if let d = Double(value), d == d.rounded(), abs(d) < 1e15 { text = String(Int(d)) }
        }
        cells.append((row - 1, max(col, 0), text))
    }
}

// MARK: - Esportazione

extension Workspace {
    enum ExportFormat: String, CaseIterable {
        case markdown, html, pdf, png, csv, xlsx

        var title: String {
            switch self {
            case .markdown: "Markdown (.md)"
            case .html: "HTML (.html)"
            case .pdf: "PDF (.pdf)"
            case .png: "Immagine (.png)"
            case .csv: "CSV (.csv)"
            case .xlsx: "Excel (.xlsx)"
            }
        }

        var ext: String {
            switch self {
            case .markdown: "md"
            case .html: "html"
            case .pdf: "pdf"
            case .png: "png"
            case .csv: "csv"
            case .xlsx: "xlsx"
            }
        }

        static func available(for page: Page) -> [ExportFormat] {
            page.isDatabase ? [.csv, .xlsx, .pdf, .png, .html] : [.pdf, .png, .markdown, .html]
        }
    }

    func export(_ page: Page, as format: ExportFormat) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = page.displayTitle + "." + format.ext
        panel.allowedContentTypes = [UTType(filenameExtension: format.ext) ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch format {
        case .markdown: try? markdown(of: page).write(to: url, atomically: true, encoding: .utf8)
        case .html: try? exportHTML(page).write(to: url, atomically: true, encoding: .utf8)
        case .csv: try? Spreadsheet.csv(tableRows(of: page, raw: true)).write(to: url, atomically: true, encoding: .utf8)
        case .xlsx:
            if !Spreadsheet.writeXLSX(tableRows(of: page, raw: true), sheetName: page.displayTitle, to: url) {
                alert("Esportazione non riuscita", "Non è stato possibile creare il file Excel.")
            }
        case .pdf, .png:
            HTMLRenderer.render(exportHTML(page), to: url, asPDF: format == .pdf)
        }
    }

    /// Righe del database (intestazione + valori) nella vista attiva.
    func tableRows(of database: Page, raw: Bool = false) -> [[String]] {
        guard let schema = database.schema else { return [] }
        let view = schema.views.first ?? DBView(name: "Tabella", layout: .table)
        let resolver = DatabaseResolver(database: database, schema: schema) { [weak self] id in self?.page(with: id) }
        let props = resolver.orderedProperties(view)
        let rows = resolver.rows(for: view)
        func rawValue(_ v: CellValue, _ p: PropertyDef) -> String {
            switch v {
            case .empty: return ""
            case .number(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
            case .bool(let b): return b ? "TRUE" : "FALSE"
            case .date(let d, let end, let time):
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX")
                f.dateFormat = time ? "yyyy-MM-dd HH:mm" : "yyyy-MM-dd"
                return f.string(from: d) + (end.map { " → " + f.string(from: $0) } ?? "")
            case .list(let items): return items.map { rawValue($0, p) }.joined(separator: ", ")
            default: return resolver.display(v, p)
            }
        }
        return [props.map(\.name)] + rows.map { row in
            props.map { raw ? rawValue(resolver.value(row, $0), $0) : resolver.displayString(row, $0) }
        }
    }

    /// HTML per l'esportazione: come html(of:), con le immagini incluse e, per i database, la tabella.
    func exportHTML(_ page: Page) -> String {
        var html = html(of: page)
        var extra = ""
        if page.isDatabase {
            let rows = tableRows(of: page)
            func esc(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
            extra += "<table>" + rows.enumerated().map { i, row in
                "<tr>" + row.map { "<\(i == 0 ? "th" : "td")>\(esc($0))</\(i == 0 ? "th" : "td")>" }.joined() + "</tr>"
            }.joined() + "</table>"
        }
        for block in page.sortedBlocks where block.kind == .image {
            if let data = block.fileData {
                let mime = NSImage(data: data) != nil && data.starts(with: [0x89, 0x50]) ? "image/png" : "image/jpeg"
                extra += "<p><img style=\"max-width:100%\" src=\"data:\(mime);base64,\(data.base64EncodedString())\"></p>"
            } else if let link = block.url, SafeNet.isWeb(link) {
                let url = link.absoluteString.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
                extra += "<p><img style=\"max-width:100%\" src=\"\(url)\"></p>"
            }
        }
        if !extra.isEmpty { html = html.replacingOccurrences(of: "</body></html>", with: extra + "</body></html>") }
        return html
    }

}

/// Trasforma l'HTML in PDF o PNG con WebKit, fuori dallo schermo.
@MainActor
final class HTMLRenderer: NSObject, WKNavigationDelegate {
    private static var active: Set<HTMLRenderer> = []
    /// Il contenuto delle pagine si disegna soltanto: gli script che ci fossero dentro non partono.
    private let webView: WKWebView = {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        return WKWebView(frame: NSRect(x: 0, y: 0, width: 820, height: 1100), configuration: configuration)
    }()
    private let url: URL
    private let asPDF: Bool

    private init(url: URL, asPDF: Bool) {
        self.url = url
        self.asPDF = asPDF
    }

    static func render(_ html: String, to url: URL, asPDF: Bool) {
        let renderer = HTMLRenderer(url: url, asPDF: asPDF)
        active.insert(renderer)
        renderer.webView.navigationDelegate = renderer
        renderer.webView.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            defer { Self.active.remove(self) }
            // Si aspetta che le immagini abbiano le dimensioni giuste.
            try? await Task.sleep(for: .milliseconds(300))
            let height = (try? await webView.evaluateJavaScript("document.documentElement.scrollHeight") as? Double) ?? 1100
            webView.frame.size.height = max(400, height)
            if asPDF {
                if let data = try? await webView.pdf() { try? data.write(to: url) }
            } else {
                let config = WKSnapshotConfiguration()
                config.rect = CGRect(x: 0, y: 0, width: 820, height: webView.frame.height)
                if let image = try? await webView.takeSnapshot(configuration: config),
                   let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: url)
                }
            }
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }
}
#endif
