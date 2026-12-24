import SwiftUI

nonisolated enum GraphPalette {
    static let colors: [Color] = [.blue, .red, .green, .orange, .purple, .teal, .pink, .indigo]
    static let names = ["Blu", "Rosso", "Verde", "Arancione", "Viola", "Verde acqua", "Rosa", "Indaco"]
    static func color(_ i: Int) -> Color { colors[((i % colors.count) + colors.count) % colors.count] }
}

/// Il disegno del grafico: assi, griglia, curve e punti. Fermo nella pagina, si sposta e ingrandisce nell'editor.
struct GraphPlot: View {
    let document: GraphDocument
    @Binding var window: GraphWindow
    var interactive = false
    /// Le note di ogni riga (valori ed errori) per l'elenco delle formule.
    var onNotes: ([GraphScene.Note]) -> Void = { _ in }

    /// Curve già calcolate da chi lo mostra.
    var ready: GraphScene?
    /// Ingrandimento della tela infinita: numeri e linee crescono insieme al riquadro, sempre nitidi.
    var scale: CGFloat = 1

    @State private var made = GraphScene()
    private var scene: GraphScene { ready ?? made }
    @State private var trace: Trace?
    @State private var start: GraphWindow?
    @State private var tracing = false
    @Environment(\.colorScheme) private var colorScheme

    private struct Trace: Equatable { var at: CGPoint; var color: Int; var title: String }

    private struct Key: Equatable {
        var document: GraphDocument
        var size: CGSize
        var x: Int, y: Int, zoom: Int
    }

    var body: some View {
        GeometryReader { geo in
            let size = CGSize(width: geo.size.width / scale, height: geo.size.height / scale)
            surface(size)
                .task(id: key(size)) {
                    guard ready == nil else { return }
                    var current = document
                    current.window = window
                    let made = await GraphEngine.build(current, size: size)
                    guard !Task.isCancelled else { return }
                    self.made = made
                    onNotes(made.notes)
                }
                .accessibilityElement()
                .accessibilityLabel("Grafico")
                .accessibilityValue(document.items.map(\.text).joined(separator: ", "))
        }
    }

    /// Si ricalcola quando cambiano le formule, o quando ci si è spostati abbastanza da uscire dal margine già pronto.
    private func key(_ size: CGSize) -> Key {
        var plain = document
        plain.window = GraphWindow(x: 0, y: 0, width: 1, stretch: window.stretch)
        let r = window.rect(size)
        func cell(_ v: Double) -> Int { let c = (v * 4).rounded(); return abs(c) < 1e15 ? Int(c) : 0 }
        return Key(document: plain, size: size, x: cell(window.x / max(r.width, 1e-12)), y: cell(window.y / max(r.height, 1e-12)), zoom: cell(log2(window.width)))
    }

    @ViewBuilder
    private func surface(_ size: CGSize) -> some View {
        let canvas = Canvas { context, _ in context.scaleBy(x: scale, y: scale); draw(&context, size) }
            .contentShape(Rectangle())
            .overlay(alignment: .topLeading) { if let trace { bubble(trace, size) } }
        #if os(macOS)
        let pointed = canvas.onContinuousHover { phase in
            if case .active(let p) = phase, start == nil { trace = nearest(p, size, reach: 14) } else { trace = nil }
        }
        if interactive {
            pointed.gesture(pan(size)).simultaneousGesture(pinch(size))
                .background(GraphScroll { delta, point in window = window.zoomed(exp(delta * 0.01), at: point, size) })
        } else { pointed }
        #else
        if interactive {
            canvas.gesture(pan(size)).simultaneousGesture(pinch(size))
        } else { canvas }
        #endif
    }

    // MARK: Gesti

    private func pan(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { drag in
                if start == nil {
                    start = window
                    #if !os(macOS)
                    // Toccando vicino a una curva la si segue con il dito; altrove si sposta il piano.
                    trace = nearest(drag.startLocation, size, reach: 24)
                    tracing = trace != nil
                    #endif
                }
                if tracing { trace = nearest(drag.location, size, reach: .infinity) ?? trace; return }
                guard let start, hypot(drag.translation.width, drag.translation.height) > 3 else { return }
                trace = nil
                let r = start.rect(size)
                window.x = start.x - drag.translation.width / size.width * r.width
                window.y = start.y + drag.translation.height / size.height * r.height
            }
            .onEnded { _ in start = nil; tracing = false }
    }

