import CoreGraphics
import Foundation

// Dalla scrittura a mano al LaTeX: 1) i tratti si raggruppano in simboli, 2) i simboli si dispongono
// (frazioni, radici, esponenti, estremi), 3) tra le letture possibili vince quella che è anche una formula sensata.

nonisolated struct InkStroke: Sendable, Equatable {
    var points: [CGPoint]
    var box: CGRect

    init?(_ points: [CGPoint]) {
        guard let first = points.first, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        self.points = points
        var a = first, b = first
        for p in points { a.x = min(a.x, p.x); a.y = min(a.y, p.y); b.x = max(b.x, p.x); b.y = max(b.y, p.y) }
        box = CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
}

nonisolated struct InkReading: Sendable, Equatable {
    struct Symbol: Sendable, Equatable, Identifiable {
        var id: Int
        /// Indici dei tratti che lo compongono.
        var strokes: [Int]
        var box: CGRect
        var label: String
        var options: [InkSymbols.Guess]
    }
    var latex: String
    var symbols: [Symbol]
    /// Si riesce a disegnare.
    var isValid: Bool
}

nonisolated struct InkReader: Sendable {
    var own: [InkSymbols.Template] = []

    /// Legge tutto quello che c'è: una formula per ogni riga di scrittura.
    func readLines(_ strokes: [InkStroke]) -> [InkReading] {
        Self.lines(strokes).map { read($0.map { strokes[$0] }) }
    }

    /// `fixed`: simboli corretti a mano, per insieme di tratti.
    func read(_ strokes: [InkStroke], fixed: [Set<Int>: String] = [:]) -> InkReading {
        guard !strokes.isEmpty, strokes.count <= 160 else { return InkReading(latex: "", symbols: [], isValid: false) }
        // Un tratto aggiunto dopo (la stanghetta della t, della f, del +) torna accanto al simbolo che completa.
        let order = Self.order(strokes), ink = order.map { strokes[$0] }
        var place = [Int](repeating: 0, count: order.count)
        for (new, old) in order.enumerated() { place[old] = new }
        var known: [Int: [InkSymbols.Guess]] = [:]
        let moved = Dictionary(fixed.compactMap { key, label in key.allSatisfy { $0 < place.count } ? (Set(key.map { place[$0] }), label) : nil }, uniquingKeysWith: { $1 })
        var unit = Self.unit(ink)
        var ways = segment(ink, unit, moved, &known)
        // La misura giusta è quella dei simboli, non dei singoli tratti: se cambia molto si raggruppa di nuovo.
        let heights = (ways.first?.items ?? []).filter { !["-", ".", "="].contains($0.label) && $0.box.height > 0 }.map { Self.short.contains($0.label) ? $0.box.height * 1.45 : min($0.box.height, $0.box.width * 4 + unit) }.sorted()
        if heights.count > 1 {
            let better = max(8, heights[min(heights.count - 1, heights.count * 6 / 10)])
            if better > unit * 1.15 || better < unit * 0.8 { unit = better; ways = segment(ink, unit, moved, &known) }
        }
        var best: (score: Float, reading: InkReading)?
        for (index, way) in ways.enumerated() {
            // Se la prima lettura è una formula normale non si cerca altro.
            if index > 0, let best, best.reading.isValid, Self.oddness(best.reading.latex) < 0.1, best.score < 0.09 * Float(max(4, way.items.count)) { break }
            if let best, way.cost > best.score { break }
            let found = finish(way.items, ink, unit)
            let score = found.score + way.cost
            if score < best?.score ?? .infinity { best = (score, found.reading) }
        }
        guard var reading = best?.reading else { return InkReading(latex: "", symbols: [], isValid: false) }
        for i in reading.symbols.indices { reading.symbols[i].strokes = reading.symbols[i].strokes.map { order[$0] }.sorted() }
        return reading
    }

    /// Dai simboli raggruppati alla formula.
    private func finish(_ items: [Item], _ strokes: [InkStroke], _ unit: CGFloat) -> (score: Float, reading: InkReading) {
        var symbols = items
        joinBars(&symbols, unit)
        joinEquals(&symbols, unit)
        attachDots(&symbols, unit)
        for i in symbols.indices { adjust(&symbols[i], unit, strokes) }
        level(&symbols, unit)
        nameFunction(&symbols, unit)
        // Le parole (sin, ln, lim…) sono ipotesi: si tengono solo se la formula intera ne guadagna.
        var kept = words(symbols, unit)
        var best = choose(Self.joined(symbols, kept), unit)
        while let doubtful = kept.indices.filter({ kept[$0].cost > 0.09 * Float(kept[$0].at.count) }).max(by: { kept[$0].cost < kept[$1].cost }) {
            let word = kept.remove(at: doubtful)
            let other = choose(Self.joined(symbols, kept), unit)
            if other.score + 0.12 < best.score { best = other } else { kept.insert(Word(cost: 0, at: word.at, word: word.word, price: word.price), at: doubtful) }
        }
        return best
    }

    /// L'ordine in cui leggere i tratti: quello di scrittura, ma chi incrocia un tratto lontano gli va accanto.
    private static func order(_ strokes: [InkStroke]) -> [Int] {
        var out = Array(strokes.indices)
        guard strokes.count > 2 else { return out }
        let unit = unit(strokes)
        for k in 2..<strokes.count {
            let late = strokes[k].box
            guard late.width < 1.3 * unit, late.height < 1.3 * unit, let at = out.firstIndex(of: k), at > 1 else { continue }
            let near = out[(at - 1)...(at - 1)].contains { strokes[$0].box.insetBy(dx: -0.12 * unit, dy: -0.12 * unit).intersects(late) }
            guard !near else { continue }
            // Solo se attraversa davvero un simbolo solo: non una radice o una linea di frazione.
            guard let i = out[..<(at - 1)].lastIndex(where: { strokes[$0].box.width < 1.4 * unit && strokes[$0].box.height < 1.8 * unit && contact(strokes[$0], strokes[k]).crosses }) else { continue }
            out.remove(at: at)
            out.insert(k, at: i + 1)
        }
        return out
    }

    // MARK: Righe e misure

    static func unit(_ strokes: [InkStroke]) -> CGFloat {
        let sizes = strokes.map { $0.box }.filter { $0.height > 0.5 * $0.width || $0.height > 14 }.map { max($0.height, $0.width * 0.7) }.filter { $0 > 5 }.sorted()
        return sizes.isEmpty ? max(20, (strokes.map { max($0.box.width, $0.box.height) }.max() ?? 20)) : max(8, sizes[sizes.count / 2])
    }

    static func lines(_ strokes: [InkStroke]) -> [[Int]] {
        guard !strokes.isEmpty else { return [] }
        let unit = unit(strokes)
        var out: [(bottom: CGFloat, items: [Int])] = []
        for i in strokes.indices.sorted(by: { strokes[$0].box.minY < strokes[$1].box.minY }) {
            let box = strokes[i].box
            if let last = out.last, box.minY < last.bottom + unit * 0.9 {
                out[out.count - 1] = (max(last.bottom, box.maxY), last.items + [i])
            } else { out.append((box.maxY, [i])) }
        }
        return out.map { $0.items.sorted() }
    }

    // MARK: Simboli

    fileprivate struct Item {
        var strokes: [Int]
        var box: CGRect
        var label: String
        var options: [InkSymbols.Guess]
        /// Solo per i pezzi già composti (frazioni, radici…).
        var latex: String?
        var axis: CGFloat?
    }

    /// Distanza minima tra due tratti, e se si incrociano.
    private static func contact(_ a: InkStroke, _ b: InkStroke) -> (distance: CGFloat, crosses: Bool) {
        var best = CGFloat.infinity
        func side(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint) -> CGFloat { (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x) }
        let pa = thin(a.points), pb = thin(b.points)
        for i in pa.indices {
            for j in pb.indices {
                best = min(best, hypot(pa[i].x - pb[j].x, pa[i].y - pb[j].y))
                if i > 0, j > 0, side(pa[i - 1], pa[i], pb[j - 1]) * side(pa[i - 1], pa[i], pb[j]) < 0,
                   side(pb[j - 1], pb[j], pa[i - 1]) * side(pb[j - 1], pb[j], pa[i]) < 0 { return (0, true) }
            }
        }
        return (best, false)
    }

    private static func thin(_ p: [CGPoint]) -> [CGPoint] {
        guard p.count > 24 else { return p }
        return (0...24).map { p[$0 * (p.count - 1) / 24] }
    }

    private func isBar(_ b: CGRect, _ unit: CGFloat) -> Bool { b.width > 0.25 * unit && b.height < 0.3 * b.width }

    private struct Way { var items: [Item]; var cost: Float }
    private struct Step { var cost: Float, structure: Float, from: Int, rank: Int, item: Item }
    private static let ways = 6

    /// Raggruppa i tratti: si prova ogni gruppo di 1–4 tratti fatti di seguito. Restituisce le divisioni migliori,
    /// con quanto costano di loro (tratti che si toccano ma restano separati…).
    private func segment(_ strokes: [InkStroke], _ unit: CGFloat, _ fixed: [Set<Int>: String], _ known: inout [Int: [InkSymbols.Guess]]) -> [Way] {
        let n = strokes.count
        var steps = [[Step]](repeating: [], count: n + 1)
        var contacts: [Int: (distance: CGFloat, crosses: Bool)] = [:]
        func touch(_ i: Int, _ j: Int) -> (distance: CGFloat, crosses: Bool) {
            if let known = contacts[i * n + j] { return known }
            let gap = max(strokes[i].box.minX - strokes[j].box.maxX, strokes[j].box.minX - strokes[i].box.maxX, strokes[i].box.minY - strokes[j].box.maxY, strokes[j].box.minY - strokes[i].box.maxY)
            let value = gap > unit ? (gap, false) : Self.contact(strokes[i], strokes[j])
            contacts[i * n + j] = value
            return value
        }
        let most = InkSymbols.most.merging(own.map { ($0.label, $0.cloud.strokes) }) { max($0, $1) }
        let locked = fixed.keys.filter { $0.max().map { $0 < n } ?? false }
        for start in 0..<n where start == 0 || !steps[start].isEmpty {
            for count in 1...4 where start + count <= n {
                let range = Array(start..<(start + count)), set = Set(range)
                let label = fixed[set]
                if label == nil, locked.contains(where: { !$0.isDisjoint(with: set) }) { continue }
                let box = range.dropFirst().reduce(strokes[start].box) { $0.union(strokes[$1].box) }
                var cost: Float = 0
                var apart = false
                if count > 1, label == nil {
                    // Ogni tratto deve essere vicino a un altro del gruppo.
                    var linked: Set<Int> = [start]
                    var grew = true
                    while grew {
                        grew = false
                        for i in range where !linked.contains(i) {
                            let near = linked.map { touch(min(i, $0), max(i, $0)).distance }.min() ?? .infinity
                            if near < 0.62 * unit { linked.insert(i); grew = true; if near > 0.2 * unit { apart = true } }
                        }
                    }
                    if linked.count < count || box.width > 3.4 * unit || box.height > 3.4 * unit { continue }
                }
                var options: [InkSymbols.Guess]
                if let label { options = [InkSymbols.Guess(label: label, cost: 0)] } else {
                    options = guess(range.map { strokes[$0] }, box, unit, start * 5 + count, &known)
                    if apart { options = options.map { InkSymbols.Guess(label: $0.label, cost: $0.cost + (["=", "\\le", "\\ge", "i"].contains($0.label) ? 0 : 0.1)) }.sorted { $0.cost < $1.cost } }
                }
                if label == nil, count > 2 {
                    // Una x fatta di quattro tratti è una "(x)" letta tutta insieme.
                    options = options.map { InkSymbols.Guess(label: $0.label, cost: $0.cost + 0.07 * Float(max(0, count - (most[$0.label] ?? 2)))) }.sorted { ($0.cost, $0.label) < ($1.cost, $1.label) }
                }
                guard let first = options.first else { continue }
                var structure: Float = 0
                // Un gruppo di più tratti deve somigliare davvero: altrimenti due lettere vicine diventano un simbolo solo.
                structure += first.cost * Float(count - 1)
                // Tratti che si incrociano o si toccano ma finiscono in simboli diversi.
                for i in range {
                    for j in max(0, start - 4)..<start where i - j <= 4 {
                        let c = touch(j, i)
                        if c.crosses { structure += 0.13 } else if c.distance < 0.07 * unit { structure += 0.09 }
                        else if isBar(strokes[i].box, unit), isBar(strokes[j].box, unit), count == 1 || first.label != "=" {
                            // Due trattini uguali uno sopra l'altro sono un "=".
                            let a = strokes[i].box, b = strokes[j].box
                            let overlap = min(a.maxX, b.maxX) - max(a.minX, b.minX)
                            if overlap > 0.6 * max(a.width, b.width), abs(a.midY - b.midY) < 0.6 * unit, i == j + 1 { structure += 0.2 }
                        }
                    }
                }
                cost += first.cost + 0.05
                let item = Item(strokes: range, box: box, label: first.label, options: options)
                let before: [(cost: Float, structure: Float)] = start == 0 ? [(0, 0)] : steps[start].map { ($0.cost, $0.structure) }
                for (rank, base) in before.enumerated() {
                    let step = Step(cost: base.cost + cost + structure, structure: base.structure + structure, from: start, rank: rank, item: item)
                    let end = start + count
                    let at = steps[end].firstIndex { step.cost < $0.cost } ?? steps[end].count
                    if at < Self.ways { steps[end].insert(step, at: at); if steps[end].count > Self.ways { steps[end].removeLast() } }
                }
            }
        }
        return steps[n].map { last in
            var out: [Item] = [], step = last
            while true {
                out.append(step.item)
                if step.from == 0 { break }
                step = steps[step.from][step.rank]
            }
            return Way(items: out.reversed(), cost: last.structure)
        }
    }

    private func guess(_ strokes: [InkStroke], _ box: CGRect, _ unit: CGFloat, _ key: Int, _ known: inout [Int: [InkSymbols.Guess]]) -> [InkSymbols.Guess] {
        if strokes.count == 1 {
            // Punti e trattini: la forma non dice nulla, contano misura e proporzioni.
            if max(box.width, box.height) < 0.13 * unit { return [.init(label: ".", cost: 0.02)] }
            if isBar(box, unit) { return [.init(label: "-", cost: 0.01)] }
        }
        if let done = known[key] { return done }
        var found = InkSymbols.guess(strokes.map(\.points), own: own, count: 8)
        if strokes.count == 2, let sure = Self.shape(strokes[0], strokes[1], unit) {
            if let at = found.firstIndex(where: { $0.label == sure.label }) { found[at].cost = min(found[at].cost, sure.cost) } else { found.append(sure) }
            found.sort { ($0.cost, $0.label) < ($1.cost, $1.label) }
        }
        known[key] = found
        return found
    }

    /// Simboli di due tratti che si riconoscono da come si incrociano, qualunque sia la calligrafia.
    static func shape(_ a: InkStroke, _ b: InkStroke, _ unit: CGFloat) -> InkSymbols.Guess? {
        func straight(_ s: InkStroke) -> Bool {
            guard let p = s.points.first, let q = s.points.last else { return false }
            let length = zip(s.points, s.points.dropFirst()).reduce(0.0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
            return length > 0.2 * unit && hypot(q.x - p.x, q.y - p.y) > 0.88 * length
        }
        func flat(_ s: InkStroke) -> Bool { s.box.width > 2.2 * s.box.height }
        func upright(_ s: InkStroke) -> Bool { s.box.height > 1.7 * s.box.width }
        /// Verso della diagonale: 1 scende andando a destra, -1 sale.
        func slope(_ s: InkStroke) -> CGFloat { let p = s.points[0], q = s.points[s.points.count - 1]; return (q.x - p.x) * (q.y - p.y) > 0 ? 1 : -1 }
        for (bar, other) in [(a, b), (b, a)] where flat(bar) && straight(bar) {
            let o = other.box, y = bar.box.midY
            // Un anello con la stanghetta dentro: theta.
            if let p = other.points.first, let q = other.points.last, hypot(p.x - q.x, p.y - q.y) < 0.3 * o.height, o.height > 0.9 * o.width, o.width > 0.3 * o.height,
               y > o.minY + 0.25 * o.height, y < o.maxY - 0.25 * o.height, bar.box.width > 0.45 * o.width, bar.box.width < 1.6 * o.width, abs(bar.box.midX - o.midX) < 0.3 * o.width {
                return .init(label: "\\theta", cost: 0.02)
            }
            // La stanghetta in cima al 5, fatta dopo.
            if !straight(other), o.height > 1.1 * o.width, y < o.minY + 0.16 * o.height, y > o.minY - 0.2 * o.height, bar.box.width < 1.2 * o.height, bar.box.maxX > o.midX,
               let p = other.points.first, let q = other.points.last, min(p.y, q.y) < o.minY + 0.25 * o.height, max(p.y, q.y) > o.maxY - 0.35 * o.height, (p.y < q.y ? q : p).x < o.midX { return .init(label: "5", cost: 0.05) }
            guard upright(other) else { continue }
            let foot = other.points.max { $0.y < $1.y }?.x ?? o.midX, x = y > o.maxY - 0.2 * o.height ? foot : o.midX, high = (y - o.minY) / max(o.height, 1), side = (x - bar.box.minX) / max(bar.box.width, 1)
            if high > 0.27, high < 0.75, side > 0.22, side < 0.78, straight(other), bar.box.width > 0.5 * o.height, bar.box.width < 2.2 * o.height { return .init(label: "+", cost: 0.012) }
            // Una stanghetta sotto un'asta è il piede dell'1.
            if high > 0.82, high < 1.2, side > 0.18, side < 0.82, bar.box.width < 1.1 * o.height, straight(other) || o.width < 0.5 * o.height { return .init(label: "1", cost: 0.03) }
        }
        // Un angolo aperto con l'asta che lo attraversa a destra: 4.
        for (corner, stem) in [(a, b), (b, a)] where straight(stem) && stem.box.height > 1.5 * stem.box.width && !straight(corner) {
            guard let p = corner.points.first, let q = corner.points.last else { continue }
            let c = corner.box, t = stem.box, left = p.x < q.x ? p : q, right = p.x < q.x ? q : p
            if c.width > 0.35 * t.height, c.height > 0.3 * t.height, c.minY < t.midY, c.maxY < t.maxY - 0.08 * t.height, left.y < right.y - 0.2 * t.height, right.y > c.minY + 0.6 * c.height,
               t.midX > c.minX + 0.4 * c.width, t.midX < c.maxX + 0.1 * c.width, contact(a, b).crosses { return .init(label: "4", cost: 0.03) }
        }
        guard !flat(a), !flat(b), contact(a, b).distance < 0.2 * unit else { return nil }
        let long = a.box.height >= b.box.height ? a : b, short = a.box.height >= b.box.height ? b : a
        if straight(short), slope(long) != slope(short) {
            let both = long.box.intersection(short.box)
            let y = both.isNull ? 0 : (both.midY - long.box.minY) / max(long.box.height, 1)
            if straight(long), short.box.height > 0.6 * long.box.height, y > 0.25, y < 0.75, short.box.maxY > long.box.minY + 0.72 * long.box.height, contact(a, b).crosses { return .init(label: "x", cost: 0.02) }
            // Il tratto corto scende da sinistra e si ferma a metà di quello lungo: y.
            if slope(long) < 0, short.box.height < 0.75 * long.box.height, abs(short.box.minY - long.box.minY) < 0.25 * long.box.height, short.box.midX < long.box.midX + 0.1 * long.box.width,
               short.box.height > 0.25 * long.box.height, long.box.height < 2.2 * unit { return .init(label: "y", cost: 0.025) }
        }
        return nil
    }

    /// Altezza rispetto ai vicini: g, y, q e p scendono sotto la riga, le cifre no; x, s e a sono basse, 5 e 8 alte.
    private func level(_ items: inout [Item], _ unit: CGFloat) {
        func kind(_ label: String) -> Int? {
            if label.count == 1, let c = label.first {
                if c.isNumber || "bdhklFi".contains(c) { return 0 }
                if "acemnorsuvwxz".contains(c) { return 1 }
                if "gqpy".contains(c) { return 2 }
            }
            return nil
        }
        /// Cima e fondo attesi, con la riga a 0 e le maiuscole alte 1.
        let shape: [Int: (top: CGFloat, bottom: CGFloat)] = [0: (1, 0), 1: (0.62, 0), 2: (0.62, -0.4)]
        let order = items.indices.sorted { items[$0].box.minX < items[$1].box.minX }
        let was = items
        for (n, i) in order.enumerated() where Set(items[i].options.prefix(4).compactMap { kind($0.label) }).count > 1 {
            var costs: [Int: (sum: Float, count: Float)] = [:]
            for m in [n - 3, n - 2, n - 1, n + 1, n + 2, n + 3] where order.indices.contains(m) {
                let near = was[order[m]], b = near.box, own = was[i].box
                guard let k = kind(near.label), let s = shape[k], near.options.count < 2 || near.options.first(where: { o in kind(o.label).map { $0 != k } ?? false }).map({ $0.cost - near.options[0].cost > 0.03 }) ?? true else { continue }
                let height = b.height / (s.top - s.bottom), base = b.maxY + s.bottom * height
                // Esponenti e indici hanno un'altra riga: non dicono niente.
                guard height > 0, max(own.minX - b.maxX, b.minX - own.maxX) < 2.6 * unit, own.height > 0.45 * b.height, own.height < 2.2 * b.height, abs(own.midY - b.midY) < 0.42 * height else { continue }
                for (c, t) in shape {
                    let off = abs((base - own.minY) / height - t.top) + abs((base - own.maxY) / height - t.bottom)
                    costs[c, default: (0, 0)].sum += Float(min(off, 1)); costs[c]!.count += 1
                }
            }
            guard let low = costs.values.map({ $0.sum / $0.count }).min() else { continue }
            for o in items[i].options.indices {
                if let c = kind(items[i].options[o].label), let cost = costs[c] { items[i].options[o].cost += 0.12 * (cost.sum / cost.count - low) }
            }
            items[i].options.sort { ($0.cost, $0.label) < ($1.cost, $1.label) }
            items[i].label = items[i].options[0].label
        }
    }

    /// Un segno alto a inizio riga, poi una lettera (di solito tra parentesi) e "=": è il nome della funzione, f(x) =.
    private func nameFunction(_ items: inout [Item], _ unit: CGFloat) {
        guard let first = items.indices.min(by: { items[$0].box.minX < items[$1].box.minX }), let equals = items.indices.filter({ items[$0].label == "=" }).min(by: { items[$0].box.minX < items[$1].box.minX }) else { return }
        let b = items[first].box, best = items[first].options.first?.cost ?? 1
        let between = items.indices.filter { $0 != first && items[$0].box.midX < items[equals].box.minX && items[$0].box.midX > b.minX }
        guard b.height > 1.3 * unit, b.height > 1.15 * b.width, (2...3).contains(between.count),
              between.contains(where: { i in items[i].options.contains { $0.label == "(" || $0.label == ")" } }) else { return }
        let cost = max(0, best - 0.02)
        if let at = items[first].options.firstIndex(where: { $0.label == "f" }) { items[first].options[at].cost = min(items[first].options[at].cost, cost) } else { items[first].options.append(.init(label: "f", cost: cost)) }
        items[first].options.sort { ($0.cost, $0.label) < ($1.cost, $1.label) }
        items[first].label = items[first].options[0].label
    }

    /// Una linea di frazione fatta in due volte, o ripassata a un'estremità, resta una linea sola.
    private func joinBars(_ items: inout [Item], _ unit: CGFloat) {
        var i = 0
        while i < items.count {
            defer { i += 1 }
            let a = items[i].box
            guard items[i].label == "-", a.width > 1.4 * unit, let j = items.indices.first(where: { j in
                let b = items[j].box
                return j != i && ["-", "."].contains(items[j].label) && b.width <= a.width && b.maxX > a.minX - 0.12 * unit && b.minX < a.maxX + 0.12 * unit
                    && b.midY > a.minY - 0.1 * unit && b.midY < a.maxY + 0.1 * unit
            }) else { continue }
            items[i].box = a.union(items[j].box)
            items[i].strokes = (items[i].strokes + items[j].strokes).sorted()
            items.remove(at: j)
            i = -1
        }
    }

    /// Due trattini uguali uno sopra l'altro, senza niente in mezzo, sono un "=".
    private func joinEquals(_ items: inout [Item], _ unit: CGFloat) {
        var i = 0
        while i < items.count {
            defer { i += 1 }
            guard items[i].label == "-", let j = items.indices.first(where: { j in
                let a = items[i].box, b = items[j].box
                return j != i && items[j].label == "-" && min(a.maxX, b.maxX) - max(a.minX, b.minX) > 0.55 * max(a.width, b.width) && abs(a.midY - b.midY) < 0.6 * unit && max(a.width, b.width) < 2.4 * unit && min(a.width, b.width) > 0.5 * max(a.width, b.width)
            }) else { continue }
            items[i].box = items[i].box.union(items[j].box)
            items[i].strokes = (items[i].strokes + items[j].strokes).sorted()
            items[i].label = "="
            items[i].options = [.init(label: "=", cost: 0.01)]
            items.remove(at: j)
            if j < i { i -= 1 }
        }
    }

    private func attachDots(_ items: inout [Item], _ unit: CGFloat) {
        // Il puntino della i, anche se fatto dopo.
        for dot in items.indices.reversed() where items.indices.contains(dot) && items[dot].label == "." {
            let b = items[dot].box
            guard let stem = items.indices.filter({ i in
                let s = items[i].box
                return i != dot && items[i].label != "." && s.height > 0.25 * unit && s.width < 0.75 * s.height && abs(s.midX - b.midX) < 0.35 * unit
                    && b.maxY < s.minY + 0.1 * s.height && s.minY - b.maxY < 0.7 * unit
                    && items[i].options.contains { ["1", "i", "l", "(", ")", "/", "r", "\\int"].contains($0.label) }
            }).min(by: { abs(items[$0].box.midX - b.midX) < abs(items[$1].box.midX - b.midX) }) else { continue }
            items[stem].strokes += items[dot].strokes
            items[stem].box = items[stem].box.union(b)
            items[stem].label = "i"
            items[stem].options = [.init(label: "i", cost: 0.02)]
            items.remove(at: dot)
        }
    }

    /// Le parole del contesto: apici, virgole, valore assoluto, simboli che esistono solo grandi o piccoli.
    private func adjust(_ item: inout Item, _ unit: CGFloat, _ strokes: [InkStroke]) {
        let b = item.box
        guard item.options.count > 1 || item.label == "." else { return }
        if item.label == "." { item.options = [.init(label: ".", cost: 0.02), .init(label: ",", cost: 0.05), .init(label: "\\cdot", cost: 0.05)]; return }
        var options = item.options
        func add(_ label: String, _ cost: Float) {
            if let i = options.firstIndex(where: { $0.label == label }) { options[i].cost = min(options[i].cost, cost) } else { options.append(.init(label: label, cost: cost)) }
        }
        func raise(_ labels: Set<String>, _ extra: Float) { for i in options.indices where labels.contains(options[i].label) { options[i].cost += extra } }
        let tall = b.height / unit
        if tall < 0.45, b.width < 0.22 * unit, b.height > 1.1 * b.width, item.strokes.count == 1, ["1", "/", "(", ")", "l", "\\int", "i", "|"].contains(item.label) { add("'", 0.05); add(",", 0.06); raise(["1", "/", "(", ")", "l", "\\int", "i"], 0.06) }
        if let one = options.first(where: { $0.label == "1" }) ?? options.first(where: { $0.label == "l" }), b.width < 0.3 * b.height { add("|", one.cost + (tall > 1.1 ? 0.02 : 0.05)); add("1", one.cost + 0.03); add("l", one.cost + 0.05) }
        // Integrali, sommatorie e radici sono più grandi delle lettere.
        if b.width < 0.6 * b.height { raise(["\\sqrt"], 0.05) }
        if item.strokes.count > 1 { raise(["m", "n", "w", "u"], 0.03) }
        if tall < 1.15 { raise(["\\int"], 0.05) } else if tall > 1.6 { raise(["1", "f", "s", "5", "/", "l", "t"], tall > 1.8 ? 0.08 : 0.04) }
        if tall < 0.75 { raise(["\\sum"], 0.06) } else if tall > 1.2 { raise(["z", "2", "3", "<", "r", "s", "x"], 0.05) }
        // Le lettere basse non sono mai più alte di tutto il resto: un segno così è una f, una parentesi o un integrale.
        if tall > 1.45 { raise(Self.short, min(0.16, 0.12 * Float(tall - 0.6))); raise(["4", "6", "8", "9", "0", "g", "y", "q"], 0.05) }
        // Lettere quasi uguali a cifre: di solito in una formula c'è la cifra, o la lettera più comune.
        if item.strokes.count == 1 { raise(["i"], 0.08) }
        raise(["o"], 0.12); raise(["q"], 0.02); raise(["l"], 0.05); raise(["g"], 0.02); raise(["\\alpha"], 0.03); raise(["p", "u", "v", "w", "F", "h", "r", "s", "i", "z", "d"], 0.02)
        raise(["\\theta", "\\lambda"], 0.015); raise(["[", "]"], 0.05)
        if let o = item.options.first(where: { $0.label == "o" }) { add("0", o.cost + 0.01) }
        item.options = options.sorted { ($0.cost, $0.label) < ($1.cost, $1.label) }
        item.label = item.options[0].label
    }

    static let short: Set<String> = ["x", "a", "c", "e", "m", "n", "o", "r", "s", "u", "v", "w", "z", "\\alpha", "\\pi"]

    private static let names = ["sin", "sen", "cos", "tan", "ln", "log", "lim", "arcsin", "arccos", "arctan", "arctg", "exp", "sinh", "cosh", "tanh", "max", "min"]

    private struct Word {
        /// Quanto è dubbia (0 = già decisa).
        var cost: Float
        var at: [Int]
        var word: String
        var price: Float
    }

    /// Riconosce le parole (sin, cos, ln, lim…) guardando le lettere vicine sulla stessa riga.
    private func words(_ items: [Item], _ unit: CGFloat) -> [Word] {
        let order = items.indices.sorted { items[$0].box.minX < items[$1].box.minX }
        var used: Set<Int> = [], found: [Word] = [], out: [Word] = []
        for start in order.indices {
            for word in Self.names {
                let letters = word.map(String.init)
                var at: [Int] = [], cost: Float = 0, k = start
                for letter in letters {
                    // Si saltano i simboli di un'altra riga (per esempio quello che sta sotto "lim").
                    if let last = at.last { while k < order.count, !Self.sameRow(items[last].box, items[order[k]].box) || items[order[k]].box.minX - items[last].box.maxX > 0.7 * unit { k += 1; if k - start > 14 { break } } }
                    guard k < order.count else { cost = .infinity; break }
                    let item = items[order[k]]
                    // La l è più alta delle lettere accanto: un 1 piccolo non basta.
                    if at.count == 1, letters[0] == "l", items[at[0]].box.height < 1.15 * item.box.height, letter != "i" { cost = .infinity; break }
                    let one = Self.letterCost(item, letter == "l" && word == "lim" && item.label == "i" ? "i" : letter)
                    guard one < 0.25 else { cost = .infinity; break }
                    cost += one
                    at.append(order[k])
                    k += 1
                }
                if cost.isFinite { found.append(Word(cost: cost, at: at, word: word, price: max(0, cost - 0.06 * Float(letters.count)))) }
            }
        }
        func rank(_ w: Word) -> Float { w.cost - 0.13 * Float(w.at.count) }
        for match in found.sorted(by: { (rank($0), $0.word) < (rank($1), $1.word) }) where rank(match) < 0.15 && used.isDisjoint(with: match.at) {
            used.formUnion(match.at)
            out.append(match)
        }
        return out
    }

    private static func joined(_ items: [Item], _ words: [Word]) -> [Item] {
        var items = items, remove: Set<Int> = []
        for match in words {
            let box = match.at.map { items[$0].box }.reduce(items[match.at[0]].box) { $0.union($1) }
            items[match.at[0]] = Item(strokes: match.at.flatMap { items[$0].strokes }.sorted(), box: box, label: "\\" + match.word, options: [.init(label: "\\" + match.word, cost: match.price)])
            remove.formUnion(match.at.dropFirst())
        }
        return items.indices.filter { !remove.contains($0) }.map { items[$0] }
    }

    private static func sameRow(_ a: CGRect, _ b: CGRect) -> Bool {
        min(a.maxY, b.maxY) - max(a.minY, b.minY) > 0.45 * min(max(a.height, 1), max(b.height, 1))
    }

    private static func letterCost(_ item: Item, _ letter: String) -> Float {
        // Lettere che scritte in fretta si confondono.
        let twins: [String: [String]] = ["s": ["5", "8", "9", "3", "g", "0", "6", "b", "/", "a", "z", "2", "\\theta"], "i": ["1", "l", "/", "r"], "l": ["1", "(", "/", "e", "|", "[", "c", "t", "f", "b", "6", "2", "\\lambda", "\\int"], "o": ["0", "a", "\\theta", "6", "c"], "g": ["9", "y", "q", "8"], "n": ["m", "h", "r", "\\pi", "u", "w"], "c": ["(", "<", "e", "0", "6"], "t": ["f"], "a": ["\\alpha", "o", "9", "u", "d"], "m": ["w", "n", "\\infty", "h", "\\pi"], "x": ["\\times"], "e": ["c", "l"]]
        if let exact = item.options.first(where: { $0.label == letter }) { return max(0, exact.cost - 0.02) }
        for twin in twins[letter] ?? [] { if let near = item.options.first(where: { $0.label == twin }) { return near.cost + 0.05 } }
        return 0.3
    }

    // MARK: Scelta della lettura

    private func choose(_ items: [Item], _ unit: CGFloat) -> (score: Float, reading: InkReading) {
        var labels = items.map(\.label)
        func latex(_ labels: [String]) -> String {
            var ready = items
            for i in ready.indices { ready[i].label = labels[i] }
            return InkLayout(unit: unit).write(ready)
        }
        func price(_ i: Int, _ label: String) -> Float { items[i].options.first { $0.label == label }?.cost ?? 0 }
        var seen: [String: Float] = [:]
        func judge(_ labels: [String]) -> (Float, String) {
            let text = latex(labels)
            let odd = seen[text] ?? Self.oddness(text)
            seen[text] = odd
            return (zip(labels.indices, labels).reduce(0) { $0 + price($1.0, $1.1) } + odd, text)
        }
        var (score, text) = judge(labels)
        var tries = 0
        // Si cambia un simbolo alla volta, poi due insieme, finché la lettura migliora.
        var improved = true
        while improved, tries < 700 {
            improved = false
            for i in items.indices {
                for option in items[i].options where option.label != labels[i] && option.cost < items[i].options[0].cost + 0.16 {
                    var next = labels
                    next[i] = option.label
                    let (s, t) = judge(next)
                    tries += 1
                    if s < score - 0.0001 { (score, text, labels) = (s, t, next); improved = true }
                }
            }
            // Le barre del valore assoluto vanno cambiate a coppie.
            let bars = items.indices.filter { i in labels[i] != "|" && items[i].options.contains { $0.label == "|" } }.sorted { items[$0].box.minX < items[$1].box.minX }
            for (n, i) in bars.enumerated() {
                for j in bars.dropFirst(n + 1) {
                    var next = labels
                    next[i] = "|"; next[j] = "|"
                    let (s, t) = judge(next)
                    tries += 1
                    if s < score - 0.0001 { (score, text, labels) = (s, t, next); improved = true }
                }
            }
            if !improved, (try? GraphParser.parse(text)) == nil {
                let doubtful = items.indices.filter { items[$0].options.count > 1 }.sorted { gap(items[$0]) < gap(items[$1]) }.prefix(8)
                outer: for i in doubtful {
                    for j in doubtful where j > i {
                        for a in items[i].options.prefix(3) {
                            for b in items[j].options.prefix(3) {
                                var next = labels
                                next[i] = a.label; next[j] = b.label
                                let (s, t) = judge(next)
                                tries += 1
                                if s < score - 0.0001 { (score, text, labels) = (s, t, next); improved = true }
                                if tries > 900 { break outer }
                            }
                        }
                    }
                }
            }
        }
        let symbols = items.indices.map { InkReading.Symbol(id: $0, strokes: items[$0].strokes, box: items[$0].box, label: labels[$0], options: items[$0].options) }
            .sorted { $0.box.minX < $1.box.minX }
        return (score, InkReading(latex: text, symbols: symbols, isValid: (try? GraphParser.parse(text)) != nil))
    }

    private func gap(_ item: Item) -> Float { item.options.count > 1 ? item.options[1].cost - item.options[0].cost : 1 }

    /// Sequenze che nessuno scrive: numeri che cominciano con 0, due segni di fila, le lettere di "sin" separate, tante θ.
    private static func spelling(_ latex: String) -> Float {
        let c = Array(latex.utf8)
        func digit(_ i: Int) -> Bool { c.indices.contains(i) && c[i] >= 48 && c[i] <= 57 }
        var cost: Float = 0, thetas = 0, inWord = false
        for i in c.indices {
            let letter = c[i] >= 97 && c[i] <= 122 || c[i] >= 65 && c[i] <= 90
            if c[i] == 92 { inWord = true; if c[i...].starts(with: Array("\\theta".utf8)) { thetas += 1 }; continue }
            if !letter { inWord = false }
            if c[i] == 48, digit(i + 1), !digit(i - 1), i == 0 || c[i - 1] != 46 && c[i - 1] != 44 { cost += 0.15 }
            if c[i] == 45 || c[i] == 43, i + 1 < c.count, c[i + 1] == 45 || c[i + 1] == 43 { cost += c[i] == 45 ? 0.3 : 0.08 }
            if !inWord, c[i] == 105, i + 1 < c.count, c[i + 1] == 110 { cost += 0.15 }
        }
        return cost + 0.06 * Float(max(0, thetas - 1))
    }

    /// Quanto è strana una formula: non valida, lettere rare, parentesi inutili. Sceglie tra letture quasi pari.
    static func oddness(_ latex: String) -> Float {
        guard let statement = try? GraphParser.parse(latex) else { return 1 }
        var cost = spelling(latex)
        func look(_ e: GraphExpr) {
            for name in e.names {
                switch name {
                case "x", "y", "t": break
                case "a", "b", "c", "n", "k", "m": cost += 0.04
                case "q" where e.names.contains("m"): cost += 0.01
                case "h", "r", "q": cost += 0.06
                case "i", "o", "l": cost += 0.2
                default: cost += name.contains("_") ? 0.12 : 0.11
                }
            }
            func walk(_ e: GraphExpr) {
                if case .user(let f, _, _) = e, f != f.lowercased() { cost += 0.05 }
                switch e {
                // 3x sì, x3 no.
                case .mul(let a, .num) where !{ if case .num = a { true } else { false } }(): cost += 0.05
                // 1x, 0x: nessuno lo scrive.
                case .mul(.num(1), _), .mul(.num(0), _): cost += 0.1
                case .pow(_, .num(1)): cost += 0.1
                // 3⁹√x: quel numerino è l'indice della radice.
                case .mul(.pow(_, .num), .call("sqrt", _)): cost += 0.12
                // e, da sola, di solito ha un esponente; e un esponente con la x di solito ha base e, 2 o 10.
                case .mul(.name("e"), .name): cost += 0.06
                case .pow(.num(let n), let p) where !p.names.isEmpty && ![2, 3, 10].contains(n): cost += 0.05
                case .div(let a, .num(0)) where a != .num(0): cost += 0.1
                case .sum(let v, _, _, _), .product(let v, _, _, _): if !["n", "k", "i", "m", "j"].contains(v) { cost += 0.08 } else if v == "m" { cost += 0.02 }
                case .integral(let v, _, _, let body): if !["x", "t", "y", "u", "s"].contains(v) { cost += 0.08 }; if !body.names.isEmpty, !body.uses(v) { cost += 0.05 }
                case .limit(let v, _, _, let body): if !["x", "h", "n", "t", "y"].contains(v) { cost += 0.08 }; if !body.uses(v) { cost += 0.08 }
                case .pow(.num, .name("x")), .pow(.name, .num): cost -= 0.01
                default: break
                }
                e.children.forEach(walk)
            }
            walk(e)
        }
        switch statement {
        case .function(let name, let variable, let e):
            if let name { cost += name == "f" ? -0.11 : ["g", "h"].contains(name) ? -0.08 : ["t", "s"].contains(name) ? 0.04 : name == name.lowercased() ? 0 : -0.03; if variable != "x" { cost += 0.08 } }
            look(e)
        // r = 2cos e: manca l'angolo, quasi sempre una θ letta male.
        case .constant("r", let e): cost += 0.16; look(e)
        case .constant(let name, let e): if !["a", "b", "c", "k", "m", "n"].contains(name) { cost += 0.05 }; look(e)
        case .value(let e):
            cost += 0.02; look(e)
            // Un conto che non ha risultato (ln di un numero negativo…) è quasi sempre una lettura sbagliata.
            if e.names.isEmpty, e.isPlain, let f = try? GraphCompiler.compile(e, variables: ["x"]), f(0).isNaN { cost += 0.2 }
        case .sideways(let e), .polar(let e): cost += 0.03; look(e)
        case .curve(let a, let b): cost += 0.03; look(a); look(b)
        case .relation(let a, _, let b): cost += a.uses("y") || b.uses("y") ? 0.06 : 0.12; look(a); look(b)
        }
        return cost
    }
}

// MARK: - Disposizione

/// Mette in ordine i simboli: chi sta sopra, sotto, dentro o accanto a chi.
nonisolated private struct InkLayout {
    typealias Item = InkReader.Item
    let unit: CGFloat

    func write(_ items: [Item]) -> String {
        var items = items
        // I contenitori (frazioni e radici) dal più largo: quelli dentro si risolvono da soli scrivendo il contenuto.
        while let at = container(items) {
            let c = items[at], b = c.box
            var inside: Set<Int> = []
            var made: Item
            if c.label == "-" {
                let (up, down) = sides(at, items)
                inside = Set(up).union(down)
                let top = write(up.map { items[$0] }), bottom = write(down.map { items[$0] })
                made = c
                made.latex = "\\frac{\(top)}{\(bottom)}"
                made.axis = b.midY
            } else {
                let content = items.indices.filter { i in
                    i != at && items[i].box.midX > b.minX + 0.12 * b.width && items[i].box.midX < b.maxX + 0.1 * unit
                        && items[i].box.midY > b.minY && items[i].box.midY < b.maxY + 0.2 * unit
                }
                // Un numerino sopra la spalla: radice terza, quarta…
                let index = items.indices.filter { i in
                    i != at && !content.contains(i) && Self.rootIndex.contains(items[i].label) && items[i].box.height < 0.75 * b.height
                        && items[i].box.midX > b.minX - 0.35 * unit && items[i].box.midX < b.minX + 0.4 * min(b.width, unit) && items[i].box.midY < b.midY
                }
                let small = content.filter { i in items[i].box.maxX < b.minX + 0.3 * unit && items[i].box.maxY < b.midY }
                inside = Set(content).union(index)
                made = c
                let order = Set(index).union(small)
                made.latex = "\\sqrt" + (order.isEmpty ? "" : "[\(write(order.sorted().map { items[$0] }))]") + "{\(write(content.filter { !order.contains($0) }.map { items[$0] }))}"
                made.axis = nil
            }
            made.box = inside.reduce(b) { $0.union(items[$1].box) }
            made.label = "□"
            items[at] = made
            items = items.indices.filter { !inside.contains($0) }.map { items[$0] }
        }
        return line(operators(items))
    }

    /// Simboli sopra e sotto una linea di frazione.
    private static let rootIndex: Set<String> = ["2", "3", "4", "5", "6", "7", "8", "9", "n"]

    private func sides(_ at: Int, _ items: [Item]) -> ([Int], [Int]) {
        let b = items[at].box
        var up: [Int] = [], down: [Int] = []
        for i in items.indices where i != at {
            let o = items[i].box
            let inside = o.midX > b.minX - 0.12 * unit && o.midX < b.maxX + 0.12 * unit && min(o.maxX, b.maxX) - max(o.minX, b.minX) > 0.4 * o.width
            guard inside || (o.minX > b.minX - 0.1 * unit && o.midX < b.maxX + 0.12 * unit) else { continue }
            if o.midY < b.midY { up.append(i) } else { down.append(i) }
        }
        return (up, down)
    }

    private func container(_ items: [Item]) -> Int? {
        items.indices.filter { i in
            guard items[i].latex == nil else { return false }
            if items[i].label == "\\sqrt" { return true }
            guard items[i].label == "-" else { return false }
            let (up, down) = sides(i, items)
            guard !up.isEmpty, !down.isEmpty else { return false }
            // Il meno di un esponente o tra due estremi non è una frazione: sopra e sotto devono essere vicini.
            let b = items[i].box
            let above = up.map { b.minY - items[$0].box.maxY }.min()!, below = down.map { items[$0].box.minY - b.maxY }.min()!
            return above < 0.9 * unit && below < 0.9 * unit && b.width > 0.35 * unit
        }.max { items[$0].box.width < items[$1].box.width }
    }

    /// Sommatorie, prodotti, limiti e integrali prendono i loro estremi.
    private func operators(_ items: [Item]) -> [Item] {
        var items = items
        while let at = items.indices.filter({ items[$0].latex == nil && ["\\sum", "\\lim", "\\int", "\\pi"].contains(items[$0].label) }).max(by: { items[$0].box.minX < items[$1].box.minX }) {
            let c = items[at], b = c.box
            func chain(_ seeds: [Int], _ row: (CGRect) -> Bool) -> [Int] {
                var out = Set(seeds), grew = !seeds.isEmpty
                while grew {
                    grew = false
                    let box = out.map { items[$0].box }.reduce(items[out.first!].box) { $0.union($1) }
                    for i in items.indices where i != at && !out.contains(i) && row(items[i].box) {
                        let o = items[i].box
                        if max(o.minX - box.maxX, box.minX - o.maxX) < 0.42 * unit { out.insert(i); grew = true }
                    }
                }
                return out.sorted()
            }
            let others = items.indices.filter { $0 != at }
            var high: [Int], low: [Int]
            if c.label == "\\int" {
                let small = 0.62 * b.height
                let near = { (o: CGRect) in o.minX > b.minX - 0.5 * unit && o.minX < b.maxX + 0.45 * unit && o.height < small }
                let top = { (o: CGRect) in o.midY < b.minY + 0.27 * b.height && o.height < small }
                let bottom = { (o: CGRect) in o.midY > b.maxY - 0.27 * b.height && o.height < small }
                high = chain(others.filter { near(items[$0].box) && top(items[$0].box) }, top)
                low = chain(others.filter { near(items[$0].box) && bottom(items[$0].box) }, bottom)
            } else {
                let over = { (o: CGRect) in o.midX > b.minX - 0.3 * unit && o.midX < b.maxX + 0.3 * unit }
                let top = { (o: CGRect) in o.midY < b.minY && b.minY - o.maxY < 0.9 * unit }
                let bottom = { (o: CGRect) in o.midY > b.maxY && o.minY - b.maxY < 0.9 * unit }
                high = c.label == "\\lim" ? [] : chain(others.filter { over(items[$0].box) && top(items[$0].box) }, top)
                low = chain(others.filter { over(items[$0].box) && bottom(items[$0].box) }, bottom)
            }
            var made = c
            if c.label == "\\pi" {
                // Una π con qualcosa sopra e sotto è un prodotto.
                made.latex = high.isEmpty || low.isEmpty ? "\\pi " : "\\prod"
                if high.isEmpty || low.isEmpty { made.label = "x"; items[at] = made; continue }
            } else { made.latex = c.label }
            if !low.isEmpty { made.latex! += "_{\(write(low.map { items[$0] }))}" }
            if !high.isEmpty { made.latex! += "^{\(write(high.map { items[$0] }))}" }
            made.latex! += " "
            made.label = "op"
            made.axis = b.midY
            // Il riquadro resta quello del segno: gli estremi non spostano la riga.
            items[at] = made
            let gone = Set(high).union(low)
            items = items.indices.filter { !gone.contains($0) }.map { items[$0] }
        }
        return items
    }

    private static let low: Set<String> = ["y", "g", "p", "q"]
    private static let middle: Set<String> = ["+", "-", "=", "<", ">", "\\le", "\\ge", "\\to", "\\cdot", "\\infty"]

    /// Riga di base e altezza "da maiuscola" stimate per un simbolo.
    private func metrics(_ item: Item) -> (base: CGFloat, height: CGFloat) {
        let b = item.box
        if item.label == "□" || item.label == "op" {
            if let axis = item.axis { return (axis + 0.45 * unit, unit) }
            return (b.maxY, b.height)
        }
        if Self.low.contains(item.label) { return (b.maxY - 0.38 * b.height, b.height) }
        if InkReader.short.contains(item.label) { return (b.maxY, b.height * 1.5) }
        if item.label == "f" || item.label == "\\int" { return (b.height > 1.35 * unit ? b.maxY - (b.height > 1.9 * unit && item.label == "f" ? 0.38 : 0.25) * b.height : b.maxY, min(b.height, 1.2 * unit)) }
        if ["(", ")", "[", "]", "|"].contains(item.label) { return (b.midY + 0.42 * min(b.height, 1.3 * unit), min(b.height, 1.3 * unit)) }
        if item.label.hasPrefix("\\"), item.label.count > 2, !["\\theta", "\\lambda", "\\sqrt", "\\infty"].contains(item.label) {
            return (item.label.contains("g") ? b.maxY - 0.25 * b.height : b.maxY, b.height)
        }
        return (b.maxY, b.height)
    }

    private enum Place { case line, up, down }

    private func place(_ item: Item, after base: Item) -> Place {
        let m = metrics(base), b = item.box
        let height = max(m.height, 0.4 * unit)
        if Self.middle.contains(item.label) || (item.latex != nil && item.axis != nil) {
            let axis = m.base - 0.42 * height, y = item.axis ?? b.midY
            if y < axis - 0.36 * height { return .up }
            if y > axis + 0.62 * height, b.height < 0.8 * unit { return .down }
            return .line
        }
        if item.label == "." || item.label == "," { return .line }
        if ["(", ")", "[", "]", "|"].contains(item.label) {
            if b.maxY < m.base - 0.3 * height { return .up }
            return b.minY > m.base - 0.4 * height ? .down : .line
        }
        let own = metrics(item)
        // Esponente: finisce ben sopra la riga di base; indice: comincia sotto la metà.
        if own.base < m.base - 0.3 * height, b.midY < m.base - 0.45 * height { return .up }
        if own.base > m.base + 0.2 * height, b.minY > m.base - 0.55 * height, own.height < 0.85 * height { return .down }
        return .line
    }

    private func takesScripts(_ item: Item) -> Bool {
        !Self.middle.contains(item.label) && !["(", "[", ".", ",", "op", "/"].contains(item.label)
    }

    private func line(_ items: [Item]) -> String {
        let sorted = items.sorted { $0.box.minX < $1.box.minX }
        var out: [(item: Item, up: [Item], down: [Item])] = []
        for item in sorted {
            if let last = out.indices.last {
                if item.label == "'" , takesScripts(out[last].item) { out[last].up.append(item); continue }
                if takesScripts(out[last].item) {
                    let place = place(item, after: out[last].item)
                    // Dopo un esponente si resta in alto finché non si torna sulla riga.
                    if place == .up { out[last].up.append(item); continue }
                    if place == .down, out[last].item.label != ")" { out[last].down.append(item); continue }
                }
            }
            out.append((item, [], []))
        }
        // Un esponente fatto solo di un "-" o di un "+" non esiste: quel segno sta sulla riga.
        for i in out.indices.reversed() where !out[i].up.isEmpty && out[i].up.allSatisfy({ Self.middle.contains($0.label) && $0.label != "\\infty" && $0.latex == nil }) {
            let signs = out[i].up
            out[i].up = []
            out.insert(contentsOf: signs.map { ($0, [], []) }, at: i + 1)
        }
        var text = ""
        var bars = 0
        for (index, part) in out.enumerated() {
            let item = part.item
            var piece = item.latex ?? item.label
            if item.latex == nil {
                if piece == "|" { bars += 1; piece = bars % 2 == 1 ? "\\left|" : "\\right|" }
                else if piece == "." {
                    // Punto a metà altezza: per. In basso: virgola dei decimali.
                    let around = [index - 1, index + 1].filter { out.indices.contains($0) }.map { metrics(out[$0].item) }
                    if let m = around.first, item.box.midY < m.base - 0.28 * m.height { piece = "\\cdot " }
                } else if piece == "x", index > 0, index + 1 < out.count, out[index - 1].item.label.first?.isNumber == true, out[index + 1].item.label.first?.isNumber == true, part.up.isEmpty {
                    piece = "\\times "
                } else if piece.hasPrefix("\\") { piece += " " }
            }
            let down = part.down.isEmpty ? "" : "_{\(write(part.down))}"
            let primes = part.up.prefix { $0.label == "'" }.count
            let rest = Array(part.up.dropFirst(primes))
            text += (piece.hasSuffix(" ") && !(down.isEmpty && rest.isEmpty) ? String(piece.dropLast()) : piece) + String(repeating: "'", count: primes) + down
            if !rest.isEmpty { text += "^{\(write(rest))}" }
        }
        return text
    }
}
