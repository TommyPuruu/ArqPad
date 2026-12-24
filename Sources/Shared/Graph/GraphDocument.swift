import Foundation

/// Un blocco Grafico: le formule e come guardarle. Le formule stanno anche nel testo del blocco, una per riga
/// (così si cercano e le legge il tutor); il resto è JSON in `tableData`.
nonisolated struct GraphItem: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var text: String
    var color = 0
    var hidden = false
    /// Estremi del cursore, per le costanti (a = 1).
    var low = -5.0
    var high = 5.0

    init(_ text: String, color: Int = 0) { self.text = text; self.color = color }

    /// Una riga letta dal testo ha sempre lo stesso identificatore: rileggere il blocco non fa ricalcolare il grafico.
    init(line: Int, _ text: String) {
        id = UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, UInt8(clamping: line)))
        self.text = text
        color = line
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        color = try c.decodeIfPresent(Int.self, forKey: .color) ?? 0
        hidden = try c.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        low = try c.decodeIfPresent(Double.self, forKey: .low) ?? -5
        high = try c.decodeIfPresent(Double.self, forKey: .high) ?? 5
    }
}

/// La parte di piano che si vede: centro, larghezza e quanto le y sono schiacciate rispetto alle x.
nonisolated struct GraphWindow: Codable, Equatable, Sendable {
    var x = 0.0, y = 0.0
    var width = 20.0
    /// Unità verticali per ogni unità orizzontale, a parità di spazio (1 = i cerchi sono rotondi).
    var stretch = 1.0

    var isValid: Bool { [x, y, width, stretch].allSatisfy(\.isFinite) && width > 1e-9 && width < 1e12 && stretch > 1e-9 && stretch < 1e12 && abs(x) < 1e13 && abs(y) < 1e13 }

    func rect(_ size: CGSize) -> CGRect {
        let w = width, h = w * size.height / max(size.width, 1) * stretch
        return CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)
    }

    func point(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        let r = rect(size)
        return CGPoint(x: (p.x - r.minX) / r.width * size.width, y: (r.maxY - p.y) / r.height * size.height)
    }

    func value(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        let r = rect(size)
        return CGPoint(x: r.minX + p.x / size.width * r.width, y: r.maxY - p.y / size.height * r.height)
    }

    /// Ingrandisce tenendo fermo un punto.
    func zoomed(_ factor: Double, at p: CGPoint, _ size: CGSize) -> GraphWindow {
        let before = value(p, size)
        var w = self
        w.width = min(max(width / factor, 1e-6), 1e9)
        let after = w.value(p, size)
        w.x += before.x - after.x
        w.y += before.y - after.y
        return w.isValid ? w : self
    }
}

