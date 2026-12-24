import PDFKit
import PencilKit
import SwiftUI

// Lettore dei PDF su cui si scrive: la penna scrive sulla pagina, il dito scorre e ingrandisce. Ogni pagina ha la sua
// tela, creata solo quando la pagina compare e tolta quando se ne va.

@Observable
final class PadPDFControl {
    var writing = false
    @ObservationIgnored weak var coordinator: PadPDFKitView.Coordinator?
}

struct PadPDFViewer: View {
    let block: Block
    @Environment(PadStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var control = PadPDFControl()

    private var locked: Bool { block.page?.isLocked == true }

    var body: some View {
        NavigationStack {
            PadPDFKitView(block: block, store: store, control: control, writing: control.writing && !locked)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .bottom) {
                    if control.writing, !locked { PadPenBar(hasUndo: false).transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom))) }
                }
                .animation(.snappy, value: control.writing)
                .navigationTitle(block.fileName ?? "PDF")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        PadDoneButton { dismiss() }
                    }
                    if !locked {
                        ToolbarItemGroup(placement: .topBarLeading) {
                            Button { control.coordinator?.undo() } label: { Label("Annulla", systemImage: "arrow.uturn.backward") }
                                .keyboardShortcut("z", modifiers: .command)
                            Button { control.coordinator?.redo() } label: { Label("Ripristina", systemImage: "arrow.uturn.forward") }
                                .keyboardShortcut("z", modifiers: [.command, .shift])
                        }
                        ToolbarItem(placement: .primaryAction) {
                            Button { control.writing.toggle() } label: {
                                Label {
                                    Text(control.writing ? "Smetti di scrivere sul PDF" : "Scrivi sul PDF")
                                } icon: {
                                    if control.writing { Image(uiImage: PadToggleIcon.on("pencil.tip", dark: colorScheme == .dark)) } else { Image(systemName: "pencil.tip.crop.circle") }
                                }
                            }
                        }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button { control.coordinator?.share() } label: { Label("Condividi", systemImage: "square.and.arrow.up") }
                    }
                }
        }
        .tint(.primary)
        #if DEBUG
        .onAppear { if ProcessInfo.processInfo.arguments.contains("-penna") { control.writing = true } }
        #endif
    }
}

struct PadPDFKitView: UIViewRepresentable {
    let block: Block
    let store: PadStore
    let control: PadPDFControl
    let writing: Bool

