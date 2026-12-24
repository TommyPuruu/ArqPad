import SwiftUI

// Geometria delle forme della tela: angoli morbidi, vertici da spostare, linee curve e punte.

/// Come si traccia il bordo o la linea.
nonisolated enum BoardDash: String, Codable, CaseIterable, Identifiable, Sendable {
    case solid, dashed, dotted
    var id: String { rawValue }
    var title: String {
        switch self {
        case .solid: "Continua"
        case .dashed: "Tratteggiata"
        case .dotted: "Punteggiata"
        }
    }

    /// Detto di un bordo invece che di una linea.
    var borderTitle: String { title.dropLast() + "o" }

    func stroke(_ width: CGFloat) -> StrokeStyle {
        let dash: [CGFloat] = switch self {
        case .solid: []
        case .dashed: [width * 3 + 2, width * 2 + 3]
        case .dotted: [0.01, width * 1.4 + 3]
        }
        return StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash)
    }
}

nonisolated enum BoardFill: String, Codable, CaseIterable, Identifiable, Sendable {
    case light, solid, none
    var id: String { rawValue }
    var title: String {
        switch self {
        case .light: "Leggero"
        case .solid: "Pieno"
        case .none: "Nessuno"
        }
    }
}

/// Estremità di una linea.
nonisolated enum BoardCap: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, arrow, triangle, circle, bar
    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "Niente"
        case .arrow: "Freccia"
        case .triangle: "Triangolo"
        case .circle: "Cerchio"
        case .bar: "Trattino"
        }
    }
}

extension BoardItem {
    /// Una forma con angoli da arrotondare o vertici da spostare.
    nonisolated var isFigure: Bool { BoardShape.shapes.contains(shape) }
    nonisolated var strokeWidth: Double { width ?? 2.5 }
    nonisolated var capStart: BoardCap { startCap ?? .none }
    nonisolated var capEnd: BoardCap { endCap ?? (shape == .line ? .none : .arrow) }

    /// Raggio massimo che ha senso per questa misura.
    nonisolated var maxRadius: Double { min(abs(w), abs(h)) / 2 }
    nonisolated var cornerRadius: Double {
        let base: Double = switch shape {
        case .rounded: 32
        case .diamond, .triangle: 16
        default: 12
        }
        return min(radius ?? base, maxRadius)
    }

    /// Ha angoli veri: il cerchio no.
    nonisolated var hasCorners: Bool { isFigure && !isSmooth }
    /// Passa morbido per i suoi punti (un cerchio, anche dopo averlo deformato).
    nonisolated var isSmooth: Bool { shape == .ellipse }