nonisolated struct GraphDocument: Codable, Equatable, Sendable {
    var items: [GraphItem] = []
    var window = GraphWindow()
    var grid = true
    /// Altezza diviso larghezza del riquadro in cui si è scelta l'inquadratura.
    var aspect = 0.0
    /// Tacche sull'asse x in multipli di π.
    var piAxis = false
    /// Zeri, massimi, minimi e intersezioni.
    var points = true

    var text: String { items.map(\.text).joined(separator: "\n") }

    init(items: [GraphItem] = []) { self.items = items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([GraphItem].self, forKey: .items) ?? []
        let saved = try c.decodeIfPresent(GraphWindow.self, forKey: .window) ?? GraphWindow()
        window = saved.isValid ? saved : GraphWindow()
        aspect = try c.decodeIfPresent(Double.self, forKey: .aspect) ?? 0
        grid = try c.decodeIfPresent(Bool.self, forKey: .grid) ?? true
        piAxis = try c.decodeIfPresent(Bool.self, forKey: .piAxis) ?? false
        points = try c.decodeIfPresent(Bool.self, forKey: .points) ?? true
    }

    /// Le righe del testo comandano: se qualcuno le ha cambiate (sincronizzazione, tutor) il resto si adegua.
    init(text: String, data: Data?) {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(40)
        if let data, let saved = try? JSONDecoder().decode(GraphDocument.self, from: data) {
            self = saved
            if saved.items.map(\.text).filter({ !$0.isEmpty }) == Array(lines) { return }
            var old = saved.items
            items = lines.enumerated().map { index, line in
                if let at = old.firstIndex(where: { $0.text == line }) { return old.remove(at: at) }
                var item = GraphItem(line: index, line)
                if saved.items.contains(where: { $0.id == item.id }) { item.id = UUID() }
                return item
            }
            return
        }
        items = lines.enumerated().map { GraphItem(line: $0, $1) }
        piAxis = lines.contains { $0.contains("sin") || $0.contains("cos") || $0.contains("tan") || $0.contains("sen") } && !lines.contains { $0.contains("lim") || $0.contains("sum") }
    }

    /// Lo stesso grafico, ma con gli identificatori di un altro: serve per confrontarli.
    func keepingIDs(of other: GraphDocument) -> GraphDocument {
        var d = self
        for (i, item) in other.items.enumerated() where d.items.indices.contains(i) { d.items[i].id = item.id }
        return d
    }

    mutating func add(_ text: String) {
        var color = 0
        while items.contains(where: { $0.color == color }), color < 8 { color += 1 }
        items.append(GraphItem(text, color: color % 8))
        addSliders()
    }

    /// La stessa inquadratura in un riquadro più largo: si vede di più ai lati, ma sopra e sotto non si taglia nulla.
    func window(in size: CGSize) -> GraphWindow {
        guard aspect.isFinite, aspect > 0, aspect < 20, size.width > 1, size.height > 1 else { return window }
        var w = window
        w.width *= max(1, aspect / (size.height / size.width))
        return w.isValid ? w : window
    }

    /// Le lettere senza valore (a, b…) diventano costanti con il cursore.
    mutating func addSliders() {
        for name in GraphEngine.missing(in: self) where items.count < 40 {
            items.append(GraphItem("\(name) = 1", color: items.count % 8))
        }
    }
}

