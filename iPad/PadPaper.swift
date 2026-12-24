import SwiftUI
import UIKit

/// Sfondo della pagina sull'iPad: quadretti, puntini o righe disegnati come una piastrella ripetuta dalla GPU.
/// Il disegno è di pochi punti per lato, anche su una pagina lunga molti fogli: niente immagini grandi
/// quanto la pagina (su una pagina lunga erano centinaia di MB e l'iPad si bloccava).
struct PadPaperBackground: View {
    let style: PaperStyle
    /// Dove cade una riga (l'inizio del primo blocco): le altre seguono ogni `spacing`.
    var phase: CGFloat = 0

    var body: some View {
        if let kind = style.kind {
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    PadPaperPattern(kind: kind, step: style.spacing, phase: phase)
                    // Fine di ogni foglio: riga tratteggiata, ombra leggera e numero del foglio dopo.
                    let sheets = Int(geo.size.height / PaperStyle.sheetHeight - 0.01)
                    if sheets >= 1 {
                        ForEach(1...sheets, id: \.self) { sheet in
                            PadSheetEdge(number: sheet + 1)
                                .offset(y: CGFloat(sheet) * PaperStyle.sheetHeight - 18)
                        }
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

private struct PadSheetEdge: View {
    let number: Int

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.primary.opacity(0), .primary.opacity(0.05)], startPoint: .top, endPoint: .bottom)
                .frame(height: 18)
            PadDashedLine().stroke(.primary.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                .frame(height: 1)
            Text("\(number)").font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 14).padding(.top, 3)
        }
    }
}

private nonisolated struct PadDashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { $0.move(to: CGPoint(x: 0, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
    }
}

/// La piastrella ripetuta: un colore "a motivo" come sfondo di una vista UIKit, che Core Animation ripete da sé.
private struct PadPaperPattern: UIViewRepresentable {
    let kind: PaperStyle.Kind
    let step: CGFloat
    let phase: CGFloat

    func makeUIView(context: Context) -> PatternHost { PatternHost() }

    func updateUIView(_ view: PatternHost, context: Context) {
        view.configure(kind: kind, step: step, phase: phase)
    }

    final class PatternHost: UIView {
        private let tiles = UIView()
        private var step: CGFloat = 20
        private var phase: CGFloat = 0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            clipsToBounds = true
            backgroundColor = .clear
            addSubview(tiles)
        }

        required init?(coder: NSCoder) { fatalError() }

        func configure(kind: PaperStyle.Kind, step: CGFloat, phase: CGFloat) {
            self.step = step
            self.phase = phase
            tiles.backgroundColor = PadPaperTile.color(kind: kind, step: step)
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Le righe cadono a phase + k·step: si sposta il motivo di quel tanto (al massimo un passo).
            var offset = phase.truncatingRemainder(dividingBy: step)
            if offset <= 0 { offset += step }
            tiles.frame = CGRect(x: 0, y: offset - step, width: bounds.width, height: bounds.height + step)
        }
    }
}

@MainActor
enum PadPaperTile {
    private static var cache: [String: UIColor] = [:]

    /// Colore a motivo che segue il tema chiaro o scuro; le piastrelle si disegnano una volta sola.
    static func color(kind: PaperStyle.Kind, step: CGFloat) -> UIColor {
        let key = "\(kind.rawValue)-\(step)"
        if let cached = cache[key] { return cached }
        let light = UIColor(patternImage: tile(kind: kind, step: step, dark: false))
        let dark = UIColor(patternImage: tile(kind: kind, step: step, dark: true))
        let color = UIColor { $0.userInterfaceStyle == .dark ? dark : light }
        cache[key] = color
        return color
    }

    private static func tile(kind: PaperStyle.Kind, step: CGFloat, dark: Bool) -> UIImage {
        let ink = dark ? UIColor.white : UIColor.black
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = 0 // risoluzione dello schermo
        return UIGraphicsImageRenderer(size: CGSize(width: step, height: step), format: format).image { context in
            let cg = context.cgContext
            switch kind {
            case .grid:
                cg.setFillColor(ink.withAlphaComponent(0.09).cgColor)
                cg.fill(CGRect(x: 0, y: step - 0.5, width: step, height: 1))
                cg.fill(CGRect(x: step - 0.5, y: 0, width: 1, height: step - 0.5))
                cg.fill(CGRect(x: 0, y: 0, width: 0.5, height: step - 0.5))
                cg.fill(CGRect(x: 0, y: 0, width: step, height: 0.5))
            case .lines:
                cg.setFillColor(ink.withAlphaComponent(0.09).cgColor)
                cg.fill(CGRect(x: 0, y: step - 0.5, width: step, height: 0.5))
                cg.fill(CGRect(x: 0, y: 0, width: step, height: 0.5))
            case .dots:
                // Il puntino è diviso tra i quattro angoli, così cade esattamente sugli incroci.
                cg.setFillColor(ink.withAlphaComponent(dark ? 0.28 : 0.24).cgColor)
                let r: CGFloat = 1.2
                for corner in [CGPoint(x: 0, y: 0), CGPoint(x: step, y: 0), CGPoint(x: 0, y: step), CGPoint(x: step, y: step)] {
                    cg.fillEllipse(in: CGRect(x: corner.x - r, y: corner.y - r, width: 2 * r, height: 2 * r))
                }
            }
        }
    }
}

// MARK: - Zoom a schermo intero

