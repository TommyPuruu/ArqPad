import ImageIO
import PencilKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// Tela infinita, come Freeform: foglietti, testi, forme, linee, collegamenti e immagini messi dove si vuole,
// con l'inchiostro della penna sopra. È una pagina normale: ogni elemento è un blocco (il testo si cerca, si
// sincronizza e finisce nei backup come gli altri) con la posizione in `tableData`; l'inchiostro sta in `inkData`.
// Le coordinate partono dal centro della tela (0, 0).

extension Page {
    /// "board", oppure "board/<sfondo>" (per esempio "board/dots:25").
    var isBoard: Bool { paperRaw == "board" || paperRaw.hasPrefix("board/") }

    var boardPaper: PaperStyle {
        get { PaperStyle(raw: paperRaw.hasPrefix("board/") ? String(paperRaw.dropFirst(6)) : "") }
        set { paperRaw = newValue.isNone ? "board" : "board/" + newValue.raw }
    }

    /// Trasforma una pagina appena creata in una tela vuota.
    func becomeBoard(in context: ModelContext) {
        for block in blocks ?? [] where block.kind != .page && block.text.isEmpty { context.delete(block) }
        boardPaper = PaperStyle(kind: .dots, spacing: 25)
        if icon.isEmpty { icon = "sf:scribble.variable:orange" }
    }
}

// MARK: - Elementi

nonisolated enum BoardShape: String, Codable, CaseIterable, Identifiable, Sendable {
    case note, text, rect, rounded, ellipse, diamond, triangle, line, arrow, link, image, graph
    var id: String { rawValue }

    static let shapes: [BoardShape] = [.rect, .rounded, .ellipse, .diamond, .triangle]
    static let lines: [BoardShape] = [.line, .arrow]

    var title: String {
        switch self {
        case .note: "Foglietto"
        case .text: "Testo"
        case .rect: "Rettangolo"
        case .rounded: "Rettangolo arrotondato"
        case .ellipse: "Cerchio"
        case .diamond: "Rombo"
        case .triangle: "Triangolo"
        case .line: "Linea"
        case .arrow: "Freccia"
        case .link: "Collegamento"
        case .image: "Immagine"
        case .graph: "Grafico"
        }
    }

    var symbol: String {
        switch self {
        case .note: "note.text"
        case .text: "textformat"
        case .rect: "rectangle"
        case .rounded: "app"
        case .ellipse: "circle"
        case .diamond: "diamond"
        case .triangle: "triangle"
        case .line: "line.diagonal"
        case .arrow: "line.diagonal.arrow"
        case .link: "point.topleft.down.to.point.bottomright.curvepath"
        case .image: "photo"
        case .graph: "chart.xyaxis.line"
        }
    }

    /// Definito da due punti: larghezza e altezza possono essere negative.
    var isLine: Bool { self == .line || self == .arrow }
    var hasText: Bool { !isLine && self != .link && self != .image && self != .graph }

    var defaultSize: CGSize {
        switch self {
        case .note: CGSize(width: 200, height: 200)
        case .text: CGSize(width: 260, height: 40)
        case .line, .arrow: CGSize(width: 180, height: -100)
        case .graph: CGSize(width: 380, height: 300)
        default: CGSize(width: 180, height: 120)
        }
    }
}

nonisolated struct BoardItem: Identifiable, Equatable, Codable, Sendable {
    var id = UUID()
    var shape: BoardShape
    var x = 0.0, y = 0.0, w = 0.0, h = 0.0
    var color = "yellow"
    var z = 0.0
    var locked = false
    var size = 18.0
    /// Solo per i collegamenti: elementi uniti.
    var from: UUID?
    var to: UUID?
    // Aspetto: nil = quello di sempre, così le tele già fatte si aprono uguali.
    /// Raggio degli angoli.
    var radius: Double?
    /// Vertici spostati a mano, da 0 a 1 dentro il riquadro.
    var points: [CGPoint]?
    /// Linee curve: quanto il mezzo si allontana dalla linea dritta, in parti della sua lunghezza (lungo la linea e di
    /// lato). Così la curva segue la linea quando si allunga, si gira o si spostano gli elementi uniti.
    var bend: CGPoint?
    var dash: BoardDash?
    var width: Double?
    var fill: BoardFill?
    var noBorder: Bool?
    var startCap: BoardCap?
    var endCap: BoardCap?
    /// Solo per i grafici; le formule stanno anche nel testo, così si cercano.
    var graph: GraphDocument?
    /// Il testo sta in Block.text, non nel JSON della posizione.
    var text = ""

    enum CodingKeys: String, CodingKey { case shape, x, y, w, h, color, z, locked, size, from, to, radius, points, bend, dash, width, fill, noBorder, startCap, endCap, graph }

    init(shape: BoardShape, x: Double = 0, y: Double = 0, w: Double, h: Double, color: String = "yellow") {
        self.shape = shape
        self.x = x; self.y = y; self.w = w; self.h = h
        self.color = color
    }

    /// I valori arrivano anche dalla sincronizzazione: numeri impossibili o enormi non devono bloccare la tela.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys, _ fallback: Double, _ range: ClosedRange<Double>) -> Double {
            guard let v = try? c.decode(Double.self, forKey: key), v.isFinite else { return fallback }
            return min(max(v, range.lowerBound), range.upperBound)
        }
        shape = try c.decode(BoardShape.self, forKey: .shape)
        let limit = Board.half
        x = number(.x, 0, -limit...limit)
        y = number(.y, 0, -limit...limit)
        w = number(.w, 100, -limit...limit)
        h = number(.h, 100, -limit...limit)
        if !shape.isLine { w = max(abs(w), 10); h = max(abs(h), 10) }
        color = (try? c.decode(String.self, forKey: .color)) ?? "yellow"
        z = number(.z, 0, -1e9...1e9)
        locked = (try? c.decode(Bool.self, forKey: .locked)) ?? false
        size = number(.size, 18, 6...200)
        from = try? c.decode(UUID.self, forKey: .from)
        to = try? c.decode(UUID.self, forKey: .to)
        func optional(_ key: CodingKeys, _ range: ClosedRange<Double>) -> Double? { c.contains(key) ? number(key, range.lowerBound, range) : nil }
        radius = optional(.radius, 0...2000)
        width = optional(.width, 0.5...40)
        if let list = try? c.decode([CGPoint].self, forKey: .points), (3...64).contains(list.count), list.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) {
            points = list.map { CGPoint(x: min(max($0.x, 0), 1), y: min(max($0.y, 0), 1)) }
        }
        if let b = try? c.decode(CGPoint.self, forKey: .bend), b.x.isFinite, b.y.isFinite { bend = CGPoint(x: min(max(b.x, -5), 5), y: min(max(b.y, -5), 5)) }
        dash = try? c.decode(BoardDash.self, forKey: .dash)
        fill = try? c.decode(BoardFill.self, forKey: .fill)
        noBorder = try? c.decode(Bool.self, forKey: .noBorder)
        startCap = try? c.decode(BoardCap.self, forKey: .startCap)
        endCap = try? c.decode(BoardCap.self, forKey: .endCap)
        graph = try? c.decode(GraphDocument.self, forKey: .graph)
    }

    var frame: CGRect { CGRect(x: min(x, x + w), y: min(y, y + h), width: abs(w), height: abs(h)) }
    var center: CGPoint { CGPoint(x: x + w / 2, y: y + h / 2) }
    var start: CGPoint { CGPoint(x: x, y: y) }
    var end: CGPoint { CGPoint(x: x + w, y: y + h) }
}

