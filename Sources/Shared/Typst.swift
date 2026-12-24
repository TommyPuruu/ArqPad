import Foundation

/// La matematica scritta come in Typst: "integral_0^1 x^2 dif x", "sum_(n=1)^oo 1/n^2", "sqrt(x)", "mat(1, 2; 3, 4)".
/// Si traduce in LaTeX al momento di disegnare: nella pagina resta quello che si è scritto. Il LaTeX resta com'è.
nonisolated enum Typst {
    /// Il LaTeX si riconosce dai comandi con la barra e dalle graffe di ^{…} e _{…}, che in Typst non esistono.
    static func isLatex(_ text: String) -> Bool {
        let c = Array(text)
        var quoted = false
        for i in c.indices {
            if c[i] == "\"" { quoted.toggle() }
            guard !quoted, i + 1 < c.count else { continue }
            if c[i] == "\\", c[i + 1].isLetter || "\\{}|,;:!".contains(c[i + 1]) { return true }
            if c[i] == "^" || c[i] == "_", c[i + 1] == "{" { return true }
        }
        return false
    }

    static func tex(_ text: String) -> String {
        guard !isLatex(text) else { return text }
        var reader = Reader(text)
        let rows = reader.rows()
        guard rows.count > 1 || reader.aligned else { return rows.first ?? "" }
        return "\\begin{aligned}" + rows.joined(separator: " \\\\ ") + "\\end{aligned}"
    }

    // MARK: Tabelle

    /// Le parole che sono un simbolo. Le lettere greche si aggiungono sotto.
    static let symbols: [String: String] = {
        var t: [String: String] = [
            // In più rispetto a Typst: i nomi che si scrivono per abitudine.
            "infty": "\\infty", "infinito": "\\infty", "int": "\\int", "integrale": "\\int", "prod": "\\prod",
            "oo": "\\infty", "infinity": "\\infty", "sum": "\\sum", "product": "\\prod", "integral": "\\int", "integral.double": "\\iint", "integral.triple": "\\iiint",
            "integral.cont": "\\oint", "partial": "\\partial", "diff": "\\partial", "dif": "\\mathrm{d}", "Dif": "\\mathrm{D}", "nabla": "\\nabla", "gradient": "\\nabla", "laplace": "\\Delta",
            "RR": "\\mathbb{R}", "NN": "\\mathbb{N}", "ZZ": "\\mathbb{Z}", "QQ": "\\mathbb{Q}", "CC": "\\mathbb{C}", "PP": "\\mathbb{P}", "EE": "\\mathbb{E}", "KK": "\\mathbb{K}",
            "in": "\\in", "in.not": "\\notin", "in.rev": "\\ni", "subset": "\\subset", "subset.eq": "\\subseteq", "subset.not": "\\not\\subset", "supset": "\\supset", "supset.eq": "\\supseteq",
            "union": "\\cup", "union.big": "\\bigcup", "sect": "\\cap", "inter": "\\cap", "sect.big": "\\bigcap", "inter.big": "\\bigcap", "without": "\\setminus", "emptyset": "\\varnothing", "nothing": "\\varnothing", "complement": "\\complement",
            "forall": "\\forall", "exists": "\\exists", "exists.not": "\\nexists", "not": "\\neg", "and": "\\land", "or": "\\lor", "top": "\\top", "bot": "\\bot", "therefore": "\\therefore", "because": "\\because",
            "times": "\\times", "div": "\\div", "dot": "\\cdot", "dot.op": "\\cdot", "dot.c": "\\cdot", "ast": "\\ast", "star": "\\star", "compose": "\\circ", "circle.small": "\\circ", "plus": "+", "minus": "-",
            "plus.minus": "\\pm", "minus.plus": "\\mp", "plus.circle": "\\oplus", "plus.o": "\\oplus", "times.circle": "\\otimes", "times.o": "\\otimes", "minus.circle": "\\ominus", "minus.o": "\\ominus",
            "approx": "\\approx", "approx.eq": "\\approxeq", "tilde": "\\sim", "tilde.op": "\\sim", "tilde.eq": "\\simeq", "tilde.equiv": "\\cong", "equiv": "\\equiv", "prop": "\\propto", "eq": "=", "eq.not": "\\neq", "eq.def": "\\coloneqq",
            "lt": "<", "gt": ">", "lt.eq": "\\le", "gt.eq": "\\ge", "lt.double": "\\ll", "gt.double": "\\gg", "lt.eq.slant": "\\leqslant", "gt.eq.slant": "\\geqslant",
            "divides": "\\mid", "divides.not": "\\nmid", "parallel": "\\parallel", "perp": "\\perp", "angle": "\\angle", "angle.l": "\\langle", "angle.r": "\\rangle", "chevron.l": "\\langle", "chevron.r": "\\rangle", "degree": "^\\circ", "prime": "'", "prime.double": "''",
            "arrow.r": "\\to", "arrow.l": "\\leftarrow", "arrow.t": "\\uparrow", "arrow.b": "\\downarrow", "arrow.l.r": "\\leftrightarrow", "arrow.r.long": "\\longrightarrow", "arrow.r.double": "\\Rightarrow", "arrow.l.double": "\\Leftarrow", "arrow.l.r.double": "\\Leftrightarrow",
            "arrow.r.double.long": "\\Longrightarrow", "arrow.l.r.double.long": "\\Longleftrightarrow", "arrow.r.bar": "\\mapsto", "arrow.r.hook": "\\hookrightarrow", "arrow.tr": "\\nearrow", "arrow.br": "\\searrow", "harpoons.rtlb": "\\rightleftharpoons",
            "dots": "\\dots", "dots.h": "\\dots", "dots.c": "\\cdots", "dots.h.c": "\\cdots", "dots.v": "\\vdots", "dots.down": "\\ddots", "ell": "\\ell", "planck": "\\hbar", "planck.reduce": "\\hbar", "aleph": "\\aleph", "Re": "\\operatorname{Re}", "Im": "\\operatorname{Im}",
            "bar.v": "|", "bar.v.double": "\\|", "quad": "\\quad ", "wide": "\\qquad ", "space": "\\ ", "thin": "\\,", "med": "\\:", "thick": "\\;", "square": "\\square", "qed": "\\blacksquare", "triangle": "\\triangle", "amp": "\\&", "percent": "\\%", "hash": "\\#", "dollar": "\\$",
            "epsilon.alt": "\\epsilon", "phi.alt": "\\phi", "theta.alt": "\\vartheta", "rho.alt": "\\varrho", "sigma.alt": "\\varsigma", "pi.alt": "\\varpi", "kappa.alt": "\\varkappa", "epsilon": "\\varepsilon", "phi": "\\varphi", "omicron": "o",
        ]
        for name in ["alpha", "beta", "gamma", "delta", "zeta", "eta", "theta", "iota", "kappa", "lambda", "mu", "nu", "xi", "pi", "rho", "sigma", "tau", "upsilon", "chi", "psi", "omega", "Gamma", "Delta", "Theta", "Lambda", "Xi", "Pi", "Sigma", "Upsilon", "Phi", "Psi", "Omega"] { t[name] = "\\" + name }
        return t
    }()

    /// Funzioni con un nome: diritte. Quelle italiane KaTeX non le conosce e si scrivono con \operatorname.
    static let operators: Set<String> = ["sin", "cos", "tan", "cot", "sec", "csc", "sinh", "cosh", "tanh", "coth", "arcsin", "arccos", "arctan", "ln", "log", "lg", "exp", "lim", "liminf", "limsup", "max", "min", "sup", "inf", "det", "dim", "ker", "deg", "gcd", "arg", "hom", "Pr"]
    static let named: Set<String> = ["sen", "tg", "cotg", "ctg", "arcsen", "arctg", "arccotg", "senh", "tgh", "sech", "csch", "sgn", "sign", "mod", "lcm", "id", "tr", "rank", "rot", "div", "grad", "span", "round", "arcsinh", "arccosh", "arctanh", "settsinh", "settcosh", "MCD", "mcm"]
    static let wraps: [String: String] = [
        "hat": "\\hat", "tilde": "\\tilde", "macron": "\\bar", "arrow": "\\vec", "dot": "\\dot", "dot.double": "\\ddot", "diaer": "\\ddot", "grave": "\\grave", "acute": "\\acute", "breve": "\\breve", "caron": "\\check", "overline": "\\overline", "underline": "\\underline",
        "cancel": "\\cancel", "cal": "\\mathcal", "scr": "\\mathscr", "bb": "\\mathbb", "frak": "\\mathfrak", "bold": "\\boldsymbol", "upright": "\\mathrm", "italic": "\\mathit", "sans": "\\mathsf", "mono": "\\mathtt", "display": "\\displaystyle", "inline": "\\textstyle",
    ]
    static let shorthands: [(String, String)] = [
        ("<==>", "\\Longleftrightarrow"), ("<=>", "\\Leftrightarrow"), ("<->", "\\leftrightarrow"), ("==>", "\\Longrightarrow"), ("-->", "\\longrightarrow"), ("|->", "\\mapsto"), ("...", "\\dots"), (":=", "\\coloneqq"), ("::=", "\\Coloneqq"),
        ("=>", "\\Rightarrow"), ("->", "\\to"), ("<-", "\\leftarrow"), ("!=", "\\neq"), ("<=", "\\le"), (">=", "\\ge"), ("<<", "\\ll"), (">>", "\\gg"), ("[|", "[\\![") , ("|]", "]\\!]"), ("||", "\\|"), ("~~>", "\\rightsquigarrow"), ("~>", "\\rightsquigarrow"),
    ].sorted { $0.0.count > $1.0.count }
    static let characters: [Character: String] = [
        "∞": "\\infty", "π": "\\pi", "θ": "\\theta", "α": "\\alpha", "β": "\\beta", "γ": "\\gamma", "δ": "\\delta", "λ": "\\lambda", "μ": "\\mu", "σ": "\\sigma", "ω": "\\omega", "ε": "\\varepsilon", "φ": "\\varphi", "Δ": "\\Delta", "Σ": "\\Sigma", "Ω": "\\Omega",
        "∫": "\\int", "∑": "\\sum", "∏": "\\prod", "≤": "\\le", "≥": "\\ge", "≠": "\\neq", "→": "\\to", "⇒": "\\Rightarrow", "⇔": "\\Leftrightarrow", "·": "\\cdot", "×": "\\times", "÷": "\\div", "±": "\\pm", "∈": "\\in", "∂": "\\partial", "∇": "\\nabla", "≈": "\\approx",
        "∀": "\\forall", "∃": "\\exists", "ℝ": "\\mathbb{R}", "−": "-", "*": "\\ast", "%": "\\%", "#": "\\#", "$": "\\$", "~": "\\ ", "{": "\\{", "}": "\\}", "²": "^{2}", "³": "^{3}", "°": "^\\circ",
    ]

    // MARK: Lettura

    private struct Reader {
        let c: [Character]
        var i = 0
        var depth = 0
        /// C'è un "&" fuori da ogni parentesi: le righe si allineano lì.
        var aligned = false

        init(_ text: String) { c = Array(text) }

        mutating func rows() -> [String] {
            var out = [""]
            while i < c.count {
                let part = run(until: [])
                out[out.count - 1] += part
                if i < c.count, c[i] == "\\" { i += 1; out.append("") } else if i < c.count { out[out.count - 1] += literal(c[i]); i += 1 }
            }
            return out.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }

        private func literal(_ ch: Character) -> String { Typst.characters[ch] ?? String(ch) }

        /// Il pezzo di una formula: `bare` dice se è tutto tra parentesi, che nelle frazioni e negli esponenti spariscono.
        private struct Piece { var tex: String; var bare: String? }

        /// Legge fino a uno dei segni di chiusura (che resta da leggere) o a un a capo "\\".
        private mutating func run(until stops: Set<Character>) -> String {
            depth += 1
            defer { depth -= 1 }
            guard depth < 60 else { let rest = String(c[i...]); i = c.count; return rest.replacingOccurrences(of: "\\", with: "") }
            var out = ""
            while i < c.count {
                let ch = c[i]
                if stops.contains(ch) || ch == "\\" { break }
                if ch.isWhitespace { i += 1; if !out.hasSuffix(" ") { out += " " }; continue }
                if ch == "&" { out += "&"; i += 1; if depth == 1 { aligned = true }; continue }
                var left = scripted()
                // Frazioni, da sinistra a destra: a/b/c = (a/b)/c.
                while let at = after("/") {
                    i = at
                    skip()
                    guard i < c.count, !stops.contains(c[i]), c[i] != "\\" else { left = Piece(tex: left.tex + "/"); break }
                    let right = scripted()
                    left = Piece(tex: "\\frac{\(left.bare ?? left.tex)}{\(right.bare ?? right.tex)}")
                }
                out += left.tex
                if let last = left.tex.last, last.isLetter, left.tex.contains("\\") { out += " " }
            }
            return out
        }

        private mutating func skip() { while i < c.count, c[i].isWhitespace { i += 1 } }

        /// La posizione dopo un segno, se viene subito (anche dopo spazi).
        private func after(_ sign: Character) -> Int? {
            var j = i
            while j < c.count, c[j].isWhitespace { j += 1 }
            return j < c.count && c[j] == sign ? j + 1 : nil
        }

        /// Un elemento con i suoi indici ed esponenti.
        private mutating func scripted() -> Piece {
            let base = atom()
            var tex = base.tex, changed = false, low = false, high = false
            while i < c.count {
                if c[i] == "'" {
                    var n = 0
                    while i < c.count, c[i] == "'" { n += 1; i += 1 }
                    tex += String(repeating: "'", count: n); changed = true
                    // f'(x): la parentesi appartiene alla funzione.
                    if i < c.count, c[i] == "(" { tex += atom().tex }
                    continue
                }
                if c[i] == "!", !(i + 1 < c.count && c[i + 1] == "=") { tex += "!"; i += 1; changed = true; continue }
                guard let at = after("_") ?? after("^") else { break }
                let up = c[at - 1] == "^"
                if up ? high : low { break }
                i = at
                skip()
                let s = script(up)
                if up { high = true } else { low = true }
                tex += (up ? "^{" : "_{") + s + "}"
                changed = true
                // sin^2(x), f_1(x): gli argomenti vengono dopo gli esponenti.
                if i < c.count, c[i] == "(", base.tex.last?.isLetter == true, base.bare == nil, !["\\sum", "\\prod", "\\int", "\\lim"].contains(base.tex) { tex += atom().tex; break }
            }
            return changed ? Piece(tex: tex) : base
        }

        private mutating func script(_ up: Bool) -> String {
            guard i < c.count else { return "" }
            // x^-1 e x^+: il segno da solo in Typst non prende il numero, ma chi scrive intende quello.
            if c[i] == "-" || c[i] == "+", i + 1 < c.count, c[i + 1].isLetter || c[i + 1].isNumber || c[i + 1] == "(" { let sign = String(c[i]); i += 1; return sign + script(up) }
            let piece = atom()
            var out = piece.bare ?? piece.tex
            // x^y^2 = x^(y^2)
            if up, let at = after("^") { i = at; skip(); out = piece.tex + "^{" + script(true) + "}" }
            return out
        }

        private mutating func atom() -> Piece {
            guard i < c.count else { return Piece(tex: "") }
            let ch = c[i]
            if ch == "\"" {
                i += 1
                var text = ""
                while i < c.count, c[i] != "\"" { text.append(c[i]); i += 1 }
                i = min(i + 1, c.count)
                return Piece(tex: "\\text{" + text.reduce(into: "") { $0 += "\\{}$&#%_^~".contains($1) ? ($1 == "\\" || $1 == "^" || $1 == "~" ? "" : "\\" + String($1)) : String($1) } + "}")
            }
            if ch.isNumber, ch.isASCII {
                var n = ""
                while i < c.count, c[i].isASCII, c[i].isNumber || ((c[i] == "." || c[i] == ",") && i + 1 < c.count && c[i + 1].isASCII && c[i + 1].isNumber && !n.contains("{,}") && !n.contains(".")) {
                    // "3,14" è un numero; negli elenchi (1, 2) la virgola è seguita da uno spazio.
                    if c[i] == ",", depth > 1 { break }
                    n += c[i] == "," ? "{,}" : String(c[i]); i += 1
                }
                return Piece(tex: n)
            }
            if ch.isASCII, ch.isLetter { return word() }
            if ch == "(" || ch == "[" { return fenced() }
            if ch == "√" || ch == "∛" {
                i += 1
                skip()
                let a = i < c.count ? atom() : Piece(tex: "")
                return Piece(tex: (ch == "√" ? "\\sqrt{" : "\\sqrt[3]{") + (a.bare ?? a.tex) + "}")
            }
            for (sign, tex) in Typst.shorthands where matches(sign) { i += sign.count; return Piece(tex: tex + (tex.last?.isLetter == true ? " " : "")) }
            i += 1
            return Piece(tex: literal(ch))
        }

        private func matches(_ s: String) -> Bool { i + s.count <= c.count && String(c[i..<(i + s.count)]) == s }

        private mutating func fenced() -> Piece {
            let open = c[i], start = i
            i += 1
            let inner = run(until: [")", "]"])
            guard i < c.count, c[i] == ")" || c[i] == "]" else {
                // Parentesi mai chiusa (si sta ancora scrivendo).
                if i < c.count { i = start + 1; return Piece(tex: String(open)) }
                return Piece(tex: String(open) + inner)
            }
            let close = c[i]
            i += 1
            let tall = inner.contains("\\frac") || inner.contains("\\sum") || inner.contains("\\int") || inner.contains("\\begin") || inner.contains("\\prod")
            // Intervalli [0, 1) e ]0, 1[: parentesi diverse vanno bene. Se dentro c'è un "&" non si possono allungare.
            let tex = tall && !inner.contains("&") ? "\\left\(open)\(inner)\\right\(close)" : "\(open)\(inner)\(close)"
            return Piece(tex: tex, bare: open == "(" && close == ")" ? inner : nil)
        }

        private mutating func word() -> Piece {
            let start = i
            while i < c.count, c[i].isASCII, c[i].isLetter { i += 1 }
            let first = String(c[start..<i])
            if first.count == 1 {
                // f(x) è un pezzo solo: f(x)/2 è una frazione.
                if i < c.count, c[i] == "(" { return Piece(tex: first + fenced().tex) }
                return Piece(tex: first)
            }
            // arrow.r.double: si prende il nome più lungo che esiste.
            var name = first, end = i, j = i
            while j + 1 < c.count, c[j] == ".", c[j + 1].isASCII, c[j + 1].isLetter {
                var k = j + 1
                while k < c.count, c[k].isASCII, c[k].isLetter { k += 1 }
                let longer = String(c[start..<k])
                if Typst.symbols[longer] != nil || Typst.wraps[longer] != nil { name = longer; end = k }
                j = k
            }
            i = end
            if i < c.count, c[i] == "(", let piece = call(name) { return piece }
            if name == "delim" { return Piece(tex: name) }
            if let tex = Typst.symbols[name] { return Piece(tex: tex) }
            if Typst.operators.contains(name) { return function("\\" + name) }
            if Typst.named.contains(name) { return function("\\operatorname{\(name)}") }
            // "xsin", "2pix", "sinx": lettere attaccate a una funzione.
            for length in stride(from: min(8, first.count - 1), through: 2, by: -1) {
                let head = String(first.prefix(length))
                if Typst.operators.contains(head) || Typst.named.contains(head) || head == "pi" { i = start + length; return Typst.operators.contains(head) ? function("\\" + head) : Piece(tex: head == "pi" ? "\\pi" : "\\operatorname{\(head)}") }
            }
            // dx, dy: il differenziale. Il resto sono lettere moltiplicate.
            i = start + 1
            if first == "dx" || first == "dy" || first == "dt" || first == "dz" || first == "dr" { i = start + 2; return Piece(tex: "\\," + first) }
            return Piece(tex: String(first.prefix(1)))
        }

        /// sin(x)/2 è (sin x)/2.
        private mutating func function(_ tex: String) -> Piece {
            if i < c.count, c[i] == "(" { return Piece(tex: tex + fenced().tex) }
            return Piece(tex: tex)
        }

        /// Gli argomenti tra parentesi: righe separate da ";", celle da ",".
        private mutating func arguments() -> [[String]] {
            i += 1
            var rows: [[String]] = [[]]
            while i < c.count {
                let cell = run(until: [",", ";", ")"]).trimmingCharacters(in: .whitespaces)
                rows[rows.count - 1].append(cell)
                guard i < c.count, c[i] != "\\" else { if i < c.count { i += 1 }; continue }
                let sign = c[i]
                i += 1
                if sign == ")" { break }
                if sign == ";" { rows.append([]) }
            }
            if rows.count > 1, rows.last == [""] { rows.removeLast() }
            return rows
        }

        private mutating func call(_ name: String) -> Piece? {
            let known: Set<String> = ["frac", "sqrt", "root", "abs", "norm", "floor", "ceil", "round", "binom", "vec", "mat", "cases", "op", "lr", "attach", "limits", "scripts", "underbrace", "overbrace", "set", "class", "stretch", "mid", "dfrac"]
            let wrap = Typst.wraps[name]
            guard known.contains(name) || wrap != nil else { return nil }
            var rows = arguments()
            // delim: "[" delle matrici e delle colonne.
            var fence: String?
            for r in rows.indices {
                rows[r].removeAll { cell in
                    guard cell.hasPrefix("d"), let q = cell.range(of: "\\text{"), cell.replacingOccurrences(of: " ", with: "").hasPrefix("delim:") else { return false }
                    fence = String(cell[q.upperBound...].prefix(cell.hasSuffix("\\{}") ? 2 : 1)); return true
                }
            }
            rows.removeAll { $0.isEmpty }
            let all = rows.flatMap { $0 }
            let one = all.joined(separator: ", ")
            func matrix(_ fallback: String) -> String {
                switch fence { case nil: fallback; case "[": "bmatrix"; case "|": "vmatrix"; case "\\{": "Bmatrix"; case "(": "pmatrix"; default: "matrix" }
            }
            if let wrap {
                if name == "arrow", all.first.map({ $0.count > 2 && !$0.hasPrefix("\\") }) ?? false { return Piece(tex: "\\overrightarrow{\(one)}") }
                if name == "hat" || name == "tilde", all.first.map({ $0.count > 2 && !$0.hasPrefix("\\") }) ?? false { return Piece(tex: "\\wide\(name){\(one)}") }
                if name == "display" || name == "inline" { return Piece(tex: "{\(wrap) \(one)}") }
                return Piece(tex: "\(wrap){\(one)}")
            }
            switch name {
            case "frac", "dfrac": return Piece(tex: "\\frac{\(all.first ?? "")}{\(all.dropFirst().joined(separator: ", "))}")
            case "sqrt": return Piece(tex: "\\sqrt{\(one)}")
            case "root": return Piece(tex: all.count > 1 ? "\\sqrt[\(all[0])]{\(all.dropFirst().joined(separator: ", "))}" : "\\sqrt{\(one)}")
            case "abs": return Piece(tex: "\\left|\(one)\\right|")
            case "norm": return Piece(tex: "\\left\\|\(one)\\right\\|")
            case "floor": return Piece(tex: "\\lfloor \(one)\\rfloor ")
            case "ceil": return Piece(tex: "\\lceil \(one)\\rceil ")
            case "round": return Piece(tex: "\\operatorname{round}(\(one))")
            case "binom": return Piece(tex: "\\binom{\(all.first ?? "")}{\(all.dropFirst().joined(separator: ", "))}")
            case "vec": let m = matrix("pmatrix"); return Piece(tex: "\\begin{\(m)}\(all.joined(separator: " \\\\ "))\\end{\(m)}")
            case "mat": let m = matrix("pmatrix"); return Piece(tex: "\\begin{\(m)}\(rows.map { $0.joined(separator: " & ") }.joined(separator: " \\\\ "))\\end{\(m)}")
            case "cases": return Piece(tex: "\\begin{cases}\(all.map { $0.contains("&") || !$0.contains("\\text{") ? $0 : $0.replacingOccurrences(of: "\\text{", with: "& \\text{") }.joined(separator: " \\\\ "))\\end{cases}")
            case "op":
                let text = one.hasPrefix("\\text{") && one.hasSuffix("}") ? String(one.dropFirst(6).dropLast()) : one
                return Piece(tex: "\\operatorname{\(text)}")
            case "underbrace", "overbrace": return Piece(tex: "\\\(name){\(all.first ?? "")}" + (all.count > 1 ? (name == "underbrace" ? "_{" : "^{") + all.dropFirst().joined(separator: ", ") + "}" : ""))
            case "set": return Piece(tex: "\\{\(one)\\}")
            case "mid": return Piece(tex: "\\mid ")
            default: return Piece(tex: one)
            }
        }
    }

    // MARK: Dal LaTeX a Typst

    /// Per ritoccare con la tastiera una formula letta dalla scrittura a mano. Solo i comandi che servono ai grafici; nil per gli altri.
    static func source(fromLatex text: String) -> String? {
        let c = Array(text)
        var i = 0, failed = false
        let back: [String: String] = ["infty": "oo", "to": "->", "rightarrow": "->", "le": "<=", "leq": "<=", "ge": ">=", "geq": ">=", "cdot": "dot", "times": "times", "int": "integral", "sum": "sum", "prod": "product", "varepsilon": "epsilon", "varphi": "phi", "phi": "phi.alt", "epsilon": "epsilon.alt", "ne": "!=", "neq": "!="]
        func group() -> String {
            while i < c.count, c[i] == " " { i += 1 }
            guard i < c.count else { failed = true; return "" }
            if c[i] == "{" { i += 1; return body("}") }
            if c[i] == "\\" { return command() }
            i += 1
            return String(c[i - 1])
        }
        func script() -> String {
            let s = group().trimmingCharacters(in: .whitespaces)
            return s.count == 1 || s == "oo" || (!s.isEmpty && s.allSatisfy(\.isNumber)) ? s : "(\(s))"
        }
        func command() -> String {
            i += 1
            var name = ""
            while i < c.count, c[i].isASCII, c[i].isLetter { name.append(c[i]); i += 1 }
            switch name {
            case "": i += 1; failed = failed || !(i <= c.count && [",", ";", " ", "!", ":"].contains(c[i - 1])); return " "
            case "frac", "dfrac", "tfrac":
                let a = group().trimmingCharacters(in: .whitespaces), b = group().trimmingCharacters(in: .whitespaces)
                func side(_ s: String) -> String { s.allSatisfy { $0.isNumber } || s.count == 1 ? s : "(\(s))" }
                return " \(side(a))/\(side(b)) "
            case "sqrt":
                if i < c.count, c[i] == "[" { i += 1; let n = body("]"); return " root(\(n), \(group()))" }
                return " sqrt(\(group()))"
            case "left", "right", "limits", "displaystyle": return ""
            case "operatorname": return " " + group()
            case "mathrm": return " " + (group() == "d" ? "dif " : { failed = true; return "" }())
            default:
                if let s = back[name] { return " \(s) " }
                if symbols[name] == "\\" + name || operators.contains(name) { return " " + name + (i < c.count && "_^(".contains(c[i]) ? "" : " ") }
                failed = true
                return ""
            }
        }
        func body(_ close: Character?) -> String {
            var out = ""
            while i < c.count {
                if let close, c[i] == close { i += 1; return out }
                switch c[i] {
                case "\\": out += command()
                case "^", "_":
                    let sign = String(c[i]); i += 1
                    while out.last == " " { out.removeLast() }
                    // L'integrale e la somma non devono attaccarsi a quello che segue.
                    out += sign + script() + " "
                case "{": i += 1; out += "(" + body("}") + ")"
                case "}": failed = true; i += 1
                default:
                    // Due lettere vicine in Typst sarebbero una parola sola.
                    if c[i].isLetter, let last = out.last, last.isLetter { out += " " }
                    out.append(c[i]); i += 1
                }
            }
            if close != nil { failed = true }
            return out
        }
        var out = body(nil)
        while out.contains("  ") { out = out.replacingOccurrences(of: "  ", with: " ") }
        for (a, b) in [(" ^", "^"), (" _", "_"), ("( ", "("), (" )", ")"), (" ,", ",")] { out = out.replacingOccurrences(of: a, with: b) }
        return failed ? nil : out.trimmingCharacters(in: .whitespaces)
    }
}
