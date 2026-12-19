import PencilKit
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

// Tela infinita su iPad. La tela di PencilKit è la vista che scorre e ingrandisce; sotto di lei stanno lo sfondo
// e gli elementi, spostati insieme nello stesso fotogramma senza ricalcolare SwiftUI. La penna disegna sempre;
// il dito sposta la tela o l'elemento che tocca.

/// Filo tra i pulsanti di SwiftUI e la tela.
@Observable
final class PadBoardControl {
    var zoom: CGFloat = 1
    @ObservationIgnored weak var coordinator: PadBoardCanvas.Coordinator?
    /// Centro dello schermo nelle misure della tela: lì si mettono gli elementi nuovi.
    var center: CGPoint { coordinator?.visibleCenter ?? .zero }
}

struct PadBoardView: View {
    @Environment(PadStore.self) private var store
    @Bindable var page: Page
    @State private var model: BoardModel
    @State private var control = PadBoardControl()
    @State private var picking = false
    @State private var photo: PhotosPickerItem?
    @State private var confirmTrash = false

    init(page: Page, store: PadStore) {
        self.page = page
        _model = State(initialValue: BoardModel(page: page, context: store.context) { store.touch(page); store.saveSoon() })
    }

    var body: some View {
        PadBoardCanvas(page: page, model: model, store: store, control: control, active: store.inkMode && !page.isLocked,
                       paper: page.boardPaper, locked: page.isLocked, toolsVersion: PadPenSettings.shared.version)
            .ignoresSafeArea()
            .overlay(alignment: .bottom) {
                HStack(spacing: 12) {
                    if !model.selection.isEmpty, model.editing == nil, !page.isLocked { BoardSelectionBar(model: model) }
                    zoomMenu
                }
                .padding(.bottom, 12)
                .animation(.snappy, value: model.selection.isEmpty)
            }
            .navigationTitle($page.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarRole(.editor)
            .toolbar { toolbar }
            .photosPicker(isPresented: $picking, selection: $photo, matching: .images)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task {
                    guard let data = try? await item.loadTransferable(type: Data.self), let ready = await Board.prepareImage(data) else { return }
                    model.addImage(ready.data, size: ready.size, name: "Immagine.\(ready.ext)", at: control.center)
                }
            }
            .onChange(of: page.title) { store.touch(page); store.saveSoon() }
            .onChange(of: page.isLocked) { model.endEditing(); model.selection = [] }
            .onDisappear {
                model.endEditing()
                store.inkMode = false
                store.save()
            }
            .confirmationDialog("Spostare \"\(page.displayTitle)\" nel Cestino?", isPresented: $confirmTrash, titleVisibility: .visible) {
                Button("Sposta nel Cestino", role: .destructive) { store.trash(page) }
            } message: {
                Text("Potrai ripristinarla da Eliminati di recente.")
            }
            #if DEBUG
            // Prova: "-tela-prova" mette qualche elemento sulla tela vuota.
            .onAppear { if ProcessInfo.processInfo.arguments.contains("-tela-prova"), model.items.isEmpty { seed() } }
            #endif
    }

    #if DEBUG
    private func seed() {
        func put(_ shape: BoardShape, _ text: String, _ x: Double, _ y: Double, color: String) -> UUID? {
            model.add(shape, at: CGPoint(x: x, y: y))
            guard let id = model.selection.first else { return nil }
            model.setColor(color)
            model.beginEditing(id)
            model.draft = text
            model.endEditing()
            return id
        }
        func join(_ a: UUID?, _ b: UUID?) {
            model.selection = Set([a, b].compactMap { $0 })
            model.connect()
        }
        let fall = put(.note, "476 d.C.\nFine dell'Impero romano d'Occidente", -220, -260, color: "yellow")
        let crisis = put(.rounded, "Crisi economica", 160, -380, color: "blue")
        let people = put(.rounded, "Popoli germanici", 160, -220, color: "green")
        let split = put(.rounded, "Divisione dell'impero", 160, -60, color: "purple")
        let odoacer = put(.ellipse, "Odoacre depone Romolo Augustolo", -220, 60, color: "orange")
        for cause in [crisis, people, split] { join(fall, cause) }
        join(fall, odoacer)
        model.selection = []
    }
    #endif