    func makeCoordinator() -> Coordinator { Coordinator(block: block, store: store, control: control) }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.displayBox = .cropBox
        view.usePageViewController(false)
        view.pageOverlayViewProvider = context.coordinator
        // Le tele ricevono i tocchi della penna; senza, PDFKit li tiene per selezionare il testo.
        view.isInMarkupMode = true
        context.coordinator.view = view
        if let data = block.fileData { view.document = PDFDocument(data: data) }
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) { context.coordinator.setWriting(writing) }

    static func dismantleUIView(_ view: PDFView, coordinator: Coordinator) { coordinator.close() }

    @MainActor
    final class Coordinator: NSObject, PDFPageOverlayViewProvider, PKCanvasViewDelegate {
        private let block: Block
        private let store: PadStore
        private let control: PadPDFControl
        weak var view: PDFView?
        /// Tele delle pagine sullo schermo e tratti di tutte le pagine.
        private var canvases: [Int: PadInkCanvasView] = [:]
        private var gestures: [Int: PadInkGestures] = [:]
        private var drawings: [Int: PKDrawing] = [:]
        private var saved: [Int: Data]
        private var changed: Set<Int> = []
        private weak var last: PadInkCanvasView?
        private var writing = false
        private var pendingSave: Task<Void, Never>?
        private var drawing = false
        private var redrawing = false
        private var waiting: [() -> Void] = []
        private var resign: NSObjectProtocol?

        init(block: Block, store: PadStore, control: PadPDFControl) {
            self.block = block
            self.store = store
            self.control = control
            saved = block.pdfInk
            super.init()
            control.coordinator = self
            resign = NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.save() }
            }
        }

        // MARK: Pagine

        func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
            guard let index = view.document?.index(for: page) else { return nil }
            if let canvas = canvases[index] { return canvas }
            let canvas = PadInkCanvasView()
            canvas.tag = index
            canvas.backgroundColor = .clear
            canvas.isOpaque = false
            // La carta del PDF è bianca anche con il tema scuro: l'inchiostro nero deve restare nero.
            canvas.overrideUserInterfaceStyle = .light
            canvas.isScrollEnabled = false
            canvas.pinchGestureRecognizer?.isEnabled = false
            canvas.drawing = drawings[index] ?? saved[index].flatMap { try? PKDrawing(data: $0) } ?? PKDrawing()
            canvas.undoManager?.removeAllActions()
            canvas.resetStrokeCount()
            canvas.delegate = self
            canvas.whenIdle = { [weak self] work in
                guard let self else { return }
                if self.drawing { self.waiting.append(work) } else { work() }
            }
            canvas.onStrokeCancelled = { [weak self] in self?.strokeEnded() }
            canvas.onPencilTouch = { [weak self, weak canvas] in
                guard let self, let canvas else { return }
                self.last = canvas
                // Non mentre la penna tocca: aprire la barra a tratto in corso lo farebbe sparire.
                guard !self.control.writing, !self.locked else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    canvas.whenIdle? { self.control.writing = true }
                }
            }
            let hold = PadInkGestures()
            hold.install(on: canvas, canvas: canvas)
            canvases[index] = canvas
            gestures[index] = hold
            apply(to: canvas)
            // Appena la pagina è sullo schermo: prima la tela non può diventare quella attiva.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak canvas] in
                if let self, let canvas, self.canvases[canvas.tag] === canvas { self.apply(to: canvas); self.redraw(canvas) }
            }
            return canvas
        }

        func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
            guard let canvas = overlayView as? PadInkCanvasView, canvases[canvas.tag] === canvas else { return }
            canvas.settle()
            if changed.contains(canvas.tag) { drawings[canvas.tag] = canvas.drawing }
            gestures[canvas.tag]?.remove()
            gestures[canvas.tag] = nil
            canvases[canvas.tag] = nil
        }

        private var locked: Bool { block.page?.isLocked == true }

        // MARK: Penna

        func setWriting(_ on: Bool) {
            guard writing != on else { return }
            writing = on
            canvases.values.forEach(apply)
            if on { (last ?? current)?.becomeFirstResponder() } else { canvases.values.first { $0.isFirstResponder }?.resignFirstResponder() }
            canvases.values.forEach(redraw)
        }

        private func redraw(_ canvas: PadInkCanvasView) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self, weak canvas] in
                guard let self, let canvas else { return }
                canvas.whenIdle? {
                    self.redrawing = true
                    canvas.redrawAll()
                    // PencilKit avvisa del cambio un attimo dopo: non è qualcosa da salvare.
                    DispatchQueue.main.async { self.redrawing = false }
                }
            }
        }

        private var current: PadInkCanvasView? {
            guard let view, let page = view.currentPage, let index = view.document?.index(for: page) else { return nil }
            return canvases[index]
        }

        private func apply(to canvas: PadInkCanvasView) {
            canvas.fingerPassesThrough = !writing
            canvas.drawingGestureRecognizer.isEnabled = !locked
            #if targetEnvironment(simulator)
            canvas.drawingPolicy = writing ? .anyInput : .pencilOnly
            #else
            canvas.drawingPolicy = .pencilOnly
            #endif
            gestures[canvas.tag]?.isEnabled = writing
            canvas.penActive = writing
            // La pagina che compare scorrendo prende il posto di quella che se n'è andata.
            if writing, canvas.window != nil, !canvases.values.contains(where: \.isFirstResponder) { canvas.becomeFirstResponder() }
        }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
            drawing = true
            PadPen.shared.closePanel()
            last = canvasView as? PadInkCanvasView
            scroll?.panGestureRecognizer.isEnabled = false
        }

        func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.strokeEnded() }
        }

        private func strokeEnded() {
            drawing = false
            scroll?.panGestureRecognizer.isEnabled = true
            let work = waiting
            waiting = []
            work.forEach { $0() }
        }

        private var scroll: UIScrollView? { view?.documentView?.enclosingScroll }

        func canvasViewSelectionDidChange(_ canvasView: PKCanvasView) { (canvasView as? PadInkCanvasView)?.selectionDidChange() }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            guard let canvas = canvasView as? PadInkCanvasView, canvases[canvas.tag] === canvas, !redrawing else { return }
            canvas.handleDrawingChange()
            changed.insert(canvas.tag)
            pendingSave?.cancel()
            pendingSave = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                guard !Task.isCancelled, let self else { return }
                if self.drawing { self.waiting.append { self.save() } } else { self.save() }
            }
        }

        func undo() { if let manager = (last ?? current)?.undoManager, manager.canUndo { manager.undo() } }
        func redo() { (last ?? current)?.redo() }

        // MARK: Salvataggio

        private func save() {
            pendingSave?.cancel()
            canvases.values.forEach { $0.settle() }
            guard !changed.isEmpty, !block.isDeleted, block.modelContext != nil else { return }
            for index in changed {
                guard let drawing = canvases[index]?.drawing ?? drawings[index] else { continue }
                saved[index] = drawing.strokes.isEmpty ? nil : drawing.dataRepresentation()
                drawings[index] = canvases[index] == nil ? drawing : nil
            }
            changed = []
            block.pdfInk = saved
            block.updatedAt = Date()
            if let page = block.page { store.touch(page) }
            store.save()
        }

        func share() {
            save()
            guard let data = block.fileData else { return }
            let ink = saved, name = (block.fileName ?? "PDF").replacingOccurrences(of: ".pdf", with: "", options: [.caseInsensitive, .anchored, .backwards])
            Task {
                let ready = await Task.detached(priority: .userInitiated) { PDFInk.merged(data, ink: ink) }.value
                PadPDFExport.share(ready, name: name)
            }
        }

        func close() {
            save()
            if let resign { NotificationCenter.default.removeObserver(resign) }
            gestures.values.forEach { $0.remove() }
            let container = store.context.container, page = block.page?.id
            if let page { Task { try? await Task.sleep(for: .seconds(2)); InkText.shared.refresh(container, page: page) } }
        }
    }
}

private extension UIView {
    var enclosingScroll: UIScrollView? {
        var view = superview
        while let current = view {
            if let scroll = current as? UIScrollView { return scroll }
            view = current.superview
        }
        return nil
    }
}