/// Dispone la pagina alla sua larghezza normale e la ingrandisce: occupa width·zoom × altezza·zoom,
/// così la vista che scorre sa fin dove andare in orizzontale e in verticale.
nonisolated struct PadZoomFrame: Layout {
    let zoom: CGFloat
    let width: CGFloat

    private func base(_ proposal: ProposedViewSize) -> CGFloat { width > 0 ? width : (proposal.width ?? PadPageView.sheetWidth) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = base(proposal)
        let size = subviews.first?.sizeThatFits(ProposedViewSize(width: w, height: nil)) ?? .zero
        return CGSize(width: w * zoom, height: size.height * zoom)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: base(proposal), height: nil))
    }
}

/// Uscendo dallo schermo intero la pagina torna alla sua misura: si toglie lo spostamento orizzontale dello zoom
/// (restava, e la pagina finiva tagliata sotto la barra laterale) e si resta allo stesso punto in altezza.
@MainActor
enum PadScrollReset {
    static func backToNormal(_ scroll: UIScrollView) {
        let top = scroll.adjustedContentInset.top
        let height = max(1, scroll.contentSize.height)
        let place = min(1, max(0, (scroll.contentOffset.y + top) / height))
        func apply() {
            guard scroll.window != nil, !scroll.isTracking, !scroll.isDecelerating else { return }
            let lowest = max(-top, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
            let y = min(max(-top, place * scroll.contentSize.height - top), lowest)
            scroll.setContentOffset(CGPoint(x: -scroll.adjustedContentInset.left, y: y), animated: false)
            #if DEBUG
            PadInkLog.write("RITORNO offset=\(scroll.contentOffset) inset=\(scroll.adjustedContentInset) vista=\(scroll.convert(scroll.bounds, to: nil)) contenuto=\(scroll.contentSize)")
            #endif
        }
        // Subito, e di nuovo quando la barra laterale ha finito di comparire (la pagina cambia larghezza).
        DispatchQueue.main.async(execute: apply)
        for delay in [0.25, 0.6] { DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: apply) }
    }
}

/// Pizzico con due dita sulla vista che scorre la pagina (anche sopra testo e inchiostro).
struct PadPinchProbe: UIViewRepresentable {
    let enabled: Bool
    /// Durante il gesto: ingrandimento rispetto all'inizio e punto (nel contenuto) tra le dita.
    let onChange: (CGFloat, CGPoint) -> Void
    /// Fine del gesto: ingrandimento finale, punto tra le dita e vista che scorre.
    let onEnd: (CGFloat, CGPoint, UIScrollView) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.coordinator = context.coordinator
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        context.coordinator.onChange = onChange
        context.coordinator.onEnd = onEnd
        context.coordinator.pinch.isEnabled = enabled
    }

    static func dismantleUIView(_ probe: Probe, coordinator: Coordinator) {
        coordinator.pinch.view?.removeGestureRecognizer(coordinator.pinch)
    }

    final class Probe: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            guard window != nil, let coordinator, coordinator.pinch.view == nil else { return }
            var view = superview
            while let current = view {
                if let scroll = current as? UIScrollView { scroll.addGestureRecognizer(coordinator.pinch); return }
                view = current.superview
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChange: ((CGFloat, CGPoint) -> Void)?
        var onEnd: ((CGFloat, CGPoint, UIScrollView) -> Void)?
        private var anchor: CGPoint = .zero
        lazy var pinch: UIPinchGestureRecognizer = {
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handle(_:)))
            pinch.delegate = self
            // Solo le dita: la penna continua a scrivere.
            pinch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            return pinch
        }()

        /// Mentre la penna scrive lo scorrimento è spento, e con lui il pizzico (può essere il palmo).
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (gestureRecognizer.view as? UIScrollView)?.panGestureRecognizer.isEnabled ?? true
        }

        @objc private func handle(_ pinch: UIPinchGestureRecognizer) {
            guard let scroll = pinch.view as? UIScrollView else { return }
            switch pinch.state {
            case .began:
                anchor = pinch.location(in: scroll)
                onChange?(pinch.scale, anchor)
            case .changed:
                onChange?(pinch.scale, anchor)
            case .ended:
                onEnd?(pinch.scale, anchor, scroll)
            default:
                onEnd?(1, anchor, scroll)
            }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// "Fine" dei fogli: la spunta scura sul giallo, che si legge in chiaro e in scuro.
struct PadDoneButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Label { Text("Fine") } icon: { Image(uiImage: PadToggleIcon.done) } }
            .buttonStyle(.glassProminent).tint(Look.accent)
    }
}

/// Icona "acceso" per la barra: il simbolo bianco su un quadratino pieno color oro, come un interruttore attivo.
/// È un'immagine a colori originali, perché la barra degli strumenti ricolora i simboli normali.
@MainActor
enum PadToggleIcon {
    private static var cache: [String: UIImage] = [:]

    /// La spunta di "Fine", scura.
    static let done = UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))?
        .withTintColor(UIColor(white: 0, alpha: 0.85), renderingMode: .alwaysOriginal) ?? UIImage()

    static func on(_ symbol: String, dark: Bool) -> UIImage {
        let key = symbol + (dark ? "-d" : "-l")
        if let cached = cache[key] { return cached }
        let side: CGFloat = 26
        let config = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        let glyph = UIImage(systemName: symbol, withConfiguration: config)?.withTintColor(.white, renderingMode: .alwaysOriginal)
        let gold = dark ? UIColor(red: 0.86, green: 0.67, blue: 0.16, alpha: 1) : UIColor(red: 0.84, green: 0.60, blue: 0.04, alpha: 1)
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            gold.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: side, height: side), cornerRadius: 7).fill()
            if let glyph {
                let size = glyph.size
                glyph.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
            }
        }.withRenderingMode(.alwaysOriginal)
        cache[key] = image
        return image
    }
}