    private var zoomMenu: some View {
        Menu {
            Button { control.coordinator?.fit() } label: { Label("Mostra tutto", systemImage: "arrow.up.left.and.down.right.magnifyingglass") }
            ForEach([0.25, 0.5, 1.0, 2.0], id: \.self) { z in
                Button("\(Int(z * 100))%") { control.coordinator?.setZoom(z) }
            }
        } label: {
            Text("\(Int((control.zoom * 100).rounded()))%").font(.subheadline.weight(.semibold)).monospacedDigit()
                .frame(minWidth: 44, minHeight: 32)
        }
        .buttonStyle(.glass)
        .accessibilityLabel("Zoom")
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { withAnimation(.snappy) { store.sidebarHidden.toggle() } } label: {
                Label(store.sidebarHidden ? "Esci da schermo intero" : "Schermo intero",
                      systemImage: store.sidebarHidden ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
        }
        if !page.isLocked {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { control.coordinator?.undo() } label: { Label("Annulla", systemImage: "arrow.uturn.backward") }
                    .keyboardShortcut("z", modifiers: .command)
                Button { control.coordinator?.redo() } label: { Label("Ripristina", systemImage: "arrow.uturn.forward") }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
            }
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("Sfondo", selection: Binding(get: { page.boardPaper.kind }, set: { setPaper($0, page.boardPaper.spacing) })) {
                        Label("Niente", systemImage: "rectangle").tag(PaperStyle.Kind?.none)
                        ForEach(PaperStyle.Kind.allCases) { Label($0.title, systemImage: $0.symbol).tag(Optional($0)) }
                    }
                    .pickerStyle(.inline)
                    if let kind = page.boardPaper.kind {
                        Picker("Dimensione", selection: Binding(get: { page.boardPaper.spacing }, set: { setPaper(kind, $0) })) {
                            ForEach(PaperStyle.sizes, id: \.self) { Text(PaperStyle.sizeTitle($0)).tag($0) }
                        }
                        .pickerStyle(.menu)
                    }
                } label: { Label("Sfondo", systemImage: (page.boardPaper.kind ?? .dots).symbol) }
                Menu {
                    Button { store.showPenSettings = true } label: { Label("Personalizza strumenti penna…", systemImage: "paintpalette") }
                } label: {
                    Label(store.inkMode ? "Smetti di scrivere a mano" : "Scrivi a mano sulla tela",
                          systemImage: store.inkMode ? "pencil.tip.crop.circle.fill" : "pencil.tip.crop.circle")
                } primaryAction: {
                    model.endEditing()
                    withAnimation(.snappy) { store.inkMode.toggle() }
                }
                Menu {
                    BoardInsertItems { model.add($0, at: control.center, edit: $0 == .text) } addImage: { picking = true }
                } label: { Label("Inserisci", systemImage: "plus.circle") }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button { control.coordinator?.saveNow(closing: true); PadPDFExport.share(model.pdf(), name: page.displayTitle) } label: {
                    Label("Esporta in PDF", systemImage: "doc.richtext")
                }
                Button {
                    page.isFavorite.toggle()
                    store.save()
                } label: {
                    Label(page.isFavorite ? "Togli dai Preferiti" : "Aggiungi ai Preferiti", systemImage: page.isFavorite ? "star.slash" : "star")
                }
                Button {
                    page.isLocked.toggle()
                    store.save()
                } label: { Label(page.isLocked ? "Sblocca la tela" : "Blocca la tela", systemImage: page.isLocked ? "lock.open" : "lock") }
                Button { store.renameFor = page.id } label: { Label("Rinomina", systemImage: "pencil") }
                Section { PadPageActions(page: page) }
                Button(role: .destructive) { confirmTrash = true } label: { Label("Sposta nel Cestino", systemImage: "trash") }
            } label: { Label("Altro", systemImage: "ellipsis") }
        }
    }

    private func setPaper(_ kind: PaperStyle.Kind?, _ spacing: CGFloat) {
        page.boardPaper = PaperStyle(kind: kind, spacing: spacing > 0 ? spacing : kind?.defaultSpacing ?? 0)
        store.touch(page)
        store.saveSoon()
    }
}

