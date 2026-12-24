import Foundation

/// Legge il testo del tutor e dei materiali: Markdown con formule LaTeX, dentro le frasi e su riga propria.
/// Uguale su Mac e iPad. Accetta tutti i modi in cui i modelli scrivono le formule: $…$, $$…$$, \(…\), \[…\], ```latex.
nonisolated enum StudyParser {
    enum Piece: Equatable {
        case heading(Int, String)
        case bullet(Int, String)
        case numbered(Int, String, String)
        case quote(String)
        case code(String)
        /// Formule di cui disegnare il grafico, una per riga.
        case graph(String)
        case table([[String]])
        case paragraph(String)
        case math(String)
        /// Formula che sta ancora arrivando.
        case pendingMath
        case divider
        case gap
    }

    /// Una riga con le formule sostituite da un segnaposto, e le formule nell'ordine in cui compaiono.
    struct Line {
        var text: AttributedString
        var formulas: [String]
    }

    /// Segnaposto usato mentre si legge il Markdown: un carattere privato, così grassetto e corsivo attorno alle formule funzionano.
    static let placeholder: Character = "\u{E000}"

    // MARK: Pezzi

    /// `streaming`: il testo sta ancora arrivando, quindi le formule a metà non si mostrano.
    static func pieces(_ text: String, streaming: Bool = false) -> [Piece] {
        var out: [Piece] = []
        var math: [String]?
        var code: [String]?
        var isGraph = false
        var table: [[String]] = []
        func closeTable() {
            if !table.isEmpty { out.append(.table(table)); table = [] }
        }
        for raw in canonical(text, streaming: streaming).components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let lines = code {
                if line.hasPrefix("```") { let body = lines.joined(separator: "\n"); out.append(isGraph ? .graph(body) : .code(body)); code = nil } else { code = lines + [raw] }
                continue
            }
            if let lines = math {
                if line == "$$" { out.append(.math(lines.joined(separator: "\n"))); math = nil } else { math = lines + [raw] }
                continue
            }
            if line.hasPrefix("|"), line.count > 1 {
                let cells = tableCells(line)
                if !cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { table.append(cells) }
                continue
            }
            closeTable()
            let indent = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) } / 2
            if line.hasPrefix("```") {
                code = []
                isGraph = line.dropFirst(3).trimmingCharacters(in: .whitespaces).lowercased() == "grafico"
            } else if line == "$$" {
                math = []
            } else if line.isEmpty {
                if out.last != .gap, !out.isEmpty { out.append(.gap) }
            } else if let level = headingLevel(line) {
                out.append(.heading(level, line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)))
            } else if line == "---" || line == "***" || line == "___" {
                out.append(.divider)
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ") || line.hasPrefix("• ") {
                out.append(.bullet(indent, String(line.dropFirst(2))))
            } else if let range = line.range(of: #"^\d+[.)] "#, options: .regularExpression) {
                out.append(.numbered(indent, line[range].trimmingCharacters(in: .whitespaces), String(line[range.upperBound...])))
            } else if line.hasPrefix(">") {
                out.append(.quote(line.drop { $0 == ">" || $0 == " " }.description))
            } else {
                out.append(.paragraph(line))
            }
        }
        closeTable()
        if let lines = code { out.append(.code(lines.joined(separator: "\n"))) }
        if let lines = math { out.append(streaming ? .pendingMath : .math(lines.joined(separator: "\n"))) }
        while out.last == .gap { out.removeLast() }
        return out
    }

    private static func headingLevel(_ line: String) -> Int? {
        let level = line.prefix { $0 == "#" }.count
        return (1...6).contains(level) && line.dropFirst(level).first == " " ? level : nil
    }

    /// Celle di una riga di tabella: le barre dentro le formule (come |x|) non dividono la cella.
    static func tableCells(_ line: String) -> [String] {
        let chars = Array(line)
        var cells: [String] = []
        var cell = ""
        var i = chars.first == "|" ? 1 : 0
        while i < chars.count {
            if chars[i] == "\\", i + 1 < chars.count {
                cell += chars[i + 1] == "|" ? "|" : String(chars[i...(i + 1)])
                i += 2
            } else if chars[i] == "$", let end = inlineEnd(chars, i) {
                cell += String(chars[i...end])
                i = end + 1
            } else if chars[i] == "|" {
                cells.append(cell.trimmingCharacters(in: .whitespaces))
                cell = ""
                i += 1
            } else {
                cell.append(chars[i])
                i += 1
            }
        }
        if !cell.trimmingCharacters(in: .whitespaces).isEmpty { cells.append(cell.trimmingCharacters(in: .whitespaces)) }
        return cells
    }

    /// Cella pronta per una tabella Markdown: le barre nelle formule diventano \vert, perché \| in LaTeX è un altro simbolo.
    static func escapedCell(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        var i = 0
        while i < chars.count {
            if chars[i] == "$", let end = inlineEnd(chars, i) {
                out += String(chars[i...end]).replacingOccurrences(of: #"(?<!\\)\|"#, with: #"\\vert "#, options: .regularExpression)
                i = end + 1
            } else {
                out += chars[i] == "|" ? "\\|" : String(chars[i])
                i += 1
            }
        }
        return out
    }

    // MARK: Formule nelle righe

    static func line(_ s: String) -> Line {
        let chars = Array(s.replacingOccurrences(of: String(placeholder), with: ""))
        var plain = ""
        var formulas: [String] = []
        var i = 0
        while i < chars.count {
            if chars[i] == "`", let end = chars[(i + 1)...].firstIndex(of: "`") {
                plain += String(chars[i...end])
                i = end + 1
            } else if chars[i] == "\\", i + 1 < chars.count {
                plain += String(chars[i...(i + 1)])
                i += 2
            } else if chars[i] == "$", let end = inlineEnd(chars, i) {
                formulas.append(String(chars[(i + 1)..<end]).trimmingCharacters(in: .whitespaces))
                plain.append(placeholder)
                i = end + 1
            } else {
                plain.append(chars[i])
                i += 1
            }
        }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return Line(text: (try? AttributedString(markdown: plain, options: options)) ?? AttributedString(plain), formulas: formulas)
    }

    /// Testo e stili per un blocco delle pagine: le formule diventano equazioni in linea vere.
    static func blockContent(_ s: String) -> (text: String, runs: [InlineRun]) {
        let line = line(s)
        var text = ""
        var runs: [InlineRun] = []
        var next = 0
        for run in line.text.runs {
            var format = InlineFormat()
            if let intent = run.inlinePresentationIntent {
                format.bold = intent.contains(.stronglyEmphasized)
                format.italic = intent.contains(.emphasized)
                format.code = intent.contains(.code)
                format.strike = intent.contains(.strikethrough)
            }
            format.link = run.link?.absoluteString
            for part in split(String(line.text[run.range].characters)) {
                let start = (text as NSString).length
                if part == String(placeholder), next < line.formulas.count {
                    var equation = InlineFormat()
                    equation.equation = line.formulas[next]
                    next += 1
                    text += "\u{FFFC}"
                    runs.append(InlineRun(location: start, length: 1, format: equation))
                } else {
                    text += part
                    if !format.isPlain { runs.append(InlineRun(location: start, length: (part as NSString).length, format: format)) }
                }
            }
        }
        return (text, runs)
    }

    /// Divide il testo tenendo ogni segnaposto da solo.
    static func split(_ s: String) -> [String] {
        var out: [String] = []
        var current = ""
        for c in s {
            if c == placeholder {
                if !current.isEmpty { out.append(current); current = "" }
                out.append(String(c))
            } else {
                current.append(c)
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    /// Posizione del $ che chiude la formula aperta in `start`, o nil se quel $ non è una formula (per esempio un prezzo).
    private static func inlineEnd(_ chars: [Character], _ start: Int) -> Int? {
        var i = start + 1
        while i < chars.count, chars[i] != "\n" {
            if chars[i] == "\\" { i += 2; continue }
            if chars[i] == "$" {
                let body = chars[(start + 1)..<i]
                guard let first = body.first, let last = body.last else { return nil }
                if first.isWhitespace || last.isWhitespace {
                    // "$ x^2 $" è una formula; "5 $ e 10 $" no.
                    return body.contains { "\\^_=".contains($0) } ? i : nil
                }
                return i + 1 < chars.count && chars[i + 1].isNumber ? nil : i
            }
            i += 1
        }
        return nil
    }

    // MARK: Forma unica

    /// Porta tutte le formule a due sole forme: $…$ dentro le frasi e blocchi con $$ su righe a sé.
    static func canonical(_ text: String, streaming: Bool = false) -> String {
        let chars = Array(text.replacingOccurrences(of: "\r\n", with: "\n"))
        var out = ""
        var i = 0

        func lineStart() -> Bool {
            for c in out.reversed() {
                if c == "\n" { return true }
                if c != " " && c != "\t" { return false }
            }
            return true
        }
        func inTable() -> Bool {
            let line = out[(out.lastIndex(of: "\n").map { out.index(after: $0) } ?? out.startIndex)...]
            return line.drop { $0 == " " }.first == "|"
        }
        func find(_ mark: [Character], from: Int) -> Int? {
            var j = from
            while j + mark.count <= chars.count {
                if Array(chars[j..<(j + mark.count)]) == mark { return j }
                j += chars[j] == "\\" ? 2 : 1
            }
            return nil
        }
        func block(_ tex: String) {
            let tex = tex.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tex.isEmpty else { return }
            while out.last == " " { out.removeLast() }
            if !out.isEmpty, out.last != "\n" { out += "\n" }
            out += "$$\n" + tex + "\n$$\n"
        }
        /// Dopo una formula su riga propria: via spazi, a capo e la punteggiatura rimasta sola.
        func skipTail(_ from: Int) -> Int {
            var j = from
            while j < chars.count, chars[j] == " " { j += 1 }
            if j < chars.count, ".,;".contains(chars[j]), j + 1 == chars.count || chars[j + 1] == "\n" { j += 1 }
            if j < chars.count, chars[j] == "\n" { j += 1 }
            return j
        }

        while i < chars.count {
            let c = chars[i]
            let next = i + 1 < chars.count ? chars[i + 1] : nil
            if c == "`" {
                if next == "`", i + 2 < chars.count, chars[i + 2] == "`", lineStart() {
                    let headEnd = chars[i...].firstIndex(of: "\n") ?? chars.count
                    let language = String(chars[(i + 3)..<headEnd]).trimmingCharacters(in: .whitespaces).lowercased()
                    let bodyStart = min(headEnd + 1, chars.count)
                    let close = find(["`", "`", "`"], from: bodyStart)
                    let body = String(chars[bodyStart..<(close ?? chars.count)])
                    var after = close.map { $0 + 3 } ?? chars.count
                    if ["latex", "tex", "math", "katex"].contains(language), !body.contains("\\documentclass"), !body.contains("\\begin{document}") {
                        if close == nil, streaming { return out + "\n$$\n" }
                        if after < chars.count, chars[after] == "\n" { after += 1 }
                        block(body.replacingOccurrences(of: "$$", with: ""))
                    } else {
                        out += String(chars[i..<after])
                    }
                    i = after
                } else if let end = chars[(i + 1)...].firstIndex(where: { $0 == "`" || $0 == "\n" }), chars[end] == "`" {
                    out += String(chars[i...end])
                    i = end + 1
                } else {
                    out.append(c)
                    i += 1
                }
            } else if (c == "$" && next == "$") || (c == "\\" && next == "[") {
                let end = find(c == "$" ? ["$", "$"] : ["\\", "]"], from: i + 2)
                if end == nil, streaming { return out + "\n$$\n" }
                let tex = String(chars[(i + 2)..<(end ?? chars.count)])
                let after = end.map { $0 + 2 } ?? chars.count
                if inTable(), !tex.contains("\n") {
                    out += "$" + tex.trimmingCharacters(in: .whitespaces) + "$"
                    i = after
                } else {
                    block(tex)
                    i = skipTail(after)
                }
            } else if c == "\\", next == "(" {
                if let end = find(["\\", ")"], from: i + 2) {
                    let tex = String(chars[(i + 2)..<end]).replacingOccurrences(of: "\n", with: " ")
                    out += "$" + tex.trimmingCharacters(in: .whitespaces) + "$"
                    i = end + 2
                } else if streaming {
                    return out
                } else {
                    out += "("
                    i += 2
                }
            } else if c == "\\", let next {
                out.append(c)
                out.append(next)
                i += 2
            } else if c == "$" {
                if let end = inlineEnd(chars, i) {
                    out += String(chars[i...end])
                    i = end + 1
                } else if streaming, !chars[i...].contains("\n"), next.map({ !$0.isWhitespace }) ?? true {
                    return out
                } else {
                    out.append(c)
                    i += 1
                }
            } else {
                out.append(c)
                i += 1
            }
        }
        return wrapBareFormulas(out)
    }

    /// Righe che sono solo LaTeX senza i simboli $ attorno: diventano formule lo stesso.
    private static func wrapBareFormulas(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        var inside = false
        return text.components(separatedBy: "\n").map { raw -> String in
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line == "$$" || line.hasPrefix("```") { inside.toggle(); return raw }
            guard !inside, !line.contains("$"), !line.contains("`"), !line.hasPrefix("|"),
                  line.range(of: #"\\(d?frac|int|sum|prod|lim|sqrt|partial|nabla|cdot|infty|vec|begin|left)(?![A-Za-z])"#, options: .regularExpression) != nil else { return raw }
            let words = line.replacingOccurrences(of: #"\\(text|mathrm|operatorname|begin|end)\{[^}]*\}"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"\\[A-Za-z]+"#, with: "", options: .regularExpression)
            return words.range(of: #"\p{L}{3,}"#, options: .regularExpression) == nil ? "$$\n\(line)\n$$" : raw
        }.joined(separator: "\n")
    }
}

extension String {
    /// Il testo senza emoji: nell'app si usano solo icone.
    var withoutEmoji: String {
        var out = ""
        for character in self {
            let scalars = character.unicodeScalars
            let isEmoji = scalars.contains { $0.properties.isEmojiPresentation }
                || (scalars.count > 1 && scalars.contains { $0.properties.isEmoji && $0.value > 0x238C })
                || scalars.contains { $0.value == 0xFE0F }
            if !isEmoji { out.append(character) }
        }
        guard out.count != count else { return self }
        // Spazio rimasto prima della fine della riga o della punteggiatura.
        return out.replacingOccurrences(of: " +(?=\\n|$|[.,!?])", with: "", options: .regularExpression)
    }
}

extension Block {
    /// Il testo del blocco con le formule in linea scritte come $…$ e le menzioni con il titolo della pagina.
    func plainWithFormulas(pageTitle: (UUID) -> String?) -> String {
        guard text.contains("\u{FFFC}") else { return text }
        let result = NSMutableString(string: text)
        for run in runs.reversed() where run.format.isAtomic && run.end <= result.length {
            var replacement = ""
            if let tex = run.format.equation {
                replacement = "$" + Typst.tex(tex.trimmingCharacters(in: .whitespacesAndNewlines)) + "$"
            } else if let raw = run.format.mention, raw.hasPrefix("page:"), let id = UUID(uuidString: String(raw.dropFirst(5))) {
                replacement = pageTitle(id) ?? ""
            }
            result.replaceCharacters(in: NSRange(location: run.location, length: run.length), with: replacement)
        }
        return (result as String).replacingOccurrences(of: "\u{FFFC}", with: "")
    }

    /// Riempie il blocco con una riga scritta dal tutor: grassetto, link e formule in linea diventano veri.
    func setStudyLine(_ line: String) {
        let content = StudyParser.blockContent(line)
        text = content.text
        runs = content.runs
    }
}
