import PencilKit
import UIKit.UIGestureRecognizerSubclass

// Tratti speciali: qualsiasi penna può scrivere tratteggiato o punteggiato. PencilKit non li ha: mentre la penna scrive il suo
// inchiostro è invisibile e la linea si disegna qui sopra, già tratteggiata; appena la penna si alza il tratto riprende il suo
// colore e una maschera che ne lascia vedere solo dei pezzi. Resta un tratto solo, da spostare, selezionare, cancellare e
// annullare come gli altri, e si vede uguale sul Mac e nei PDF.

enum PadDash {
    /// Pieni e vuoti, uguali mentre si scrive e a tratto finito. I capi tondi escono di mezzo spessore da ogni pezzo.
    static func lengths(_ dash: BoardDash, width: CGFloat) -> [CGFloat] {
        dash == .dashed ? [width * 2 + 5, width * 2 + 5] : [0.01, width * 1.9 + 3]
    }

    /// `ink` è l'inchiostro vero del tratto scritto invisibile, `width` lo spessore scelto per la penna.
    static func apply(_ dash: BoardDash, to stroke: PKStroke, ink: PKInk? = nil, width chosen: CGFloat? = nil) -> PKStroke {
        let ink = ink ?? stroke.ink
        let plain = PKStroke(ink: ink, path: stroke.path, transform: stroke.transform, mask: stroke.mask)
        guard dash != .solid, stroke.mask == nil, stroke.path.count > 1 else { return plain }
        let points = stroke.path.interpolatedPoints(by: .distance(2)).map(\.location)
        let widths = stroke.path.map { max($0.size.width, $0.size.height) }.sorted()
        guard points.count > 3, let widest = widths.last else { return plain }
        let width = max(chosen ?? widths[widths.count / 2], 1)
        let line = CGMutablePath()
        line.addLines(between: points)
        let pieces = line.copy(dashingWithPhase: 0, lengths: lengths(dash, width: width))
            .copy(strokingWithWidth: dash == .dashed ? widest * 1.1 : width * 1.05, lineCap: .round, lineJoin: .round, miterLimit: 2)
        return PKStroke(ink: ink, path: stroke.path, transform: stroke.transform, mask: UIBezierPath(cgPath: pieces))
    }
}

/// La linea tratteggiata mentre la si scrive: segue la penna senza mai rubarle il tocco.
final class PadDashLive: UIGestureRecognizer {
    struct Style: Equatable {
        let dash: BoardDash
        let color: UIColor
        let opacity: Float
        let width: CGFloat
    }

    /// nil: la penna scelta scrive normale e qui non succede niente.
    var style: Style?
    private weak var tracked: UITouch?
    /// Il tratto in corso: pezzi già fermi e, in cima, quello che cresce. A ogni movimento si ridisegna solo l'ultimo,
    /// così un tratto lungo costa quanto uno corto.
    private var current: CALayer?
    private var piece: CAShapeLayer?
    private var count = 0
    private var length: CGFloat = 0
    /// Linee già finite, finché il tratto vero non prende il loro posto.
    private var finished: [CALayer] = []
    private var path = CGMutablePath()
    private var last: CGPoint = .zero

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    private var canvas: PKCanvasView? { view as? PKCanvasView }

    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard tracked == nil else {
            // Un secondo dito: si scorre o si ingrandisce, non si scrive.
            if tracked?.type != .pencil { drop(); state = .failed }
            return
        }
        guard let style, let canvas, canvas.drawingGestureRecognizer.isEnabled,
              let touch = touches.first(where: { $0.type == .pencil }) ?? (canvas.drawingPolicy == .anyInput && touches.count == 1 ? touches.first : nil)
        else { state = .failed; return }
        tracked = touch
        let whole = CALayer()
        whole.opacity = style.opacity
        whole.allowsGroupOpacity = true
        whole.zPosition = 1000
        canvas.layer.addSublayer(whole)
        current = whole
        length = 0
        last = touch.preciseLocation(in: canvas)
        startPiece(at: last)
    }

    private func startPiece(at point: CGPoint) {
        guard let style, let canvas, let current else { return }
        let scale = canvas.zoomScale
        let layer = CAShapeLayer()
        layer.fillColor = nil
        layer.strokeColor = style.color.resolvedColor(with: canvas.traitCollection).cgColor
        layer.lineWidth = style.width * scale
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.lineDashPattern = PadDash.lengths(style.dash, width: max(style.width, 1)).map { NSNumber(value: Double($0 * scale)) }
        // Il tratteggio riprende da dove si era fermato il pezzo prima.
        layer.lineDashPhase = length
        layer.contentsScale = canvas.traitCollection.displayScale
        current.addSublayer(layer)
        piece = layer
        count = 0
        path = CGMutablePath()
        path.move(to: point)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch), let canvas, piece != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for sample in event.coalescedTouches(for: touch) ?? [touch] { add(sample.preciseLocation(in: canvas)) }
        // Il pezzo previsto toglie il ritardo sotto la punta; al prossimo movimento si rifà.
        let shown = path.mutableCopy() ?? path
        shown.addLine(to: last)
        for sample in event.predictedTouches(for: touch) ?? [] { shown.addLine(to: sample.preciseLocation(in: canvas)) }
        piece?.path = shown
    }

    private func add(_ point: CGPoint) {
        guard hypot(point.x - last.x, point.y - last.y) > 0.3 else { return }
        let start = path.currentPoint, end = CGPoint(x: (last.x + point.x) / 2, y: (last.y + point.y) / 2)
        path.addQuadCurve(to: end, control: last)
        // Tra due campioni la curva è quasi dritta: bastano la corda e i due lati.
        length += (2 * hypot(end.x - start.x, end.y - start.y) + hypot(last.x - start.x, last.y - start.y) + hypot(end.x - last.x, end.y - last.y)) / 3
        last = point
        count += 1
        if count >= 120 {
            piece?.path = path.copy()
            startPiece(at: end)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = tracked, touches.contains(touch), let current {
            path.addLine(to: last)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            piece?.path = path.copy()
            CATransaction.commit()
            finished.append(current)
            self.current = nil
            piece = nil
            // Di norma la toglie `clear`; se il tratto non è mai arrivato (un tocco a vuoto) sparisce da sola.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.remove(current) }
        }
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { drop(); state = .failed }

    override func reset() {
        super.reset()
        drop()
        tracked = nil
    }

    /// Il tratto vero è pronto: la linea provvisoria se ne va un attimo dopo, quando PencilKit l'ha già mostrato.
    func clear() {
        let old = finished
        finished = []
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { old.forEach { $0.removeFromSuperlayer() } }
    }

    /// Quello che si stava scrivendo non diventerà un tratto.
    func drop() {
        current?.removeFromSuperlayer()
        current = nil
        piece = nil
    }

    private func remove(_ layer: CALayer) {
        layer.removeFromSuperlayer()
        finished.removeAll { $0 === layer }
    }
}
