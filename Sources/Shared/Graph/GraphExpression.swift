import Foundation

// Il linguaggio dei grafici: legge Typst, LaTeX e scrittura semplice ("x^2", "sin 3x", "\sum_{n=1}^{\infty}…")
// e lo trasforma in un'espressione da calcolare (GraphCompiler).

nonisolated indirect enum GraphExpr: Sendable, Equatable {
    case num(Double)
    case name(String)
    case add(GraphExpr, GraphExpr), sub(GraphExpr, GraphExpr), mul(GraphExpr, GraphExpr), div(GraphExpr, GraphExpr), pow(GraphExpr, GraphExpr)
    case neg(GraphExpr)
    case call(String, [GraphExpr])
    /// Funzione definita da chi scrive: f(x), f'(x), f''(x)…
    case user(String, primes: Int, GraphExpr)
    case sum(String, GraphExpr, GraphExpr, GraphExpr), product(String, GraphExpr, GraphExpr, GraphExpr)
    /// Senza estremi: la primitiva.
    case integral(String, GraphExpr?, GraphExpr?, GraphExpr)
    /// side: -1 da sinistra, 1 da destra, 0 da entrambe le parti.
    case limit(String, GraphExpr, side: Int, GraphExpr)
    case derivative(String, Int, GraphExpr)
    case compare(GraphExpr, String, GraphExpr)
    case cases([GraphCase])

    static let infinity = GraphExpr.num(.infinity)
}

nonisolated struct GraphCase: Sendable, Equatable { var value: GraphExpr; var conditions: [GraphExpr] }

/// Una riga del grafico, già capita.
nonisolated enum GraphStatement: Sendable, Equatable {
    /// y = …, oppure solo l'espressione. `name` se è f(x) = …
    case function(name: String?, variable: String, GraphExpr)
    /// a = 3
    case constant(name: String, GraphExpr)
    /// Un'espressione senza x: si mostra il valore.
    case value(GraphExpr)
    /// x = g(y)
    case sideways(GraphExpr)
    case polar(GraphExpr)
    /// (cos t, sin t), o un punto fisso
    case curve(GraphExpr, GraphExpr)
    /// F(x, y) = 0, <, >, ≤, ≥
    case relation(GraphExpr, String, GraphExpr)
}

nonisolated struct GraphProblem: Error, Equatable, Sendable { var text: String }