nonisolated enum Board {
    /// Metà del lato della tela: 40.000 punti, una cinquantina di schermi per lato.
    static let half: Double = 20_000
    static let zoom: ClosedRange<CGFloat> = 0.1...4
    static let colors = ["yellow", "orange", "pink", "purple", "blue", "green", "gray"]

    static func title(_ color: String) -> String {
        ["yellow": "Giallo", "orange": "Arancione", "pink": "Rosa", "purple": "Viola", "blue": "Blu", "green": "Verde", "gray": "Grigio"][color] ?? color
    }

    static func color(_ name: String) -> Color {
        switch name {
        case "orange": .orange
        case "pink": .pink
        case "purple": .purple
        case "blue": .blue
        case "green": .green
        case "gray": .gray
        default: .yellow
        }
    }

    /// Punto del bordo dell'elemento sulla retta verso `target`.
    static func edge(_ item: BoardItem, toward target: CGPoint) -> CGPoint {
        let c = item.center, r = item.frame
        let dx = target.x - c.x, dy = target.y - c.y
        guard dx != 0 || dy != 0 else { return c }
        if item.isFigure, item.shape != .ellipse || item.points != nil, let exit = BoardGeometry.exit(item.vertices, from: c, toward: target) { return exit }
        if item.shape == .ellipse {
            let k = 1 / sqrt(pow(dx / max(r.width / 2, 1), 2) + pow(dy / max(r.height / 2, 1), 2))
            return CGPoint(x: c.x + dx * k, y: c.y + dy * k)
        }
        let kx = dx == 0 ? CGFloat.infinity : r.width / 2 / abs(dx), ky = dy == 0 ? CGFloat.infinity : r.height / 2 / abs(dy)
        let k = min(kx, ky)
        return CGPoint(x: c.x + dx * k, y: c.y + dy * k)
    }

    static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
        let t = length == 0 ? 0 : min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length))
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }

    /// Immagine pronta per la tela: al massimo 2400 punti e senza dati nascosti (posizione GPS, modello del telefono…).
    static func prepareImage(_ data: Data) async -> (data: Data, size: CGSize, ext: String)? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2400] as CFDictionary) else { return nil }
            let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
            let output = NSMutableData(), type: UTType = opaque ? .jpeg : .png
            guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            return (output as Data, CGSize(width: image.width, height: image.height), opaque ? "jpg" : "png")
        }.value
    }
}

// MARK: - Modello

/// Riga di allineamento mostrata mentre si sposta un elemento.
struct BoardGuide: Equatable {
    var vertical: Bool
    var at: CGFloat
    var from: CGFloat
    var to: CGFloat
}

@Observable
final class BoardModel {
    let page: Page
    @ObservationIgnored private let context: ModelContext
    /// Chiamata dopo ogni modifica salvata.
    @ObservationIgnored private let onChange: () -> Void
    /// Sull'iPad è quello della tela di PencilKit: "annulla" va indietro nell'ordine vero, tratti ed elementi insieme.
    @ObservationIgnored var undoManager = UndoManager()

    private(set) var items: [BoardItem] = []
    var selection: Set<UUID> = [] {
        didSet {
            if let id = reshaping, selection != [id] { reshaping = nil }
            if selection.isEmpty { showsStyle = false }
        }
    }
    /// Il pannello "Stile" è aperto.
    var showsStyle = false
    var canStyle: Bool { selected.contains { $0.isFigure || $0.shape.isLine || $0.shape == .link } }
    /// Forma di cui si stanno spostando i vertici ("Modifica forma").
    private(set) var reshaping: UUID?
    private(set) var editing: UUID?
    /// Grafico aperto nell'editor.
    var graphEdit: BoardGraphEdit?
    var draft = ""
    private(set) var guides: [BoardGuide] = []
    /// Riquadro di selezione trascinato sul vuoto (Mac).
    private(set) var marquee: CGRect?
    /// Parte di tela da disegnare (più larga dello schermo); cambia di rado, non a ogni fotogramma.
    private(set) var visible: CGRect = .infinite
    /// Scala a cui si disegnano gli elementi: segue lo zoom quando si ferma, così il testo è sempre nitido.
    var renderScale: CGFloat = 1

    @ObservationIgnored private var blocks: [UUID: Block] = [:]
    /// File delle immagini tolte, per poterle ripristinare con "annulla".
    @ObservationIgnored private var files: [UUID: (data: Data?, name: String?)] = [:]
    @ObservationIgnored private var savedStamp: Date?

    var isLocked: Bool { page.isLocked }

    init(page: Page, context: ModelContext, onChange: @escaping () -> Void) {
        self.page = page
        self.context = context
        self.onChange = onChange
        load()
    }

    // MARK: Lettura e scrittura

    private func load() {
        blocks = [:]
        var loaded: [BoardItem] = [], loose = 0.0
        let decoder = JSONDecoder()
        for block in page.sortedBlocks {
            if let data = block.tableData, var item = try? decoder.decode(BoardItem.self, from: data) {
                item.id = block.id
                item.text = block.text
                blocks[block.id] = block
                loaded.append(item)
            } else if block.kind.isTextual, !block.text.isEmpty {
                // Un blocco senza posizione (pagina diventata tela): si mette in fila, non si perde.
                var item = BoardItem(shape: .text, x: -130, y: loose, w: 260, h: 40)
                item.id = block.id
                item.text = block.text
                item.h = Self.textHeight(item)
                loose += item.h + 12
                blocks[block.id] = block
                loaded.append(item)
            }
        }
        items = loaded.sorted { $0.z < $1.z }
        savedStamp = page.updatedAt
    }

    /// La pagina è cambiata da fuori (sincronizzazione): si rilegge.
    func reloadIfChanged() {
        guard page.updatedAt != savedStamp, editing == nil, drag == nil else { return }
        undoManager.removeAllActions(withTarget: self)
        load()
        selection.formIntersection(items.map(\.id))
    }

    private func write(_ old: [BoardItem]) {
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        for item in items where before[item.id] != item || blocks[item.id] == nil {
            let block: Block
            if let known = blocks[item.id] { block = known } else {
                block = Block(kind: item.shape == .image ? .image : .text)
                block.id = item.id
                if let file = files[item.id] { block.fileData = file.data; block.fileName = file.name }
                context.insert(block)
                block.page = page
                blocks[item.id] = block
            }
            if block.text != item.text { block.text = item.text }
            block.sortIndex = item.z
            block.tableData = try? encoder.encode(item)
            block.updatedAt = Date()
        }
        let ids = Set(items.map(\.id))
        for item in old where !ids.contains(item.id) {
            guard let block = blocks.removeValue(forKey: item.id) else { continue }
            if block.fileData != nil { files[item.id] = (block.fileData, block.fileName) }
            context.delete(block)
        }
        onChange()
        savedStamp = page.updatedAt
    }

    /// Esegue una modifica, la salva e la rende annullabile.
    private func change(_ name: String, _ work: () -> Void) {
        guard !isLocked else { return }
        let old = items
        work()
        commit(name, old)
    }

    private func commit(_ name: String, _ old: [BoardItem]) {
        guard old != items else { return }
        write(old)
        undoManager.registerUndo(withTarget: self) { $0.restore(old, name) }
        undoManager.setActionName(name)
    }

    private func restore(_ snapshot: [BoardItem], _ name: String) {
        let old = items
        cancelEditing()
        items = snapshot
        selection.formIntersection(snapshot.map(\.id))
        commit(name, old)
    }

    func fileData(_ id: UUID) -> Data? { blocks[id]?.fileData }

    // MARK: Geometria

    func item(_ id: UUID?) -> BoardItem? { id.flatMap { id in items.first { $0.id == id } } }
    var selected: [BoardItem] { items.filter { selection.contains($0.id) } }

    /// Inizio e fine di una linea o di un collegamento (nil se uno dei due elementi non c'è più).
    func ends(_ item: BoardItem) -> (CGPoint, CGPoint)? {
        guard item.shape == .link else { return (item.start, item.end) }
        guard let a = self.item(item.from), let b = self.item(item.to) else { return nil }
        guard let bend = item.bend else { return (Board.edge(a, toward: b.center), Board.edge(b, toward: a.center)) }
        // Curvo: esce dai due elementi nella direzione della curva.
        let toward = BoardGeometry.bent(a.center, b.center, CGPoint(x: bend.x * 2, y: bend.y * 2))
        return (Board.edge(a, toward: toward), Board.edge(b, toward: toward))
    }

    /// Punto di mezzo di una linea curva (nil se è dritta).
    func middle(_ item: BoardItem) -> CGPoint? {
        guard let bend = item.bend, let (a, b) = base(item) else { return nil }
        return BoardGeometry.bent(a, b, bend)
    }

    /// La linea dritta da cui si misura la curva: per un collegamento va da centro a centro.
    private func base(_ item: BoardItem) -> (CGPoint, CGPoint)? {
        guard item.shape == .link else { return (item.start, item.end) }
        guard let a = self.item(item.from), let b = self.item(item.to) else { return nil }
        return (a.center, b.center)
    }

    func bounds(_ item: BoardItem) -> CGRect {
        guard item.shape == .link || item.shape.isLine else { return item.frame }
        guard let (a, b) = ends(item) else { return .null }
        return BoardGeometry.box(BoardGeometry.along(a, middle(item), b))
    }

    /// Rettangolo che contiene tutto (gli elementi; l'inchiostro lo aggiunge chi lo conosce).
    var contentBounds: CGRect { items.reduce(CGRect.null) { $0.union(bounds($1)) } }

