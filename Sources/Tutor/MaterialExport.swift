#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Esporta un materiale di studio in PDF: titolo, contenuto impaginato in A4, pronto da stampare.
@MainActor
enum MaterialExport {
    /// Chiede dove salvare e scrive il PDF. Restituisce il file salvato.
    @discardableResult
    static func exportPDF(_ item: StudyItem) async -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = safeName(item.title.isEmpty ? (item.materialKind?.title ?? "Materiale") : item.title) + ".pdf"
        panel.prompt = "Esporta"
        panel.message = "Esporta «\(item.title)» in PDF"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return await write(item, to: url) ? url : nil
    }

    /// Impagina il materiale e scrive il PDF.
    static func write(_ item: StudyItem, to url: URL) async -> Bool {
        // Le formule vengono disegnate con KaTeX, come nell'app, prima di impaginare.
        let formulas = await renderFormulas(in: markdown(for: item))
        var inlinePictures: [String: MathPicture] = [:]
        for tex in inlineFormulas(in: markdown(for: item)) {
            inlinePictures[tex] = await MathPicture.render(tex, display: false, size: 10.5, dark: false)
        }

        let printInfo = NSPrintInfo()
        printInfo.paperSize = NSSize(width: 595.28, height: 841.89) // A4
        for edge in [\NSPrintInfo.topMargin, \.bottomMargin] { printInfo[keyPath: edge] = 56 }
        printInfo.leftMargin = 60
        printInfo.rightMargin = 60
        printInfo.horizontalPagination = .fit
        printInfo.verticalPagination = .automatic
        printInfo.isHorizontallyCentered = false
        printInfo.isVerticallyCentered = false
        printInfo.jobDisposition = .save
        printInfo.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url

        let width = printInfo.paperSize.width - printInfo.leftMargin - printInfo.rightMargin
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 10))
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.backgroundColor = .white
        textView.drawsBackground = true
        textView.textStorage?.setAttributedString(document(for: item, formulas: formulas, inlinePictures: inlinePictures))
        textView.sizeToFit()

        let operation = NSPrintOperation(view: textView, printInfo: printInfo)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        return operation.run()
    }

    // MARK: Formule

    /// Il testo riga per riga, con le formule su riga propria già separate.
    static func splitLines(_ text: String) -> [(line: String, math: String?)] {
        var out: [(String, String?)] = []
        var math: [String]?
        for raw in StudyParser.canonical(text).components(separatedBy: "\n") {
            let isMark = raw.trimmingCharacters(in: .whitespaces) == "$$"
            if let lines = math {
                if isMark { out.append(("", lines.joined(separator: "\n"))); math = nil } else { math = lines + [raw] }
            } else if isMark {
                math = []
            } else {
                out.append((raw, nil))
            }
        }
        if let math { out.append(("", math.joined(separator: "\n"))) }
        return out
    }

    /// Formule dentro le frasi, disegnate alla dimensione del testo.
    private static func inlineFormulas(in text: String) -> Set<String> {
        Set(splitLines(text).flatMap { StudyParser.line($0.line).formulas })
    }

    private static func mathKey(_ tex: String) -> MathRenderer.Key {
        MathRenderer.Key(tex: tex.trimmingCharacters(in: .whitespaces), display: true, fontSize: 13,
                         colorHex: MathRenderer.hex(.black, appearance: NSAppearance(named: .aqua)))
    }

    private static func renderFormulas(in text: String) async -> [String: NSImage] {
        var images: [String: NSImage] = [:]
        for tex in Set(splitLines(text).compactMap(\.math)) {
            let result: MathRenderer.Result? = await withCheckedContinuation { continuation in
                MathRenderer.shared.render(mathKey(tex)) { continuation.resume(returning: $0) }
            }
            if let result, result.error == nil { images[tex] = result.image }
        }
        return images
    }

    private static func safeName(_ name: String) -> String {
        name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
    }

    // MARK: Testo

    /// Il materiale come Markdown, qualunque sia il tipo.
    static func markdown(for item: StudyItem) -> String {
        switch item.materialKind {
        case .flashcards:
            let cards = item.decode([Flashcard].self) ?? []
            return cards.enumerated().map { i, card in
                "## \(i + 1). \(card.front)\n\n\(card.back)"
            }.joined(separator: "\n\n")
        case .quiz:
            let questions = item.decode(QuizSet.self)?.questions ?? []
            let body = questions.enumerated().map { i, q in
                let options = q.options.enumerated().map { j, o in "- \(Character(UnicodeScalar(65 + j)!)). \(o)" }.joined(separator: "\n")
                return "## Domanda \(i + 1)\n\n\(q.question)\n\n\(options)"
            }.joined(separator: "\n\n")
            let answers = questions.enumerated().map { i, q in
                let letter = q.options.indices.contains(q.answer) ? String(Character(UnicodeScalar(65 + q.answer)!)) : "?"
                return "- **\(i + 1). \(letter)**: \(q.explanation)"
            }.joined(separator: "\n")
            return body + "\n\n# Soluzioni\n\n" + answers
        case .exercises:
            let list = item.decode([Exercise].self) ?? []
            let body = list.enumerated().map { i, e in "## Esercizio \(i + 1)\n\n\(e.text)" }.joined(separator: "\n\n")
            let solutions = list.enumerated().map { i, e in "## Esercizio \(i + 1)\n\n\(e.solution)" }.joined(separator: "\n\n")
            return body + "\n\n# Soluzioni\n\n" + solutions
        case .simulation:
            let sim = item.decode(ExamSimulation.self)
            return "Tempo: \(sim?.minutes ?? 0) minuti\n\n\(sim?.exam ?? "")\n\n# Soluzioni\n\n\(sim?.solutions ?? "")"
        default:
            return item.text
        }
    }

    /// Markdown → testo impaginato: titoli, elenchi, citazioni, grassetto e corsivo.
    static func document(for item: StudyItem, formulas: [String: NSImage] = [:], inlinePictures: [String: MathPicture] = [:]) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let ink = NSColor.black
        let soft = NSColor(white: 0.35, alpha: 1)

        func paragraph(spacingBefore: CGFloat = 0, after: CGFloat = 6, indent: CGFloat = 0, head: CGFloat? = nil) -> NSParagraphStyle {
            let style = NSMutableParagraphStyle()
            style.paragraphSpacingBefore = spacingBefore
            style.paragraphSpacing = after
            style.lineHeightMultiple = 1.15
            style.firstLineHeadIndent = head ?? indent
            style.headIndent = indent
            return style
        }

        func inline(_ text: String, font: NSFont, color: NSColor, style: NSParagraphStyle) -> NSAttributedString {
            let line = StudyParser.line(text)
            let parsed = line.text
            var nextFormula = 0
            let out = NSMutableAttributedString()
            for run in parsed.runs {
                var runFont = font
                if let intent = run.inlinePresentationIntent {
                    var traits: NSFontDescriptor.SymbolicTraits = []
                    if intent.contains(.stronglyEmphasized) { traits.insert(.bold) }
                    if intent.contains(.emphasized) { traits.insert(.italic) }
                    if intent.contains(.code) {
                        runFont = NSFont.monospacedSystemFont(ofSize: font.pointSize * 0.92, weight: .regular)
                    } else if !traits.isEmpty {
                        let descriptor = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(traits))
                        runFont = NSFont(descriptor: descriptor, size: font.pointSize) ?? font
                    }
                }
                let attributes: [NSAttributedString.Key: Any] = [.font: runFont, .foregroundColor: color, .paragraphStyle: style]
                for part in StudyParser.split(String(parsed[run.range].characters)) {
                    guard part == String(StudyParser.placeholder), nextFormula < line.formulas.count else {
                        out.append(NSAttributedString(string: part, attributes: attributes))
                        continue
                    }
                    let tex = line.formulas[nextFormula]
                    nextFormula += 1
                    guard let picture = inlinePictures[tex] else {
                        out.append(NSAttributedString(string: tex, attributes: attributes))
                        continue
                    }
                    // Nei titoli la formula cresce con il testo.
                    let factor = min(font.pointSize / 11.5, 470 / max(picture.size.width, 1))
                    let attachment = NSTextAttachment()
                    attachment.image = picture.native
                    attachment.bounds = CGRect(x: 0, y: (picture.baseline - picture.size.height) * factor,
                                               width: picture.size.width * factor, height: picture.size.height * factor)
                    let piece = NSMutableAttributedString(attachment: attachment)
                    piece.addAttributes(attributes, range: NSRange(location: 0, length: piece.length))
                    out.append(piece)
                }
            }
            out.append(NSAttributedString(string: "\n", attributes: [.font: font, .paragraphStyle: style]))
            return out
        }

        let base = NSFont.systemFont(ofSize: 11.5)
        result.append(inline(item.title, font: .systemFont(ofSize: 22, weight: .bold), color: ink, style: paragraph(after: 2)))
        let subtitle = [item.materialKind?.title, item.updatedAt.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: "it_IT")))]
            .compactMap { $0 }.joined(separator: " · ")
        result.append(inline(subtitle, font: .systemFont(ofSize: 10.5), color: soft, style: paragraph(after: 16)))

        var inCode = false
        for (raw, math) in splitLines(markdown(for: item)) {
            if let math {
                let centered = NSMutableParagraphStyle()
                centered.alignment = .center
                centered.paragraphSpacing = 8
                centered.paragraphSpacingBefore = 4
                if let image = formulas[math] {
                    // Le formule troppo larghe si riducono alla larghezza della pagina.
                    let maxWidth: CGFloat = 470
                    let scale = min(1, maxWidth / max(image.size.width, 1))
                    let attachment = NSTextAttachment()
                    attachment.image = image
                    attachment.bounds = CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
                    let piece = NSMutableAttributedString(attachment: attachment)
                    piece.append(NSAttributedString(string: "\n"))
                    piece.addAttribute(.paragraphStyle, value: centered, range: NSRange(location: 0, length: piece.length))
                    result.append(piece)
                } else {
                    result.append(inline("`\(math)`", font: base, color: ink, style: centered))
                }
                continue
            }
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") { inCode.toggle(); continue }
            if inCode {
                result.append(inline("`\(raw)`", font: base, color: ink, style: paragraph(after: 0, indent: 12)))
                continue
            }
            if line.isEmpty { continue }
            if line == "---" || line == "***" {
                result.append(inline(" ", font: base, color: ink, style: paragraph(after: 8)))
            } else if let level = line.prefix(while: { $0 == "#" }).count as Int?, level > 0, level <= 6, line.dropFirst(level).first == " " {
                let sizes: [CGFloat] = [18, 15, 13, 12, 12, 12]
                result.append(inline(String(line.dropFirst(level + 1)), font: .systemFont(ofSize: sizes[level - 1], weight: .bold), color: ink,
                                     style: paragraph(spacingBefore: level == 1 ? 14 : 10, after: 6)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                let depth = CGFloat((raw.count - raw.drop(while: { $0 == " " }).count) / 2)
                result.append(inline("•\t" + line.dropFirst(2), font: base, color: ink,
                                     style: paragraph(after: 3, indent: 16 + depth * 14, head: depth * 14)))
            } else if let dot = line.firstIndex(of: "."), line[..<dot].allSatisfy(\.isNumber), !line[..<dot].isEmpty, line[line.index(after: dot)...].hasPrefix(" ") {
                result.append(inline(String(line[..<dot]) + ".\t" + line[line.index(dot, offsetBy: 2)...], font: base, color: ink,
                                     style: paragraph(after: 3, indent: 18, head: 0)))
            } else if line.hasPrefix(">") {
                let quote = line.drop(while: { $0 == ">" || $0 == " " })
                let italic = NSFont(descriptor: base.fontDescriptor.withSymbolicTraits(.italic), size: base.pointSize) ?? base
                result.append(inline(String(quote), font: italic, color: soft, style: paragraph(after: 6, indent: 14)))
            } else {
                result.append(inline(line, font: base, color: ink, style: paragraph(after: 7)))
            }
        }
        return result
    }
}
#endif