nonisolated enum GraphParser {
    static let functions: Set<String> = [
        "sin", "cos", "tan", "cot", "sec", "csc", "asin", "acos", "atan", "sinh", "cosh", "tanh", "asinh", "acosh", "atanh",
        "exp", "ln", "log", "sqrt", "cbrt", "abs", "sign", "floor", "ceil", "round", "gamma", "erf", "min", "max", "mod", "fact", "root", "logb",
    ]
    static let aliases: [String: String] = [
        "sen": "sin", "tg": "tan", "ctg": "cot", "cotan": "cot", "arcsin": "asin", "arcsen": "asin", "arccos": "acos", "arctan": "atan", "arctg": "atan",
        "senh": "sinh", "sh": "sinh", "ch": "cosh", "tgh": "tanh", "th": "tanh", "sgn": "sign", "segno": "sign", "radice": "sqrt", "lg": "log", "cosec": "csc",
        "arsinh": "asinh", "arcosh": "acosh", "artanh": "atanh", "radq": "sqrt",
    ]
    static let greek: Set<String> = ["alpha", "beta", "gamma", "delta", "theta", "lambda", "mu", "sigma", "omega", "phi", "varphi", "rho", "tau", "epsilon", "varepsilon"]

    static func parse(_ text: String) throws(GraphProblem) -> GraphStatement {
        // Scritto come in Typst: si traduce. Se così non torna, si prova come scrittura semplice ("lim x->0").
        guard !Typst.isLatex(text) else { return try statement(text) }
        do { return try statement(Typst.tex(text)) } catch {
            guard let plain = try? statement(text) else { throw error }
            return plain
        }
    }

    private static func statement(_ text: String) throws(GraphProblem) -> GraphStatement {
        var parser = Parser(tokens: try tokens(text.replacingOccurrences(of: "{,}", with: ".")))
        return try parser.statement()
    }

    // MARK: Parole

    enum Token: Equatable { case num(Double), name(String), op(String), command(String) }

    private static let symbols: [Character: Token] = [
        "−": .op("-"), "–": .op("-"), "×": .op("*"), "·": .op("*"), "⋅": .op("*"), "∙": .op("*"), "÷": .op("/"), "∗": .op("*"),
        "≤": .op("<="), "≥": .op(">="), "→": .op("->"), "′": .op("'"), "’": .op("'"), "″": .op("''"),
        "π": .name("pi"), "∞": .name("infty"), "∫": .command("int"), "∑": .command("sum"), "Σ": .command("sum"), "∏": .command("prod"), "Π": .command("prod"),
        "√": .command("root1"), "∛": .command("root3"), "∂": .name("d"), "θ": .name("theta"), "α": .name("alpha"), "β": .name("beta"), "λ": .name("lambda"), "ϑ": .name("theta"),
        "φ": .name("phi"), "ω": .name("omega"), "μ": .name("mu"), "σ": .name("sigma"), "δ": .name("delta"), "ε": .name("epsilon"), "ρ": .name("rho"), "τ": .name("tau"),
    ]
    private static let raised = Dictionary(uniqueKeysWithValues: zip("⁰¹²³⁴⁵⁶⁷⁸⁹⁻⁺ⁿˣ", "0123456789-+nx"))

    static func tokens(_ text: String) throws(GraphProblem) -> [Token] {
        guard text.count < 2000 else { throw GraphProblem(text: "Formula troppo lunga") }
        var out: [Token] = []
        let c = Array(text)
        var i = 0
        while i < c.count {
            let ch = c[i]
            if ch.isWhitespace || ch == "$" { i += 1; continue }
            if raised[ch] != nil {
                var inner = ""
                while i < c.count, let r = raised[c[i]] { inner.append(r); i += 1 }
                out.append(.op("^")); out.append(.op("{")); out += try tokens(inner); out.append(.op("}"))
                continue
            }
            if let known = symbols[ch] { out.append(known); i += 1; continue }
            if ch.isASCII, ch.isNumber || (ch == "." && i + 1 < c.count && c[i + 1].isASCII && c[i + 1].isNumber) {
                var s = ""
                while i < c.count, c[i].isASCII, c[i].isNumber || c[i] == "." { s.append(c[i]); i += 1 }
                // La virgola è decimale solo tra due cifre attaccate, fuori da una coppia (1,2).
                if i + 1 < c.count, c[i] == ",", c[i + 1].isASCII, c[i + 1].isNumber, !s.contains("."), !insidePair(out) {
                    s.append("."); i += 1
                    while i < c.count, c[i].isASCII, c[i].isNumber { s.append(c[i]); i += 1 }
                }
                guard let n = Double(s) else { throw GraphProblem(text: "Numero non valido: \(s)") }
                out.append(.num(n))
                continue
            }
            if ch == "\\" {
                i += 1
                var s = ""
                while i < c.count, c[i].isASCII, c[i].isLetter { s.append(c[i]); i += 1 }
                if s.isEmpty {
                    if i < c.count {
                        if c[i] == "\\" { out.append(.op(";;")) } else if c[i] == "%" { out.append(.op("%")) } else if "{}|".contains(c[i]) { out.append(.op(c[i] == "|" ? "|" : c[i] == "{" ? "(" : ")")) }
                        i += 1
                    }
                    continue
                }
                // Le parole dentro \text{…} ("se", "altrimenti") non sono matematica; \mathrm{d} è il differenziale.
                if s == "text", i < c.count, c[i] == "{" { while i < c.count, c[i] != "}" { i += 1 }; i += 1; continue }
                if s == "mathrm", i + 2 < c.count, c[i] == "{", c[i + 2] == "}" { out.append(.name(String(c[i + 1]))); i += 3; continue }
                switch s {
                case "left", "right", "big", "Big", "bigl", "bigr", "Bigl", "Bigr", "displaystyle", "limits", "nolimits", "quad", "qquad", "mathrm", "mathit", "text", "dfracstyle", "textstyle":
                    if s == "left" || s == "right", i < c.count, c[i] == "." { i += 1 }
                case "cdot", "times", "ast": out.append(.op("*"))
                case "div": out.append(.op("/"))
                case "le", "leq", "leqslant": out.append(.op("<="))
                case "ge", "geq", "geqslant": out.append(.op(">="))
                case "lt": out.append(.op("<"))
                case "gt": out.append(.op(">"))
                case "ne", "neq": out.append(.op("!="))
                case "to", "rightarrow", "longrightarrow": out.append(.op("->"))
                case "vert", "lvert", "rvert", "mid": out.append(.op("|"))
                case "lbrace": out.append(.op("("))
                case "rbrace": out.append(.op(")"))
                case "prime": out.append(.op("'"))
                case "partial": out.append(.name("d"))
                case "infty": out.append(.name("infty"))
                case "pi", "e": out.append(.name(s))
                case "operatorname":
                    var name = ""
                    if i < c.count, c[i] == "*" { i += 1 }
                    if i < c.count, c[i] == "{" { i += 1; while i < c.count, c[i] != "}" { name.append(c[i]); i += 1 }; i += 1 }
                    name = aliases[name] ?? name
                    guard functions.contains(name) else { throw GraphProblem(text: "Funzione sconosciuta: \(name)") }
                    out.append(.command(name))
                case "tfrac", "dfrac", "frac": out.append(.command("frac"))
                case "sqrt": out.append(.command("root"))
                case "begin", "end":
                    var name = ""
                    if i < c.count, c[i] == "{" { i += 1; while i < c.count, c[i] != "}" { name.append(c[i]); i += 1 }; i += 1 }
                    guard name == "cases" else { throw GraphProblem(text: "Struttura non supportata: \(name)") }
                    out.append(.command(s + "cases"))
                case "int", "sum", "prod", "lim": out.append(.command(s))
                case "lfloor": out.append(.command("floor")); out.append(.op("("))
                case "lceil": out.append(.command("ceil")); out.append(.op("("))
                case "rfloor", "rceil": out.append(.op(")"))
                default:
                    let name = aliases[s] ?? s
                    if greek.contains(name) { out.append(.name(name)) }
                    else if functions.contains(name) { out.append(.command(name)) }
                    else { throw GraphProblem(text: "Comando sconosciuto: \\\(s)") }
                }
                continue
            }
            if ch.isASCII, ch.isLetter {
                var word = ""
                while i < c.count, c[i].isASCII, c[i].isLetter { word.append(c[i]); i += 1 }
                split(word, into: &out)
                continue
            }
            let two = i + 1 < c.count ? String([ch, c[i + 1]]) : ""
            if ["<=", ">=", "->", "!=", "**"].contains(two) { out.append(.op(two == "**" ? "^" : two)); i += 2; continue }
            if "+-*/^_=<>()[]{}|,;!'%:&".contains(ch) { out.append(.op(String(ch))); i += 1; continue }
            throw GraphProblem(text: "Simbolo non riconosciuto: \(ch)")
        }
        return out
    }

    private static func insidePair(_ tokens: [Token]) -> Bool {
        var depth = 0
        for token in tokens.reversed() {
            if token == .op(")") { depth += 1 }
            if token == .op("(") { if depth == 0 { return true }; depth -= 1 }
        }
        return false
    }

    /// Separa le lettere attaccate: "xsinx" → x, sin, x. Le funzioni conosciute vincono, poi pi, inf e i nomi greci.
    private static func split(_ word: String, into out: inout [Token]) {
        let c = Array(word)
        var i = 0
        let commands: Set<String> = ["int", "sum", "prod", "lim"]
        let names = ["pi": "pi", "inf": "infty", "infinito": "infty", "infty": "infty", "theta": "theta"]
        while i < c.count {
            var found = false
            for length in stride(from: min(8, c.count - i), through: 2, by: -1) {
                let piece = String(c[i..<(i + length)])
                if let name = names[piece] { out.append(.name(name)); i += length; found = true; break }
                if piece == "integrale" || commands.contains(piece) { out.append(.command(piece)); i += length; found = true; break }
                let name = aliases[piece] ?? piece
                if functions.contains(name), name != "fact", name != "root", name != "logb", !(length == 2 && piece != word && ["ch", "sh", "th"].contains(piece)) {
                    out.append(.command(name)); i += length; found = true; break
                }
            }
            if !found { out.append(.name(String(c[i]))); i += 1 }
        }
    }

    // MARK: Regole

    struct Parser {
        let tokens: [Token]
        var at = 0
        /// Integrali aperti: quando si incontra "dx" si sa la variabile e che l'integrale è finito.
        var integrals: [(depth: Int, variable: String?)] = []
        var depth = 0
        var bars = 0
        var nesting = 0

        init(tokens: [Token]) { self.tokens = tokens }

        var now: Token? { at < tokens.count ? tokens[at] : nil }
        func peek(_ n: Int = 1) -> Token? { at + n < tokens.count ? tokens[at + n] : nil }
        mutating func eat(_ op: String) -> Bool { if now == .op(op) { at += 1; return true }; return false }
        mutating func need(_ op: String) throws(GraphProblem) {
            guard eat(op) else { throw GraphProblem(text: now == nil ? "Manca «\(op)»" : "Qui serve «\(op)»") }
        }

        mutating func statement() throws(GraphProblem) -> GraphStatement {
            guard !tokens.isEmpty else { throw GraphProblem(text: "Scrivi una formula") }
            // "1 + 2 =" come nelle Note: l'uguale in fondo chiede il risultato.
            if tokens.last == .op("="), tokens.count > 1 {
                var shorter = Parser(tokens: Array(tokens.dropLast()))
                return try shorter.statement()
            }
            // f(x) = …
            if case .name(let f)? = now, peek() == .op("("), case .name(let v)? = peek(2), peek(3) == .op(")"), peek(4) == .op("="), f != v, !["x", "y", "e", "pi"].contains(f) {
                at = 5
                let body = try whole()
                return .function(name: f, variable: v, body)
            }
            if let pair = try pair() { return pair }
            let left = try additive()
            guard case .op(let sign)? = now, ["=", "<", ">", "<=", ">="].contains(sign) else {
                guard now == nil else { throw leftover() }
                return classify(left)
            }
            at += 1
            let right = try whole()
            guard sign == "=" else { return .relation(left, sign, right) }
            if left == .name("y"), !right.uses("y") { return .function(name: nil, variable: "x", right) }
            if right == .name("y"), !left.uses("y") { return .function(name: nil, variable: "x", left) }
            if left == .name("x"), !right.uses("x") { return .sideways(right) }
            if left == .name("r"), !right.uses("r"), !right.uses("x"), !right.uses("y") { return .polar(right) }
            if case .name(let name) = left, !["x", "y", "e", "pi", "infty", "theta", "t"].contains(name), !right.uses("x"), !right.uses("y") { return .constant(name: name, right) }
            // f'(x) = …, \int … = … : un'uguaglianza già completa, si disegna il primo membro.
            if !left.uses("y"), !right.uses("y"), !left.isPlain { return classify(left) }
            return .relation(left, "=", right)
        }

        private func classify(_ e: GraphExpr) -> GraphStatement {
            if e.uses("y") { return .relation(e, "=", .num(0)) }
            if e.uses("x") { return .function(name: nil, variable: "x", e) }
            if e.uses("theta") { return .polar(e) }
            return .value(e)
        }

        private func leftover() -> GraphProblem { GraphProblem(text: "Non capisco questa parte della formula") }

        private mutating func whole() throws(GraphProblem) -> GraphExpr {
            let e = try additive()
            guard now == nil else { throw leftover() }
            return e
        }

        private mutating func pair() throws(GraphProblem) -> GraphStatement? {
            guard now == .op("(") else { return nil }
            var level = 0, comma = false
            for (i, token) in tokens.enumerated() {
                if [.op("("), .op("{"), .op("[")].contains(token) { level += 1 }
                if [.op(")"), .op("}"), .op("]")].contains(token) { level -= 1; if level == 0, i < tokens.count - 1 { return nil } }
                if level == 1, token == .op(",") || token == .op(";") { comma = true }
            }
            guard comma, level == 0 else { return nil }
            at = 1
            let a = try additive()
            guard eat(",") || eat(";") else { throw leftover() }
            let b = try additive()
            try need(")")
            return .curve(a, b)
        }

        // Un integrale è finito quando, alla sua stessa profondità, si è già letto "dx".
        private var closed: Bool { if let last = integrals.last { return last.variable != nil && last.depth == depth }; return false }

        mutating func additive() throws(GraphProblem) -> GraphExpr {
            nesting += 1
            defer { nesting -= 1 }
            guard nesting < 60 else { throw GraphProblem(text: "Formula troppo annidata") }
            var left = try term()
            while !closed {
                if eat("+") { left = .add(left, try term()) }
                else if eat("-") { left = .sub(left, try term()) }
                else { break }
            }
            return left
        }

        private mutating func term() throws(GraphProblem) -> GraphExpr {
            if eat("-") { return .neg(try term()) }
            if eat("+") { return try term() }
            var left = try power()
            while !closed {
                if eat("*") { left = .mul(left, try signed()) }
                else if eat("/") { left = .div(left, try signed()) }
                else if startsFactor { left = .mul(left, try power()) }
                else { break }
            }
            return left
        }

        private mutating func signed() throws(GraphProblem) -> GraphExpr {
            if eat("-") { return .neg(try signed()) }
            return try power()
        }

        private var startsFactor: Bool {
            switch now {
            case .num, .name: true
            case .command(let c): c != "endcases"
            case .op("("), .op("{"), .op("["): true
            case .op("|"): bars == 0
            default: false
            }
        }

        private mutating func power() throws(GraphProblem) -> GraphExpr {
            var base = try factor()
            while true {
                if eat("!") { base = .call("fact", [base]) }
                else if eat("%") { base = .div(base, .num(100)) }
                else if eat("^") { base = .pow(base, try script()) }
                else { return base }
            }
        }

        /// Esponente o indice: {…}, oppure un solo elemento (anche con il segno).
        private mutating func script() throws(GraphProblem) -> GraphExpr {
            if eat("-") { return .neg(try script()) }
            if eat("+") { return try script() }
            if now == .op("{") { return try group("{", "}") }
            // x^2^3 = x^(2^3); x^2y = x²·y
            let base = try factor()
            return eat("^") ? .pow(base, try script()) : base
        }

        private mutating func group(_ open: String, _ close: String) throws(GraphProblem) -> GraphExpr {
            try need(open)
            depth += 1
            let savedBars = bars
            bars = 0
            defer { depth -= 1; bars = savedBars }
            let e = try additive()
            try need(close)
            return e
        }

        private mutating func factor() throws(GraphProblem) -> GraphExpr {
            switch now {
            case .num(let n): at += 1; return .num(n)
            case .op("("): return try group("(", ")")
            case .op("["): return try group("[", "]")
            case .op("{"): return try group("{", "}")
            case .op("|"):
                at += 1; bars += 1; depth += 1
                let e = try additive()
                bars -= 1; depth -= 1
                try need("|")
                return .call("abs", [e])
            case .name(let name): return try named(name)
            case .command(let command): return try commanded(command)
            case nil: throw GraphProblem(text: "La formula non è finita")
            case .op(let op): throw GraphProblem(text: "«\(op)» fuori posto")
            }
        }

        private mutating func named(_ name: String) throws(GraphProblem) -> GraphExpr {
            // dx dentro un integrale
            if name == "d", !integrals.isEmpty, integrals[integrals.count - 1].variable == nil, case .name(let v)? = peek() {
                at += 2
                integrals[integrals.count - 1].variable = v
                return .num(1)
            }
            at += 1
            if now == .op("_") {
                // x_0, a_1: l'indice fa parte del nome.
                at += 1
                var label = ""
                if eat("{") {
                    while let token = now, token != .op("}") { label += Self.plain(token); at += 1 }
                    try need("}")
                } else if let token = now { label = Self.plain(token); at += 1 }
                return .name(name + "_" + label)
            }
            var primes = 0
            while true {
                if eat("'") { primes += 1 } else if eat("''") { primes += 2 } else { break }
            }
            let callable = !["x", "y", "e", "pi", "infty", "t", "n", "k", "theta"].contains(name)
            if primes > 0 {
                guard callable else { throw GraphProblem(text: "«\(name)'» non è una funzione") }
                return .user(name, primes: primes, now == .op("(") ? try group("(", ")") : .name("x"))
            }
            if callable, ["f", "g", "h", "F", "G", "H", "p", "q", "u", "v"].contains(name), now == .op("(") {
                return .user(name, primes: 0, try group("(", ")"))
            }
            return .name(name)
        }

        private static func plain(_ token: Token) -> String {
            switch token {
            case .num(let n): n == n.rounded() && abs(n) < 1e9 ? String(Int(n)) : String(n)
            case .name(let s), .op(let s), .command(let s): s
            }
        }

        /// Quello che viene dopo un operatore grande: il resto del termine, prodotti compresi.
        private mutating func body() throws(GraphProblem) -> GraphExpr { try term() }

        private mutating func scripts() throws(GraphProblem) -> (low: [Token]?, high: GraphExpr?) {
            var low: [Token]?, high: GraphExpr?
            for _ in 0..<2 {
                if now == .op("_") {
                    at += 1
                    var part: [Token] = []
                    if eat("{") {
                        var level = 1
                        while let token = now {
                            if token == .op("{") { level += 1 }
                            if token == .op("}") { level -= 1; if level == 0 { break } }
                            part.append(token); at += 1
                        }
                        try need("}")
                    } else {
                        if now == .op("-") { part.append(.op("-")); at += 1 }
                        if let token = now { part.append(token); at += 1 }
                    }
                    low = part
                } else if eat("^") {
                    let saved = integrals
                    integrals = []
                    high = try script()
                    integrals = saved
                }
            }
            return (low, high)
        }

        private static func expression(_ tokens: [Token]) throws(GraphProblem) -> GraphExpr {
            var parser = Parser(tokens: tokens)
            return try parser.whole()
        }

        private mutating func commanded(_ command: String) throws(GraphProblem) -> GraphExpr {
            at += 1
            switch command {
            case "frac":
                if let d = try derivative() { return d }
                let top = try argument(), bottom = try argument()
                return .div(top, bottom)
            case "root":
                if now == .op("[") {
                    let index = try group("[", "]")
                    return .call("root", [try argument(), index])
                }
                return .call("sqrt", [try argument()])
            case "root1": return .call("sqrt", [try factor()])
            case "root3": return .call("cbrt", [try factor()])
            case "int", "integrale":
                let (low, high) = try scripts()
                integrals.append((depth, nil))
                let outerBars = bars
                bars = 0
                let body = try integrand()
                bars = outerBars
                let found = integrals.removeLast().variable
                guard let found else { throw GraphProblem(text: "All'integrale manca «dx»") }
                guard (low == nil) == (high == nil) else { throw GraphProblem(text: "All'integrale manca un estremo") }
                return .integral(found, try low.map { t throws(GraphProblem) in try Self.expression(t) }, high, body)
            case "sum", "prod":
                let (low, high) = try scripts()
                guard let low, low.count >= 3, case .name(let index) = low[0], low[1] == .op("=") else { throw GraphProblem(text: "Sotto la sommatoria serve per esempio n = 1") }
                guard let high else { throw GraphProblem(text: "Sopra la sommatoria manca l'ultimo valore") }
                let from = try Self.expression(Array(low.dropFirst(2)))
                let body = try body()
                return command == "sum" ? .sum(index, from, high, body) : .product(index, from, high, body)
            case "lim":
                guard var low = try scripts().low, low.count >= 3, case .name(let v) = low[0], low[1] == .op("->") else { throw GraphProblem(text: "Sotto il limite serve per esempio x → 0") }
                // 0^+, 0^{+}, 0+
                var side = 0
                if low.last == .op("}") { low.removeLast() }
                if let last = low.last, last == .op("+") || last == .op("-") {
                    side = last == .op("+") ? 1 : -1
                    low.removeLast()
                    if low.last == .op("{") { low.removeLast() }
                    if low.last == .op("^") { low.removeLast() }
                }
                return .limit(v, try Self.expression(Array(low.dropFirst(2))), side: side, try body())
            case "begincases": return try cases()
            default: return try function(command)
            }
        }

        private mutating func integrand() throws(GraphProblem) -> GraphExpr {
            try additive()
        }

        /// \frac{d}{dx} …, \frac{d^2}{dx^2} …, \frac{df}{dx}
        private mutating func derivative() throws(GraphProblem) -> GraphExpr? {
            let start = at
            func no() -> GraphExpr? { nil }
            guard eat("{"), now == .name("d") else { at = start; return no() }
            at += 1
            var order = 1, subject: String?
            if eat("^") {
                _ = eat("{")
                guard case .num(let n)? = now, n >= 1, n <= 4 else { at = start; return no() }
                order = Int(n); at += 1
                if peek(0) == .op("}"), peek(1) == .op("}") { at += 1 }
            }
            if case .name(let f)? = now { subject = f; at += 1 }
            guard eat("}"), eat("{"), now == .name("d"), case .name(let v)? = peek() else { at = start; return no() }
            at += 2
            if eat("^") { if eat("{") { at += 1; _ = eat("}") } else { at += 1 } }
            guard eat("}") else { at = start; return no() }
            if let subject {
                return .user(subject, primes: order, .name(v))
            }
            return .derivative(v, order, try body())
        }

        private mutating func argument() throws(GraphProblem) -> GraphExpr {
            if now == .op("{") { return try group("{", "}") }
            return try factor()
        }

        private mutating func function(_ name: String) throws(GraphProblem) -> GraphExpr {
            var name = name, power: GraphExpr?, base: GraphExpr?
            for _ in 0..<2 {
                if eat("^") {
                    let p = try script()
                    if p == .neg(.num(1)), ["sin", "cos", "tan", "sinh", "cosh", "tanh"].contains(name) { name = "a" + name } else { power = p }
                } else if name == "log", eat("_") { base = try script() }
            }
            var args: [GraphExpr] = []
            if now == .op("(") || now == .op("{") {
                let open = now == .op("(") ? ("(", ")") : ("{", "}")
                at += 1; depth += 1
                let savedBars = bars
                bars = 0
                repeat { args.append(try additive()) } while eat(",") || eat(";")
                bars = savedBars
                depth -= 1
                try need(open.1)
            } else {
                // sin 2x, ln x², cos πx: prende il prodotto fino alla prossima funzione o al segno.
                var e = try signed()
                while !closed, juxtaposed { e = .mul(e, try self.power()) }
                args = [e]
            }
            let count = ["min", "max"].contains(name) ? 2...8 : name == "mod" ? 2...2 : name == "log" ? 1...2 : 1...1
            guard count.contains(args.count) else { throw GraphProblem(text: "Numero di valori sbagliato in \(name)") }
            var e: GraphExpr = if let base { .call("logb", [args[0], base]) } else if name == "log", args.count == 2 { .call("logb", args) } else { .call(name, args) }
            if let power { e = .pow(e, power) }
            return e
        }

        private var juxtaposed: Bool {
            switch now {
            case .num: return true
            case .name("d"):
                if !integrals.isEmpty, integrals[integrals.count - 1].variable == nil, case .name? = peek() { return false }
                return true
            case .name: return true
            case .command("root"), .command("root1"), .command("frac"): return true
            default: return false
            }
        }

        private mutating func cases() throws(GraphProblem) -> GraphExpr {
            var list: [GraphCase] = []
            depth += 1
            defer { depth -= 1 }
            while let token = now, token != .command("endcases") {
                let value = try additive()
                _ = eat(","); _ = eat("&")
                // "se", "if", "per", "altrimenti" arrivano come lettere sparse: si saltano fino alla condizione.
                var conditions: [GraphExpr] = []
                skipWords()
                if let token = now, token != .op(";;"), token != .command("endcases") {
                    var left = try additive()
                    while case .op(let sign)? = now, ["<", ">", "<=", ">=", "=", "!="].contains(sign) {
                        at += 1
                        let right = try additive()
                        conditions.append(.compare(left, sign, right))
                        left = right
                    }
                    guard !conditions.isEmpty else { throw GraphProblem(text: "Manca la condizione di un caso") }
                }
                list.append(GraphCase(value: value, conditions: conditions))
                _ = eat(";;")
            }
            at += 1
            guard !list.isEmpty, at <= tokens.count else { throw GraphProblem(text: "Funzione a tratti incompleta") }
            return .cases(list)
        }

        private mutating func skipWords() {
            func word(_ at: Int, _ word: String) -> Bool {
                for (i, c) in word.enumerated() where !(at + i < tokens.count && tokens[at + i] == .name(String(c))) { return false }
                return true
            }
            let braced = now == .op("{")
            let start = braced ? at + 1 : at
            for w in ["altrimenti", "otherwise", "per", "se", "if"] where word(start, w) {
                at = start + w.count
                if braced { _ = eat("}") }
                return
            }
        }
    }
}