    private func pinch(_ size: CGSize) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                tracing = false
                trace = nil
                let from = pinchStart ?? window
                if pinchStart == nil { pinchStart = window }
                window = from.zoomed(value.magnification, at: value.startLocation, size)
                // Mentre si ingrandisce lo spostamento riparte da qui.
                start = window
            }
            .onEnded { _ in pinchStart = nil; start = nil }
    }
    @State private var pinchStart: GraphWindow?

    /// Il punto notevole o il punto di una curva più vicino.
    private func nearest(_ p: CGPoint, _ size: CGSize, reach: Double) -> Trace? {
        let limit = min(reach, 14)
        if let dot = scene.dots.map({ ($0, distance(window.point($0.at, size), p)) }).filter({ $0.1 < limit }).min(by: { $0.1 < $1.1 })?.0 {
            return Trace(at: dot.at, color: dot.color, title: dot.title)
        }
        let x = window.value(p, size).x
        var best: (Trace, Double)?
        for one in scene.traces {
            let y = one.f(x)
            guard y.isFinite else { continue }
            let at = CGPoint(x: x, y: y), far = abs(window.point(at, size).y - p.y)
            if far < reach, far < best?.1 ?? .infinity { best = (Trace(at: at, color: one.color, title: ""), far) }
        }
        return best?.0
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }

    private func bubble(_ trace: Trace, _ size: CGSize) -> some View {
        let p = window.point(trace.at, size)
        let digits = max(3, min(8, Int(log10(max(abs(trace.at.x), 1) / max(scene.scale, 1e-12))) + 1))
        return ZStack(alignment: .topLeading) {
            Circle().fill(GraphPalette.color(trace.color)).stroke(.background, lineWidth: 2).frame(width: 11, height: 11)
                .position(p)
            VStack(alignment: .leading, spacing: 1) {
                if !trace.title.isEmpty { Text(trace.title).font(.caption2).foregroundStyle(.secondary) }
                Text("(\(GraphText.number(trace.at.x, digits: digits)); \(GraphText.number(trace.at.y, digits: digits)))").font(.caption.monospacedDigit().weight(.medium))
            }
            .fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.regularMaterial, in: .rect(cornerRadius: 8))
            .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
            .position(x: min(max(p.x, 76), max(76, size.width - 76)), y: p.y > 56 ? p.y - 32 : p.y + 32)
        }
        .allowsHitTesting(false)
    }

    // MARK: Disegno

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        let r = window.rect(size)
        guard window.isValid, size.width > 10, size.height > 10 else { return }
        axes(&context, size, r)
        let toScreen = CGAffineTransform(a: size.width / r.width, b: 0, c: 0, d: -size.height / r.height,
                                         tx: -r.minX * size.width / r.width, ty: r.maxY * size.height / r.height)
        for area in scene.areas { context.fill(area.path.applying(toScreen), with: .color(GraphPalette.color(area.color).opacity(colorScheme == .dark ? 0.28 : 0.18))) }
        for x in scene.asymptotes {
            var line = Path()
            let sx = window.point(CGPoint(x: x, y: 0), size).x
            line.move(to: CGPoint(x: sx, y: 0)); line.addLine(to: CGPoint(x: sx, y: size.height))
            context.stroke(line, with: .color(.secondary.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
        }
        for curve in scene.curves {
            var path = Path()
            for line in curve.lines { path.addLines(line) }
            context.stroke(path.applying(toScreen), with: .color(GraphPalette.color(curve.color).opacity(curve.thin ? 0.75 : 1)),
                           style: StrokeStyle(lineWidth: curve.thin ? 1.5 : 2.5, lineCap: .round, lineJoin: .round, dash: curve.dashed ? [7, 5] : []))
        }
        for dot in scene.dots {
            let p = window.point(dot.at, size)
            guard p.x > -10, p.y > -10, p.x < size.width + 10, p.y < size.height + 10 else { continue }
            let color = GraphPalette.color(dot.color)
            let radius: Double = dot.kind == .point || dot.kind == .open ? 5 : 3.5
            let circle = Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
            if dot.kind == .point || dot.kind == .sum { context.fill(circle, with: .color(color)) } else {
                context.fill(circle, with: .style(.background))
                context.stroke(circle, with: .color(color), lineWidth: 2)
            }
        }
    }

    private func step(_ span: Double, _ length: Double, pi: Bool) -> (Double, Int) {
        let raw = span / max(length, 1) * min(76, max(length / 5, 40))
        if pi {
            let n = (log2(raw / .pi)).rounded(.up)
            if n >= -4, n < 20 { return (.pi * pow(2, n), n <= 0 ? 4 : 2) }
        }
        let base = pow(10, floor(log10(raw)))
        for (k, parts) in [(1.0, 5), (2, 4), (5, 5), (10, 5)] where raw <= k * base * 1.0001 { return (k * base, parts) }
        return (10 * base, 5)
    }

    private func axes(_ context: inout GraphicsContext, _ size: CGSize, _ r: CGRect) {
        let (dx, nx) = step(r.width, size.width, pi: document.piAxis), (dy, ny) = step(r.height, size.height, pi: false)
        let ox = min(max(window.point(.zero, size).x, 0), size.width), oy = min(max(window.point(.zero, size).y, 0), size.height)
        func lines(_ step: Double, _ vertical: Bool) -> Path {
            var path = Path()
            let low = vertical ? r.minX : r.minY, high = vertical ? r.maxX : r.maxY
            var k = (low / step).rounded(.up)
            while k * step <= high {
                let p = window.point(CGPoint(x: k * step, y: k * step), size)
                if vertical { path.move(to: CGPoint(x: p.x, y: 0)); path.addLine(to: CGPoint(x: p.x, y: size.height)) }
                else { path.move(to: CGPoint(x: 0, y: p.y)); path.addLine(to: CGPoint(x: size.width, y: p.y)) }
                k += 1
            }
            return path
        }
        if document.grid {
            context.stroke(lines(dx / Double(nx), true), with: .color(.primary.opacity(0.05)), lineWidth: 0.75)
            context.stroke(lines(dy / Double(ny), false), with: .color(.primary.opacity(0.05)), lineWidth: 0.75)
            context.stroke(lines(dx, true), with: .color(.primary.opacity(0.13)), lineWidth: 0.75)
            context.stroke(lines(dy, false), with: .color(.primary.opacity(0.13)), lineWidth: 0.75)
        }
        var axis = Path()
        if r.minY <= 0, r.maxY >= 0 {
            axis.move(to: CGPoint(x: 0, y: oy)); axis.addLine(to: CGPoint(x: size.width, y: oy))
            axis.move(to: CGPoint(x: size.width - 7, y: oy - 4)); axis.addLine(to: CGPoint(x: size.width - 1, y: oy)); axis.addLine(to: CGPoint(x: size.width - 7, y: oy + 4))
        }
        if r.minX <= 0, r.maxX >= 0 {
            axis.move(to: CGPoint(x: ox, y: 0)); axis.addLine(to: CGPoint(x: ox, y: size.height))
            axis.move(to: CGPoint(x: ox - 4, y: 7)); axis.addLine(to: CGPoint(x: ox, y: 1)); axis.addLine(to: CGPoint(x: ox + 4, y: 7))
        }
        context.stroke(axis, with: .color(.primary.opacity(0.65)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
        // I numeri restano visibili anche quando l'asse è fuori: si appoggiano al bordo.
        func label(_ text: String, _ p: CGPoint, _ anchor: UnitPoint) {
            let resolved = context.resolve(Text(text).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary))
            let s = resolved.measure(in: size)
            var box = CGRect(x: p.x - s.width * anchor.x, y: p.y - s.height * anchor.y, width: s.width, height: s.height)
            box.origin.x = min(max(box.minX, 3), max(3, size.width - s.width - 3)); box.origin.y = min(max(box.minY, 2), max(2, size.height - s.height - 2))
            context.fill(Path(roundedRect: box.insetBy(dx: -2, dy: 0), cornerRadius: 3), with: .style(.background.opacity(0.75)))
            context.draw(resolved, in: box)
        }
        let digits = { (v: Double, step: Double) in max(3, Int(log10(max(abs(v), 1e-300) / step).rounded(.up)) + 2) }
        var k = (r.minX / dx).rounded(.up)
        while k * dx <= r.maxX {
            let v = k * dx, x = window.point(CGPoint(x: v, y: 0), size).x
            if k != 0, x > 14, x < size.width - 18 { label(document.piAxis ? GraphText.pi(v) : GraphText.number(v, digits: digits(v, dx)), CGPoint(x: x, y: oy + 4), .top) }
            k += 1
        }
        k = (r.minY / dy).rounded(.up)
        while k * dy <= r.maxY {
            let v = k * dy, y = window.point(CGPoint(x: 0, y: v), size).y
            if k != 0, y > 14, y < size.height - 12 { label(GraphText.number(v, digits: digits(v, dy)), CGPoint(x: ox - 5, y: y), .trailing) }
            k += 1
        }
        if r.minX < 0, r.maxX > 0, r.minY < 0, r.maxY > 0 { label("0", CGPoint(x: ox - 5, y: oy + 4), .topTrailing) }
    }
}

#if os(macOS)
/// Rotella e due dita sul trackpad: ingrandiscono il grafico sotto il puntatore.
private struct GraphScroll: NSViewRepresentable {
    let onScroll: (Double, CGPoint) -> Void

    final class Catcher: NSView {
        var onScroll: (Double, CGPoint) -> Void = { _, _ in }
        private var monitor: Any?
        override var isFlipped: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === self.window else { return event }
                let point = self.convert(event.locationInWindow, from: nil)
                guard self.bounds.contains(point) else { return event }
                let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 8
                if delta != 0 { self.onScroll(delta, point) }
                return nil
            }
        }
    }

    func makeNSView(context: Context) -> Catcher { let view = Catcher(); view.onScroll = onScroll; return view }
    func updateNSView(_ view: Catcher, context: Context) { view.onScroll = onScroll }
    static func dismantleNSView(_ view: Catcher, coordinator: ()) { view.removeFromSuperview() }
}
#endif

