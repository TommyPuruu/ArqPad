import PencilKit
import SwiftUI

// Si scrive una formula dove si vuole, a mano o con la tastiera, e dall'uguale nasce il grafico: qui si trova l'uguale,
// si legge la sua riga e si propone di aggiungerla. Uguale nelle pagine e sulla tela, su iPad e Mac.

/// Gli "=" scritti a mano e la riga di cui fanno parte.
nonisolated enum InkEquals {
    struct Found: Sendable, Equatable, Identifiable {
        /// I tratti della riga, come punti.
        var line: [[CGPoint]]
        /// Riquadro del solo uguale.
        var equals: CGRect
        /// Riquadro di tutta la riga.
        var box: CGRect
        var id: String { "\(Int(equals.midX))-\(Int(equals.midY))" }
    }

    /// L'uguale sotto il dito o la penna, con la sua riga.
    /// `scale`: ingrandimento della tela. Tutto si misura come appare sullo schermo, così funziona a ogni zoom.
    static func find(in drawing: PKDrawing, at p: CGPoint, reach: CGFloat, scale: CGFloat = 1, skipping last: Bool = false) -> Found? {
        let k = max(scale, 0.05)
        // Solo la fascia attorno al punto: una pagina può avere migliaia di tratti.
        let band = CGRect(x: p.x - 3000 / k, y: p.y - 260 / k, width: 6000 / k, height: 520 / k)
        let near = (last ? Array(drawing.strokes.dropLast()) : drawing.strokes).filter { $0.ink.inkType != .marker && $0.renderBounds.intersects(band) }
        // Prima i trattini vicini al punto: quasi sempre non ce ne sono, e non serve leggere gli altri.
        let spot = CGRect(origin: p, size: .zero).insetBy(dx: -reach - 6 / k, dy: -reach - 40 / k)
        guard near.filter({ $0.renderBounds.intersects(spot) }).count > 1 else { return nil }
        let strokes = near.compactMap { InkStroke(InkPath.points($0, step: 3 / k).map { CGPoint(x: $0.x * k, y: $0.y * k) }) }
        let p = CGPoint(x: p.x * k, y: p.y * k), reach = reach * k
        let hit = pairs(strokes).filter { $0.box.insetBy(dx: -reach, dy: -reach).contains(p) }
            .min { hypot($0.box.midX - p.x, $0.box.midY - p.y) < hypot($1.box.midX - p.x, $1.box.midY - p.y) }
        guard let found = hit.flatMap({ line(around: $0, strokes) }) else { return nil }
        let back = CGAffineTransform(scaleX: 1 / k, y: 1 / k)
        return Found(line: found.line.map { $0.map { $0.applying(back) } }, equals: found.equals.applying(back), box: found.box.applying(back))
    }

    /// Tutti gli uguali di un disegno.
    static func all(in drawing: PKDrawing) -> [Found] {
        let strokes = drawing.strokes.filter { $0.ink.inkType != .marker }.compactMap { InkStroke(InkPath.points($0)) }
        return pairs(strokes).prefix(200).compactMap { line(around: $0, strokes) }
    }

    typealias Pair = (a: Int, b: Int, box: CGRect)

    /// Due trattini uguali, uno sopra l'altro, senza niente in mezzo.
    static func pairs(_ strokes: [InkStroke]) -> [Pair] {
        let bars = strokes.indices.filter { let b = strokes[$0].box; return b.width > 6 && b.width < 170 && b.width > 2.3 * b.height }
            .sorted { strokes[$0].box.minX < strokes[$1].box.minX }
        var out: [Pair] = [], used: Set<Int> = []
        for (n, i) in bars.enumerated() where !used.contains(i) {
            let a = strokes[i].box
            var best: (Int, CGFloat)?
            for j in bars[(n + 1)...] {
                let b = strokes[j].box
                if b.minX > a.maxX { break }
                guard !used.contains(j) else { continue }
                let wide = max(a.width, b.width), gap = abs(a.midY - b.midY)
                guard min(a.maxX, b.maxX) - b.minX > 0.55 * wide, min(a.width, b.width) > 0.5 * wide, gap > 0.12 * wide, gap < 0.95 * wide, gap < best?.1 ?? .infinity else { continue }
                best = (j, gap)
            }
            guard let j = best?.0 else { continue }
            let box = a.union(strokes[j].box), inner = box.insetBy(dx: box.width * 0.15, dy: 0)
            // Con qualcosa in mezzo è una frazione, non un uguale.
            // Un puntino in mezzo è un tocco andato a vuoto, non un segno.
            guard !strokes.indices.contains(where: { $0 != i && $0 != j && max(strokes[$0].box.width, strokes[$0].box.height) > 0.3 * box.width && inner.contains(CGPoint(x: strokes[$0].box.midX, y: strokes[$0].box.midY)) }) else { continue }
            used.formUnion([i, j])
            out.append((i, j, box))
        }
        return out
    }

    /// La riga: si parte dall'uguale e si va a destra e a sinistra finché i simboli sono vicini; frazioni, esponenti ed
    /// estremi si aggiungono dopo. Le righe sopra e sotto restano fuori.
    static func line(around pair: Pair, _ strokes: [InkStroke]) -> Found? {
        let eq = pair.box, axis = eq.midY
        // Puntini sopra, sotto o dentro l'uguale: tocchi andati a vuoto, non fanno parte della formula.
        let around = eq.insetBy(dx: -0.15 * eq.width, dy: -1.3 * eq.width)
        let stray = Set(strokes.indices.filter { i in
            let b = strokes[i].box
            return i != pair.a && i != pair.b && max(b.width, b.height) < 0.3 * eq.width && around.contains(CGPoint(x: b.midX, y: b.midY))
        })
        let close = strokes.indices.filter { !stray.contains($0) }.map { strokes[$0] }.filter { abs($0.box.midY - axis) < eq.width * 2 && $0.box.maxX > eq.minX - eq.width * 14 && $0.box.minX < eq.maxX + eq.width * 14 }
        let unit = min(max(InkReader.unit(close), eq.width * 0.6), eq.width * 2.6)
        var chosen: Set<Int> = [pair.a, pair.b], low = eq.minX, high = eq.maxX
        func core(_ b: CGRect) -> Bool { b.midY > axis - 1.3 * unit && b.midY < axis + 0.95 * unit || b.minY < axis - 0.2 * unit && b.maxY > axis + 0.2 * unit && b.height < 5 * unit }
        var grew = true
        func grow() {
            grew = true
            while grew {
                grew = false
                for i in strokes.indices where !chosen.contains(i) && !stray.contains(i) {
                    let b = strokes[i].box
                    guard core(b), b.minX < high + 1.7 * unit, b.maxX > low - 1.7 * unit else { continue }
                    chosen.insert(i); low = min(low, b.minX); high = max(high, b.maxX); grew = true
                }
            }
        }
        grow()
        // La linea di frazione scritta un po' più in basso (o in alto) dell'uguale: sta subito sotto a simboli già presi.
        var level: [CGRect] = []
        for i in strokes.indices where !chosen.contains(i) && !stray.contains(i) {
            let b = strokes[i].box
            guard b.width > 0.9 * unit, b.height < 0.3 * b.width, abs(b.midY - axis) < 2.2 * unit, chosen.contains(where: { c in
                let c = strokes[c].box
                return c.height > 0.4 * unit && c.midX > b.minX && c.midX < b.maxX && max(b.minY - c.maxY, c.minY - b.maxY) < 0.7 * unit && !c.contains(CGPoint(x: b.midX, y: b.midY))
            }) else { continue }
            chosen.insert(i); level.append(b); low = min(low, b.minX); high = max(high, b.maxX)
        }
        // Quello che segue la frazione sta all'altezza della sua linea, anche se la riga è scesa un po'.
        for i in chosen where i != pair.a && i != pair.b && strokes[i].box.width > 1.4 * unit && strokes[i].box.height < 0.3 * strokes[i].box.width { level.append(strokes[i].box) }
        if !level.isEmpty {
            grew = true
            while grew {
                grew = false
                for i in strokes.indices where !chosen.contains(i) && !stray.contains(i) {
                    let b = strokes[i].box
                    guard b.minX < high + 1.7 * unit, b.maxX > low - 1.7 * unit, level.contains(where: { bar in
                        abs(b.midY - bar.midY) < 0.7 * unit && (b.minX > bar.maxX - 0.3 * unit || b.maxX < bar.minX + 0.3 * unit)
                    }) else { continue }
                    chosen.insert(i); low = min(low, b.minX); high = max(high, b.maxX); grew = true
                }
            }
            grow()
        }
        // Sopra e sotto una linea di frazione o un segno alto (Σ, ∫, radice), e gli esponenti degli esponenti.
        let tall = chosen.filter { i in
            let b = strokes[i].box
            return i != pair.a && i != pair.b && (b.width > 0.9 * unit && b.height < 0.3 * b.width || b.height > 1.35 * unit)
        }.map { strokes[$0].box }
        let bars = tall.filter { $0.height < 0.3 * $0.width }
        grew = true
        while grew {
            grew = false
            for i in strokes.indices where !chosen.contains(i) && !stray.contains(i) {
                let b = strokes[i].box
                guard abs(b.midY - axis) < 3 * unit else { continue }
                // Un esponente: piccolo, in alto a destra di un simbolo della riga.
                if b.height < 0.95 * unit, b.midY < axis || !bars.isEmpty, chosen.contains(where: { c in
                    let c = strokes[c].box
                    return b.minX > c.midX && b.minX < c.maxX + 0.45 * unit && b.midY > c.minY - 0.6 * unit && b.midY < c.midY + 0.1 * unit
                }) { chosen.insert(i); grew = true; continue }
                guard tall.contains(where: { b.midX > $0.minX - 0.4 * unit && b.midX < $0.maxX + 0.4 * unit }) else { continue }
                // Attaccato alla linea di frazione, o a qualcosa che è già della riga.
                let near = bars.contains { $0.insetBy(dx: -0.3 * unit, dy: -0.95 * unit).intersects(b) }
                    || chosen.contains { strokes[$0].box.insetBy(dx: -0.65 * unit, dy: -0.4 * unit).intersects(b) }
                if near { chosen.insert(i); grew = true }
            }
        }
        guard chosen.count > 2 else { return nil }
        let list = chosen.sorted()
        return Found(line: list.map { strokes[$0].points }, equals: eq, box: list.reduce(CGRect.null) { $0.union(strokes[$1].box) })
    }
}