nonisolated extension GraphExpr {
    var children: [GraphExpr] {
        switch self {
        case .num, .name: []
        case .add(let a, let b), .sub(let a, let b), .mul(let a, let b), .div(let a, let b), .pow(let a, let b), .compare(let a, _, let b): [a, b]
        case .neg(let a), .user(_, _, let a), .derivative(_, _, let a): [a]
        case .call(_, let args): args
        case .sum(_, let a, let b, let c), .product(_, let a, let b, let c): [a, b, c]
        case .integral(_, let a, let b, let c): [a, b, c].compactMap { $0 }
        case .limit(_, let a, _, let c): [a, c]
        case .cases(let list): list.flatMap { [$0.value] + $0.conditions }
        }
    }

    /// Nomi liberi: le variabili legate da somme, integrali definiti e limiti non contano.
    var names: Set<String> {
        switch self {
        case .name(let n): return ["e", "pi", "infty"].contains(n) ? [] : [n]
        case .sum(let v, let a, let b, let c), .product(let v, let a, let b, let c): return a.names.union(b.names).union(c.names.subtracting([v]))
        case .integral(let v, let a?, let b?, let c): return a.names.union(b.names).union(c.names.subtracting([v]))
        case .integral(let v, _, _, let c): return c.names.union([v])
        case .limit(let v, let a, _, let c): return a.names.union(c.names.subtracting([v]))
        case .derivative(let v, _, let c): return c.names.union([v])
        default: return children.reduce(into: []) { $0.formUnion($1.names) }
        }
    }

    func uses(_ name: String) -> Bool { names.contains(name) }

    /// Senza funzioni di chi scrive, integrali, somme, limiti o derivate.
    var isPlain: Bool {
        switch self {
        case .user, .sum, .product, .integral, .limit, .derivative: false
        default: children.allSatisfy(\.isPlain)
        }
    }

    /// Le funzioni chiamate (f, g…).
    var userFunctions: Set<String> {
        var out = children.reduce(into: Set<String>()) { $0.formUnion($1.userFunctions) }
        if case .user(let f, _, _) = self { out.insert(f) }
        return out
    }
}
