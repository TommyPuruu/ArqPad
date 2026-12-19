import Foundation

struct FormulaError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

/// Interprete delle formule in stile Notion: `prop("Prezzo") * 2`, `if(prop("Fatto"), "✅", "❌")`,
/// `dateBetween(prop("Scadenza"), now(), "days")`, `prop("Nome").upper()`, operatori `and or not ? :`.
struct FormulaEngine {
    let resolver: DatabaseResolver
    let row: Page
    var depth = 0

    func evaluate(_ source: String) -> Result<CellValue, FormulaError> {
        do {
            var parser = try Parser(tokens: Lexer.tokens(source), engine: self)
            let value = try parser.parseExpression()
            if !parser.atEnd { throw FormulaError("Simbolo inatteso: \(parser.peekDescription)") }
            return .success(value)
        } catch let error as FormulaError {
            return .failure(error)
        } catch {
            return .failure(FormulaError("\(error)"))
        }
    }

    // MARK: Lexer

    enum Token: Equatable {
        case number(Double), string(String), ident(String), op(String), lparen, rparen, comma, dot, question, colon, lbracket, rbracket
    }

    enum Lexer {
        static func tokens(_ s: String) throws -> [Token] {
            var out: [Token] = []
            let chars = Array(s)
            var i = 0
            while i < chars.count {
                let c = chars[i]
                if c.isWhitespace { i += 1; continue }
                if c.isNumber || (c == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                    var j = i
                    while j < chars.count, chars[j].isNumber || chars[j] == "." { j += 1 }
                    out.append(.number(Double(String(chars[i..<j])) ?? 0)); i = j; continue
                }
                if c == "\"" || c == "“" || c == "”" || c == "'" {
                    var j = i + 1, text = ""
                    while j < chars.count, !(chars[j] == "\"" || chars[j] == "”" || chars[j] == "“" || (c == "'" && chars[j] == "'")) {
                        if chars[j] == "\\", j + 1 < chars.count {
                            j += 1
                            text.append(chars[j] == "n" ? "\n" : chars[j])
                        } else { text.append(chars[j]) }
                        j += 1
                    }
                    guard j < chars.count else { throw FormulaError("Manca la virgoletta di chiusura") }
                    out.append(.string(text)); i = j + 1; continue
                }
                if c.isLetter || c == "_" {
                    var j = i
                    while j < chars.count, chars[j].isLetter || chars[j].isNumber || chars[j] == "_" { j += 1 }
                    out.append(.ident(String(chars[i..<j]))); i = j; continue
                }
                let two = i + 1 < chars.count ? String(chars[i...i + 1]) : ""
                if ["==", "!=", ">=", "<=", "&&", "||"].contains(two) { out.append(.op(two)); i += 2; continue }
                switch c {
                case "(": out.append(.lparen)
                case ")": out.append(.rparen)
                case "[": out.append(.lbracket)
                case "]": out.append(.rbracket)
                case ",": out.append(.comma)
                case ".": out.append(.dot)
                case "?": out.append(.question)
                case ":": out.append(.colon)
                case "+", "-", "*", "/", "%", "^", ">", "<", "!": out.append(.op(String(c)))
                case "≥": out.append(.op(">="))
                case "≤": out.append(.op("<="))
                case "≠": out.append(.op("!="))
                default: throw FormulaError("Carattere non valido: \(c)")
                }
                i += 1
            }
            return out
        }
    }

    // MARK: Parser che valuta direttamente

    struct Parser {
        let tokens: [Token]
        let engine: FormulaEngine
        var pos = 0

        init(tokens: [Token], engine: FormulaEngine) throws {
            self.tokens = tokens
            self.engine = engine
            if tokens.isEmpty { throw FormulaError("Formula vuota") }
        }

        var atEnd: Bool { pos >= tokens.count }
        var peek: Token? { atEnd ? nil : tokens[pos] }
        var peekDescription: String { peek.map { "\($0)" } ?? "fine" }

        mutating func next() -> Token? { defer { pos += 1 }; return peek }