/// Una formula letta da una riga scritta a mano.
nonisolated struct InkFormula: Sendable, Equatable {
    var text = ""
    var isValid = false
    /// Il risultato, se è un calcolo ("2+3=").
    var value: String?
    /// Ha una curva da disegnare.
    var plots = false
    /// I tratti letti davvero (senza le parole che stavano prima).
    var strokes: [[CGPoint]] = []

    @concurrent static func read(_ line: [[CGPoint]], equals: CGRect, own: [InkSymbols.Template]) async -> InkFormula {
        // Il lettore conosce le misure di una pagina: una formula scritta sulla tela ingrandita si riporta a quella grandezza.
        let k = equals.width > 0 ? 26 / equals.width : 1, fit = k > 1.6 || k < 0.6 ? k : 1
        let strokes = line.compactMap { InkStroke(fit == 1 ? $0 : $0.map { CGPoint(x: $0.x * fit, y: $0.y * fit) }) }, reader = InkReader(own: own)
        let equals = equals.applying(CGAffineTransform(scaleX: fit, y: fit))
        var best = reader.read(strokes), used = strokes
        // "Sia y = 2x": se così non è una formula, si prova senza le parole che la precedono.
        if !best.isValid || unknown(best.latex) > 2 {
            for start in cuts(strokes, equals) {
                if Task.isCancelled { break }
                let part = strokes.filter { $0.box.midX > start }, reading = reader.read(part)
                if reading.isValid, unknown(reading.latex) <= 2 { best = reading; used = part; break }
            }
        }
        var out = InkFormula(text: best.latex, isValid: best.isValid, strokes: used.map(\.points))
        guard best.isValid, let statement = try? GraphParser.parse(best.latex) else { return out }
        out.text = GraphText.typed(best.latex)
        switch statement {
        case .value:
            let scene = await GraphEngine.build(GraphDocument(items: [GraphItem(out.text)]), size: CGSize(width: 120, height: 80))
            if case .value(let v)? = scene.notes.first { out.value = out.text.hasSuffix("=") ? String(GraphText.value(v).dropFirst(2)) : GraphText.value(v) }
        case .constant: break
        default: out.plots = true
        }
        return out
    }

    private static func unknown(_ text: String) -> Int { GraphEngine.missing(in: GraphDocument(items: [GraphItem(text)])).count }

    /// Gli spazi tra le parole a sinistra dell'uguale, dal più lontano.
    private static func cuts(_ strokes: [InkStroke], _ equals: CGRect) -> [CGFloat] {
        let left = strokes.map(\.box).filter { $0.midX < equals.minX }.sorted { $0.minX < $1.minX }
        guard var end = left.first?.maxX else { return [] }
        let space = InkReader.unit(strokes) * 0.4
        var out: [CGFloat] = []
        for b in left.dropFirst() {
            if b.minX - end > space { out.append((end + b.minX) / 2) }
            end = max(end, b.maxX)
        }
        return Array(out.suffix(5))
    }
}

