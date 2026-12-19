import PencilKit
import SwiftUI

/// Grande quanto il foglio, dentro la vista che scorre: tiene la tela (grande quanto lo schermo) sulla parte
/// visibile. Così dita, scorrimento e pizzico arrivano alla pagina anche quando toccano la tela.
final class PadInkContainer: UIView {
    let canvas = PadInkCanvasView()
    var onLayout: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(canvas)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        onLayout?()
    }

    /// Solo la tela riceve i tocchi, mai questo contenitore: il testo sotto resta toccabile.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// Inchiostro sopra tutta la pagina: una tela trasparente grande quanto lo schermo, che segue lo scorrimento
/// del foglio (PencilKit disegna solo la parte visibile: veloce, poca memoria e niente lampeggi).
/// Apple Pencil scrive appena tocca la pagina (e si accende la barra degli strumenti); il dito scorre
/// e scrive il testo come sempre. Lo scarabocchio veloce cancella, due dita annullano, tre ripetono.
struct PadPageInk: UIViewRepresentable {
    let page: Page
    /// Modalità penna: barra visibile; nel simulatore anche il puntatore disegna.
    let active: Bool
    let store: PadStore
    /// Margine tra il bordo della tela e l'inizio del testo: l'inchiostro si salva rispetto al testo.
    let origin: CGPoint
    /// Scala del foglio sullo schermo (zoom e rimpicciolimento per la finestra). È lo zoom vero di PencilKit: il disegno
    /// resta nelle misure del foglio, così il tratto ha lo stesso spessore a ogni zoom e nulla si ridisegna.
    var scale: CGFloat = 1
    /// Pizzico in corso (solo vista, non si scrive): lo mostra PencilKit, attorno al punto tra le dita.
    var pinch: CGFloat = 1
    var pinchPoint: CGPoint = .zero
    /// Versione degli strumenti scelti: cambiandola si rifà la tavolozza.
    var toolsVersion = 0

    func makeCoordinator() -> Coordinator { Coordinator(page: page, store: store) }