// MARK: - Tela

struct PadBoardCanvas: UIViewRepresentable {
    let page: Page
    let model: BoardModel
    let store: PadStore
    let control: PadBoardControl
    let active: Bool
    let paper: PaperStyle
    let locked: Bool
    var toolsVersion = 0

    func makeCoordinator() -> Coordinator { Coordinator(page: page, model: model, store: store, control: control) }

    func makeUIView(context: Context) -> Container {
        let view = Container(model: model)
        context.coordinator.install(in: view)
        return view
    }

    func updateUIView(_ view: Container, context: Context) {
        let coordinator = context.coordinator
        coordinator.whenIdle("aggiorna") {
            view.grid.style = paper
            view.canvas.isUserInteractionEnabled = true
            view.canvas.drawingGestureRecognizer.isEnabled = !locked
            #if targetEnvironment(simulator)
            // Nel simulatore non c'è la penna: in modalità penna disegna il dito, altrimenti muove gli elementi.
            view.canvas.drawingPolicy = active ? .anyInput : .pencilOnly
            #endif
            coordinator.active = active
            coordinator.gestures.isEnabled = active
            coordinator.refreshPicker(toolsVersion)
            coordinator.showPicker(active)
            coordinator.sync()
        }
    }

    static func dismantleUIView(_ view: Container, coordinator: Coordinator) { coordinator.close() }

    /// Sfondo, elementi e tela, uno sopra l'altro.
    final class Container: UIView {
        let canvas = PadInkCanvasView()
        let grid = PadBoardGrid()
        let host: UIHostingController<Layer>
        let model: BoardModel
        var onLayout: (() -> Void)?

        /// Gli elementi su un piano grande quanto la tela, con (0, 0) al centro.
        struct Layer: View {
            let model: BoardModel
            var body: some View {
                let side = Board.half * 2 * model.renderScale
                BoardLayer(model: model, accent: PadAccent.color)
                    .offset(x: side / 2, y: side / 2)
                    .frame(width: side, height: side, alignment: .topLeading)
                    .tint(PadAccent.color)
            }
        }

        init(model: BoardModel) {
            self.model = model
            host = UIHostingController(rootView: Layer(model: model))
            super.init(frame: .zero)
            backgroundColor = .systemBackground
            clipsToBounds = true
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
            host.view.layer.anchorPoint = .zero
            addSubview(grid)
            addSubview(host.view)
            addSubview(canvas)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

        override func layoutSubviews() {
            super.layoutSubviews()
            onLayout?()
        }

        /// Il controller degli elementi fa parte di quello della pagina: senza, il campo di testo perde subito il cursore.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else {
                host.willMove(toParent: nil)
                host.removeFromParent()
                return
            }
            guard host.parent == nil else { return }
            var next: UIResponder? = superview
            while let current = next, !(current is UIViewController) { next = current.next }
            guard let parent = next as? UIViewController else { return }
            parent.addChild(host)
            host.didMove(toParent: parent)
        }

