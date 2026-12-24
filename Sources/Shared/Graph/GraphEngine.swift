import SwiftUI
import Foundation

/// Quello che c'è da disegnare, già calcolato in coordinate del piano: spostare e ingrandire non ricalcola nulla finché non serve.
nonisolated struct GraphScene: Sendable {
    struct Curve: Sendable { var item: Int; var color: Int; var lines: [[CGPoint]]; var dashed = false; var thin = false }
    struct Area: Sendable { var color: Int; var path: Path }
    struct Dot: Sendable {
        enum Kind: Sendable { case zero, maximum, minimum, crossing, axis, point, open, sum }
        var color: Int; var at: CGPoint; var kind: Kind
        var title: String {
            switch kind {
            case .zero: "Zero"
            case .maximum: "Massimo"
            case .minimum: "Minimo"
            case .crossing: "Intersezione"
            case .axis: "Intersezione con l'asse y"
            case .point: "Punto"
            case .open: "Limite"
            case .sum: "Somma parziale"
            }
        }
    }
    /// Che cosa dire accanto a ogni riga.
    enum Note: Sendable, Equatable { case none, value(Double), error(String) }

    var curves: [Curve] = []
    var areas: [Area] = []
    var dots: [Dot] = []
    /// Asintoti verticali.
    var asymptotes: [Double] = []
    var notes: [Note] = []
    /// Le funzioni y = f(x), per seguirle con il puntatore.
    var traces: [(item: Int, color: Int, f: GraphFunction)] = []
    /// La zona calcolata.
    var area = CGRect.zero
    var scale = 0.0
}