    var selectionBounds: CGRect { selected.reduce(CGRect.null) { $0.union(bounds($1)) } }

    /// Elementi da disegnare: solo quelli vicini allo schermo.
    var shown: [BoardItem] {
        items.filter { selection.contains($0.id) || bounds($0).insetBy(dx: -30, dy: -30).intersects(visible) }
    }

    /// Chi mostra la tela la chiama mentre si scorre: si ricalcola solo quando lo schermo esce dalla zona già disegnata.
    func show(_ rect: CGRect) {
        guard !visible.contains(rect) || visible.width > rect.width * 4 || visible.isInfinite else { return }
        visible = rect.insetBy(dx: -rect.width * 0.75, dy: -rect.height * 0.75)
    }

    func hit(_ p: CGPoint, tolerance: CGFloat) -> BoardItem? {
        items.last { item in
            if item.shape.isLine || item.shape == .link {
                guard let (a, b) = ends(item) else { return false }
                let line = BoardGeometry.along(a, middle(item), b)
                return zip(line, line.dropFirst()).contains { Board.distance(p, $0, $1) <= tolerance + item.strokeWidth / 2 }
            }
            return item.frame.insetBy(dx: -tolerance / 3, dy: -tolerance / 3).contains(p)
        }
    }

    // MARK: Tocchi

    func tap(_ p: CGPoint, tolerance: CGFloat, extend: Bool = false) {
        endEditing()
        // Un tocco su un punto della forma scelta non toglie la scelta, anche se cade appena fuori.
        if !extend, let (_, id) = handle(at: p, tolerance: tolerance), hit(p, tolerance: tolerance).map({ $0.id == id }) ?? true { return }
        guard let item = hit(p, tolerance: tolerance) else { if !extend { selection = [] }; return }
        if extend {
            if selection.remove(item.id) == nil { selection.insert(item.id) }
        } else {
            selection = [item.id]
        }
    }

    /// Tocco veloce con il dito: chiude il testo e toglie la scelta, ma non sceglie nulla.
    func quickTap(_ p: CGPoint, tolerance: CGFloat) {
        endEditing()
        if handle(at: p, tolerance: tolerance) != nil || hit(p, tolerance: tolerance).map({ selection.contains($0.id) }) == true { return }
        if !selection.isEmpty { selection = [] }
    }

    /// Dito fermo su un elemento: lo sceglie, e da lì lo si può spostare. Falso sul vuoto.
    func press(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        guard !isLocked, editing == nil else { return false }
        if handle(at: p, tolerance: tolerance) == nil {
            guard let item = hit(p, tolerance: tolerance) else { return false }
            if !selection.contains(item.id) { selection = [item.id] }
        }
        beginDrag(p, tolerance: tolerance)
        return true
    }

    /// Doppio tocco: scrive dentro l'elemento; sul vuoto crea un testo.
    func doubleTap(_ p: CGPoint, tolerance: CGFloat) {
        endEditing()
        // Su un punto: il vertice si toglie, la linea torna dritta, gli angoli tornano quelli di prima.
        if let (handle, id) = handle(at: p, tolerance: tolerance), let i = items.firstIndex(where: { $0.id == id }) {
            switch handle {
            case .vertex(let n):
                guard items[i].vertices.count > 3 else { return }
                change("Togli il punto") { var list = items[i].vertices; list.remove(at: n); items[i].setVertices(list) }
                return
            case .bend: change("Raddrizza") { items[i].bend = nil }; return
            case .radius: change("Angoli") { items[i].radius = nil }; return
            case .size, .side: break
            }
        }
        if let item = hit(p, tolerance: tolerance) {
            selection = [item.id]
            beginEditing(item.id)
        } else {
            add(.text, at: p, edit: true)
        }
    }

    /// Punti da trascinare. `size`: -1, 0, 1 su ogni asse (le linee hanno solo i due estremi); `radius` arrotonda gli angoli;
    /// `bend` curva una linea; `vertex` e `side` cambiano la forma (da un lato nasce un punto nuovo).
    enum Handle: Hashable {
        case size(Int, Int), radius, bend, vertex(Int), side(Int)

        /// Non cambia la misura ma la forma: si vede con il colore dell'accento.
        var isShaping: Bool { self == .radius || self == .bend }
    }

    func handles(_ item: BoardItem) -> [(Handle, CGPoint)] {
        if item.locked { return [] }
        if item.shape == .link || item.shape.isLine {
            guard let (a, b) = ends(item) else { return [] }
            let mid = (Handle.bend, middle(item) ?? BoardGeometry.middle(a, b))
            return item.shape == .link ? [mid] : [(.size(-1, -1), a), (.size(1, 1), b), mid]
        }
        let round: [(Handle, CGPoint)] = item.hasCorners ? [(.radius, radiusHandle(item))] : []
        if reshaping == item.id {
            let list = item.vertices
            let sides = list.count >= 24 ? [] : list.indices.map { (Handle.side($0), item.sideMiddle($0)) }
            return list.indices.map { (Handle.vertex($0), list[$0]) } + round + sides
        }
        // Le immagini si ingrandiscono solo dagli angoli, in proporzione.
        var out: [(Handle, CGPoint)] = []
        for dx in -1...1 { for dy in -1...1 where (dx, dy) != (0, 0) && (item.shape != .image || dx != 0 && dy != 0) {
            out.append((.size(dx, dy), CGPoint(x: item.x + item.w * Double(dx + 1) / 2, y: item.y + item.h * Double(dy + 1) / 2)))
        } }
        return out + round
    }

    #if os(macOS)
    private static let gap: CGFloat = 20
    #else
    private static let gap: CGFloat = 34
    #endif

    /// Il punto verde: dal primo angolo verso il centro, tanto più dentro quanto più l'angolo è tondo.
    private func radiusHandle(_ item: BoardItem) -> CGPoint {
        let v = item.vertices[0], u = Self.inward(item)
        let d = Self.gap / max(renderScale, 0.05) + item.cornerRadius
        // Mai oltre il centro: su una forma piccola resterebbe fuori.
        let k = min(d, max(BoardGeometry.distance(v, item.center) * 0.92, 1))
        return CGPoint(x: v.x + u.x * k, y: v.y + u.y * k)
    }

    private static func inward(_ item: BoardItem) -> CGPoint {
        let v = item.vertices[0], c = item.center, d = max(BoardGeometry.distance(v, c), 0.001)
        return CGPoint(x: (c.x - v.x) / d, y: (c.y - v.y) / d)
    }

    var canReshape: Bool { selected.count == 1 && selected[0].isFigure && !selected[0].locked }

    func toggleReshape() {
        endEditing()
        reshaping = reshaping == nil && canReshape ? selected[0].id : nil
    }

    func resetShape() {
        reshaping = nil
        edit("Forma originale") { $0.points = nil; $0.radius = nil }
    }

    private enum Drag {
        case move(start: CGPoint, old: [BoardItem])
        case resize(Handle, id: UUID, start: CGPoint, old: [BoardItem])
        case marquee(start: CGPoint, selection: Set<UUID>)
    }
    @ObservationIgnored private var drag: Drag?

    private func handle(at p: CGPoint, tolerance: CGFloat) -> (Handle, UUID)? {
        guard selection.count == 1, let item = selected.first else { return nil }
        return handles(item)
            .map { ($0.0, hypot($0.1.x - p.x, $0.1.y - p.y)) }
            .filter { $0.1 <= tolerance }.min { $0.1 < $1.1 }.map { ($0.0, item.id) }
    }

    /// Trascinando da qui si muove un elemento (e non la tela)?
    /// `onlySelected`: con il dito si trascina solo quello già scelto, così scorrendo non si sposta niente per sbaglio.
    func canDrag(_ p: CGPoint, tolerance: CGFloat, onlySelected: Bool = false) -> Bool {
        guard !isLocked, editing == nil else { return false }
        if handle(at: p, tolerance: tolerance) != nil { return true }
        guard let item = hit(p, tolerance: tolerance) else { return false }
        return !item.locked && item.shape != .link && (!onlySelected || selection.contains(item.id))
    }

    func beginDrag(_ p: CGPoint, tolerance: CGFloat, extend: Bool = false, marquee allowsMarquee: Bool = false) {
        endEditing()
        guard !isLocked else { return }
        if let (handle, id) = handle(at: p, tolerance: tolerance) {
            drag = .resize(handle, id: id, start: p, old: items)
        } else if let item = hit(p, tolerance: tolerance), item.shape != .link {
            if !selection.contains(item.id) { selection = extend ? selection.union([item.id]) : [item.id] }
            if !item.locked { drag = .move(start: p, old: items) }
        } else if allowsMarquee {
            if !extend { selection = [] }
            drag = .marquee(start: p, selection: selection)
        }
    }