    func makeUIView(context: Context) -> PadInkContainer {
        let container = PadInkContainer()
        let canvas = container.canvas
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        #if targetEnvironment(simulator)
        canvas.drawingPolicy = .anyInput
        #else
        canvas.drawingPolicy = .pencilOnly
        #endif
        context.coordinator.origin = origin
        context.coordinator.scale = scale
        context.coordinator.container = container
        context.coordinator.pinch = pinch
        context.coordinator.pinchPoint = pinchPoint
        if let data = page.inkData, let drawing = try? PKDrawing(data: data) {
            canvas.drawing = PadInkOrder.arranged(drawing).transformed(using: CGAffineTransform(translationX: origin.x, y: origin.y))
            canvas.undoManager?.removeAllActions()
        }
        canvas.resetStrokeCount()
        canvas.delegate = context.coordinator
        let store = store, locked = page.isLocked
        let coordinator = context.coordinator
        coordinator.canvas = canvas
        canvas.whenIdle = { [weak coordinator] work in coordinator?.whenIdle("evidenziatore", work) }
        canvas.onStrokeCancelled = { [weak coordinator] in coordinator?.strokeCancelled() }
        canvas.onPencilTouch = { [weak coordinator] in
            guard !locked, !store.inkMode else { return }
            // La modalità penna cambia la pagina e apre la tavolozza: si accende quando il primo tratto è finito.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                coordinator?.whenIdle("penna") {
                    guard !store.inkMode else { return }
                    store.focus(nil)
                    withAnimation(.snappy) { store.inkMode = true }
                }
            }
        }
        container.onLayout = { [weak coordinator] in coordinator?.attach(); coordinator?.sync() }
        DispatchQueue.main.async { coordinator.attach(); coordinator.sync() }
        #if DEBUG
        // Prova: "-cerchio-prova" disegna un cerchio attorno all'inchiostro e lo tocca con la penna.
        // Prova: "-tratto-prova" aggiunge una riga, per controllare che l'inchiostro si salvi.
        if ProcessInfo.processInfo.arguments.contains("-tratto-prova") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let points = (0...40).map { i in
                    PKStrokePoint(location: CGPoint(x: 80 + Double(i) * 6, y: 300 + sin(Double(i) / 4) * 20), timeOffset: Double(i) * 0.01,
                                  size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                }
                canvas.drawing.strokes.append(PKStroke(ink: PKInk(.pen, color: .systemRed), path: PKStrokePath(controlPoints: points, creationDate: Date())))
            }
        }
        if ProcessInfo.processInfo.arguments.contains("-cerchio-prova"), let bounds = Optional(canvas.drawing.bounds), !bounds.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                func stroke(_ pts: [CGPoint]) -> PKStroke {
                    let p = pts.enumerated().map { PKStrokePoint(location: $0.element, timeOffset: Double($0.offset) * 0.01, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2) }
                    return PKStroke(ink: PKInk(.pen, color: .systemBlue), path: PKStrokePath(controlPoints: p, creationDate: Date()))
                }
                let r = bounds.insetBy(dx: -20, dy: -20)
                let circle = (0...80).map { i -> CGPoint in
                    let a = Double(i) / 80 * 2 * .pi
                    return CGPoint(x: r.midX + cos(a) * r.width / 2, y: r.midY + sin(a) * r.height / 2)
                }
                canvas.drawing.strokes.append(stroke(circle))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    canvas.drawing.strokes.append(stroke([CGPoint(x: r.midX, y: r.midY), CGPoint(x: r.midX + 1, y: r.midY + 1)]))
                }
            }
        }
        #endif
        return container
    }

    func updateUIView(_ container: PadInkContainer, context: Context) {
        let coordinator = context.coordinator
        coordinator.whenIdle("aggiorna") { apply(to: container.canvas, coordinator) }
    }

    private func apply(to canvas: PadInkCanvasView, _ coordinator: Coordinator) {
        #if DEBUG
        if let pan = coordinator.debugScroll?.panGestureRecognizer {
            PadInkLog.write("pan tipi=\(pan.allowedTouchTypes) bounce=\(coordinator.debugScroll?.alwaysBounceVertical ?? false)")
        }
        PadInkLog.write("update origin=\(origin) scale=\(scale) zoomScale=\(canvas.zoomScale) offset=\(canvas.contentOffset) frame=\(canvas.frame.size) tool=\(type(of: canvas.tool))")
        #endif
        coordinator.scale = scale
        if coordinator.origin != origin {
            // Cambia il margine del foglio: i tratti restano accanto al testo.
            let dx = origin.x - coordinator.origin.x, dy = origin.y - coordinator.origin.y
            coordinator.origin = origin
            coordinator.moving = true
            canvas.drawing = canvas.drawing.transformed(using: CGAffineTransform(translationX: dx, y: dy))
            // I tratti da annullare si riferivano alla posizione di prima: non si possono più annullare.
            canvas.undoManager?.removeAllActions()
            canvas.resetStrokeCount()
            coordinator.moving = false
        }
        coordinator.pinch = pinch
        coordinator.pinchPoint = pinchPoint
        coordinator.sync()
        canvas.isUserInteractionEnabled = !page.isLocked
        canvas.fingerPassesThrough = !active
        coordinator.gestures.isEnabled = active
        coordinator.refreshPicker(toolsVersion)
        coordinator.showPicker(active)
        if !active { coordinator.saveNow(closing: true) }
    }

    static func dismantleUIView(_ container: PadInkContainer, coordinator: Coordinator) {
        coordinator.abandonStroke()
        coordinator.gestures.remove()
        coordinator.detach()
        coordinator.showPicker(false)
        coordinator.saveNow(closing: true)
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let page: Page
        let store: PadStore
        weak var canvas: PadInkCanvasView?
        var origin: CGPoint = .zero
        var scale: CGFloat = 1
        var moving = false
        weak var container: PadInkContainer?
        var pinch: CGFloat = 1
        var pinchPoint: CGPoint = .zero
        private weak var scroll: UIScrollView?
        private var offsetObservation: NSKeyValueObservation?

        /// Mette la tela sopra la parte visibile del foglio: stesso punto dello schermo, stesso scorrimento.
        /// Durante il pizzico PencilKit la ingrandisce attorno al punto tra le dita (nessuno scrive mentre pizzica).
        func sync() {
            guard !drawing, let canvas, let container, let scroll, container.window != nil else { return }
            let visible = scroll.convert(scroll.bounds, to: container)
            if canvas.frame != visible { canvas.frame = visible }
            let zoom = scale * pinch
            if abs(canvas.zoomScale - zoom) > 0.0001 {
                canvas.minimumZoomScale = min(zoom, 1)
                canvas.maximumZoomScale = max(zoom, 1)
                canvas.pinchGestureRecognizer?.isEnabled = false
                canvas.setZoomScale(zoom, animated: false)
            }
            if pinch == 1, canvas.contentSize != container.bounds.size { canvas.contentSize = container.bounds.size }
            let offset = CGPoint(x: visible.minX + pinchPoint.x * (pinch - 1), y: visible.minY + pinchPoint.y * (pinch - 1))
            if abs(canvas.contentOffset.x - offset.x) > 0.01 || abs(canvas.contentOffset.y - offset.y) > 0.01 {
                canvas.contentOffset = offset
            }
        }

        func detach() {
            offsetObservation?.invalidate()
            offsetObservation = nil
            if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
            resignObserver = nil
        }

        // MARK: Tratto in corso

        /// La penna (o la gomma) è sulla tela. Finché scrive, la tela non si tocca: spostarla, ridisegnarla o salvare
        /// faceva sparire per un attimo il tratto in corso. Tutto il resto aspetta che la penna si alzi.
        private(set) var drawing = false
        private var waiting: [(name: String, work: () -> Void)] = []
        private var resignObserver: NSObjectProtocol?

        /// Subito se la penna è alzata, altrimenti alla fine del tratto (di ogni lavoro conta solo l'ultimo).
        func whenIdle(_ name: String, _ work: @escaping () -> Void) {
            guard drawing else { work(); return }
            waiting.removeAll { $0.name == name }
            waiting.append((name, work))
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            #if DEBUG
            PadInkLog.write("INIZIO tratto")
            #endif
            drawing = true
            setFingerGestures(enabled: false)
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            #if DEBUG
            PadInkLog.write("FINE tratto")
            #endif
            drawing = false
            setFingerGestures(enabled: true)
            // PencilKit aggiunge il tratto al disegno subito dopo: prima di allora non si tocca niente.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.flush() }
        }

        /// Il tratto è diventato una selezione: la penna non sta più scrivendo, anche se è ancora giù.
        func strokeCancelled() {
            guard drawing else { return }
            drawing = false
            setFingerGestures(enabled: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.flush() }
        }

        private func flush() {
            guard !drawing else { return }
            let work = waiting
            waiting = []
            work.forEach { $0.work() }
            sync()
        }

        /// La pagina si chiude: quello che aspettava non serve più.
        func abandonStroke() {
            guard drawing else { return }
            drawing = false
            waiting = []
            setFingerGestures(enabled: true)
        }

        /// Il palmo appoggiato mentre si scrive non deve scorrere, ingrandire o annullare.
        private func setFingerGestures(enabled: Bool) {
            gestures.isPaused = !enabled
            guard let scroll else { return }
            scroll.panGestureRecognizer.isEnabled = enabled
            if !enabled, scroll.isDecelerating { scroll.setContentOffset(scroll.contentOffset, animated: false) }
        }

        let gestures = PadInkGestures()
        private var picker: PKToolPicker?
        private var pickerVisible = false

        private var pickerVersion = 0

        func refreshPicker(_ version: Int) {
            guard version != pickerVersion else { return }
            pickerVersion = version
            guard let old = picker, let canvas else { return }
            let wasVisible = pickerVisible
            showPicker(false)
            old.removeObserver(canvas)
            picker = nil
            if wasVisible { showPicker(true) }
        }

        /// Palette di Apple in modalità penna; nascosta quando si torna al testo.
        func showPicker(_ visible: Bool) {
            guard let canvas, visible != pickerVisible else { return }
            pickerVisible = visible
            if visible {
                let picker = picker ?? PadToolPicker.make()
                self.picker = picker
                picker.addObserver(canvas)
                picker.setVisible(true, forFirstResponder: canvas)
                #if DEBUG
                // Prova: "-prima-penna" sceglie la prima penna della tavolozza (non il lazo rimasto da prove precedenti).
                if ProcessInfo.processInfo.arguments.contains("-prima-penna"),
                   let first = picker.toolItems.first(where: { $0 is PKToolPickerInkingItem }) {
                    picker.selectedToolItemIdentifier = first.identifier
                }
                #endif
                #if DEBUG
                // Prova: "-poi-strumento <tipo>" passa a quello strumento dopo 6 secondi.
                let args = ProcessInfo.processInfo.arguments
                if let i = args.firstIndex(of: "-poi-strumento"), i + 1 < args.count {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                        if let item = picker.toolItems.first(where: { $0.identifier.hasPrefix("arqpad.\(args[i + 1]).") }) {
                            picker.selectedToolItemIdentifier = item.identifier
                            PadInkLog.write("STRUMENTO \(item.identifier)")
                        }
                    }
                }
                #endif
                canvas.toolPicker = picker
                canvas.becomeFirstResponder()
            } else if let picker {
                picker.setVisible(false, forFirstResponder: canvas)
                picker.removeObserver(canvas)
                canvas.resignFirstResponder()
            }
        }
        private var pendingSave: Task<Void, Never>?
        private var dirty = false

        init(page: Page, store: PadStore) {
            self.page = page
            self.store = store
        }

        /// La penna non fa mai scorrere la pagina (scrive); il dito sì. Gesti con le dita sulla pagina.
        func attach() {
            #if DEBUG
            PadInkLog.write("attach scroll=\(outerScrollView.map { String(describing: type(of: $0)) } ?? "nessuna") window=\(canvas?.window != nil)")
            #endif
            guard let canvas, let scroll = outerScrollView, scroll !== self.scroll else { return }
            self.scroll = scroll
            #if DEBUG
            // Prova: "-scorri-prova N" scorre la pagina di N punti dopo l'apertura.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-scorri-prova"), i + 1 < args.count, let y = Double(args[i + 1]) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false) }
            }
            #endif
            // La tela segue lo scorrimento nello stesso fotogramma.
            offsetObservation?.invalidate()
            offsetObservation = scroll.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.sync() }
            }
            scroll.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue),
                                                             NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
            gestures.install(on: scroll, canvas: canvas)
            // Uscendo dall'app si salva subito, anche a metà di un tratto o prima della pausa.
            if resignObserver == nil {
                resignObserver = NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.drawing = false
                        self.setFingerGestures(enabled: true)
                        self.flush()
                        self.saveNow(closing: true)
                    }
                }
            }
        }

        #if DEBUG
        var debugScroll: UIScrollView? { outerScrollView }
        #endif

        private var outerScrollView: UIScrollView? {
            var view = container?.superview
            while let current = view {
                if let scroll = current as? UIScrollView { return scroll }
                view = current.superview
            }
            return nil
        }

        #if DEBUG
        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            PadInkLog.write("scroll offset=\(scrollView.contentOffset) scale=\(scrollView.zoomScale)")
        }
        #endif

        func canvasViewSelectionDidChange(_ canvasView: PKCanvasView) {
            (canvasView as? PadInkCanvasView)?.selectionDidChange()
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            #if DEBUG
            PadInkLog.write("drawing strokes=\(canvasView.drawing.strokes.count) tool=\(type(of: canvasView.tool))")
            #endif
            guard !moving else { return }
            (canvasView as? PadInkCanvasView)?.handleDrawingChange()
            dirty = true
            // Si salva poco dopo l'ultimo tratto, non a ogni movimento della penna.
            pendingSave?.cancel()
            pendingSave = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(800))
                guard !Task.isCancelled, let self else { return }
                self.whenIdle("salva") { self.saveNow() }
            }
        }

        private var saveTask: Task<Void, Never>?

        func saveNow(closing: Bool = false) {
            pendingSave?.cancel()
            // Un salvataggio più vecchio ancora in corso non deve sovrascrivere questo.
            if dirty { saveTask?.cancel() }
            guard dirty, let canvas else { return }
            dirty = false
            let saved = canvas.drawing.transformed(using: CGAffineTransform(translationX: -origin.x, y: -origin.y))
            #if DEBUG
            if let last = saved.strokes.last, let first = last.path.first, let end = last.path.last {
                PadInkLog.write("salvato ordine=\(saved.strokes.map { String($0.ink.inkType.rawValue.split(separator: ".").last ?? "") }) punto=\(first.size) az=\(first.azimuth) alt=\(first.altitude) larghezza=\(first.size.width) da=\(first.location.applying(last.transform)) a=\(end.location.applying(last.transform)) scala=\(scale)")
            }
            #endif
            guard !saved.strokes.isEmpty else {
                page.inkData = nil
                store.touch(page)
                store.save()
                return
            }
            // Il disegno si converte in dati fuori dal thread principale: la penna resta fluida anche con tanto inchiostro.
            // Se si chiude la pagina (o si esce dalla penna) si salva subito, per non perdere nulla.
            if closing {
                page.inkData = saved.dataRepresentation()
                store.touch(page)
                store.save()
                return
            }
            saveTask?.cancel()
            // Il salvataggio finisce anche se nel frattempo la pagina si chiude.
            saveTask = Task { [weak self, page, store] in
                let data = await Task.detached(priority: .utility) { saved.dataRepresentation() }.value
                // Nel frattempo può essere cominciato un altro tratto: scrivere ora aggiornerebbe la pagina sotto la penna.
                while self?.drawing == true, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(150)) }
                guard !Task.isCancelled else { return }
                page.inkData = data
                store.touch(page)
                store.save()
            }
        }
    }
}

#if DEBUG
/// Registro di prova dell'inchiostro (solo nel simulatore, con "-registro-penna <file>").
enum PadInkLog {
    static let path: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-registro-penna"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }()

    static func write(_ line: String) {
        guard let path else { return }
        let text = String(format: "%.3f ", CACurrentMediaTime()) + line + "\n"
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile(); handle.write(Data(text.utf8)); try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: Data(text.utf8))
        }
    }
}
#endif