        mutating func expect(_ t: Token) throws {
            guard peek == t else { throw FormulaError("Atteso \(t == .rparen ? ")" : t == .comma ? "," : "\(t)")") }
            pos += 1
        }

        mutating func parseExpression() throws -> CellValue { try parseTernary() }

        mutating func parseTernary() throws -> CellValue {
            let cond = try parseOr()
            if peek == .question {
                pos += 1
                let a = try parseTernary()
                try expect(.colon)
                let b = try parseTernary()
                return truthy(cond) ? a : b
            }
            return cond
        }

        mutating func parseOr() throws -> CellValue {
            var left = try parseAnd()
            while peek == .op("||") || peek == .ident("or") {
                pos += 1
                let right = try parseAnd()
                left = .bool(truthy(left) || truthy(right))
            }
            return left
        }

        mutating func parseAnd() throws -> CellValue {
            var left = try parseNot()
            while peek == .op("&&") || peek == .ident("and") {
                pos += 1
                let right = try parseNot()
                left = .bool(truthy(left) && truthy(right))
            }
            return left
        }

        mutating func parseNot() throws -> CellValue {
            if peek == .op("!") || peek == .ident("not") {
                // `not(...)` come funzione è gestita come prefisso: stesso risultato.
                pos += 1
                return .bool(!truthy(try parseNot()))
            }
            return try parseComparison()
        }

        mutating func parseComparison() throws -> CellValue {
            let left = try parseAdditive()
            if case .op(let o)? = peek, ["==", "!=", ">", "<", ">=", "<="].contains(o) {
                pos += 1
                let right = try parseAdditive()
                return .bool(compare(left, right, o))
            }
            return left
        }

        mutating func parseAdditive() throws -> CellValue {
            var left = try parseMultiplicative()
            while case .op(let o)? = peek, o == "+" || o == "-" {
                pos += 1
                let right = try parseMultiplicative()
                if o == "+" {
                    if case .text = left { left = .text(text(left) + text(right)) }
                    else if case .text = right { left = .text(text(left) + text(right)) }
                    else { left = .number(try num(left) + num(right)) }
                } else {
                    left = .number(try num(left) - num(right))
                }
            }
            return left
        }

        mutating func parseMultiplicative() throws -> CellValue {
            var left = try parsePower()
            while case .op(let o)? = peek, ["*", "/", "%"].contains(o) {
                pos += 1
                let right = try parsePower()
                let a = try num(left), b = try num(right)
                switch o {
                case "*": left = .number(a * b)
                case "/": left = b == 0 ? .empty : .number(a / b)
                default: left = b == 0 ? .empty : .number(a.truncatingRemainder(dividingBy: b))
                }
            }
            return left
        }

        mutating func parsePower() throws -> CellValue {
            let base = try parseUnary()
            if peek == .op("^") {
                pos += 1
                let exp = try parsePower()
                return .number(pow(try num(base), try num(exp)))
            }
            return base
        }

        mutating func parseUnary() throws -> CellValue {
            if peek == .op("-") { pos += 1; return .number(-(try num(try parseUnary()))) }
            if peek == .op("+") { pos += 1; return try parseUnary() }
            return try parsePostfix()
        }

        mutating func parsePostfix() throws -> CellValue {
            var value = try parsePrimary()
            // Metodi con il punto: prop("Nome").length()
            while peek == .dot {
                pos += 1
                guard case .ident(let name)? = next() else { throw FormulaError("Atteso il nome di una funzione dopo il punto") }
                var args = [value]
                if peek == .lparen { args += try parseArgs() }
                value = try call(name, args)
            }
            return value
        }

        mutating func parseArgs() throws -> [CellValue] {
            try expect(.lparen)
            var args: [CellValue] = []
            if peek == .rparen { pos += 1; return args }
            while true {
                args.append(try parseExpression())
                if peek == .comma { pos += 1; continue }
                try expect(.rparen)
                return args
            }
        }