        /// Mentre si scrive in un elemento, i tocchi lì dentro vanno al testo e non alla tela.
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            if let item = model.item(model.editing) {
                let p = convert(point, to: host.view), s = model.renderScale
                let board = CGPoint(x: p.x / s - Board.half, y: p.y / s - Board.half)
                if item.frame.insetBy(dx: -6, dy: -6).contains(board), let hit = host.view.hitTest(p, with: event) { return hit }
            }
            return super.hitTest(point, with: event)
        }
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
        let page: Page
        let model: BoardModel
        let store: PadStore
        let control: PadBoardControl
        let gestures = PadInkGestures()
        var active = false
        private weak var container: Container?
        private var canvas: PadInkCanvasView? { container?.canvas }
        private var placed = false
        private var observers: [NSObjectProtocol] = []
        private let itemPan = UIPanGestureRecognizer()

        init(page: Page, model: BoardModel, store: PadStore, control: PadBoardControl) {
            self.page = page
            self.model = model
            self.store = store
            self.control = control
            super.init()
            control.coordinator = self
        }

        private static let origin = CGAffineTransform(translationX: Board.half, y: Board.half)

        func install(in view: Container) {
            container = view
            let canvas = view.canvas
            canvas.backgroundColor = .clear
            canvas.isOpaque = false
            canvas.contentInsetAdjustmentBehavior = .never
            canvas.drawingPolicy = .pencilOnly
            canvas.takesFingers = true
            canvas.minimumZoomScale = Board.zoom.lowerBound
            canvas.maximumZoomScale = Board.zoom.upperBound
            canvas.showsVerticalScrollIndicator = false
            canvas.showsHorizontalScrollIndicator = false
            canvas.scrollsToTop = false
            if let data = page.inkData, let drawing = try? PKDrawing(data: data) {
                canvas.drawing = PadInkOrder.arranged(drawing).transformed(using: Self.origin)
                canvas.undoManager?.removeAllActions()
            }
            canvas.resetStrokeCount()
            canvas.delegate = self
            if let undo = canvas.undoManager { model.undoManager = undo }
            canvas.whenIdle = { [weak self] work in self?.whenIdle("evidenziatore", work) }
            canvas.onStrokeCancelled = { [weak self] in self?.strokeEnded() }
            canvas.onPencilTouch = { [weak self] in
                guard let self, !self.page.isLocked, !self.store.inkMode else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    self.whenIdle("penna") {
                        guard !self.store.inkMode else { return }
                        self.model.endEditing()
                        withAnimation(.snappy) { self.store.inkMode = true }
                    }
                }
            }
            view.onLayout = { [weak self] in self?.sync() }
            gestures.install(on: view, canvas: canvas)

            let fingers = [NSNumber(value: UITouch.TouchType.direct.rawValue), NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
            canvas.panGestureRecognizer.allowedTouchTypes = fingers
            itemPan.addTarget(self, action: #selector(dragItem(_:)))
            itemPan.maximumNumberOfTouches = 1
            canvas.panGestureRecognizer.require(toFail: itemPan)
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapItem(_:)))
            let double = UITapGestureRecognizer(target: self, action: #selector(doubleTapItem(_:)))
            double.numberOfTapsRequired = 2
            pinch.addTarget(self, action: #selector(pinchBoard(_:)))
            for g in [itemPan, tap, double, pinch] as [UIGestureRecognizer] {
                g.allowedTouchTypes = fingers
                g.delegate = self
                view.addGestureRecognizer(g)
            }

            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.drawing = false
                    self?.model.endEditing()
                    self?.saveNow(closing: true)
                    self?.store.save()
                }
            })
            observers.append(center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] note in
                let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
                MainActor.assumeIsolated { if let frame { self?.avoidKeyboard(frame) } }
            })
        }

        func close() {
            drawing = false
            waiting = []
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            gestures.remove()
            showPicker(false)
            savePlace()
            saveNow(closing: true)
        }

        // MARK: Posizione e zoom

        /// Posizioni delle tele aperte, per ritrovarle com'erano (solo su questo iPad).
        private static let placesKey = "padBoardPlaces"

        private func savePlace() {
            guard placed, let canvas else { return }
            var places = UserDefaults.standard.dictionary(forKey: Self.placesKey) as? [String: [Double]] ?? [:]
            if places.count > 200 { places.removeAll() }
            let c = visibleCenter
            places[page.id.uuidString] = [c.x, c.y, canvas.zoomScale]
            UserDefaults.standard.set(places, forKey: Self.placesKey)
        }

        var visibleCenter: CGPoint {
            guard let canvas, canvas.zoomScale > 0 else { return .zero }
            return CGPoint(x: (canvas.contentOffset.x + canvas.bounds.width / 2) / canvas.zoomScale - Board.half,
                           y: (canvas.contentOffset.y + canvas.bounds.height / 2) / canvas.zoomScale - Board.half)
        }

        private func show(center: CGPoint, zoom: CGFloat) {
            guard let canvas, canvas.bounds.width > 0 else { return }
            let z = min(max(zoom, Board.zoom.lowerBound), Board.zoom.upperBound)
            allowZoom()
            if abs(canvas.zoomScale - z) > 0.0001 { canvas.setZoomScale(z, animated: false) }
            fixContentSize()
            canvas.contentOffset = CGPoint(x: (center.x + Board.half) * z - canvas.bounds.width / 2, y: (center.y + Board.half) * z - canvas.bounds.height / 2)
            settle()
        }

        /// PencilKit può rimettere i suoi limiti (1–1) quando la tela entra nella finestra: si riscrivono.
        private func allowZoom() {
            guard let canvas else { return }
            if canvas.minimumZoomScale != Board.zoom.lowerBound { canvas.minimumZoomScale = Board.zoom.lowerBound }
            if canvas.maximumZoomScale != Board.zoom.upperBound { canvas.maximumZoomScale = Board.zoom.upperBound }
        }

        private func fixContentSize() {
            guard let canvas else { return }
            let side = Board.half * 2 * canvas.zoomScale
            if abs(canvas.contentSize.width - side) > 1 { canvas.contentSize = CGSize(width: side, height: side) }
        }

        func setZoom(_ zoom: CGFloat) { show(center: visibleCenter, zoom: zoom) }

        /// Tutto il contenuto sullo schermo.
        func fit() {
            guard let canvas else { return }
            var box = model.contentBounds
            if !canvas.drawing.strokes.isEmpty { box = box.union(canvas.drawing.bounds.offsetBy(dx: -Board.half, dy: -Board.half)) }
            guard !box.isNull else { show(center: .zero, zoom: 1); return }
            let safe = canvas.bounds.inset(by: container?.safeAreaInsets ?? .zero).insetBy(dx: 40, dy: 60)
            let zoom = min(1, safe.width / max(box.width, 1), safe.height / max(box.height, 1))
            show(center: CGPoint(x: box.midX, y: box.midY), zoom: zoom)
        }

        /// Sposta elementi e sfondo sotto la tela, nello stesso fotogramma dello scorrimento.
        func sync() {
            guard let container, container.bounds.width > 0 else { return }
            let canvas = container.canvas
            if canvas.frame != container.bounds {
                // Cambia la finestra (barra laterale, rotazione): il centro resta al centro.
                let center = visibleCenter, zoom = canvas.zoomScale
                canvas.frame = container.bounds
                if placed { show(center: center, zoom: zoom); return }
            }
            if !placed {
                placed = true
                let places = UserDefaults.standard.dictionary(forKey: Self.placesKey) as? [String: [Double]]
                if let p = places?[page.id.uuidString], p.count == 3, p.allSatisfy(\.isFinite) { show(center: CGPoint(x: p[0], y: p[1]), zoom: p[2]) } else { fit() }
                return
            }
            let zoom = canvas.zoomScale, offset = canvas.contentOffset, scale = model.renderScale
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let side = Board.half * 2 * scale
            container.host.view.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            container.host.view.center = CGPoint(x: -offset.x, y: -offset.y)
            container.host.view.transform = CGAffineTransform(scaleX: zoom / scale, y: zoom / scale)
            container.grid.place(size: container.bounds.size, origin: CGPoint(x: Board.half * zoom - offset.x, y: Board.half * zoom - offset.y), zoom: zoom)
            CATransaction.commit()
            model.show(CGRect(x: offset.x / zoom - Board.half, y: offset.y / zoom - Board.half,
                              width: container.bounds.width / zoom, height: container.bounds.height / zoom))
        }

        /// Zoom fermo: gli elementi si ridisegnano alla misura vera.
        private func settle() {
            guard let canvas else { return }
            if abs(model.renderScale - canvas.zoomScale) > 0.001 { model.renderScale = canvas.zoomScale }
            if abs(control.zoom - canvas.zoomScale) > 0.001 { control.zoom = canvas.zoomScale }
            sync()
            savePlace()
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) { sync() }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { sync() }

        /// Il pizzico di PencilKit parte ma non ingrandisce: lo zoom si applica qui, e il punto tra le dita resta sotto le dita.
        private let pinch = UIPinchGestureRecognizer()
        private var pinchZoom: CGFloat = 1
        private var pinchPoint: CGPoint = .zero

        @objc private func pinchBoard(_ g: UIPinchGestureRecognizer) {
            guard let canvas, let container else { return }
            let finger = g.location(in: container)
            switch g.state {
            case .began:
                // Un dito era su un elemento: con il secondo si ingrandisce, l'elemento torna dov'era.
                if itemPan.state == .began || itemPan.state == .changed {
                    model.cancelDrag()
                    itemPan.isEnabled = false
                    itemPan.isEnabled = true
                }
                canvas.panGestureRecognizer.isEnabled = false
                allowZoom()
                pinchZoom = canvas.zoomScale / max(g.scale, 0.01)
                pinchPoint = CGPoint(x: (canvas.contentOffset.x + finger.x) / canvas.zoomScale, y: (canvas.contentOffset.y + finger.y) / canvas.zoomScale)
            case .changed:
                // Alzando un dito il punto di mezzo salterebbe sull'altro.
                guard g.numberOfTouches > 1 else { return }
                let z = min(max(pinchZoom * g.scale, Board.zoom.lowerBound), Board.zoom.upperBound)
                if abs(canvas.zoomScale - z) > 0.0001 { canvas.setZoomScale(z, animated: false) }
                fixContentSize()
                canvas.contentOffset = CGPoint(x: pinchPoint.x * z - finger.x, y: pinchPoint.y * z - finger.y)
            default:
                if !drawing { canvas.panGestureRecognizer.isEnabled = true }
                settle()
                #if DEBUG
                PadInkLog.write("TELA zoom=\(canvas.zoomScale) contenuto=\(canvas.contentSize) centro=\(visibleCenter)")
                #endif
            }
        }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { savePlace() }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) { if !decelerate { savePlace() } }

        /// L'elemento in cui si scrive resta sopra la tastiera.
        private func avoidKeyboard(_ frame: CGRect) {
            guard let container, let canvas, let item = model.item(model.editing), let window = container.window else { return }
            let top = container.convert(window.convert(frame, from: nil), from: window).minY - 24
            let bottom = (item.frame.maxY + Board.half) * canvas.zoomScale - canvas.contentOffset.y
            guard top > 100, bottom > top else { return }
            canvas.setContentOffset(CGPoint(x: canvas.contentOffset.x, y: canvas.contentOffset.y + bottom - top), animated: true)
        }

        // MARK: Elementi

        private func point(_ g: UIGestureRecognizer) -> CGPoint {
            guard let canvas else { return .zero }
            let p = g.location(in: canvas)
            return CGPoint(x: p.x / canvas.zoomScale - Board.half, y: p.y / canvas.zoomScale - Board.half)
        }

        /// Un dito copre una ventina di punti: la precisione è sullo schermo, non sulla tela.
        private var reach: CGFloat { 22 / max(canvas?.zoomScale ?? 1, 0.01) }

        @objc private func tapItem(_ g: UITapGestureRecognizer) {
            // Il secondo tocco di un doppio tocco è anche un tocco singolo: non deve chiudere il testo appena aperto.
            guard !drawing, !page.isLocked, CACurrentMediaTime() - lastDouble > 0.35 else { return }
            model.tap(point(g), tolerance: reach)
        }

        @objc private func doubleTapItem(_ g: UITapGestureRecognizer) {
            guard !drawing, !page.isLocked else { return }
            lastDouble = CACurrentMediaTime()
            let p = point(g)
            // Dopo che tutti i gesti di questo tocco hanno finito.
            DispatchQueue.main.async { [self] in
                model.doubleTap(p, tolerance: reach)
                #if DEBUG
                PadInkLog.write("DOPPIO in \(p) scrive=\(model.editing != nil)")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in PadInkLog.write("DOPO scrive=\(model.editing != nil) elementi=\(model.items.count)") }
                #endif
            }
        }

        private var dragStart: CGPoint = .zero
        private var lastDouble: CFTimeInterval = 0

        @objc private func dragItem(_ g: UIPanGestureRecognizer) {
            switch g.state {
            case .began:
                model.beginDrag(dragStart, tolerance: reach)
                model.updateDrag(point(g), snap: 0)
            case .changed: model.updateDrag(point(g), snap: 7 / max(canvas?.zoomScale ?? 1, 0.01))
            default: model.endDrag()
            }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if g === itemPan { dragStart = boardPoint(touch) }
            #if targetEnvironment(simulator)
            return !active || (g === pinch && !drawing)
            #else
            return !drawing
            #endif
        }

        private func boardPoint(_ touch: UITouch) -> CGPoint {
            guard let canvas else { return .zero }
            let p = touch.location(in: canvas)
            return CGPoint(x: p.x / canvas.zoomScale - Board.half, y: p.y / canvas.zoomScale - Board.half)
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            if g === pinch { return !drawing }
            return g !== itemPan || (!drawing && model.canDrag(dragStart, tolerance: reach))
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { g !== itemPan || other === pinch }

        func undo() { whenIdle("annulla") { [self] in model.endEditing(); if canvas?.undoManager?.canUndo == true { canvas?.undoManager?.undo() } } }
        func redo() { whenIdle("ripeti") { [self] in model.endEditing(); canvas?.redo() } }

        // MARK: Inchiostro (stesse regole delle pagine: finché la penna scrive, la tela non si tocca)

        private var drawing = false
        private var waiting: [(name: String, work: () -> Void)] = []
        private var dirty = false
        private var pendingSave: Task<Void, Never>?
        private var saveTask: Task<Void, Never>?

        func whenIdle(_ name: String, _ work: @escaping () -> Void) {
            guard drawing else { work(); return }
            waiting.removeAll { $0.name == name }
            waiting.append((name, work))
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            drawing = true
            gestures.isPaused = true
            if !model.selection.isEmpty { model.selection = [] }
            canvasView.panGestureRecognizer.isEnabled = false
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) { strokeEnded() }

        private func strokeEnded() {
            guard drawing else { return }
            drawing = false
            gestures.isPaused = false
            canvas?.panGestureRecognizer.isEnabled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self, !self.drawing else { return }
                let work = self.waiting
                self.waiting = []
                work.forEach { $0.work() }
            }
        }

        func canvasViewSelectionDidChange(_ canvasView: PKCanvasView) { canvas?.selectionDidChange() }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            canvas?.handleDrawingChange()
            dirty = true
            pendingSave?.cancel()
            pendingSave = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(800))
                guard !Task.isCancelled, let self else { return }
                self.whenIdle("salva") { self.saveNow() }
            }
        }

        func saveNow(closing: Bool = false) {
            pendingSave?.cancel()
            guard dirty, let canvas else { return }
            saveTask?.cancel()
            dirty = false
            let saved = canvas.drawing.transformed(using: Self.origin.inverted())
            if saved.strokes.isEmpty || closing {
                page.inkData = saved.strokes.isEmpty ? nil : saved.dataRepresentation()
                store.touch(page)
                store.save()
                return
            }
            saveTask = Task { [weak self, page, store] in
                let data = await Task.detached(priority: .utility) { saved.dataRepresentation() }.value
                while self?.drawing == true, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(150)) }
                guard !Task.isCancelled else { return }
                page.inkData = data
                store.touch(page)
                store.save()
            }
        }

        // MARK: Tavolozza

        private var picker: PKToolPicker?
        private var pickerVisible = false
        private var pickerVersion = 0

        func refreshPicker(_ version: Int) {
            guard version != pickerVersion else { return }
            pickerVersion = version
            guard let old = picker, let canvas else { return }
            let visible = pickerVisible
            showPicker(false)
            old.removeObserver(canvas)
            picker = nil
            if visible { showPicker(true) }
        }

        func showPicker(_ visible: Bool) {
            guard let canvas, visible != pickerVisible else { return }
            pickerVisible = visible
            if visible {
                let picker = picker ?? PadToolPicker.make()
                self.picker = picker
                picker.addObserver(canvas)
                picker.setVisible(true, forFirstResponder: canvas)
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-prima-penna"), let first = picker.toolItems.first(where: { $0 is PKToolPickerInkingItem }) {
                    picker.selectedToolItemIdentifier = first.identifier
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
    }
}