nonisolated enum GraphEngine {
    /// Lettere usate ma mai definite.
    static func missing(in document: GraphDocument) -> [String] {
        var used: [String] = [], known: Set<String> = ["x", "y", "t", "theta", "r"]
        for item in document.items {
            guard let s = try? GraphParser.parse(item.text) else { continue }
            var names: Set<String> = []
            switch s {
            case .function(let name, let v, let e): if let name { known.insert(name) }; names = e.names.subtracting([v])
            case .constant(let name, let e): known.insert(name); names = e.names
            case .value(let e), .sideways(let e), .polar(let e): names = e.names
            case .curve(let a, let b), .relation(let a, _, let b): names = a.names.union(b.names)
            }
            for name in names.sorted() where !used.contains(name) { used.append(name) }
        }
        return used.filter { !known.contains($0) }
    }

    private struct Line { var index: Int; var item: GraphItem; var statement: GraphStatement }

    @concurrent static func build(_ document: GraphDocument, size: CGSize) async -> GraphScene {
        var scene = GraphScene()
        guard size.width > 20, size.height > 20, document.window.isValid else { return scene }
        let view = document.window.rect(size)
        // Un po' di margine: spostando il grafico la curva c'è già.
        let area = view.insetBy(dx: -view.width * 0.35, dy: -view.height * 0.35)
        let px = view.width / size.width, py = view.height / size.height
        scene.area = area
        scene.scale = px
        scene.notes = Array(repeating: .none, count: document.items.count)

        var lines: [Line] = [], scope = GraphScope()
        for (i, item) in document.items.enumerated() {
            if item.text.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            do {
                let s = try GraphParser.parse(item.text)
                if case .function(let name?, let v, let body) = s { scope.functions[name] = (v, body) }
                lines.append(Line(index: i, item: item, statement: s))
            } catch { scene.notes[i] = .error((error as? GraphProblem)?.text ?? "Formula non valida") }
        }
        for name in missing(in: document) { scope.constants[name] = 1 }
        // Le costanti possono dipendere una dall'altra, in qualunque ordine.
        for _ in 0..<4 {
            for line in lines {
                if case .constant(let name, let e) = line.statement, let f = try? GraphCompiler.compile(e, variables: ["x"], scope: scope) { scope.constants[name] = f(0) }
            }
        }

        var functions: [(item: Int, color: Int, f: GraphFunction, lines: [[CGPoint]])] = []
        for line in lines {
            if Task.isCancelled { return scene }
            let i = line.index, color = line.item.color, shown = !line.item.hidden
            func plot(_ e: GraphExpr, _ variable: String, thin: Bool = false) throws(GraphProblem) -> (GraphFunction, [[CGPoint]]) {
                let f = try GraphCompiler.compile(e, variables: [variable], scope: scope)
                let sampled = sample({ f($0) }, area, px, py)
                scene.curves.append(.init(item: i, color: color, lines: sampled.lines, thin: thin))
                if !thin { scene.asymptotes += sampled.asymptotes }
                return (f, sampled.lines)
            }
            do {
                switch line.statement {
                case .function(_, let v, let e):
                    if !shown { _ = try GraphCompiler.compile(e, variables: [v], scope: scope); continue }
                    let (f, curve) = try plot(e, v)
                    if curve.isEmpty, !(-40...40).contains(where: { f(area.midX + Double($0) / 80 * area.width).isFinite }) {
                        scene.notes[i] = .error("Nessun valore in questa zona")
                    }
                    functions.append((i, color, f, curve))
                    scene.traces.append((i, color, f))
                case .constant(_, let e):
                    let f = try GraphCompiler.compile(e, variables: ["x"], scope: scope)
                    if case .num = e {} else if case .neg(.num) = e {} else {
                        scene.notes[i] = .value(f(0))
                        if shown { try illustrate(e, f(0)) }
                    }
                case .value(let e):
                    let f = try GraphCompiler.compile(e, variables: ["x"], scope: scope)
                    let v = f(0)
                    scene.notes[i] = .value(v)
                    if shown { try illustrate(e, v) }
                case .sideways(let e):
                    let f = try GraphCompiler.compile(e, variables: ["y"], scope: scope)
                    guard shown else { continue }
                    let flipped = CGRect(x: area.minY, y: area.minX, width: area.height, height: area.width)
                    let sampled = sample({ f($0) }, flipped, py, px)
                    scene.curves.append(.init(item: i, color: color, lines: sampled.lines.map { $0.map { CGPoint(x: $0.y, y: $0.x) } }))
                case .polar(let e):
                    let f = try GraphCompiler.compile(e, variables: ["theta"], scope: scope)
                    guard shown else { continue }
                    scene.curves.append(.init(item: i, color: color, lines: parametric({ let r = f($0); return CGPoint(x: r * cos($0), y: r * sin($0)) }, 0, 12 * .pi, 6000, area)))
                case .curve(let a, let b):
                    let names = a.names.union(b.names).subtracting(scope.constants.keys)
                    let v = names.first ?? "t"
                    guard names.count <= 1 else { throw GraphProblem(text: "Una curva ha una sola variabile, per esempio t") }
                    let fx = try GraphCompiler.compile(a, variables: [v], scope: scope), fy = try GraphCompiler.compile(b, variables: [v], scope: scope)
                    guard shown else { continue }
                    if names.isEmpty {
                        let p = CGPoint(x: fx(0), y: fy(0))
                        guard p.x.isFinite, p.y.isFinite else { throw GraphProblem(text: "Il punto non esiste") }
                        scene.dots.append(.init(color: color, at: p, kind: .point))
                    } else {
                        let circular = line.item.text.contains("sin") || line.item.text.contains("cos") || line.item.text.contains("sen")
                        scene.curves.append(.init(item: i, color: color, lines: parametric({ CGPoint(x: fx($0), y: fy($0)) }, circular ? 0 : -12, circular ? 4 * .pi : 12, 4000, area)))
                    }
                case .relation(let a, let sign, let b):
                    let f = try GraphCompiler.compile(.sub(a, b), variables: ["x", "y"], scope: scope)
                    guard shown else { continue }
                    let found = implicit({ f($0, $1) }, sign, area, px, py)
                    scene.curves.append(.init(item: i, color: color, lines: found.lines, dashed: sign == "<" || sign == ">"))
                    if let region = found.region { scene.areas.append(.init(color: color, path: Path(region))) }
                }
            } catch { scene.notes[i] = .error((error as? GraphProblem)?.text ?? "Formula non valida") }

            /// Il significato di un risultato: l'area di un integrale, le somme parziali di una serie, l'avvicinarsi a un limite.
            func illustrate(_ e: GraphExpr, _ value: Double) throws(GraphProblem) {
                switch e {
                case .integral(let v, let from?, let to?, let body) where body.names.subtracting([v]).subtracting(scope.constants.keys).isEmpty:
                    let (f, _) = try plot(body, v, thin: true)
                    var a = try GraphCompiler.compile(from, variables: ["x"], scope: scope)(0), b = try GraphCompiler.compile(to, variables: ["x"], scope: scope)(0)
                    if a > b { swap(&a, &b) }
                    a = max(a, area.minX); b = min(b, area.maxX)
                    guard a < b else { return }
                    let path = CGMutablePath(), n = 400
                    path.move(to: CGPoint(x: a, y: 0))
                    for k in 0...n {
                        let x = a + (b - a) * Double(k) / Double(n)
                        var y = f(x)
                        if !y.isFinite { y = f(x + (b - a) * 1e-6) }
                        path.addLine(to: CGPoint(x: x, y: y.isFinite ? min(max(y, area.minY - area.height), area.maxY + area.height) : 0))
                    }
                    path.addLine(to: CGPoint(x: b, y: 0))
                    path.closeSubpath()
                    scene.areas.append(.init(color: color, path: Path(path)))
                case .sum(let v, let from, let to, let body), .product(let v, let from, let to, let body):
                    guard body.names.subtracting([v]).subtracting(scope.constants.keys).isEmpty else { return }
                    let isSum = if case .sum = e { true } else { false }
                    let term = try GraphCompiler.compile(body, variables: [v], scope: scope)
                    let a = try GraphCompiler.compile(from, variables: ["x"], scope: scope)(0).rounded(), b = try GraphCompiler.compile(to, variables: ["x"], scope: scope)(0)
                    guard a.isFinite else { return }
                    var total = isSum ? 0.0 : 1.0, n = a
                    while n <= min(b, a + 200), n <= area.maxX {
                        total = isSum ? total + term(n) : total * term(n)
                        guard total.isFinite else { break }
                        scene.dots.append(.init(color: color, at: CGPoint(x: n, y: total), kind: .sum))
                        n += 1
                    }
                    if b.isInfinite, value.isFinite { level(value) }
                case .limit(let v, let to, _, let body) where body.names.subtracting([v]).subtracting(scope.constants.keys).isEmpty:
                    let (f, _) = try plot(body, v, thin: true)
                    let a = try GraphCompiler.compile(to, variables: ["x"], scope: scope)(0)
                    guard value.isFinite else { return }
                    if a.isInfinite { level(value) } else { scene.dots.append(.init(color: color, at: CGPoint(x: a, y: value), kind: f(a).isFinite && abs(f(a) - value) < 1e-9 ? .point : .open)) }
                default: break
                }
            }
            func level(_ y: Double) {
                scene.curves.append(.init(item: i, color: color, lines: [[CGPoint(x: area.minX, y: y), CGPoint(x: area.maxX, y: y)]], dashed: true, thin: true))
            }
        }
        if document.points, !Task.isCancelled { notable(&scene, functions, view, px, py) }
        scene.asymptotes = Array(Set(scene.asymptotes.map { ($0 / px).rounded() * px })).sorted()
        if scene.asymptotes.count > 40 { scene.asymptotes = [] }
        return scene
    }

    // MARK: y = f(x)

    /// Campiona fitto solo dove la curva piega; si ferma ai bordi del dominio e si interrompe nei salti.
    static func sample(_ f: (Double) -> Double, _ area: CGRect, _ px: Double, _ py: Double) -> (lines: [[CGPoint]], asymptotes: [Double]) {
        var lines: [[CGPoint]] = [], line: [CGPoint] = [], asymptotes: [Double] = []
        let steps = min(2400, max(200, Int(area.width / px / 2.5)))
        let top = area.maxY + area.height * 2, bottom = area.minY - area.height * 2
        var budget = 60_000
        func value(_ x: Double) -> Double { budget -= 1; return f(x) }
        func close() { if line.count > 1 { lines.append(line) }; line = [] }
        func put(_ x: Double, _ y: Double) { line.append(CGPoint(x: x, y: min(max(y, bottom), top))) }
        func join(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ depth: Int) {
            if y0.isFinite != y1.isFinite {
                // Il bordo del dominio, per bisezione.
                var a = x0, b = x1, ya = y0, yb = y1
                for _ in 0..<26 {
                    let m = (a + b) / 2, ym = value(m)
                    if ym.isFinite == ya.isFinite { a = m; ya = ym } else { b = m; yb = ym }
                }
                if y0.isFinite { if ya > top || ya < bottom { asymptotes.append(a) }; put(a, ya); close() }
                else { close(); if yb > top || yb < bottom { asymptotes.append(b) }; put(b, yb); if x1 > b { put(x1, y1) } }
                return
            }
            guard y0.isFinite else { return }
            if (y0 > top && y1 > top) || (y0 < bottom && y1 < bottom), depth > 2 { put(x1, y1); return }
            let m = (x0 + x1) / 2
            guard depth < 10, budget > 0 else {
                if abs(y1 - y0) > 30 * py {
                    // Salto o asintoto: la linea si interrompe.
                    if (y0 > area.maxY && y1 < area.minY) || (y0 < area.minY && y1 > area.maxY) || abs(value(m)) > max(abs(y0), abs(y1), area.height) * 3 { asymptotes.append(m) }
                    close()
                }
                put(x1, y1)
                return
            }
            let ym = value(m)
            if !ym.isFinite { join(x0, y0, m, ym, depth + 1); if ym.isInfinite { asymptotes.append(m) }; join(m, ym, x1, y1, depth + 1); return }
            let bend = abs(ym - (y0 + y1) / 2) / py
            if bend > 0.25 || (depth < 1) || abs(y1 - y0) > 60 * py && bend > 0.02 * abs(y1 - y0) / py {
                join(x0, y0, m, ym, depth + 1)
                join(m, ym, x1, y1, depth + 1)
            } else { put(m, ym); put(x1, y1) }
        }
        // I punti non cadono mai su valori tondi: 1/x, tan x e simili non si incontrano proprio nel buco.
        let shift = area.width / Double(steps) * 0.137
        var x0 = area.minX - shift, y0 = value(x0)
        if y0.isFinite { put(x0, y0) }
        for i in 1...(steps + 1) {
            if i % 64 == 0, Task.isCancelled { return ([], []) }
            let x1 = area.minX - shift + area.width * Double(i) / Double(steps), y1 = value(x1)
            if line.isEmpty, y0.isFinite, y1.isFinite { put(x0, y0) }
            join(x0, y0, x1, y1, 0)
            x0 = x1; y0 = y1
        }
        close()
        return (lines, asymptotes)
    }

    static func parametric(_ f: (Double) -> CGPoint, _ from: Double, _ to: Double, _ steps: Int, _ area: CGRect) -> [[CGPoint]] {
        var lines: [[CGPoint]] = [], line: [CGPoint] = []
        let far = area.insetBy(dx: -area.width * 3, dy: -area.height * 3)
        for i in 0...steps {
            let p = f(from + (to - from) * Double(i) / Double(steps))
            let jump = line.last.map { abs($0.x - p.x) > area.width * 0.5 || abs($0.y - p.y) > area.height * 0.5 } ?? false
            if !p.x.isFinite || !p.y.isFinite || !far.contains(p) || jump {
                if line.count > 1 { lines.append(line) }
                line = far.contains(p) && p.x.isFinite && p.y.isFinite ? [p] : []
            } else { line.append(p) }
        }
        if line.count > 1 { lines.append(line) }
        return lines
    }

    // MARK: F(x, y) = 0

    static func implicit(_ f: (Double, Double) -> Double, _ sign: String, _ area: CGRect, _ px: Double, _ py: Double) -> (lines: [[CGPoint]], region: CGPath?) {
        let step = 5.0
        let nx = min(420, Int(area.width / px / step)), ny = min(420, Int(area.height / py / step))
        let dx = area.width / Double(nx), dy = area.height / Double(ny)
        var values = [Double](repeating: 0, count: (nx + 1) * (ny + 1))
        for j in 0...ny {
            if Task.isCancelled { return ([], nil) }
            for i in 0...nx { values[j * (nx + 1) + i] = f(area.minX + Double(i) * dx, area.minY + Double(j) * dy) }
        }
        var pieces: [[CGPoint]] = []
        let region = sign == "=" ? nil : CGMutablePath()
        let inside: (Double) -> Bool = sign.hasPrefix("<") ? { $0 <= 0 } : { $0 >= 0 }
        func cross(_ a: CGPoint, _ va: Double, _ b: CGPoint, _ vb: Double) -> CGPoint? {
            // Un passo di regola falsa in più: bordi lisci anche con pochi quadretti.
            var a = a, b = b, va = va, vb = vb
            let size = max(abs(va), abs(vb))
            for _ in 0..<3 {
                let t = va == vb ? 0.5 : min(max(va / (va - vb), 0.02), 0.98)
                let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), v = f(p.x, p.y)
                if !v.isFinite || abs(v) > size * 1.5 { return nil }
                if v == 0 { return p }
                if (v < 0) == (va < 0) { a = p; va = v } else { b = p; vb = v }
            }
            let t = va == vb ? 0.5 : va / (va - vb)
            return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        }
        for j in 0..<ny {
            if Task.isCancelled { return ([], nil) }
            var run: Int?
            func endRun(_ i: Int) {
                if let start = run { region?.addRect(CGRect(x: area.minX + Double(start) * dx, y: area.minY + Double(j) * dy, width: Double(i - start) * dx, height: dy)); run = nil }
            }
            for i in 0..<nx {
                let v = [values[j * (nx + 1) + i], values[j * (nx + 1) + i + 1], values[(j + 1) * (nx + 1) + i + 1], values[(j + 1) * (nx + 1) + i]]
                guard v.allSatisfy(\.isFinite) else { endRun(i); continue }
                let positive = v.filter { $0 > 0 }.count
                if positive == 0 || positive == 4 {
                    if region != nil, v.allSatisfy(inside) { if run == nil { run = i } } else { endRun(i) }
                    continue
                }
                endRun(i)
                let x = area.minX + Double(i) * dx, y = area.minY + Double(j) * dy
                let p = [CGPoint(x: x, y: y), CGPoint(x: x + dx, y: y), CGPoint(x: x + dx, y: y + dy), CGPoint(x: x, y: y + dy)]
                var cuts: [CGPoint] = [], polygon: [CGPoint] = []
                for k in 0..<4 {
                    let n = (k + 1) % 4
                    if inside(v[k]) { polygon.append(p[k]) }
                    if (v[k] > 0) != (v[n] > 0) {
                        // Sempre dallo stesso capo: due quadretti vicini trovano lo stesso punto e la linea resta unita.
                        let forward = k < 2
                        guard let c = forward ? cross(p[k], v[k], p[n], v[n]) : cross(p[n], v[n], p[k], v[k]) else { continue }
                        cuts.append(c); polygon.append(c)
                    }
                }
                if cuts.count == 2 { pieces.append(cuts) } else if cuts.count == 4 {
                    let middle = f(x + dx / 2, y + dy / 2) > 0
                    if middle == (v[0] > 0) { pieces.append([cuts[0], cuts[1]]); pieces.append([cuts[2], cuts[3]]) } else { pieces.append([cuts[3], cuts[0]]); pieces.append([cuts[1], cuts[2]]) }
                }
                if let region, polygon.count > 2 { region.addLines(between: polygon); region.closeSubpath() }
            }
            endRun(nx)
        }
        return (chain(pieces, dx * 1e-4, dy * 1e-4), region)
    }

    /// Unisce i pezzetti che si toccano in linee lunghe.
    private static func chain(_ pieces: [[CGPoint]], _ ex: Double, _ ey: Double) -> [[CGPoint]] {
        struct Key: Hashable { var x: Int64, y: Int64 }
        func key(_ p: CGPoint) -> Key { Key(x: Int64((p.x / ex).rounded()), y: Int64((p.y / ey).rounded())) }
        guard pieces.allSatisfy({ $0.allSatisfy { abs($0.x / ex) < 1e17 && abs($0.y / ey) < 1e17 } }) else { return pieces }
        var ends: [Key: [Int]] = [:]
        for (i, piece) in pieces.enumerated() { ends[key(piece[0]), default: []].append(i); ends[key(piece[1]), default: []].append(i) }
        var used = [Bool](repeating: false, count: pieces.count), out: [[CGPoint]] = []
        for i in pieces.indices where !used[i] {
            used[i] = true
            var line = pieces[i]
            for _ in 0..<2 {
                while let next = ends[key(line[line.count - 1])]?.first(where: { !used[$0] }) {
                    used[next] = true
                    line.append(key(pieces[next][0]) == key(line[line.count - 1]) ? pieces[next][1] : pieces[next][0])
                }
                line.reverse()
            }
            out.append(line)
        }
        return out
    }

    // MARK: Punti notevoli

    private static func notable(_ scene: inout GraphScene, _ functions: [(item: Int, color: Int, f: GraphFunction, lines: [[CGPoint]])], _ view: CGRect, _ px: Double, _ py: Double) {
        func add(_ color: Int, _ p: CGPoint, _ kind: GraphScene.Dot.Kind) {
            guard view.contains(p), !scene.dots.contains(where: { abs($0.at.x - p.x) < 4 * px && abs($0.at.y - p.y) < 4 * py }) else { return }
            // Un valore che è zero a meno degli arrotondamenti si scrive 0.
            scene.dots.append(.init(color: color, at: CGPoint(x: abs(p.x) < px * 1e-4 ? 0 : p.x, y: abs(p.y) < py * 1e-4 ? 0 : p.y), kind: kind))
        }
        func root(_ g: (Double) -> Double, _ a: Double, _ b: Double) -> Double? {
            var a = a, b = b, ga = g(a)
            let start = max(abs(ga), abs(g(b)))
            for _ in 0..<60 { let m = (a + b) / 2, gm = g(m); if !gm.isFinite { return nil }; if gm == 0 { return m }; if (gm < 0) == (ga < 0) { a = m; ga = gm } else { b = m } }
            let x = (a + b) / 2
            return abs(g(x)) <= start * 0.5 + 1e-12 ? x : nil
        }
        for (n, one) in functions.enumerated() {
            if Task.isCancelled { return }
            var zeros: [CGPoint] = [], peaks: [(CGPoint, GraphScene.Dot.Kind)] = []
            for line in one.lines {
                for (p, q) in zip(line, line.dropFirst()) where q.x > p.x {
                    if (p.y < 0) != (q.y < 0), let x = root({ one.f($0) }, p.x, q.x) { zeros.append(CGPoint(x: x, y: 0)) }
                }
                guard line.count > 4 else { continue }
                for k in 1..<(line.count - 1) {
                    let a = line[k - 1], b = line[k], c = line[k + 1]
                    let up = b.y >= a.y && b.y > c.y, down = b.y <= a.y && b.y < c.y
                    guard up || down, view.contains(b) else { continue }
                    // Ricerca aurea del punto più alto (o più basso).
                    var lo = a.x, hi = c.x
                    for _ in 0..<50 {
                        let m1 = lo + (hi - lo) * 0.382, m2 = lo + (hi - lo) * 0.618
                        if (one.f(m1) < one.f(m2)) == up { lo = m1 } else { hi = m2 }
                    }
                    let x = (lo + hi) / 2, y = one.f(x)
                    // Le increspature degli arrotondamenti non sono massimi.
                    let near = max(abs(one.f(x - 6 * px) - y), abs(one.f(x + 6 * px) - y))
                    if y.isFinite, near > 1e-9 * max(1, abs(y)), near > 1e-4 * py {
                        peaks.append((CGPoint(x: x, y: y), up ? .maximum : .minimum))
                        if abs(y) < 1e-9 * max(1, near) { zeros.append(CGPoint(x: x, y: 0)) }
                    }
                }
            }
            // Troppi punti (sin 50x) sarebbero solo disordine.
            if peaks.count <= 24 { for (p, kind) in peaks { add(one.color, p, kind) } }
            if zeros.count <= 24 { for p in zeros { add(one.color, p, .zero) } }
            let y = one.f(0)
            if y.isFinite { add(one.color, CGPoint(x: 0, y: y), .axis) }
            for other in functions.dropFirst(n + 1).prefix(6) {
                let g = { (x: Double) in one.f(x) - other.f(x) }
                var found: [CGPoint] = [], x0 = view.minX - px * 0.137, y0 = g(x0)
                for k in 1...400 {
                    let x1 = view.minX - px * 0.137 + view.width * Double(k) / 400, y1 = g(x1)
                    if y0.isFinite, y1.isFinite, (y0 < 0) != (y1 < 0), let x = root(g, x0, x1), abs(g(x)) < py { found.append(CGPoint(x: x, y: one.f(x))) }
                    x0 = x1; y0 = y1
                }
                if found.count <= 24 { for p in found { add(one.color, p, .crossing) } }
            }
        }
    }

    // MARK: Inquadratura

    /// La zona che mostra bene tutto: guarda dove cambiano le funzioni e dove stanno i punti.
    @concurrent static func fitted(_ document: GraphDocument, size: CGSize) async -> GraphWindow {
        var base = document
        base.window = GraphWindow(x: 0, y: 0, width: document.piAxis ? 4.4 * .pi : 20, stretch: 1)
        base.points = true
        let scene = await build(base, size: size)
        var ys: [Double] = [], xs: [Double] = []
        for curve in scene.curves where !(curve.thin && curve.dashed) {
            for p in curve.lines.joined() where abs(p.x) <= base.window.width / 2 && abs(p.y) < 1e6 { ys.append(p.y) }
        }
        // Con un cerchio, un'ellisse o una curva polare le proporzioni restano vere e la curva si vede tutta.
        if document.items.contains(where: { item in
            guard !item.hidden, let s = try? GraphParser.parse(item.text) else { return false }
            switch s { case .curve, .polar: return true; default: return false }
        }) {
            let all = scene.curves.flatMap { $0.lines.joined() }
            let far = all.map { abs(Double($0.x)) }.max() ?? 10, high = all.map { abs(Double($0.y)) }.max() ?? 10
            base.window.width = min(20, max(6, 2.6 * far, 2.6 * high * Double(size.width / size.height)))
            return base.window
        }
        for dot in scene.dots { ys += [dot.at.y, dot.at.y]; xs.append(dot.at.x) }
        guard ys.count > 1, scene.asymptotes.isEmpty else { return base.window }
        ys.sort()
        // I punti che contano (zeri, estremi, area colorata) guidano l'inquadratura.
        let marks = scene.dots.filter { $0.kind != .sum }.map(\.at) + scene.areas.filter { _ in scene.curves.contains { $0.thin } }.flatMap { area in
            let r = area.path.boundingRect
            return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY)]
        }
        let wide = base.window.rect(size)
        let near = marks.filter(wide.contains)
        if !document.piAxis, !near.isEmpty, near.count * 10 >= marks.count * 6, scene.dots.allSatisfy({ $0.kind != .sum }) {
            let far = near.map { Double(abs($0.x)) }.max() ?? 0, high = near.map { Double(abs($0.y)) }.max() ?? 0
            base.window.width = min(20, max(8, 2.6 * far, 2.6 * high * Double(size.width / size.height)))
        }
        let normal = base.window.rect(size)
        let inside = Double(ys.filter { $0 > normal.minY && $0 < normal.maxY }.count) / Double(ys.count)
        var low = ys[ys.count * 6 / 100], high = ys[min(ys.count - 1, ys.count * 94 / 100)]
        let tall = high - low > normal.height * 0.12
        // Se la vista normale mostra i punti importanti, si tengono le proporzioni vere.
        if tall, near.isEmpty ? inside > 0.45 : near.count * 10 >= marks.count * 6 && inside > 0.08 { return base.window }
        let heights = scene.dots.map { Double($0.at.y) }
        low = min(low, heights.min() ?? low, 0); high = max(high, heights.max() ?? high, 0)
        var window = base.window
        let height = max((high - low) * 1.25, 1e-6)
        window.y = (high + low) / 2
        window.stretch = height / (window.width * size.height / size.width)
        return window.isValid ? window : base.window
    }
}