        mutating func parsePrimary() throws -> CellValue {
            guard let token = next() else { throw FormulaError("La formula finisce troppo presto") }
            switch token {
            case .number(let n): return .number(n)
            case .string(let s): return .text(s)
            case .lparen:
                let v = try parseExpression()
                try expect(.rparen)
                return v
            case .lbracket:
                var items: [CellValue] = []
                if peek == .rbracket { pos += 1; return .list(items) }
                while true {
                    items.append(try parseExpression())
                    if peek == .comma { pos += 1; continue }
                    try expect(.rbracket)
                    return .list(items)
                }
            case .ident(let name):
                switch name {
                case "true": return .bool(true)
                case "false": return .bool(false)
                case "pi": return .number(.pi)
                case "e" where peek != .lparen: return .number(M_E)
                default: break
                }
                guard peek == .lparen else { throw FormulaError("Nome sconosciuto: \(name)") }
                // `if` valuta solo il ramo scelto per evitare errori inutili.
                if name == "if" {
                    try expect(.lparen)
                    let cond = try parseExpression()
                    try expect(.comma)
                    let a = try parseExpression()
                    try expect(.comma)
                    let b = try parseExpression()
                    try expect(.rparen)
                    return truthy(cond) ? a : b
                }
                return try call(name, try parseArgs())
            default:
                throw FormulaError("Simbolo inatteso: \(token)")
            }
        }

        // MARK: Funzioni