/// Una funzione scritta con la tastiera in mezzo al testo.
nonisolated enum GraphTyped {
    private static let signs: [Character: String] = ["²": "^2", "³": "^3", "⁴": "^4", "×": "*", "·": "*", "÷": "/", "−": "-", "–": "-", "π": "pi", "≤": "<=", "≥": ">=", "√": "sqrt"]

    /// La formula da disegnare, o nil: un uguale in una frase qualunque non deve far comparire niente.
    static func formula(in text: String) -> String? {
        guard text.count < 400, text.contains(where: { "=<>≤≥".contains($0) }) else { return nil }
        for line in text.split(separator: "\n") {
            let plain = line.map { signs[$0] ?? String($0) }.joined().trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".;,")))
            guard plain.count >= 3 else { continue }
            if good(plain) { return plain }
            // "Studia la funzione y = x^2": quello che viene da "y =", "f(x) =" o "r =" in poi.
            if let match = plain.firstMatch(of: /(?:^|[\s:,;(])((?:[yr]|[a-zA-Z]\([a-z]\))\s*[=<>].+)$/) {
                let tail = String(match.output.1)
                if good(tail) { return tail }
            }
        }
        return nil
    }

    private static func good(_ text: String) -> Bool {
        guard let statement = try? GraphParser.parse(text) else { return false }
        let missing = GraphEngine.missing(in: GraphDocument(items: [GraphItem(text)])).count
        switch statement {
        case .function: return missing <= 2
        case .polar, .curve, .relation: return missing <= 1
        case .constant, .value, .sideways: return false
        }
    }
}