/// Una formula disegnata; se non è valida (o mentre si prepara) mostra il testo.
struct GraphFormula: View {
    let text: String
    var size: CGFloat = 17
    @Environment(\.colorScheme) private var colorScheme
    @State private var picture: MathPicture?

    var body: some View {
        Group {
            if let picture {
                picture.image.resizable().scaledToFit().frame(maxWidth: picture.size.width, maxHeight: picture.size.height, alignment: .leading)
                    .frame(idealWidth: picture.size.width, idealHeight: picture.size.height)
            } else {
                Text(text).font(.system(size: size * 0.85, design: .monospaced)).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .task(id: "\(text)|\(colorScheme == .dark)|\(size)") {
            picture = await MathPicture.render(GraphText.tex(text), display: true, size: size, dark: colorScheme == .dark)
        }
        .accessibilityLabel(text)
    }
}

/// Il blocco nella pagina: grafico fermo e legenda.
struct GraphBlockContent: View {
    let text: String
    let data: Data?
    var height: CGFloat = 320
    /// Un grafico scritto dal tutor non ha ancora un'inquadratura: la si trova qui.
    @State private var found: GraphWindow?

    var body: some View {
        let document = GraphDocument(text: text, data: data)
        if document.items.isEmpty {
            Label("Scrivi una funzione, a mano o con la tastiera", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                .font(Look.body).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 90)
                .background(.primary.opacity(0.05), in: .rect(cornerRadius: 14, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { geo in
                    GraphPlot(document: document, window: .constant(data == nil ? found ?? document.window : document.window(in: geo.size)))
                }
                    .frame(height: height)
                    .clipShape(.rect(cornerRadius: 10))
                GraphLegend(document: document)
            }
            .task(id: text) { if data == nil { found = await GraphEngine.fitted(document, size: CGSize(width: 600, height: height)) } }
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.primary.opacity(0.14), lineWidth: 1))
        }
    }
}

struct GraphLegend: View {
    let document: GraphDocument
    @State private var values: [UUID: String] = [:]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { entries }
            VStack(alignment: .leading, spacing: 6) { entries }
        }
        .task(id: document.text) {
            // I risultati (integrali, somme, limiti) si scrivono accanto alla formula.
            let scene = await GraphEngine.build(document, size: CGSize(width: 120, height: 80))
            var out: [UUID: String] = [:]
            for (item, note) in zip(document.items, scene.notes) { if case .value(let v) = note { out[item.id] = GraphText.value(v) } }
            values = out
        }
    }

    private var entries: some View {
        ForEach(document.items.filter { !$0.hidden && !$0.text.isEmpty }) { item in
            HStack(spacing: 7) {
                Circle().fill(GraphPalette.color(item.color)).frame(width: 9, height: 9)
                GraphFormula(text: item.text, size: 14)
                if let value = values[item.id] { Text(value).font(Look.body.monospacedDigit()).foregroundStyle(.secondary) }
            }
            .fixedSize()
        }
    }
}