        func call(_ name: String, _ a: [CellValue]) throws -> CellValue {
            func arg(_ i: Int) throws -> CellValue {
                guard i < a.count else { throw FormulaError("\(name)() vuole più argomenti") }
                return a[i]
            }
            let cal = Calendar.current
            switch name {
            case "prop":
                let propName = text(try arg(0))
                guard let property = engine.resolver.schema.properties.first(where: { $0.name == propName }) else {
                    throw FormulaError("Proprietà non trovata: \(propName)")
                }
                return engine.resolver.value(engine.row, property, depth: engine.depth)
            case "ifs":
                var i = 0
                while i + 1 < a.count { if truthy(a[i]) { return a[i + 1] }; i += 2 }
                return a.count % 2 == 1 ? a.last! : .empty
            case "and": return .bool(a.allSatisfy(truthy))
            case "or": return .bool(a.contains(where: truthy))
            case "not": return .bool(!truthy(try arg(0)))
            case "empty", "isEmpty": return .bool(a.first?.isEmpty ?? true)
            case "length":
                if case .list(let l) = try arg(0) { return .number(Double(l.count)) }
                return .number(Double(text(try arg(0)).count))
            case "concat":
                if a.allSatisfy({ if case .list = $0 { true } else { false } }) {
                    return .list(a.flatMap { v -> [CellValue] in if case .list(let l) = v { return l } else { return [] } })
                }
                return .text(a.map(text).joined())
            case "join":
                if case .list(let l) = try arg(0) { return .text(l.map(text).joined(separator: a.count > 1 ? text(a[1]) : "")) }
                return .text(a.dropFirst().map(text).joined(separator: text(a[0])))
            case "upper": return .text(text(try arg(0)).uppercased())
            case "lower": return .text(text(try arg(0)).lowercased())
            case "trim": return .text(text(try arg(0)).trimmingCharacters(in: .whitespaces))
            case "contains", "includes":
                if case .list(let l) = try arg(0) { return .bool(l.contains { text($0) == text(a[1]) }) }
                return .bool(text(try arg(0)).localizedCaseInsensitiveContains(text(try arg(1))))
            case "test": return .bool(text(try arg(0)).range(of: text(try arg(1)), options: .regularExpression) != nil)
            case "replace", "replaceAll":
                let s = text(try arg(0)), pattern = text(try arg(1)), with = a.count > 2 ? text(a[2]) : ""
                guard let regex = try? NSRegularExpression(pattern: pattern) else { return .text(s) }
                let range = name == "replace" ? (regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))?.range ?? NSRange(location: NSNotFound, length: 0)) : NSRange(s.startIndex..., in: s)
                guard range.location != NSNotFound else { return .text(s) }
                return .text(regex.stringByReplacingMatches(in: s, range: range, withTemplate: with))
            case "slice", "substring":
                if case .list(let l) = try arg(0) {
                    let start = max(0, Int(try num(try arg(1)))), end = a.count > 2 ? min(l.count, Int(try num(a[2]))) : l.count
                    return .list(start < end ? Array(l[start..<end]) : [])
                }
                let s = Array(text(try arg(0)))
                let start = max(0, min(s.count, Int(try num(try arg(1)))))
                let end = a.count > 2 ? max(start, min(s.count, Int(try num(a[2])))) : s.count
                return .text(String(s[start..<end]))
            case "repeat": return .text(String(repeating: text(try arg(0)), count: max(0, Int(try num(try arg(1))))))
            case "format", "toString": return .text(text(try arg(0)))
            case "toNumber":
                if case .date(let d, _, _) = try arg(0) { return .number(d.timeIntervalSince1970 * 1000) }
                return try arg(0).number.map(CellValue.number) ?? .empty
            case "round":
                let places = a.count > 1 ? try num(a[1]) : 0
                let m = pow(10, places)
                return .number((try num(try arg(0)) * m).rounded() / m)
            case "ceil": return .number(ceil(try num(try arg(0))))
            case "floor": return .number(floor(try num(try arg(0))))
            case "abs": return .number(abs(try num(try arg(0))))
            case "sqrt": return .number(sqrt(try num(try arg(0))))
            case "cbrt": return .number(cbrt(try num(try arg(0))))
            case "pow": return .number(pow(try num(try arg(0)), try num(try arg(1))))
            case "exp": return .number(exp(try num(try arg(0))))
            case "ln": return .number(log(try num(try arg(0))))
            case "log10": return .number(log10(try num(try arg(0))))
            case "log2": return .number(log2(try num(try arg(0))))
            case "sign": return .number((try num(try arg(0))).sign == .minus ? -1 : 1)
            case "min", "max", "sum", "mean", "average", "median":
                var nums: [Double] = []
                for v in a {
                    if case .list(let l) = v { nums += l.compactMap(\.number) } else { nums.append(try num(v)) }
                }
                guard !nums.isEmpty else { return .empty }
                switch name {
                case "min": return .number(nums.min()!)
                case "max": return .number(nums.max()!)
                case "sum": return .number(nums.reduce(0, +))
                case "median":
                    let s = nums.sorted()
                    return .number(s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2)
                default: return .number(nums.reduce(0, +) / Double(nums.count))
                }
            case "now": return .date(Date(), end: nil, time: true)
            case "today": return .date(cal.startOfDay(for: Date()), end: nil, time: false)
            case "fromTimestamp": return .date(Date(timeIntervalSince1970: try num(try arg(0)) / 1000), end: nil, time: true)
            case "timestamp": return .number((try date(try arg(0))).timeIntervalSince1970 * 1000)
            case "parseDate":
                guard let d = DatabaseResolver.parseFilterDate(text(try arg(0))) else { throw FormulaError("Data non valida") }
                return .date(d, end: nil, time: false)
            case "start", "dateStart": return .date(try date(try arg(0)), end: nil, time: false)
            case "end", "dateEnd":
                if case .date(let d, let e, let t) = try arg(0) { return .date(e ?? d, end: nil, time: t) }
                throw FormulaError("end() vuole una data")
            case "dateRange": return .date(try date(try arg(0)), end: try date(try arg(1)), time: false)
            case "dateAdd", "dateSubtract":
                let d = try date(try arg(0))
                let amount = Int(try num(try arg(1))) * (name == "dateSubtract" ? -1 : 1)
                guard let unit = Self.unit(text(try arg(2))) else { throw FormulaError("Unità non valida") }
                return .date(cal.date(byAdding: unit, value: amount, to: d) ?? d, end: nil, time: unit == .hour || unit == .minute)
            case "dateBetween":
                let d1 = try date(try arg(0)), d2 = try date(try arg(1))
                guard let unit = Self.unit(text(try arg(2))) else { throw FormulaError("Unità non valida") }
                return .number(Double(cal.dateComponents([unit], from: d2, to: d1).value(for: unit) ?? 0))
            case "formatDate":
                let d = try date(try arg(0))
                let f = DateFormatter()
                f.locale = Locale(identifier: "it_IT")
                f.dateFormat = a.count > 1 ? Self.momentToICU(text(a[1])) : "d MMMM yyyy"
                return .text(f.string(from: d))
            case "year": return .number(Double(cal.component(.year, from: try date(try arg(0)))))
            case "month": return .number(Double(cal.component(.month, from: try date(try arg(0)))))
            case "date", "day":
                // In Notion date() = giorno del mese, day() = giorno della settimana (lunedì = 1).
                let d = try date(try arg(0))
                if name == "date" { return .number(Double(cal.component(.day, from: d))) }
                let weekday = cal.component(.weekday, from: d)
                return .number(Double(weekday == 1 ? 7 : weekday - 1))
            case "hour": return .number(Double(cal.component(.hour, from: try date(try arg(0)))))
            case "minute": return .number(Double(cal.component(.minute, from: try date(try arg(0)))))
            case "week": return .number(Double(cal.component(.weekOfYear, from: try date(try arg(0)))))
            case "id": return .text(engine.row.id.uuidString)
            case "at":
                guard case .list(let l) = try arg(0) else { throw FormulaError("at() vuole un elenco") }
                let i = Int(try num(try arg(1)))
                return l.indices.contains(i) ? l[i] : .empty
            case "first", "last":
                if case .list(let l) = try arg(0) { return (name == "first" ? l.first : l.last) ?? .empty }
                if case .pages(let p) = try arg(0) { return (name == "first" ? p.first : p.last).map { .pages([$0]) } ?? .empty }
                return try arg(0)
            case "unique":
                guard case .list(let l) = try arg(0) else { return try arg(0) }
                var seen = Set<String>()
                return .list(l.filter { seen.insert(text($0)).inserted })
            case "reverse":
                guard case .list(let l) = try arg(0) else { return .text(String(text(try arg(0)).reversed())) }
                return .list(l.reversed())
            case "sort":
                guard case .list(let l) = try arg(0) else { return try arg(0) }
                return .list(l.sorted { a, b in
                    if let x = a.number, let y = b.number { return x < y }
                    return text(a).localizedStandardCompare(text(b)) == .orderedAscending
                })
            case "count":
                if case .list(let l) = try arg(0) { return .number(Double(l.count)) }
                if case .pages(let p) = try arg(0) { return .number(Double(p.count)) }
                if case .options(let o) = try arg(0) { return .number(Double(o.count)) }
                return .number(a[0].isEmpty ? 0 : 1)
            case "split": return .list(text(try arg(0)).components(separatedBy: a.count > 1 ? text(a[1]) : ",").map { .text($0) })
            case "padStart", "padEnd":
                let s = text(try arg(0)), len = Int(try num(try arg(1))), pad = a.count > 2 ? text(a[2]) : " "
                guard s.count < len, !pad.isEmpty else { return .text(s) }
                let fill = String(String(repeating: pad, count: len).prefix(len - s.count))
                return .text(name == "padStart" ? fill + s : s + fill)
            case "link": return .text(text(try arg(0)))
            case "style", "unstyle": return .text(text(try arg(0)))
            case "toUpperCase": return .text(text(try arg(0)).uppercased())
            case "toLowerCase": return .text(text(try arg(0)).lowercased())
            default:
                throw FormulaError("Funzione sconosciuta: \(name)()")
            }
        }

        static func unit(_ s: String) -> Calendar.Component? {
            switch s.lowercased() {
            case "years", "year", "anni": .year
            case "quarters", "months", "month", "mesi": .month
            case "weeks", "week", "settimane": .weekOfYear
            case "days", "day", "giorni": .day
            case "hours", "hour", "ore": .hour
            case "minutes", "minute", "minuti": .minute
            default: nil
            }
        }

        /// Converte i formati di data stile Moment.js usati da Notion (YYYY, MMMM, Do…) in ICU.
        static func momentToICU(_ s: String) -> String {
            s.replacingOccurrences(of: "YYYY", with: "yyyy")
                .replacingOccurrences(of: "YY", with: "yy")
                .replacingOccurrences(of: "dddd", with: "EEEE")
                .replacingOccurrences(of: "ddd", with: "EEE")
                .replacingOccurrences(of: "DD", with: "dd")
                .replacingOccurrences(of: "Do", with: "d")
                .replacingOccurrences(of: "D", with: "d")
        }

        // MARK: Conversioni

        func truthy(_ v: CellValue) -> Bool {
            switch v {
            case .bool(let b): b
            case .number(let n): n != 0
            default: !v.isEmpty
            }
        }

        func num(_ v: CellValue) throws -> Double {
            if v == .empty { return 0 }
            if case .options(let o) = v, let n = o.first.flatMap({ Double($0.name) }) { return n }
            guard let n = v.number else { throw FormulaError("Serve un numero, trovato \"\(text(v))\"") }
            return n
        }

        func date(_ v: CellValue) throws -> Date {
            if case .date(let d, _, _) = v { return d }
            if case .text(let s) = v, let d = DatabaseResolver.parseFilterDate(s) { return d }
            throw FormulaError("Serve una data")
        }

        func text(_ v: CellValue) -> String {
            switch v {
            case .number(let n): n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
            case .bool(let b): b ? "true" : "false"
            default: engine.resolver.display(v, nil)
            }
        }

        func compare(_ a: CellValue, _ b: CellValue, _ op: String) -> Bool {
            let order: ComparisonResult
            if let x = a.number, let y = b.number, !(a.isText || b.isText) {
                order = x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
            } else if let x = a.date, let y = b.date {
                order = x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
            } else {
                let s1 = text(a), s2 = text(b)
                order = s1 == s2 ? .orderedSame : s1.localizedStandardCompare(s2)
            }
            switch op {
            case "==": return order == .orderedSame
            case "!=": return order != .orderedSame
            case ">": return order == .orderedDescending
            case "<": return order == .orderedAscending
            case ">=": return order != .orderedAscending
            default: return order != .orderedDescending
            }
        }
    }

    /// Nomi delle funzioni per l'aiuto nell'editor delle formule.
    static let functionHelp: [(String, String)] = [
        ("prop(\"Nome\")", "Valore di una proprietà"),
        ("if(cond, a, b)", "a se la condizione è vera, altrimenti b"),
        ("ifs(c1, a, c2, b, altro)", "Più condizioni in fila"),
        ("and / or / not", "Logica"),
        ("empty(x)", "Vero se x è vuoto"),
        ("concat(a, b)", "Unisce testi"),
        ("length(x)", "Lunghezza di un testo o elenco"),
        ("contains(testo, cerca)", "Vero se il testo contiene"),
        ("replace / replaceAll", "Sostituisce (espressione regolare)"),
        ("upper / lower", "Maiuscolo / minuscolo"),
        ("slice(testo, inizio, fine)", "Una parte del testo"),
        ("format(x)", "Converte in testo"),
        ("toNumber(x)", "Converte in numero"),
        ("round(x, cifre)", "Arrotonda"),
        ("floor / ceil / abs / sqrt / pow", "Matematica"),
        ("min / max / sum / mean / median", "Su numeri o elenchi"),
        ("now() / today()", "Data e ora correnti"),
        ("dateAdd(data, n, \"days\")", "Aggiunge tempo"),
        ("dateSubtract(data, n, \"months\")", "Toglie tempo"),
        ("dateBetween(d1, d2, \"days\")", "Differenza fra date"),
        ("formatDate(data, \"DD/MM/YYYY\")", "Data come testo"),
        ("year / month / date / day / hour", "Parti di una data"),
        ("x.metodo()", "Ogni funzione si può usare col punto"),
    ]
}

extension CellValue {
    var isText: Bool { if case .text = self { true } else { false } }
}