extension GraphText {
    /// Quello che si modifica con la tastiera è scritto come in Typst, ma solo se vuol dire esattamente la stessa cosa.
    nonisolated static func typed(_ text: String) -> String {
        guard Typst.isLatex(text), let source = Typst.source(fromLatex: text), let a = try? GraphParser.parse(text), let b = try? GraphParser.parse(source), a == b else { return text }
        return source
    }
}

extension GraphDocument {
    /// Un grafico nuovo con questa formula, già inquadrato.
    static func made(_ text: String, size: CGSize) async -> GraphDocument {
        var document = GraphDocument(text: text, data: nil)
        document.addSliders()
        document.window = await GraphEngine.fitted(document, size: size)
        document.aspect = size.height / size.width
        return document
    }
}

/// Le pagine scorrono dall'alto, l'inchiostro sta dove lo si è scritto: un blocco nuovo deve cominciare sotto l'inchiostro.
nonisolated enum InkSpace {
    /// Righe vuote da mettere prima (nil se il testo arriva già più in basso).
    static func lines(ink: Data?, textHeight: CGFloat, line: CGFloat = 20) -> String? {
        guard let ink, let drawing = try? PKDrawing(data: ink), !drawing.strokes.isEmpty else { return nil }
        let missing = drawing.bounds.maxY + 16 - textHeight
        guard missing > 0, missing < 20_000 else { return nil }
        // Un testo di n a capo è alto n + 1 righe.
        return String(repeating: "\n", count: max(1, Int((missing / line).rounded(.up)) - 1))
    }
}

// MARK: - La proposta

/// Quello che si può fare con la formula letta.
struct GraphOfferActions {
    var add: (String) -> Void
    /// Aggiunge la formula al grafico che c'è già (nil se non ce n'è uno).
    var extend: ((String) -> Void)?
    /// Apre l'editor con la scrittura, per correggerla.
    var edit: ([[CGPoint]]) -> Void
}