    /// `snap`: distanza entro cui ci si allinea agli altri elementi (0 = mai).
    func updateDrag(_ p: CGPoint, snap: CGFloat, proportional: Bool = false) {
        switch drag {
        case .move(let start, let old):
            var dx = p.x - start.x, dy = p.y - start.y
            let moving = old.filter { selection.contains($0.id) && !$0.locked && $0.shape != .link }
            guard !moving.isEmpty else { return }
            let box = moving.reduce(CGRect.null) { $0.union($1.frame) }
            let (sx, sy, lines) = align(box.offsetBy(dx: dx, dy: dy), excluding: Set(moving.map(\.id)), reach: snap)
            dx += sx; dy += sy
            if guides != lines { guides = lines }
            let ids = Set(moving.map(\.id))
            items = old.map { item in
                guard ids.contains(item.id) else { return item }
                var new = item
                new.x = Self.clamp(item.x + dx)
                new.y = Self.clamp(item.y + dy)
                return new
            }
        case .resize(let handle, let id, let start, let old):
            guard let i = old.firstIndex(where: { $0.id == id }) else { return }
            var item = old[i]
            let dx = p.x - start.x, dy = p.y - start.y
            switch handle {
            case .radius:
                let u = Self.inward(item)
                // Relativo a dove si è preso: anche se il punto era fermo al centro, si muove subito.
                item.radius = min(max(item.cornerRadius + dx * u.x + dy * u.y, 0), item.maxRadius)
            case .bend:
                guard let (a, b) = base(item), let ends = ends(item) else { return }
                let old = middle(item) ?? BoardGeometry.middle(ends.0, ends.1), now = CGPoint(x: old.x + dx, y: old.y + dy)
                // Vicino alla linea dritta ci si appoggia sopra.
                item.bend = Board.distance(now, a, b) < max(4, snap) ? nil : BoardGeometry.bend(a, b, through: now)
            case .vertex(let n):
                var list = item.vertices
                guard list.indices.contains(n) else { return }
                list[n] = magnet(CGPoint(x: list[n].x + dx, y: list[n].y + dy), list, n, snap)
                item.setVertices(list)
            case .side(let n):
                var list = item.vertices
                guard list.indices.contains(n) else { return }
                let mid = item.sideMiddle(n)
                list.insert(CGPoint(x: mid.x + dx, y: mid.y + dy), at: n + 1)
                item.setVertices(list)
            case .size(let hx, let hy):
            if item.shape.isLine {
                if hx < 0 { item.x += dx; item.y += dy; item.w -= dx; item.h -= dy } else { item.w += dx; item.h += dy }
            } else {
                let least = item.shape == .graph ? 140.0 : item.shape == .text ? 30.0 : 24.0
                var w = max(least, item.w + dx * Double(hx)), h = max(least, item.h + dy * Double(hy))
                if item.shape == .image || proportional, hx != 0, hy != 0 {
                    let k = max(w / item.w, h / item.h)
                    w = item.w * k; h = item.h * k
                }
                if hx < 0 { item.x += item.w - w }
                if hy < 0 { item.y += item.h - h }
                item.w = w; item.h = h
            }
            }
            items[i] = item
        case .marquee(let start, let before):
            let rect = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
            marquee = rect
            let now = before.union(items.filter { bounds($0).intersects(rect) }.map(\.id))
            if now != selection { selection = now }
        case nil: break
        }
    }

    /// Un vertice si allinea in orizzontale e in verticale agli altri.
    private func magnet(_ p: CGPoint, _ list: [CGPoint], _ skip: Int, _ reach: CGFloat) -> CGPoint {
        var out = p
        for (i, q) in list.enumerated() where i != skip {
            if abs(q.x - p.x) < reach { out.x = q.x }
            if abs(q.y - p.y) < reach { out.y = q.y }
        }
        return out
    }

    /// Annulla il trascinamento in corso: tutto torna com'era prima.
    func cancelDrag() {
        switch drag {
        case .move(_, let old), .resize(_, _, _, let old): items = old
        default: break
        }
        drag = nil
        marquee = nil
        guides = []
    }

    func endDrag() {
        switch drag {
        case .move(_, let old): commit("Sposta", old)
        case .resize(let handle, let id, _, let old):
            fitText(id)
            commit(handle.isShaping || reshaping != nil ? "Modifica forma" : "Ridimensiona", old)
        default: break
        }
        drag = nil
        marquee = nil
        guides = []
    }

    private static func clamp(_ v: Double) -> Double { min(max(v, -Board.half + 100), Board.half - 100) }

    /// Allineamento ai bordi e ai centri degli elementi vicini.
    private func align(_ box: CGRect, excluding: Set<UUID>, reach: CGFloat) -> (CGFloat, CGFloat, [BoardGuide]) {
        guard reach > 0 else { return (0, 0, []) }
        var bestX: (CGFloat, CGFloat, CGRect)?, bestY: (CGFloat, CGFloat, CGRect)?
        for item in items where !excluding.contains(item.id) && !item.shape.isLine && item.shape != .link {
            let f = item.frame
            guard f.intersects(visible) else { continue }
            for a in [box.minX, box.midX, box.maxX] {
                for b in [f.minX, f.midX, f.maxX] where abs(b - a) < min(reach, abs(bestX?.0 ?? .infinity)) { bestX = (b - a, b, f) }
            }
            for a in [box.minY, box.midY, box.maxY] {
                for b in [f.minY, f.midY, f.maxY] where abs(b - a) < min(reach, abs(bestY?.0 ?? .infinity)) { bestY = (b - a, b, f) }
            }
        }
        let moved = box.offsetBy(dx: bestX?.0 ?? 0, dy: bestY?.0 ?? 0)
        var lines: [BoardGuide] = []
        if let bestX { lines.append(BoardGuide(vertical: true, at: bestX.1, from: min(moved.minY, bestX.2.minY), to: max(moved.maxY, bestX.2.maxY))) }
        if let bestY { lines.append(BoardGuide(vertical: false, at: bestY.1, from: min(moved.minX, bestY.2.minX), to: max(moved.maxX, bestY.2.maxX))) }
        return (bestX?.0 ?? 0, bestY?.0 ?? 0, lines)
    }

    // MARK: Testo

    func beginEditing(_ id: UUID) {
        if let item = item(id), item.shape == .graph, !isLocked, !item.locked { graphEdit = BoardGraphEdit(item: id); return }
        guard !isLocked, let item = item(id), item.shape.hasText, !item.locked else { return }
        draft = item.text
        editing = id
    }

    private func cancelEditing() { editing = nil; draft = "" }

