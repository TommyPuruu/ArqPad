#if os(macOS)
import AppKit
import Foundation
import ImageIO
import PDFKit

/// Il testo di un documento diviso nelle sue parti naturali: pagine di un PDF, diapositive, minuti di una lezione.
nonisolated struct StudyDocument: Codable, Sendable {
    struct Section: Codable, Sendable {
        /// "pag. 12", "diapositiva 3", "min 14"…
        var label: String
        var text: String
        /// Riconosciuto da un'immagine: può contenere errori.
        var scanned = false
    }
    struct Heading: Codable, Sendable {
        var title: String
        /// Posizione in `sections`.
        var section: Int
        var level: Int
    }
    var sections: [Section] = []
    var outline: [Heading] = []

    var isEmpty: Bool { sections.allSatisfy { $0.text.isEmpty } }
    var scannedCount: Int { sections.count { $0.scanned } }
}

/// Legge il testo dei file, tutto sul Mac: PDF (anche scansioni), Word, PowerPoint, Excel, foto e scrittura a mano.
nonisolated enum StudyReader {
    enum Kind: String, Codable, Sendable { case pdf, image, drawing, file }

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tif", "tiff", "gif", "webp", "bmp"]
    static let textExtensions: Set<String> = ["txt", "text", "md", "markdown", "csv", "tsv", "tex", "bib", "json", "xml", "srt", "vtt",
                                              "swift", "py", "c", "h", "cpp", "hpp", "java", "js", "ts", "m", "r", "sql", "sh", "ipynb"]
    static let richExtensions: Set<String> = ["rtf", "doc", "docx", "odt"]
    static let officeExtensions: Set<String> = ["pptx", "xlsx"]
    static let webExtensions: Set<String> = ["html", "htm"]
    /// Tutti i file di cui si sa leggere qualcosa.
    static let extensions = imageExtensions.union(textExtensions).union(richExtensions).union(officeExtensions).union(webExtensions).union(["pdf"])

    static func kind(ofFile name: String) -> Kind {
        let ext = (name as NSString).pathExtension.lowercased()
        return ext == "pdf" ? .pdf : imageExtensions.contains(ext) ? .image : .file
    }

    @concurrent static func read(_ data: Data, name: String, kind: Kind) async -> StudyDocument {
        switch kind {
        case .pdf: return await pdf(data)
        case .image:
            guard let image = picture(data, maxSide: 3000) else { return StudyDocument() }
            return StudyDocument(sections: [.init(label: "immagine", text: recognize(image), scanned: true)])
        case .drawing:
            var sections: [StudyDocument.Section] = []
            for (index, image) in handwriting(data).enumerated() {
                guard !Task.isCancelled else { break }
                sections.append(.init(label: "parte \(index + 1)", text: recognize(image), scanned: true))
            }
            return StudyDocument(sections: sections)
        case .file: return file(data, ext: (name as NSString).pathExtension.lowercased())
        }
    }

    // MARK: PDF

    private struct PDFBox: @unchecked Sendable { let document: PDFDocument }

    private static func pdf(_ data: Data) async -> StudyDocument {
        guard let document = PDFDocument(data: data) else { return StudyDocument() }
        let count = min(document.pageCount, 3000)
        var result = StudyDocument()
        var toRecognize: [Int] = []
        for i in 0..<count {
            let text = autoreleasepool { clean(document.page(at: i)?.string ?? "") }
            // Pochi caratteri: una scansione, o una pagina fatta solo di figure.
            if text.filter(\.isLetter).count < 40 { toRecognize.append(i) }
            result.sections.append(.init(label: "pag. \(i + 1)", text: text))
        }
        // PDFKit non lavora su più pagine dello stesso documento insieme: si disegnano una alla volta, si riconoscono due alla volta.
        let box = PDFBox(document: document)
        await withTaskGroup(of: (Int, String).self) { group in
            var next = 0
            func add() {
                guard next < toRecognize.count, !Task.isCancelled else { return }
                let index = toRecognize[next]
                next += 1
                guard let image = autoreleasepool(invoking: { box.document.page(at: index).flatMap { render($0, maxSide: 2400) } }) else { add(); return }
                group.addTask(priority: .utility) { (index, recognize(image)) }
            }
            add(); add()
            while let (index, text) = await group.next() {
                if text.count > result.sections[index].text.count {
                    result.sections[index].text = text
                    result.sections[index].scanned = true
                }
                add()
            }
        }
        if let root = document.outlineRoot { addOutline(root, level: 0, document: document, to: &result) }
        return result
    }

    private static func addOutline(_ node: PDFOutline, level: Int, document: PDFDocument, to result: inout StudyDocument) {
        guard level < 3 else { return }
        for i in 0..<node.numberOfChildren {
            guard result.outline.count < 200, let child = node.child(at: i) else { return }
            if let page = child.destination?.page, let label = child.label, !label.isEmpty {
                result.outline.append(.init(title: label, section: document.index(for: page), level: level))
            }
            addOutline(child, level: level + 1, document: document, to: &result)
        }
    }

    private static func render(_ page: PDFPage, maxSide: CGFloat) -> CGImage? {
        let bounds = page.bounds(for: .cropBox)
        let turned = page.rotation % 180 != 0
        let size = turned ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        guard size.width > 1, size.height > 1 else { return nil }
        let scale = min(maxSide / max(size.width, size.height), 4)
        let width = Int(size.width * scale), height = Int(size.height * scale)
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)
        return context.makeImage()
    }

    // MARK: Immagini e scrittura a mano

    private static func picture(_ data: Data, maxSide: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxSide,
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func handwriting(_ data: Data) -> [CGImage] { HandwritingReader.pieces(data).map(\.image) }

    private static func recognize(_ image: CGImage) -> String { clean(HandwritingReader.lines(image).map(\.text).joined(separator: "\n")) }

    /// Una pagina o un'immagine da far vedere al tutor: figure, grafici, formule che il testo non rende.
    @concurrent static func preview(_ data: Data, kind: Kind, section: Int) async -> Data? {
        let image: CGImage?
        switch kind {
        case .pdf:
            // Il documento deve restare vivo finché la pagina si disegna.
            let document = PDFDocument(data: data)
            image = withExtendedLifetime(document) { document?.page(at: section).flatMap { render($0, maxSide: 1500) } }
        case .image: image = picture(data, maxSide: 1500)
        case .drawing:
            let parts = handwriting(data)
            image = parts.indices.contains(section) ? parts[section] : nil
        case .file: image = nil
        }
        guard let image else { return nil }
        let rep = NSBitmapImageRep(cgImage: image)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    // MARK: Altri file

    private static func file(_ data: Data, ext: String) -> StudyDocument {
        if ext == "pptx" { return slides(data) }
        if ext == "xlsx" { return sheets(data) }
        var text = ""
        if richExtensions.contains(ext) {
            text = (try? NSAttributedString(data: data, options: [:], documentAttributes: nil))?.string ?? ""
        } else if textExtensions.contains(ext) || webExtensions.contains(ext) || ext.isEmpty {
            text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            if ext.isEmpty, text.contains("\0") { text = "" }
            if webExtensions.contains(ext) { text = plain(html: text) }
        }
        return StudyDocument(sections: parts(clean(text)))
    }

    /// Testo senza pagine: parti da circa 4000 caratteri, tagliate tra un paragrafo e l'altro.
    static func parts(_ text: String, size: Int = 4000) -> [StudyDocument.Section] {
        var out: [String] = []
        var current = ""
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            var rest = line
            while rest.count > size {
                if !current.isEmpty { out.append(current); current = "" }
                out.append(String(rest.prefix(size)))
                rest = rest.dropFirst(size)
            }
            if current.count + rest.count > size, !current.isEmpty { out.append(current); current = "" }
            current += (current.isEmpty ? "" : "\n") + rest
        }
        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { out.append(current) }
        return out.enumerated().map { .init(label: "parte \($0.offset + 1)", text: $0.element) }
    }

    private static func slides(_ data: Data) -> StudyDocument {
        unzipped(data, only: ["ppt/slides/slide*.xml", "ppt/notesSlides/notesSlide*.xml", "ppt/notesSlides/_rels/*.rels"]) { folder in
            // Le note del relatore dicono da sole a quale diapositiva appartengono.
            var notes: [Int: String] = [:]
            for url in xmlFiles(folder.appending(path: "ppt/notesSlides")) {
                guard let rels = xml(folder.appending(path: "ppt/notesSlides/_rels/\(url.lastPathComponent).rels")),
                      let match = rels.firstMatch(of: /slides\/slide(\d+)\.xml/), let slide = Int(match.1) else { continue }
                notes[slide] = paragraphs(xml(url) ?? "", paragraph: "a:p", run: "a:t")
            }
            let sections = xmlFiles(folder.appending(path: "ppt/slides")).map { url -> StudyDocument.Section in
                let number = Int(url.deletingPathExtension().lastPathComponent.filter(\.isNumber)) ?? 0
                var text = paragraphs(xml(url) ?? "", paragraph: "a:p", run: "a:t")
                if let note = notes[number], note.filter(\.isLetter).count > 3 { text += "\nNote del relatore: " + note }
                return .init(label: "diapositiva \(number)", text: clean(text))
            }
            return StudyDocument(sections: sections)
        }
    }

    private static func sheets(_ data: Data) -> StudyDocument {
        unzipped(data, only: ["xl/sharedStrings.xml", "xl/worksheets/sheet*.xml"]) { folder in
            let shared = matches("si", in: xml(folder.appending(path: "xl/sharedStrings.xml")) ?? "").map { paragraphs($0.body, paragraph: nil, run: "t") }
            var sections: [StudyDocument.Section] = []
            for (index, url) in xmlFiles(folder.appending(path: "xl/worksheets")).enumerated() {
                let rows = matches("row", in: xml(url) ?? "").prefix(5000).map { row in
                    matches("c", in: row.body).map { cell -> String in
                        if cell.attributes.contains("t=\"inlineStr\"") { return paragraphs(cell.body, paragraph: nil, run: "t") }
                        let value = matches("v", in: cell.body).first?.body ?? ""
                        if cell.attributes.contains("t=\"s\""), let i = Int(value), shared.indices.contains(i) { return shared[i] }
                        return entities(value)
                    }.joined(separator: " | ")
                }
                for part in parts(rows.joined(separator: "\n")) {
                    sections.append(.init(label: "foglio \(index + 1), \(part.label)", text: part.text))
                }
            }
            return StudyDocument(sections: sections)
        }
    }

    /// Apre un file di Office (uno zip) in una cartella temporanea, prendendo solo le parti con il testo.
    private static func unzipped(_ data: Data, only: [String], _ body: (URL) -> StudyDocument) -> StudyDocument {
        let tmp = FileManager.default.temporaryDirectory.appending(path: "arqpad-lettura-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let archive = tmp.appending(path: "file.zip"), folder = tmp.appending(path: "dentro", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: archive)
            let unzip = Process()
            unzip.executableURL = URL(filePath: "/usr/bin/unzip")
            unzip.arguments = ["-qq", "-o", archive.path] + only + ["-d", folder.path]
            unzip.standardOutput = FileHandle.nullDevice
            unzip.standardError = FileHandle.nullDevice
            unzip.standardInput = FileHandle.nullDevice
            try unzip.run()
            unzip.waitUntilExit()
        } catch { return StudyDocument() }
        return body(folder)
    }

    private static func xmlFiles(_ folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "xml" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func xml(_ url: URL) -> String? {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 40_000_000 else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    /// Elementi `<name …>…</name>` di un XML semplice, senza annidamenti dello stesso nome.
    private static func matches(_ name: String, in xml: String) -> [(attributes: String, body: String)] {
        var out: [(String, String)] = []
        var rest = xml[...]
        while let open = rest.range(of: "<" + name) {
            rest = rest[open.upperBound...]
            guard let first = rest.first, first == ">" || first == " " || first == "/" else { continue }
            guard let end = rest.firstIndex(of: ">") else { break }
            let attributes = String(rest[..<end])
            rest = rest[rest.index(after: end)...]
            if attributes.hasSuffix("/") { out.append((attributes, "")); continue }
            guard let close = rest.range(of: "</" + name + ">") else { break }
            out.append((attributes, String(rest[..<close.lowerBound])))
            rest = rest[close.upperBound...]
        }
        return out
    }

    private static func paragraphs(_ xml: String, paragraph: String?, run: String) -> String {
        guard let paragraph else { return entities(matches(run, in: xml).map(\.body).joined()) }
        return matches(paragraph, in: xml).map { entities(matches(run, in: $0.body).map(\.body).joined()) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func entities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func plain(html: String) -> String {
        var text = html.replacing(/(?is)<(script|style|head)\b.*?<\/\1>/, with: " ")
        text = text.replacing(/(?i)<(br|\/p|\/div|\/li|\/tr|\/h[1-6])\b[^>]*>/, with: "\n")
        return entities(text.replacing(/<[^>]+>/, with: ""))
    }

    /// Toglie le righe vuote ripetute e i trattini di fine riga dei PDF ("deri-\nvata").
    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\u{0}", with: "")
            .replacing(/(\p{Ll})[-\u{AD}]\n(\p{Ll})/) { "\($0.1)\($0.2)" }
            .replacing(/\n\s*\n\s*\n+/, with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
#endif