/// La formula già letta, con l'anteprima: il riquadro si apre completo, della misura giusta.
struct GraphOffered: Identifiable {
    var found: InkEquals.Found
    var formula: InkFormula
    var preview: GraphDocument?
    var id: String { found.id }

    static let plot = CGSize(width: 292, height: 170)

    /// Il riquadro si attacca a tutta la riga: ovunque vada, non la copre.
    var anchor: CGRect { found.box.insetBy(dx: -4, dy: -4) }

    static func read(_ found: InkEquals.Found) async -> GraphOffered {
        let formula = await InkFormula.read(found.line, equals: found.equals, own: InkMemory.shared.templates)
        var out = GraphOffered(found: found, formula: formula)
        guard formula.isValid else { return out }
        if formula.plots { out.preview = await .made(formula.text, size: plot) }
        return out
    }
}

/// Il riquadro che esce dall'uguale: la formula letta, un'anteprima e i pulsanti.
struct GraphOffer: View {
    let offered: GraphOffered
    let actions: GraphOfferActions
    let close: () -> Void
    /// Disegnarla la prima volta richiede un paio di secondi: intanto si vede il testo, e il riquadro non cambia misura.
    @State private var picture: MathPicture?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let formula = offered.formula, plot = GraphOffered.plot
        VStack(alignment: .leading, spacing: 12) {
            if formula.isValid {
                HStack(spacing: 8) {
                    if let picture = picture?.fitting(formula.value == nil ? plot.width : plot.width * 0.6) { picture.image.resizable().scaledToFit().frame(maxWidth: picture.size.width, maxHeight: min(44, picture.size.height)).accessibilityLabel(formula.text) }
                    else { Text(formula.text).font(.system(size: 17, design: .monospaced)).lineLimit(2) }
                    if let value = formula.value { Text(value).font(.title2.monospacedDigit().weight(.semibold)).textSelection(.enabled) }
                }
                .frame(height: 44, alignment: .leading)
                .task { picture = await MathPicture.render(GraphText.tex(formula.text), display: true, size: 20, dark: colorScheme == .dark) }
                if let preview = offered.preview {
                    GraphPlot(document: preview, window: .constant(preview.window))
                        .frame(width: plot.width, height: plot.height)
                        .clipShape(.rect(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.primary.opacity(0.12)))
                        .allowsHitTesting(false)
                }
                if formula.plots || formula.value != nil {
                    wide(formula.plots ? "Aggiungi grafico" : "Aggiungi il calcolo", "plus", prominent: true) { actions.add(formula.text) }
                }
                if let extend = actions.extend { wide("Aggiungi al grafico che c'è già", "square.stack.3d.up") { extend(formula.text) } }
            } else {
                Label("Non riesco a leggere bene questa formula.", systemImage: "questionmark.circle").font(Look.body).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            wide(formula.isValid ? "Correggi o modifica" : "Correggi i simboli", "pencil", prominent: !formula.isValid) { actions.edit(formula.strokes) }
        }
        .padding(16)
        .frame(width: plot.width + 32, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func wide(_ title: String, _ symbol: String, prominent: Bool = false, _ action: @escaping () -> Void) -> some View {
        let button = Button { close(); action() } label: {
            Label(title, systemImage: symbol).font(Look.body.weight(prominent ? .semibold : .regular)).frame(maxWidth: .infinity, minHeight: Look.target * 0.75)
                .foregroundStyle(prominent ? AnyShapeStyle(Look.onAccent) : AnyShapeStyle(.primary))
        }
        if prominent { button.buttonStyle(.glassProminent).tint(Look.accent) } else { button.buttonStyle(.glass) }
    }
}

/// Gli uguali scritti sulla pagina, da toccare con il dito o cliccare. Sta sotto la tela della penna: chi scrive non lo sente.
struct InkEqualsLayer: View {
    let data: Data?
    let actions: () -> GraphOfferActions
    @State private var found: [InkEquals.Found] = []
    @State private var reading: InkEquals.Found?
    @State private var open: GraphOffered?
    @State private var hovered: InkEquals.Found.ID?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(found) { one in
                let area = one.equals.insetBy(dx: -10, dy: -max(10, (Look.target - one.equals.height) / 2)), busy = reading?.id == one.id || open?.id == one.id
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Look.accent.opacity(busy ? 0.28 : hovered == one.id ? 0.16 : 0.001))
                    .frame(width: area.width, height: area.height)
                    .contentShape(.rect)
                    .onTapGesture { if reading == nil { reading = one } }
                    #if os(macOS)
                    .onHover { hovered = $0 ? one.id : nil }
                    .help("Crea il grafico di questa formula")
                    #endif
                    .accessibilityElement()
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Uguale scritto a mano")
                    .accessibilityHint("Riconosce la formula e propone il grafico")
                    .accessibilityAction { if reading == nil { reading = one } }
                    .offset(x: area.minX, y: area.minY)
            }
            if let open {
                Color.clear.frame(width: open.anchor.width, height: open.anchor.height)
                    .popover(isPresented: Binding { self.open != nil } set: { if !$0 { self.open = nil } }) {
                        GraphOffer(offered: open, actions: actions()) { self.open = nil }.presentationCompactAdaptation(.popover)
                    }
                    .padding(.leading, max(0, open.anchor.minX)).padding(.top, max(0, open.anchor.minY))
                    .allowsHitTesting(false)
            }
        }
        .task(id: reading) {
            guard let one = reading else { return }
            let offered = await GraphOffered.read(one)
            guard !Task.isCancelled else { return }
            open = offered
            reading = nil
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: data) {
            guard let data else { found = []; return }
            // Quando ci si ferma: cercare a ogni tratto sarebbe solo batteria sprecata.
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let all = await Task.detached(priority: .utility) { (try? PKDrawing(data: data)).map(InkEquals.all) ?? [] }.value
            if !Task.isCancelled, all != found { found = all }
        }
    }
}