    func endEditing() {
        guard let id = editing else { return }
        let text = draft
        cancelEditing()
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        // Una casella di testo lasciata vuota non serve a niente.
        if items[i].shape == .text, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            change("Testo") { items.remove(at: i); selection.remove(id) }
            return
        }
        change("Testo") {
            items[i].text = text
            fitText(id)
        }
    }

    /// L'elemento cresce se il testo non ci sta (la casella di testo si adatta anche in meno).
    private func fitText(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].shape == .text || items[i].shape == .note else { return }
        let needed = Self.textHeight(items[i])
        if items[i].shape == .text || needed > items[i].h { items[i].h = needed }
    }

    static func inset(_ shape: BoardShape) -> CGFloat {
        switch shape {
        case .text: 4
        case .note: 14
        case .ellipse, .diamond, .triangle: 26
        default: 12
        }
    }

    private static func textHeight(_ item: BoardItem) -> Double {
        let pad = inset(item.shape)
        let text = item.text.isEmpty ? " " : item.text.hasSuffix("\n") ? item.text + " " : item.text
        let box = (text as NSString).boundingRect(with: CGSize(width: max(10, item.w - pad * 2), height: 100_000),
                                                  options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                  attributes: [.font: PlatformFont.systemFont(ofSize: item.size)], context: nil)
        return ceil(box.height) + pad * 2 + 4
    }

    // MARK: Comandi

    private var top: Double { (items.map(\.z).max() ?? 0) + 1 }

    /// Aggiunge un elemento con il centro in `p`.
    func add(_ shape: BoardShape, at p: CGPoint, edit: Bool = false) {
        guard !isLocked else { return }
        endEditing()
        // Un grafico comincia dalle formule: prima l'editor, poi l'elemento.
        if shape == .graph { graphEdit = BoardGraphEdit(at: p); return }
        let size = shape.defaultSize
        var item = BoardItem(shape: shape, x: p.x - size.width / 2, y: p.y - size.height / 2, w: size.width, h: size.height,
                             color: shape == .note ? "yellow" : shape == .text ? "gray" : "blue")
        if shape == .arrow { item.bend = BoardGeometry.soft }
        // Non esattamente sopra un altro appena inserito.
        while items.contains(where: { abs($0.x - item.x) < 8 && abs($0.y - item.y) < 8 }) { item.x += 24; item.y += 24 }
        item.z = top
        change(shape.title) { items.append(item) }
        selection = [item.id]
        if edit { beginEditing(item.id) }
    }

    /// Una casella con del testo già pronto (incollato).
    func addText(_ text: String, at p: CGPoint) {
        guard !isLocked else { return }
        endEditing()
        var item = BoardItem(shape: .text, x: p.x, y: p.y, w: 320, h: 40, color: "gray")
        item.text = text
        item.h = Self.textHeight(item)
        item.z = top
        change("Testo") { items.append(item) }
        selection = [item.id]
    }

    /// Salva quello che si è fatto nell'editor: un grafico nuovo, cambiato, o tolto se è rimasto vuoto.
    func save(_ document: GraphDocument, _ edit: BoardGraphEdit) {
        guard !isLocked else { return }
        if let id = edit.item {
            guard let i = items.firstIndex(where: { $0.id == id }) else { return }
            change("Grafico") {
                if document.items.isEmpty { items.remove(at: i); selection.remove(id) } else { items[i].graph = document; items[i].text = document.text }
            }
            return
        }
        guard !document.items.isEmpty else { return }
        let size = BoardShape.graph.defaultSize
        var item = BoardItem(shape: .graph, x: edit.at.x - size.width / 2, y: edit.at.y - size.height / 2, w: size.width, h: size.height, color: "blue")
        while items.contains(where: { abs($0.x - item.x) < 8 && abs($0.y - item.y) < 8 }) { item.x += 24; item.y += 24 }
        item.graph = document
        item.text = document.text
        item.z = top
        change("Grafico") { items.append(item) }
        selection = [item.id]
    }

    #if DEBUG
    func insert(_ item: BoardItem) { change("Prova") { var item = item; item.z = top; items.append(item) } }
    #endif

    func addImage(_ data: Data, size: CGSize, name: String, at p: CGPoint) {
        guard !isLocked, size.width > 0, size.height > 0 else { return }
        let k = min(1, 360 / max(size.width, size.height)), w = size.width * k, h = size.height * k
        var item = BoardItem(shape: .image, x: p.x - w / 2, y: p.y - h / 2, w: w, h: h, color: "gray")
        item.z = top
        files[item.id] = (data, name)
        change("Immagine") { items.append(item) }
        selection = [item.id]
    }

    var canConnect: Bool { selected.filter { !$0.shape.isLine && $0.shape != .link }.count == 2 }

    /// Una freccia tra i due elementi scelti: li segue quando si spostano.
    func connect() {
        let pair = selected.filter { !$0.shape.isLine && $0.shape != .link }
        guard pair.count == 2 else { return }
        var link = BoardItem(shape: .link, w: 10, h: 10, color: "gray")
        link.from = pair[0].id
        link.to = pair[1].id
        link.bend = BoardGeometry.soft
        link.z = (items.map(\.z).min() ?? 0) - 1
        change("Collegamento") { items.insert(link, at: 0) }
        selection = [link.id]
    }

    func delete() {
        guard editing == nil else { return }
        let gone = Set(selected.filter { !$0.locked }.map(\.id))
        guard !gone.isEmpty else { return }
        change("Elimina") {
            items.removeAll { item in
                gone.contains(item.id) || item.shape == .link && [item.from, item.to].contains { $0.map(gone.contains) ?? true }
            }
        }
        selection.subtract(gone)
    }

    func duplicate() {
        let source = selected
        guard !source.isEmpty else { return }
        let ids = Dictionary(uniqueKeysWithValues: source.map { ($0.id, UUID()) })
        change("Duplica") {
            var z = top
            for var item in source {
                let old = item.id
                if item.shape == .link {
                    // Un collegamento si copia solo insieme ai suoi due elementi.
                    guard let a = item.from.flatMap({ ids[$0] }), let b = item.to.flatMap({ ids[$0] }) else { continue }
                    item.from = a; item.to = b
                }
                item.id = ids[old] ?? UUID()
                item.x += 24; item.y += 24
                item.z = z; z += 1
                if let block = blocks[old], block.fileData != nil { files[item.id] = (block.fileData, block.fileName) }
                items.append(item)
            }
        }
        selection = Set(ids.values).intersection(items.map(\.id))
    }

    private func edit(_ name: String, _ work: (inout BoardItem) -> Void) {
        change(name) { for i in items.indices where selection.contains(items[i].id) { work(&items[i]) } }
    }

    func setColor(_ color: String) { edit("Colore") { $0.color = color } }

    func setDash(_ dash: BoardDash) { edit("Tratto") { $0.dash = dash == .solid ? nil : dash; $0.noBorder = nil } }
    func setWidth(_ width: Double) { edit("Spessore") { $0.width = width; $0.noBorder = nil } }
    func setFill(_ fill: BoardFill) { edit("Riempimento") { $0.fill = fill == .light ? nil : fill; if fill == .none { $0.noBorder = nil } } }
    func setBorder(_ on: Bool) { edit("Bordo") { $0.noBorder = on ? nil : true; if !on, $0.fill == BoardFill.none { $0.fill = nil } } }
    /// Quanto è curva una linea: 0 è dritta. Se era già curva resta dalla stessa parte.
    func setCurve(_ amount: Double) {
        edit("Curva") { item in
            guard item.shape.isLine || item.shape == .link else { return }
            let side = (item.bend?.y ?? 1) < 0 ? -1.0 : 1.0
            item.bend = amount == 0 ? nil : CGPoint(x: 0, y: amount * side)
        }
    }

    func flipCurve() { edit("Curva") { if let bend = $0.bend { $0.bend = CGPoint(x: bend.x, y: -bend.y) } } }

    func setCap(_ cap: BoardCap, end: Bool) { edit("Estremità") { if end { $0.endCap = cap } else { $0.startCap = cap } } }

    func changeTextSize(_ step: Double) {
        edit("Dimensione del testo") { if $0.shape.hasText { $0.size = min(96, max(10, ($0.size * (step > 0 ? 1.2 : 1 / 1.2)).rounded())) } }
        let old = items
        for id in selection { fitText(id) }
        if old != items { write(old) }
    }

    func toggleLock() {
        let lock = selected.contains { !$0.locked }
        edit(lock ? "Blocca" : "Sblocca") { $0.locked = lock }
    }

    func bringToFront() { restack(front: true) }
    func sendToBack() { restack(front: false) }

    private func restack(front: Bool) {
        change(front ? "Porta davanti" : "Porta dietro") {
            let count = Double(selection.count)
            var z = front ? top : (items.map(\.z).min() ?? 0) - count
            for i in items.indices where selection.contains(items[i].id) { items[i].z = z; z += 1 }
            items.sort { $0.z < $1.z }
        }
    }

    enum Alignment: String, CaseIterable, Identifiable {
        case left, centerX, right, top, centerY, bottom
        var id: String { rawValue }
        var title: String {
            switch self {
            case .left: "A sinistra"; case .centerX: "Al centro"; case .right: "A destra"
            case .top: "In alto"; case .centerY: "A metà"; case .bottom: "In basso"
            }
        }
        var symbol: String {
            switch self {
            case .left: "align.horizontal.left"; case .centerX: "align.horizontal.center"; case .right: "align.horizontal.right"
            case .top: "align.vertical.top"; case .centerY: "align.vertical.center"; case .bottom: "align.vertical.bottom"
            }
        }
    }

    func align(_ to: Alignment) {
        let box = selectionBounds
        edit("Allinea") { item in
            guard item.shape != .link, !item.locked else { return }
            let f = item.frame
            switch to {
            case .left: item.x += box.minX - f.minX
            case .centerX: item.x += box.midX - f.midX
            case .right: item.x += box.maxX - f.maxX
            case .top: item.y += box.minY - f.minY
            case .centerY: item.y += box.midY - f.midY
            case .bottom: item.y += box.maxY - f.maxY
            }
        }
    }

    func nudge(_ dx: Double, _ dy: Double) {
        edit("Sposta") { if !$0.locked { $0.x = Self.clamp($0.x + dx); $0.y = Self.clamp($0.y + dy) } }
    }

    func selectAll() { endEditing(); selection = Set(items.map(\.id)) }

    // MARK: PDF

    /// Tutta la tela su un foglio grande quanto il contenuto, con i colori chiari.
    func pdf() async -> Data? {
        endEditing()
        var graphs: [UUID: BoardGraph.Ready] = [:]
        for item in items where item.shape == .graph { graphs[item.id] = await BoardGraph.prepare(item, dark: false) }
        let drawing = page.inkData.flatMap { try? PKDrawing(data: $0) }
        var box = contentBounds
        if let drawing, !drawing.strokes.isEmpty { box = box.union(drawing.bounds) }
        guard !box.isNull else { return nil }
        box = box.insetBy(dx: -40, dy: -40)
        var ink: CGImage?
        if let drawing, !drawing.strokes.isEmpty {
            // Con una tela enorme l'inchiostro si disegna meno fitto, per non esaurire la memoria.
            let scale = min(3, 8000 / max(box.width, box.height))
            #if os(macOS)
            NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
                ink = drawing.image(from: box, scale: scale).cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
            #else
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent { ink = drawing.image(from: box, scale: scale).cgImage }
            #endif
        }
        let view = ZStack(alignment: .topLeading) {
            Color.white
            ForEach(items) { BoardItemView(item: $0, ends: self.ends($0), mid: self.middle($0), data: self.fileData($0.id), scale: 1, immediate: true, graph: graphs[$0.id]) }
                .offset(x: -box.minX, y: -box.minY)
            if let ink { Image(decorative: ink, scale: 1).resizable() }
        }
        .frame(width: box.width, height: box.height, alignment: .topLeading)
        .clipped()
        .environment(\.colorScheme, .light)
        let output = NSMutableData()
        ImageRenderer(content: view).render { size, draw in
            var media = CGRect(origin: .zero, size: size)
            guard let consumer = CGDataConsumer(data: output), let pdf = CGContext(consumer: consumer, mediaBox: &media, nil) else { return }
            pdf.beginPDFPage(nil)
            draw(pdf)
            pdf.endPDFPage()
            pdf.closePDF()
        }
        return output.length > 0 ? output as Data : nil
    }
}