    /// Vertici da 0 a 1 dentro il riquadro: quelli spostati a mano o quelli della forma.
    nonisolated var corners: [CGPoint] {
        if let points, points.count >= 3 { return points }
        switch shape {
        case .diamond: return [CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 0.5), CGPoint(x: 0.5, y: 1), CGPoint(x: 0, y: 0.5)]
        case .triangle: return [CGPoint(x: 0.5, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        case .ellipse:
            return (0..<8).map { i in
                let a = Double(i) * .pi / 4 - .pi / 2
                return CGPoint(x: 0.5 + cos(a) / 2, y: 0.5 + sin(a) / 2)
            }
        default: return [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        }
    }

    /// Vertici sulla tela.
    nonisolated var vertices: [CGPoint] { corners.map { CGPoint(x: x + $0.x * w, y: y + $0.y * h) } }

    /// Mezzo del lato che parte dal vertice `n`, sul contorno.
    nonisolated func sideMiddle(_ n: Int) -> CGPoint {
        let list = vertices, c = list.count, p1 = list[n], p2 = list[(n + 1) % c], mid = BoardGeometry.middle(p1, p2)
        guard isSmooth else { return mid }
        let p0 = list[(n + c - 1) % c], p3 = list[(n + 2) % c], k = 3 / 8 / 5.6
        return CGPoint(x: mid.x + (p2.x - p0.x - p3.x + p1.x) * k, y: mid.y + (p2.y - p0.y - p3.y + p1.y) * k)
    }

    /// Mette i vertici dove si vuole: il riquadro li segue.
    nonisolated mutating func setVertices(_ list: [CGPoint]) {
        let box = BoardGeometry.box(list)
        guard list.count >= 3, box.width >= 8, box.height >= 8 else { return }
        x = box.minX; y = box.minY; w = box.width; h = box.height
        points = list.map { CGPoint(x: ($0.x - box.minX) / box.width, y: ($0.y - box.minY) / box.height) }
    }

    /// Il contorno dentro `r` (la forma occupa tutto il rettangolo).
    nonisolated func outline(in r: CGRect, scale: CGFloat = 1) -> Path {
        let cornerRadius = self.cornerRadius * scale
        if points == nil {
            if shape == .ellipse { return Path(ellipseIn: r) }
            if shape == .rect || shape == .rounded { return Path(roundedRect: r, cornerRadius: min(cornerRadius, min(r.width, r.height) / 2), style: .continuous) }
        }
        let list = corners.map { CGPoint(x: r.minX + $0.x * r.width, y: r.minY + $0.y * r.height) }
        return isSmooth ? BoardGeometry.smooth(list) : BoardGeometry.rounded(list, radius: cornerRadius)
    }
}

nonisolated enum BoardGeometry {
    static func box(_ list: [CGPoint]) -> CGRect {
        let xs = list.map(\.x), ys = list.map(\.y)
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return .null }
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    static func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

    /// Poligono con gli angoli arrotondati: su un lato corto la curva si stringe da sola.
    static func rounded(_ list: [CGPoint], radius: CGFloat) -> Path {
        Path { path in
            let n = list.count
            guard n >= 3 else { return }
            guard radius > 0.5 else { path.addLines(list); path.closeSubpath(); return }
            path.move(to: middle(list[n - 1], list[0]))
            for i in 0..<n {
                let before = list[(i + n - 1) % n], corner = list[i], after = list[(i + 1) % n]
                let a = distance(before, corner), b = distance(corner, after)
                guard a > 0.1, b > 0.1 else { continue }
                let cosine = ((before.x - corner.x) * (after.x - corner.x) + (before.y - corner.y) * (after.y - corner.y)) / (a * b)
                let half = acos(min(1, max(-1, cosine))) / 2
                // La curva può prendersi al massimo metà di ognuno dei due lati.
                let r = min(radius, tan(half) * min(a, b) / 2)
                if r > 0.5, half < .pi / 2 - 0.01 { path.addArc(tangent1End: corner, tangent2End: after, radius: r) } else { path.addLine(to: corner) }
            }
            path.closeSubpath()
        }
    }

    /// Curva chiusa e morbida che passa per tutti i punti.
    static func smooth(_ list: [CGPoint]) -> Path {
        Path { path in
            let n = list.count
            guard n >= 3 else { return }
            path.move(to: list[0])
            for i in 0..<n {
                let p0 = list[(i + n - 1) % n], p1 = list[i], p2 = list[(i + 1) % n], p3 = list[(i + 2) % n]
                path.addCurve(to: p2, control1: CGPoint(x: p1.x + (p2.x - p0.x) / 5.6, y: p1.y + (p2.y - p0.y) / 5.6),
                              control2: CGPoint(x: p2.x - (p3.x - p1.x) / 5.6, y: p2.y - (p3.y - p1.y) / 5.6))
            }
            path.closeSubpath()
        }
    }

    /// La curva leggera delle frecce nuove.
    static let soft = CGPoint(x: 0, y: 0.15)

    /// Il mezzo di una linea curva: `bend.x` lungo la linea, `bend.y` di lato, in parti della sua lunghezza.
    static func bent(_ a: CGPoint, _ b: CGPoint, _ bend: CGPoint) -> CGPoint {
        let mid = middle(a, b), dx = b.x - a.x, dy = b.y - a.y
        return CGPoint(x: mid.x + dx * bend.x + dy * bend.y, y: mid.y + dy * bend.x - dx * bend.y)
    }

    /// Quanto curvare la linea perché il suo mezzo passi per `p`.
    static func bend(_ a: CGPoint, _ b: CGPoint, through p: CGPoint) -> CGPoint? {
        let mid = middle(a, b), dx = b.x - a.x, dy = b.y - a.y, square = dx * dx + dy * dy
        guard square > 1 else { return nil }
        let vx = p.x - mid.x, vy = p.y - mid.y
        return CGPoint(x: min(max((vx * dx + vy * dy) / square, -5), 5), y: min(max((vx * dy - vy * dx) / square, -5), 5))
    }

    /// Punto di controllo della curva che passa per `mid`.
    static func control(_ a: CGPoint, _ mid: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: 2 * mid.x - (a.x + b.x) / 2, y: 2 * mid.y - (a.y + b.y) / 2)
    }

    /// Punti lungo una linea, dritta o curva.
    static func along(_ a: CGPoint, _ bend: CGPoint?, _ b: CGPoint) -> [CGPoint] {
        guard let bend else { return [a, b] }
        let c = control(a, bend, b)
        return (0...24).map { i in
            let t = Double(i) / 24, u = 1 - t
            return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        }
    }

    /// Dove la retta dal centro verso `target` esce dal poligono.
    static func exit(_ list: [CGPoint], from c: CGPoint, toward target: CGPoint) -> CGPoint? {
        let dx = target.x - c.x, dy = target.y - c.y
        var best: CGFloat = 0
        for i in list.indices {
            let p = list[i], q = list[(i + 1) % list.count], ex = q.x - p.x, ey = q.y - p.y
            let cross = dx * ey - dy * ex
            guard abs(cross) > 1e-9 else { continue }
            let t = ((p.x - c.x) * ey - (p.y - c.y) * ex) / cross, s = ((p.x - c.x) * dy - (p.y - c.y) * dx) / cross
            if t > best, s >= -0.001, s <= 1.001 { best = t }
        }
        return best > 0 ? CGPoint(x: c.x + dx * best, y: c.y + dy * best) : nil
    }

    /// Punta di una linea che arriva in `tip` con direzione `angle`: parte da tracciare e parte da riempire.
    static func cap(_ cap: BoardCap, at tip: CGPoint, angle: CGFloat, width: CGFloat, scale: CGFloat) -> (line: Path, solid: Path) {
        var line = Path(), solid = Path()
        let size = (8 + width * 2) * scale
        func at(_ turn: CGFloat, _ length: CGFloat) -> CGPoint { CGPoint(x: tip.x + cos(angle + turn) * length, y: tip.y + sin(angle + turn) * length) }
        switch cap {
        case .none: break
        case .arrow:
            // Le due alette sono un po' curve, come fatte a mano.
            line.move(to: at(2.5, size))
            line.addQuadCurve(to: tip, control: at(2.85, size * 0.45))
            line.addQuadCurve(to: at(-2.5, size), control: at(-2.85, size * 0.45))
        case .triangle:
            line.addLines([at(2.65, size), tip, at(-2.65, size)]); line.closeSubpath()
            solid = line
        case .circle: solid.addEllipse(in: CGRect(x: tip.x - size * 0.42, y: tip.y - size * 0.42, width: size * 0.84, height: size * 0.84))
        case .bar: line.addLines([at(.pi / 2, size * 0.6), at(-.pi / 2, size * 0.6)])
        }
        return (line, solid)
    }
}

#if DEBUG
extension BoardModel {
    /// Prova: forme e linee in tutti gli stili; la scelta e "Modifica forma" cambiano con `state`.
    func demoShapes(_ state: String) {
        defer { showsStyle = CommandLine.arguments.contains("-stile") }
        func put(_ shape: BoardShape, _ x: Double, _ y: Double, _ color: String, _ text: String = "", _ work: (inout BoardItem) -> Void = { _ in }) -> UUID {
            var item = BoardItem(shape: shape, x: x, y: y, w: shape.isLine ? 180 : 170, h: shape.isLine ? -60 : 110, color: color)
            item.text = text
            work(&item)
            insert(item)
            return item.id
        }
        let rect = put(.rect, -400, -300, "blue", "Rettangolo")
        let round = put(.rounded, -190, -300, "green", "Tondo")
        let diamond = put(.diamond, 20, -300, "purple", "Rombo") { $0.dash = .dashed }
        _ = put(.triangle, 230, -300, "orange", "") { $0.dash = .dotted; $0.width = 4 }
        let circle = put(.ellipse, -400, -140, "pink", "Pieno") { $0.fill = .solid }
        let free = put(.rect, -190, -140, "blue", "Libera") { $0.points = [CGPoint(x: 0, y: 0.1), CGPoint(x: 0.7, y: 0), CGPoint(x: 1, y: 0.6), CGPoint(x: 0.5, y: 1), CGPoint(x: 0.1, y: 0.8)]; $0.radius = 20 }
        _ = put(.ellipse, 20, -140, "green", "") { $0.fill = BoardFill.none; $0.width = 6 }
        _ = put(.rect, 230, -140, "gray", "Senza bordo") { $0.noBorder = true }
        _ = put(.arrow, 230, 90, "green") { $0.bend = BoardGeometry.soft }
        let curve = put(.arrow, -400, 90, "blue") { $0.bend = CGPoint(x: 0.05, y: 0.33); $0.dash = .dashed }
        _ = put(.line, -190, 90, "orange") { $0.startCap = .circle; $0.endCap = .triangle; $0.width = 4 }
        _ = put(.line, 20, 90, "purple") { $0.dash = .dotted; $0.width = 6; $0.startCap = .bar; $0.endCap = .bar }
        var link = BoardItem(shape: .link, w: 10, h: 10, color: "gray")
        link.from = diamond; link.to = free; link.bend = BoardGeometry.soft
        insert(link)
        let chosen = ["rect": rect, "tondo": round, "libera": free, "curva": curve, "cerchio": circle][state] ?? rect
        selection = [chosen]
        if state == "libera" || state == "cerchio" { toggleReshape() }
    }
}
#endif