nonisolated enum GraphText {
    /// Un numero come si scrive in italiano, senza cifre inutili.
    static func number(_ v: Double, digits: Int = 6) -> String {
        if v.isNaN { return "non esiste" }
        if v.isInfinite { return v > 0 ? "+∞" : "−∞" }
        if v == 0 || abs(v) < 1e-12 { return "0" }
        let size = abs(v)
        if size >= 1e9 || size < 1e-4 {
            let e = floor(log10(size)), m = v / pow(10, e)
            return "\(number(m, digits: 4))·10\(superscript(Int(e)))"
        }
        let decimals = max(0, digits - 1 - Int(floor(log10(size))))
        var s = String(format: "%.\(min(decimals, 12))f", v)
        if s.contains(".") { while s.last == "0" { s.removeLast() }; if s.last == "." { s.removeLast() } }
        return s.replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: "-", with: "−")
    }

    static func superscript(_ n: Int) -> String {
        let map = Dictionary(uniqueKeysWithValues: zip("-0123456789", "⁻⁰¹²³⁴⁵⁶⁷⁸⁹"))
        return String(String(n).compactMap { map[$0] })
    }

    /// Il valore esatto, se è riconoscibile: 1/3, π²/6, √2, e…
    static func exact(_ v: Double) -> String? {
        guard v.isFinite, abs(v) > 1e-6, abs(v) < 1e5, abs(v - v.rounded()) > 1e-9 else { return nil }
        let sign = v < 0 ? "−" : "", a = abs(v)
        func ratio(_ x: Double, _ limit: Int) -> (Int, Int)? {
            for q in 1...limit { let p = (x * Double(q)).rounded(); if p > 0, p < 2000, abs(p / Double(q) - x) < 3e-9 * max(1, x) { return (Int(p), q) } }
            return nil
        }
        if let (p, q) = ratio(a, 60) { return "\(sign)\(p)/\(q)" }
        for (name, unit, limit) in [("π", Double.pi, 24), ("π²", Double.pi * Double.pi, 24), ("√π", Double.pi.squareRoot(), 8), ("e", M_E, 8), ("√2", 2.0.squareRoot(), 8), ("√3", 3.0.squareRoot(), 8), ("√5", 5.0.squareRoot(), 8), ("ln 2", M_LN2, 6)] {
            if let (p, q) = ratio(a / unit, limit), p < 60 { return sign + (p == 1 ? "" : "\(p)") + name + (q == 1 ? "" : "/\(q)") }
        }
        return nil
    }

    static func value(_ v: Double) -> String {
        guard let exact = exact(v) else { return "= " + number(v) }
        return "= \(exact) ≈ \(number(v))"
    }

    /// Multipli di π per l'asse.
    static func pi(_ v: Double) -> String {
        for q in [1, 2, 3, 4, 6, 8, 16] {
            let p = v / .pi * Double(q)
            guard abs(p - p.rounded()) < 1e-6 else { continue }
            let n = Int(p.rounded())
            if n == 0 { return "0" }
            return (n < 0 ? "−" : "") + (abs(n) == 1 ? "" : "\(abs(n))") + "π" + (q == 1 ? "" : "/\(q)")
        }
        return number(v, digits: 4)
    }

    private static let words = GraphParser.functions.union(GraphParser.aliases.keys).union(["lim", "int", "sum", "prod"]).subtracting(["fact", "root", "logb", "ch", "sh", "th"]).sorted { $0.count > $1.count }

    /// La formula come va disegnata: "sin x" diventa \sin x anche se è scritta senza barra.
    static func tex(_ text: String) -> String {
        if !Typst.isLatex(text) { return Typst.tex(text) }
        let c = Array(text)
        var out = "", i = 0
        let known: Set<String> = ["sin", "cos", "tan", "cot", "sec", "csc", "sinh", "cosh", "tanh", "exp", "ln", "log", "min", "max", "lim", "int", "sum", "prod", "arcsin", "arccos", "arctan", "sqrt"]
        while i < c.count {
            if c[i] == "\\" {
                out.append(c[i]); i += 1
                while i < c.count, c[i].isLetter { out.append(c[i]); i += 1 }
                continue
            }
            if c[i].isLetter, c[i].isASCII {
                let rest = String(c[i..<min(c.count, i + 8)])
                if rest.hasPrefix("sqrt("), let end = closing(c, i + 4) {
                    out += "\\sqrt{" + tex(String(c[(i + 5)..<end])) + "}"
                    i = end + 1
                    continue
                }
                if rest.hasPrefix("pi") { out += "\\pi "; i += 2; continue }
                if let word = words.first(where: { rest.hasPrefix($0) }) {
                    out += known.contains(word) ? "\\\(word) " : "\\operatorname{\(word)}"
                    i += word.count
                    continue
                }
            }
            switch c[i] {
            case "π": out += "\\pi "
            case "∞": out += "\\infty "
            case "≤": out += "\\le "
            case "≥": out += "\\ge "
            case "*", "·": out += "\\cdot "
            case "θ": out += "\\theta "
            case "→": out += "\\to "
            case "<" where i + 1 < c.count && c[i + 1] == "=": out += "\\le "; i += 1
            case ">" where i + 1 < c.count && c[i + 1] == "=": out += "\\ge "; i += 1
            case "^" where i + 1 < c.count && c[i + 1] == "(":
                if let end = closing(c, i + 1) { out += "^{" + tex(String(c[(i + 2)..<end])) + "}"; i = end } else { out.append("^") }
            default: out.append(c[i])
            }
            i += 1
        }
        return out
    }

    private static func closing(_ c: [Character], _ open: Int) -> Int? {
        var level = 0
        for i in open..<c.count {
            if c[i] == "(" { level += 1 }
            if c[i] == ")" { level -= 1; if level == 0 { return i } }
        }
        return nil
    }
}