// MARK: - Disegno

/// Tutti gli elementi, con l'origine (0, 0) nell'angolo: chi la mostra la sposta e la ingrandisce.
struct BoardLayer: View {
    let model: BoardModel
    /// Zoom attuale, per tenere maniglie e contorni della stessa misura sullo schermo.
    var accent: Color

    var body: some View {
        let scale = model.renderScale
        ZStack(alignment: .topLeading) {
            ForEach(model.shown) { item in
                BoardItemView(item: item, ends: model.ends(item), mid: model.middle(item), data: item.shape == .image ? model.fileData(item.id) : nil,
                              scale: scale, hidesText: model.editing == item.id)
                    .equatable()
            }
            ForEach(model.selected) { BoardSelectionFrame(model: model, item: $0, scale: scale, accent: accent) }
            if let id = model.editing, let item = model.item(id) { BoardTextEditor(model: model, item: item, scale: scale) }
            ForEach(Array(model.guides.enumerated()), id: \.offset) { _, guide in
                Path { path in
                    let a = guide.at * scale
                    path.move(to: guide.vertical ? CGPoint(x: a, y: guide.from * scale) : CGPoint(x: guide.from * scale, y: a))
                    path.addLine(to: guide.vertical ? CGPoint(x: a, y: guide.to * scale) : CGPoint(x: guide.to * scale, y: a))
                }
                .stroke(accent, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            if let r = model.marquee {
                Rectangle().fill(accent.opacity(0.12)).strokeBorder(accent.opacity(0.7), lineWidth: 1)
                    .frame(width: r.width * scale, height: r.height * scale)
                    .offset(x: r.minX * scale, y: r.minY * scale)
            }
        }
        .frame(width: 1, height: 1, alignment: .topLeading)
    }
}

struct BoardItemView: View, Equatable {
    let item: BoardItem
    let ends: (CGPoint, CGPoint)?
    var mid: CGPoint?
    let data: Data?
    let scale: CGFloat
    var hidesText = false
    /// Per il PDF: l'immagine si legge subito, non in sottofondo.
    var immediate = false
    var graph: BoardGraph.Ready?

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.item == b.item && a.scale == b.scale && a.hidesText == b.hidesText
            && a.ends?.0 == b.ends?.0 && a.ends?.1 == b.ends?.1 && a.mid == b.mid && (a.data == nil) == (b.data == nil)
    }

    var body: some View {
        if item.shape == .image {
            BoardImage(id: item.id, data: data, immediate: immediate)
                .frame(width: item.w * scale, height: item.h * scale)
                .clipShape(.rect(cornerRadius: 8 * scale))
                .offset(x: item.x * scale, y: item.y * scale)
                .accessibilityLabel("Immagine")
        } else if item.shape == .graph {
            BoardGraph(item: item, scale: scale, ready: graph).offset(x: item.x * scale, y: item.y * scale)
        } else if item.shape.isLine || item.shape == .link {
            if let (a, b) = ends { line(a, b) }
        } else {
            shape
        }
    }

    /// Si disegna alla misura vera dello zoom: testo e bordi nitidi, e le righe vanno a capo sempre allo stesso punto.
    private var shape: some View {
        // Un elemento enorme molto ingrandito occuperebbe troppa memoria: lì si accetta un po' meno nitidezza.
        let k = min(scale, 2600 / max(item.w, item.h, 1)), margin: CGFloat = item.shape == .note ? 10 : BoardDraw.margin(item)
        return Canvas { context, _ in
            context.scaleBy(x: k, y: k)
            context.translateBy(x: margin, y: margin)
            BoardDraw.shape(item, hidesText: hidesText, in: &context)
        }
        .frame(width: (item.w + margin * 2) * k, height: (item.h + margin * 2) * k)
        .scaleEffect(scale / k, anchor: .topLeading)
        .offset(x: (item.x - margin) * scale, y: (item.y - margin) * scale)
        .accessibilityElement()
        .accessibilityLabel(item.text.isEmpty ? item.shape.title : "\(item.shape.title), \(item.text)")
    }

    private func line(_ a: CGPoint, _ b: CGPoint) -> some View {
        func scaled(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * scale, y: p.y * scale) }
        let start = scaled(a), end = scaled(b), width = item.strokeWidth, color = Board.color(item.color)
        let control = mid.map { BoardGeometry.control(start, scaled($0), end) }
        let from = control ?? end, to = control ?? start
        let first = BoardGeometry.cap(item.capStart, at: start, angle: atan2(start.y - from.y, start.x - from.x), width: width, scale: scale)
        let last = BoardGeometry.cap(item.capEnd, at: end, angle: atan2(end.y - to.y, end.x - to.x), width: width, scale: scale)
        return ZStack {
            Path { path in
                path.move(to: start)
                if let control { path.addQuadCurve(to: end, control: control) } else { path.addLine(to: end) }
            }
            .stroke(color, style: (item.dash ?? .solid).stroke(width * scale))
            Path { $0.addPath(first.line); $0.addPath(last.line) }
                .stroke(color, style: StrokeStyle(lineWidth: width * scale, lineCap: .round, lineJoin: .round))
            Path { $0.addPath(first.solid); $0.addPath(last.solid) }.fill(color)
        }
        .accessibilityElement()
        .accessibilityLabel(item.shape.title)
    }
}

enum BoardDraw {
    /// Spazio attorno alla forma: il bordo, e la curva che può uscire dal riquadro dei suoi punti.
    static func margin(_ item: BoardItem) -> CGFloat {
        guard item.isFigure else { return 2 }
        let base = 2.0
        guard item.points != nil, item.isSmooth else { return base }
        let box = item.outline(in: CGRect(x: 0, y: 0, width: item.w, height: item.h)).boundingRect
        return max(-box.minX, -box.minY, box.maxX - item.w, box.maxY - item.h, 0) + base
    }

    /// Sul colore pieno il testo è bianco, tranne sul giallo.
    static func ink(_ item: BoardItem) -> Color {
        if item.shape == .note { return .black.opacity(0.85) }
        return item.isFigure && item.fill == .solid ? (item.color == "yellow" ? .black.opacity(0.85) : .white) : .primary
    }

