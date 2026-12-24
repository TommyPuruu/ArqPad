import PencilKit
import SwiftUI

/// Blocco Disegno nella pagina: anteprima leggera; un tocco apre la tela a tutto schermo, come gli schizzi di Note.
struct PadDrawingBlock: View {
    @Environment(PadStore.self) private var store
    let block: Block
    let locked: Bool

    var body: some View {
        DrawingPreview(data: block.fileData, placeholder: locked ? "Disegno vuoto" : "Tocca per disegnare con Apple Pencil")
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture { if !locked { store.drawingEdit = block.id } }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Disegno")
            .accessibilityHint(locked ? "" : "Apre la tela per disegnare")
    }
}

/// Tela a tutto schermo con la palette degli strumenti di Apple (penna, evidenziatore, gomma, righello).
struct PadDrawingEditor: View {
    @Environment(PadStore.self) private var store
    let block: Block
    @State private var drawing = PKDrawing()
    @State private var loaded = false
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Group {
                if loaded {
                    PadDrawingCanvas(drawing: $drawing)
                        .ignoresSafeArea(edges: .bottom)
                        .overlay(alignment: .bottom) { PadPenBar() }
                } else {
                    Color.clear
                }
            }
            .navigationTitle(block.page?.displayTitle ?? "Disegno")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    // La stessa spunta scura sul giallo che chiude la penna sulla pagina.
                    PadDoneButton { finish() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .destructive) { confirmClear = true } label: {
                        Label("Cancella tutto", systemImage: "trash")
                    }
                    .disabled(drawing.strokes.isEmpty)
                }
            }
            .confirmationDialog("Cancellare tutto il disegno?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Cancella tutto", role: .destructive) { drawing = PKDrawing() }
            }
        }
        .onAppear {
            if let data = block.fileData, let saved = try? PKDrawing(data: data) { drawing = saved }
            loaded = true
        }
    }

    private func finish() {
        if drawing.strokes.isEmpty {
            // Come gli schizzi di Note: un disegno lasciato vuoto non resta nella pagina.
            store.drawingEdit = nil
            store.delete(block)
            return
        }
        block.fileData = drawing.dataRepresentation()
        block.updatedAt = Date()
        block.page.map(store.touch)
        store.save()
        store.drawingEdit = nil
    }
}

/// Tela del blocco Disegno: stessi strumenti, scarabocchio e gesti della pagina.
/// La penna disegna, il dito scorre (nel simulatore disegna anche il puntatore); la tela si allunga scrivendo in basso.
struct PadDrawingCanvas: UIViewRepresentable {
    @Binding var drawing: PKDrawing

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> PadInkCanvasView {
        let canvas = PadInkCanvasView()
        canvas.drawing = PadInkOrder.arranged(drawing)
        canvas.resetStrokeCount()
        canvas.fingerPassesThrough = false
        #if targetEnvironment(simulator)
        canvas.drawingPolicy = .anyInput
        #else
        canvas.drawingPolicy = .pencilOnly
        #endif
        canvas.backgroundColor = .systemBackground
        canvas.alwaysBounceVertical = true
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.delegate = context.coordinator
        canvas.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        #if targetEnvironment(simulator)
        // Senza Apple Pencil disegna un dito: per scorrere ne servono due.
        canvas.panGestureRecognizer.minimumNumberOfTouches = 2
        #endif
        context.coordinator.canvas = canvas
        context.coordinator.gestures.install(on: canvas, canvas: canvas)
        context.coordinator.gestures.isEnabled = true
        canvas.penActive = true
        DispatchQueue.main.async {
            canvas.becomeFirstResponder()
            context.coordinator.growIfNeeded()
        }
        return canvas
    }

    func updateUIView(_ canvas: PadInkCanvasView, context: Context) {
        context.coordinator.parent = self
        if canvas.drawing != drawing {
            canvas.drawing = drawing
            canvas.resetStrokeCount()
        }
        context.coordinator.growIfNeeded()
    }

    static func dismantleUIView(_ canvas: PadInkCanvasView, coordinator: Coordinator) {
        coordinator.gestures.remove()
    }

    @MainActor
    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: PadDrawingCanvas
        weak var canvas: PadInkCanvasView?
        let gestures = PadInkGestures()

        init(parent: PadDrawingCanvas) { self.parent = parent }

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { PadPen.shared.closePanel() }

        func canvasViewSelectionDidChange(_ canvasView: PKCanvasView) {
            (canvasView as? PadInkCanvasView)?.selectionDidChange()
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            (canvasView as? PadInkCanvasView)?.handleDrawingChange()
            if parent.drawing != canvasView.drawing { parent.drawing = canvasView.drawing }
            growIfNeeded()
        }

        /// Spazio libero sotto l'ultimo tratto, così si può continuare a scrivere scorrendo.
        func growIfNeeded() {
            guard let canvas, canvas.bounds.width > 0 else { return }
            // Un disegno vuoto non ha confini (maxY è infinito): la tela diventava infinita e non riceveva i tratti.
            let bottom = canvas.drawing.strokes.isEmpty ? 0 : canvas.drawing.bounds.maxY
            let needed = max(canvas.bounds.height * 1.5, bottom + canvas.bounds.height * 0.75)
            if abs(canvas.contentSize.height - needed) > 1 || canvas.contentSize.width != canvas.bounds.width {
                canvas.contentSize = CGSize(width: canvas.bounds.width, height: needed)
            }
        }
    }
}