/// Puntini, quadretti o righe della tela: un motivo ripetuto spostato e ingrandito, senza ridisegnare nulla.
/// Da lontano il passo raddoppia, così non diventa mai una macchia grigia.
final class PadBoardGrid: UIView {
    var style: PaperStyle = .none { didSet { if style != oldValue { shown = 0; tiles.isHidden = style.isNone; replay() } } }
    private let tiles = UIView()
    private var shown: CGFloat = 0
    private var last: (CGSize, CGPoint, CGFloat)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        tiles.layer.anchorPoint = .zero
        tiles.isHidden = true
        addSubview(tiles)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) non usato") }

    private func replay() { if let last { place(size: last.0, origin: last.1, zoom: last.2) } }

    func place(size: CGSize, origin: CGPoint, zoom: CGFloat) {
        last = (size, origin, zoom)
        guard let kind = style.kind, style.spacing > 0, zoom > 0 else { return }
        // Passo della tela (k volte quello scelto) che sullo schermo resta tra 14 e 28 punti, o più largo se si ingrandisce.
        var k: CGFloat = 1
        while style.spacing * zoom * k < 14 { k *= 2 }
        let step = style.spacing * k * zoom
        // Motivo disegnato a un passo fisso, poi scalato di poco.
        let base = pow(2, log2(step).rounded())
        if shown != base {
            shown = base
            tiles.backgroundColor = PadPaperTile.color(kind: kind, step: base)
        }
        let s = step / base
        var x = origin.x.truncatingRemainder(dividingBy: step), y = origin.y.truncatingRemainder(dividingBy: step)
        if x > 0 { x -= step }
        if y > 0 { y -= step }
        tiles.bounds = CGRect(x: 0, y: 0, width: (size.width + 2 * step) / s, height: (size.height + 2 * step) / s)
        tiles.center = CGPoint(x: x, y: y)
        tiles.transform = CGAffineTransform(scaleX: s, y: s)
    }
}

/// Crea una tela infinita e la apre.
struct PadNewBoardButton: View {
    @Environment(PadStore.self) private var store
    let parent: Page?
    var title = "Tela infinita"

    var body: some View {
        Button {
            let page = store.createPage(in: parent, rootPages: parent == nil ? store.allPages().filter { $0.parent == nil } : [])
            page.becomeBoard(in: store.context)
            store.save()
            store.route = .page(page.id)
        } label: { Label(title, systemImage: "scribble.variable") }
    }
}