    static func shape(_ item: BoardItem, hidesText: Bool, in context: inout GraphicsContext) {
        let r = CGRect(x: 0, y: 0, width: item.w, height: item.h), color = Board.color(item.color)
        switch item.shape {
        case .text: break
        case .note:
            // Carta chiara con testo scuro in tutti e due i temi, come un vero foglietto.
            var shadow = context
            let paper = Path(roundedRect: r, cornerRadius: 10, style: .continuous)
            shadow.addFilter(.shadow(color: .black.opacity(0.22), radius: 4, y: 2))
            shadow.fill(paper, with: .color(.white))
            context.fill(paper, with: .color(color.opacity(0.42)))
        default:
            let width = item.strokeWidth, border = item.noBorder != true
            let p = item.outline(in: r.insetBy(dx: border ? min(width / 2, r.width / 4) : 0, dy: border ? min(width / 2, r.height / 4) : 0))
            switch item.fill ?? .light {
            case .light: context.fill(p, with: .color(color.opacity(0.18)))
            case .solid: context.fill(p, with: .color(color))
            case .none: break
            }
            if border { context.stroke(p, with: .color(color), style: (item.dash ?? .solid).stroke(width)) }
        }
        guard !hidesText, !item.text.isEmpty else { return }
        let pad = BoardModel.inset(item.shape)
        let text = context.resolve(Text(item.text).font(.system(size: item.size)).foregroundStyle(ink(item)))
        let box = r.insetBy(dx: min(pad, r.width / 3), dy: min(pad, r.height / 3))
        if item.shape == .text || item.shape == .note {
            context.draw(text, in: box)
        } else {
            // Nelle forme il testo sta al centro.
            let size = text.measure(in: box.size)
            context.draw(text, in: CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height))
        }
    }
}

/// Immagine letta fuori dal thread principale e tenuta in memoria finché serve.
private struct BoardImage: View {
    let id: UUID
    let data: Data?
    let immediate: Bool
    @State private var image: CGImage?

    private static let cache: NSCache<NSUUID, CGImage> = {
        let cache = NSCache<NSUUID, CGImage>()
        cache.totalCostLimit = 160_000_000
        return cache
    }()

    nonisolated static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: 2400] as CFDictionary)
    }

    var body: some View {
        if let shown = image ?? Self.cache.object(forKey: id as NSUUID) ?? (immediate ? data.flatMap(Self.decode) : nil) {
            Image(decorative: shown, scale: 1).resizable()
        } else {
            Rectangle().fill(.gray.opacity(0.2))
                .overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
                .task(id: id) {
                    guard let data else { return }
                    let decoded = await Task.detached(priority: .userInitiated) { Self.decode(data) }.value
                    guard let decoded else { return }
                    Self.cache.setObject(decoded, forKey: id as NSUUID, cost: decoded.bytesPerRow * decoded.height)
                    image = decoded
                }
        }
    }
}

/// Contorno e maniglie dell'elemento scelto.
private struct BoardSelectionFrame: View {
    let model: BoardModel
    let item: BoardItem
    let scale: CGFloat
    let accent: Color

    var body: some View {
        let f = model.bounds(item)
        if !f.isNull {
            if !item.shape.isLine && item.shape != .link {
                if model.reshaping == item.id {
                    // Modificando la forma basta il suo bordo; se non ne ha uno, si vede il contorno.
                    if item.noBorder == true {
                        item.outline(in: CGRect(x: item.x * scale, y: item.y * scale, width: item.w * scale, height: item.h * scale), scale: scale)
                            .stroke(accent, lineWidth: 1.5)
                    }
                } else {
                    Rectangle().strokeBorder(accent, style: StrokeStyle(lineWidth: 1.5, dash: item.locked ? [5, 4] : []))
                        .frame(width: f.width * scale, height: f.height * scale)
                        .offset(x: f.minX * scale, y: f.minY * scale)
                }
            } else if let (a, b) = model.ends(item) {
                Path { path in path.addLines(BoardGeometry.along(a, model.middle(item), b).map { CGPoint(x: $0.x * scale, y: $0.y * scale) }) }
                    .stroke(accent.opacity(0.28), style: StrokeStyle(lineWidth: item.strokeWidth * scale + 8, lineCap: .round))
            }
            if model.selection.count == 1, model.editing == nil, !model.isLocked {
                ForEach(model.handles(item), id: \.0) { handle, p in
                    BoardKnob(handle: handle, sides: CGSize(width: abs(item.w) * scale, height: abs(item.h) * scale), at: CGPoint(x: p.x * scale, y: p.y * scale))
                }
            }
        }
    }
}

/// Un punto da trascinare: tondo agli angoli, a pillola sui lati, piccolo dove può nascere un vertice.
/// Pieno d'accento quello che arrotonda gli angoli o curva la linea.
private struct BoardKnob: View {
    let handle: BoardModel.Handle
    /// Lati dell'elemento sullo schermo: su uno corto la pillola si accorcia.
    let sides: CGSize
    let at: CGPoint

    #if os(macOS)
    private let dot: CGFloat = 10
    #else
    private let dot: CGFloat = 16
    #endif

    private var size: CGSize {
        let thin = dot * 0.55
        return switch handle {
        case .size(0, _): CGSize(width: max(thin, min(dot * 1.5, sides.width * 0.3)), height: thin)
        case .size(_, 0): CGSize(width: thin, height: max(thin, min(dot * 1.5, sides.height * 0.3)))
        case .size, .vertex: CGSize(width: dot, height: dot)
        case .radius, .bend: CGSize(width: dot * 1.2, height: dot * 1.2)
        case .side: CGSize(width: dot * 0.62, height: dot * 0.62)
        }
    }

    var body: some View {
        let size = size
        Capsule().fill(handle.isShaping ? Look.accent : .white)
            .strokeBorder(handle.isShaping ? .white : .black.opacity(0.2), lineWidth: handle.isShaping ? dot * 0.15 : 0.5)
            .shadow(color: .black.opacity(0.32), radius: 2, y: 1)
            .frame(width: size.width, height: size.height)
            .offset(x: at.x - size.width / 2, y: at.y - size.height / 2)
    }
}

/// Si scrive direttamente dentro l'elemento.
private struct BoardTextEditor: View {
    let model: BoardModel
    let item: BoardItem
    let scale: CGFloat

    var body: some View {
        let pad = BoardModel.inset(item.shape)
        field
            .padding(pad)
            .frame(width: item.w, alignment: .topLeading)
            .frame(minHeight: item.h, alignment: item.shape == .text || item.shape == .note ? .topLeading : .center)
            .scaleEffect(scale, anchor: .topLeading)
            .offset(x: item.x * scale, y: item.y * scale)
    }

    private var field: some View { BoardTextField(model: model, item: item, draft: model.draft) }
}

#if os(macOS)
/// Campo di testo nativo: prende la tastiera appena compare. Esc chiude.
private struct BoardTextField: NSViewRepresentable {
    let model: BoardModel
    let item: BoardItem
    /// Solo per rimisurare l'altezza a ogni lettera.
    let draft: String

    final class TextView: NSTextView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                window?.makeFirstResponder(self)
                setSelectedRange(NSRange(location: string.utf16.count, length: 0))
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let model: BoardModel
        init(_ model: BoardModel) { self.model = model }
        func textDidChange(_ notification: Notification) { if let view = notification.object as? NSTextView { model.draft = view.string } }
        func textDidEndEditing(_ notification: Notification) { model.endEditing() }
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
            model.endEditing()
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> TextView {
        let view = TextView(frame: .zero)
        let color = NSColor(BoardDraw.ink(item))
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isHorizontallyResizable = false
        view.font = .systemFont(ofSize: item.size)
        view.textColor = color
        view.insertionPointColor = color
        view.alignment = item.shape == .text || item.shape == .note ? .natural : .center
        view.string = model.draft
        view.delegate = context.coordinator
        view.setAccessibilityIdentifier("testo-tela")
        return view
    }

    func updateNSView(_ view: TextView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TextView, context: Context) -> CGSize? {
        let width = proposal.width ?? item.w
        // L'altezza segue il testo: si rilegge a ogni lettera.
        let text = model.draft.isEmpty ? " " : model.draft + (model.draft.hasSuffix("\n") ? " " : "")
        let box = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: item.size)])
            .boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
        return CGSize(width: width, height: ceil(box.height) + 2)
    }
}
#else
/// Campo di testo nativo: prende la tastiera appena compare, anche dentro la tela che scorre e si ingrandisce.
private struct BoardTextField: UIViewRepresentable {
    let model: BoardModel
    let item: BoardItem
    /// Solo per rimisurare l'altezza a ogni lettera.
    let draft: String