/// Accanto a una riga di testo che è una funzione.
struct GraphChip: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Crea grafico", systemImage: BoardShape.graph.symbol).font(Look.detail.weight(.semibold)).padding(.horizontal, 4)
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule).focusable(false)
        .help("Disegna questa funzione")
        .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .trailing)))
    }
}

#if os(macOS)
/// Il riquadro sulla tela del Mac, attaccato all'uguale.
@MainActor enum GraphOfferPopover {
    static func present(_ found: InkEquals.Found, in view: NSView, at rect: @escaping (CGRect) -> CGRect, actions: GraphOfferActions) {
        Task {
            let offered = await GraphOffered.read(found)
            if view.window != nil { show(offered, in: view, at: rect(offered.anchor), actions) }
        }
    }

    private static func show(_ offered: GraphOffered, in view: NSView, at rect: CGRect, _ actions: GraphOfferActions) {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: GraphOffer(offered: offered, actions: actions) { [weak popover] in popover?.close() })
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
    }
}
#else
/// Il riquadro sopra la tela di PencilKit, attaccato all'uguale.
@MainActor enum GraphOfferPopover {
    private final class Keeper: NSObject, UIPopoverPresentationControllerDelegate {
        func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }
    }
    private static let keeper = Keeper()

    static func present(_ found: InkEquals.Found, in view: UIView, at rect: @escaping (CGRect) -> CGRect, actions: GraphOfferActions) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            let offered = await GraphOffered.read(found)
            if view.window != nil { show(offered, in: view, at: rect(offered.anchor), actions) }
        }
    }

    private static func show(_ offered: GraphOffered, in view: UIView, at rect: CGRect, _ actions: GraphOfferActions) {
        var next: UIResponder? = view
        while let current = next, !(current is UIViewController) { next = current.next }
        guard let parent = next as? UIViewController, parent.presentedViewController == nil else { return }
        weak var shown: UIViewController?
        let host = UIHostingController(rootView: GraphOffer(offered: offered, actions: actions) { shown?.dismiss(animated: true) })
        shown = host
        host.sizingOptions = .preferredContentSize
        host.modalPresentationStyle = .popover
        host.popoverPresentationController?.sourceView = view
        host.popoverPresentationController?.sourceRect = rect
        host.popoverPresentationController?.permittedArrowDirections = [.up, .down]
        host.popoverPresentationController?.delegate = keeper
        parent.present(host, animated: true)
    }
}
#endif