    final class TextView: UITextView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                self?.opened = CACurrentMediaTime()
                self?.becomeFirstResponder()
            }
        }

        private var opened: CFTimeInterval = 0
        /// Dopo il doppio tocco PencilKit si riprende la tastiera, in ritardo, per il suo menu di selezione: qui non gliela si dà.
        override var canResignFirstResponder: Bool { CACurrentMediaTime() - opened > 0.8 }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        let model: BoardModel
        init(_ model: BoardModel) { self.model = model }
        func textViewDidChange(_ textView: UITextView) { model.draft = textView.text }
        func textViewDidEndEditing(_ textView: UITextView) { model.endEditing() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeUIView(context: Context) -> TextView {
        let view = TextView()
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.font = .systemFont(ofSize: item.size)
        view.textColor = UIColor(BoardDraw.ink(item))
        view.textAlignment = item.shape == .text || item.shape == .note ? .natural : .center
        view.text = model.draft
        view.delegate = context.coordinator
        view.accessibilityIdentifier = "testo-tela"
        return view
    }

    func updateUIView(_ view: TextView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: TextView, context: Context) -> CGSize? {
        let width = proposal.width ?? item.w
        return CGSize(width: width, height: uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }
}
#endif

// MARK: - Comandi dell'elemento scelto

/// Colore, testo, disposizione, duplica, elimina: prendono il posto degli strumenti nella barra della tela.
struct BoardSelectionTools: View {
    let model: BoardModel

    var body: some View {
        let selected = model.selected
        if selected.count == 1, selected[0].shape == .graph {
            WriteBarButton(title: "Modifica il grafico", symbol: "pencil") { model.beginEditing(selected[0].id) }
        } else {
            menu("Colore", "paintpalette") {
                ForEach(Board.colors, id: \.self) { name in
                    Button { model.setColor(name) } label: {
                        Label { Text(Board.title(name)) } icon: { Image(systemName: "circle.fill").foregroundStyle(Board.color(name)) }
                    }
                }
            }
        }
        // Una funzione scritta con la tastiera diventa un grafico.
        if selected.count == 1, selected[0].shape.hasText, let formula = GraphTyped.formula(in: selected[0].text) {
            WriteBarButton(title: "Crea grafico", symbol: BoardShape.graph.symbol) { model.offer(near: selected[0].frame).add(formula) }
        }
        if model.canStyle {
            WriteBarButton(title: "Stile", symbol: "paintbrush", isOn: model.showsStyle) {
                withAnimation(.smooth(duration: 0.22)) { model.showsStyle.toggle() }
            }
        }
        if !selected.isEmpty, selected.allSatisfy({ $0.shape.isLine || $0.shape == .link }) {
            let curved = selected.contains { $0.bend != nil }
            WriteBarButton(title: curved ? "Raddrizza" : "Curva", symbol: curved ? "line.diagonal" : "beziercurve") {
                model.setCurve(curved ? 0 : BoardGeometry.soft.y)
            }
        }
        if model.canReshape {
            WriteBarButton(title: model.reshaping == nil ? "Modifica forma" : "Fine", symbol: "skew", isOn: model.reshaping != nil) { model.toggleReshape() }
        }
        if selected.contains(where: { $0.shape.hasText }) {
            if selected.count == 1 { WriteBarButton(title: "Scrivi", symbol: "character.cursor.ibeam") { model.beginEditing(selected[0].id) } }
            WriteBarButton(title: "Testo più piccolo", symbol: "textformat.size.smaller") { model.changeTextSize(-1) }
            WriteBarButton(title: "Testo più grande", symbol: "textformat.size.larger") { model.changeTextSize(1) }
        }
        if model.canConnect { WriteBarButton(title: "Collega con una freccia", symbol: BoardShape.link.symbol) { model.connect() } }
        menu("Disponi", "square.3.layers.3d") {
            Button { model.bringToFront() } label: { Label("Porta davanti", systemImage: "square.3.layers.3d.top.filled") }
            Button { model.sendToBack() } label: { Label("Porta dietro", systemImage: "square.3.layers.3d.bottom.filled") }
            if selected.count > 1 {
                Section("Allinea") {
                    ForEach(BoardModel.Alignment.allCases) { a in
                        Button { model.align(a) } label: { Label(a.title, systemImage: a.symbol) }
                    }
                }
            }
            Button { model.toggleLock() } label: {
                let locked = !selected.contains { !$0.locked }
                Label(locked ? "Sblocca" : "Blocca", systemImage: locked ? "lock.open" : "lock")
            }
        }
        BoardBarRule()
        WriteBarButton(title: "Duplica", symbol: "plus.square.on.square") { model.duplicate() }
        WriteBarButton(title: "Elimina", symbol: "trash") { model.delete() }
    }

    private func menu<Items: View>(_ title: String, _ symbol: String, @ViewBuilder _ items: () -> Items) -> some View {
        Menu(content: items) { WriteBarIcon(symbol: symbol) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .help(title).accessibilityLabel(title)
    }
}

/// Il pannello "Stile": riempimento, bordo e spessore di una forma; tratto, curva ed estremità di una linea.
/// Mostra com'è adesso il primo elemento scelto.
struct BoardStylePanel: View {
    let model: BoardModel

    private static let widths: [Double] = [1, 2.5, 4, 6, 10]

    var body: some View {
        if let first = model.selected.first(where: { $0.isFigure || $0.shape.isLine || $0.shape == .link }) {
            VStack(alignment: .leading, spacing: 2) {
                if first.isFigure { figure(first) } else { line(first) }
            }
        }
    }

    @ViewBuilder
    private func figure(_ item: BoardItem) -> some View {
        let border = item.noBorder != true
        row("Riempimento") {
            ForEach(BoardFill.allCases) { fill in WriteBarWord(title: fill.title, isOn: (item.fill ?? .light) == fill) { model.setFill(fill) } }
        }
        row("Bordo") {
            ForEach(BoardDash.allCases) { dash in WriteBarWord(title: dash.borderTitle, isOn: border && (item.dash ?? .solid) == dash) { model.setDash(dash) } }
            WriteBarWord(title: "Nessuno", isOn: !border) { model.setBorder(false) }
        }
        widths(item, border: border)
        if item.points != nil || item.radius != nil {
            row("Forma") { WriteBarWord(title: "Torna all'originale") { model.resetShape() } }
        }
    }

    @ViewBuilder
    private func line(_ item: BoardItem) -> some View {
        let amount = item.bend.map { abs($0.y) } ?? 0
        row("Linea") {
            ForEach(BoardDash.allCases) { dash in WriteBarWord(title: dash.title, isOn: (item.dash ?? .solid) == dash) { model.setDash(dash) } }
        }
        widths(item, border: true)
        row("Curva") {
            WriteBarWord(title: "Dritta", isOn: item.bend == nil) { model.setCurve(0) }
            WriteBarWord(title: "Morbida", isOn: item.bend != nil && amount < 0.25) { model.setCurve(BoardGeometry.soft.y) }
            WriteBarWord(title: "Ampia", isOn: item.bend != nil && amount >= 0.25) { model.setCurve(0.35) }
            WriteBarButton(title: "Curva dall'altra parte", symbol: "arrow.up.and.down") { model.flipCurve() }
                .disabled(item.bend == nil).opacity(item.bend == nil ? 0.35 : 1)
        }
        row("Estremità") {
            cap("Inizio", item.capStart) { model.setCap($0, end: false) }
            cap("Fine", item.capEnd) { model.setCap($0, end: true) }
        }
    }

    private func widths(_ item: BoardItem, border: Bool) -> some View {
        row("Spessore") {
            ForEach(Self.widths, id: \.self) { width in
                WriteBarWord(title: width.formatted(), isOn: border && item.strokeWidth == width) { model.setWidth(width) }
                    .accessibilityLabel("\(width.formatted()) punti")
            }
        }
    }

    private func row<Items: View>(_ title: String, @ViewBuilder _ items: () -> Items) -> some View { BarPanelRow(title: title, content: items) }

    private func cap(_ title: String, _ current: BoardCap, _ set: @escaping (BoardCap) -> Void) -> some View {
        Menu {
            Picker(title, selection: Binding(get: { current }, set: set)) {
                ForEach(BoardCap.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Text("\(title): \(current.title.lowercased())").font(Look.body).foregroundStyle(.primary)
                Image(systemName: "chevron.up.chevron.down").font(Look.detail).imageScale(.small).foregroundStyle(.secondary)
            }
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 12).frame(height: WriteBarSize.hit - 4).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }
}
