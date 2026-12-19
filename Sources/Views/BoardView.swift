#if os(macOS)
import PencilKit
import SwiftUI
import UniformTypeIdentifiers

/// Tela infinita sul Mac: trackpad e rotella la spostano, il pizzico (o ⌘ + rotella) ingrandisce, gli elementi si
/// modificano con il mouse. L'inchiostro dell'iPad si vede e basta: macOS non ha la tela di disegno di PencilKit.
struct BoardView: View {
    @Bindable var page: Page
    let workspace: Workspace
    @State private var model: BoardModel
    @State private var zoom: CGFloat = 1
    /// Punto della tela al centro della finestra.
    @State private var center: CGPoint = .zero
    @State private var size: CGSize = .zero
    @State private var settle: Task<Void, Never>?
    @State private var choosingImage = false

    init(page: Page, workspace: Workspace) {
        self.page = page
        self.workspace = workspace
        _model = State(initialValue: BoardModel(page: page, context: workspace.context) { page.touch(); workspace.save() })
    }

    private var origin: CGPoint { CGPoint(x: size.width / 2 - center.x * zoom, y: size.height / 2 - center.y * zoom) }

    private func board(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x - origin.x) / zoom, y: (p.y - origin.y) / zoom) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            BoardGrid(style: page.boardPaper, origin: origin, zoom: zoom)
            BoardLayer(model: model, accent: Theme.accent)
                .scaleEffect(zoom / model.renderScale, anchor: .topLeading)
                .offset(x: origin.x, y: origin.y)
            if let ink = page.inkData {
                BoardInk(data: ink, area: model.visible, scale: model.renderScale)
                    .scaleEffect(zoom, anchor: .topLeading)
                    .offset(x: origin.x, y: origin.y)
                    .allowsHitTesting(false)
            }
            BoardMouse(model: model, toBoard: board, pan: { dx, dy in
                move(to: CGPoint(x: center.x - dx / zoom, y: center.y - dy / zoom), zoom: zoom)
            }, magnify: { factor, p in
                let fixed = board(p), new = min(max(zoom * factor, Board.zoom.lowerBound), Board.zoom.upperBound)
                // Il punto sotto il puntatore resta fermo.
                move(to: CGPoint(x: fixed.x - (p.x - size.width / 2) / new, y: fixed.y - (p.y - size.height / 2) / new), zoom: new)
            }, pasteImage: { add($0, name: "Immagine") }, tolerance: 8 / zoom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
        .background(Theme.background)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { new in
            let first = size == .zero
            size = new
            if first { fit() } else { move(to: center, zoom: zoom) }
        }
        .overlay(alignment: .top) { tools.padding(.top, 12) }
        .overlay(alignment: .bottom) {
            HStack(spacing: 10) {
                if !model.selection.isEmpty, model.editing == nil, !page.isLocked { BoardSelectionBar(model: model) }
                Menu("\(Int((zoom * 100).rounded()))%") {
                    Button("Mostra tutto") { fit() }
                    ForEach([0.25, 0.5, 1.0, 2.0], id: \.self) { z in Button("\(Int(z * 100))%") { move(to: center, zoom: z) } }
                }
                .menuIndicator(.hidden).fixedSize().buttonStyle(.glass)
            }
            .padding(.bottom, 14)
        }
        .fileImporter(isPresented: $choosingImage, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { add(url) }
        }
        .dropDestination(for: URL.self) { urls, p in
            for url in urls where url.isFileURL { add(url, at: board(p)) }
            return !urls.isEmpty
        }
        .onChange(of: page.updatedAt) { model.reloadIfChanged() }
        .onAppear { workspace.currentBoard = model }
        .onDisappear {
            model.endEditing()
            settle?.cancel()
            if workspace.currentBoard === model { workspace.currentBoard = nil }
        }
    }

    private func move(to new: CGPoint, zoom z: CGFloat) {
        let limit = Board.half
        center = CGPoint(x: min(max(new.x, -limit), limit), y: min(max(new.y, -limit), limit))
        zoom = z
        guard size.width > 0 else { return }
        model.show(CGRect(x: center.x - size.width / 2 / z, y: center.y - size.height / 2 / z, width: size.width / z, height: size.height / z))
        guard abs(model.renderScale - z) > 0.001 else { return }
        // Gli elementi si ridisegnano nitidi quando lo zoom si ferma.
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { model.renderScale = zoom }
        }
    }

    private func fit() {
        var box = model.contentBounds
        if let data = page.inkData, let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty { box = box.union(drawing.bounds) }
        guard !box.isNull, size.width > 0 else { move(to: .zero, zoom: 1); return }
        let z = min(1, max(size.width - 80, 50) / max(box.width, 1), max(size.height - 160, 50) / max(box.height, 1))
        move(to: CGPoint(x: box.midX, y: box.midY), zoom: max(z, Board.zoom.lowerBound))
    }

    private func add(_ url: URL, at p: CGPoint? = nil) {
        Task {
            let data = await Task.detached { () -> Data? in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url, options: .mappedIfSafe)
            }.value
            if let data { add(data, name: url.deletingPathExtension().lastPathComponent, at: p) }
        }
    }

    private func add(_ data: Data, name: String, at p: CGPoint? = nil) {
        Task {
            guard let ready = await Board.prepareImage(data) else { return }
            model.addImage(ready.data, size: ready.size, name: "\(name).\(ready.ext)", at: p ?? center)
        }
    }

    private var tools: some View {
        HStack(spacing: 4) {
            TextField("Nuova tela", text: Binding(get: { page.title }, set: { page.title = $0; page.touch(); workspace.save() }))
                .textFieldStyle(.plain).font(.system(size: 14, weight: .semibold))
                .frame(width: 170).padding(.horizontal, 10).disabled(page.isLocked)
            if !page.isLocked {
                Divider().frame(height: 18)
                tool(.note)
                tool(.text)
                Menu { ForEach(BoardShape.shapes) { item($0) } } label: { Image(systemName: "square.on.circle") }
                    .help("Forme").frame(width: 34)
                Menu { ForEach(BoardShape.lines) { item($0) } } label: { Image(systemName: "line.diagonal.arrow") }
                    .help("Linee").frame(width: 34)
                Button { choosingImage = true } label: { Image(systemName: "photo").frame(width: 28, height: 26).contentShape(.rect) }.help("Immagine")
                Menu {
                    Picker("Sfondo", selection: Binding(get: { page.boardPaper.kind }, set: { kind in
                        page.boardPaper = PaperStyle(kind: kind, spacing: page.boardPaper.spacing > 0 ? page.boardPaper.spacing : kind?.defaultSpacing ?? 0)
                        page.touch()
                        workspace.save()
                    })) {
                        Text("Niente").tag(PaperStyle.Kind?.none)
                        ForEach(PaperStyle.Kind.allCases) { Label($0.title, systemImage: $0.symbol).tag(Optional($0)) }
                    }
                    .pickerStyle(.inline)
                } label: { Image(systemName: (page.boardPaper.kind ?? .dots).symbol) }
                .help("Sfondo").frame(width: 34)
            }
            Button(action: exportPDF) { Image(systemName: "square.and.arrow.up").frame(width: 28, height: 26).contentShape(.rect) }
                .help("Esporta in PDF")
        }
        .buttonStyle(.plain)
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .glassEffect(.regular, in: .capsule)
    }

    private func tool(_ shape: BoardShape) -> some View {
        Button { model.add(shape, at: center, edit: shape == .text) } label: {
            Image(systemName: shape.symbol).frame(width: 28, height: 26).contentShape(.rect)
        }
        .help(shape.title)
    }

    private func item(_ shape: BoardShape) -> some View {
        Button { model.add(shape, at: center) } label: { Label(shape.title, systemImage: shape.symbol) }
    }

    private func exportPDF() {
        guard let data = model.pdf() else { NSSound.beep(); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = page.displayTitle.replacingOccurrences(of: "/", with: "-") + ".pdf"
        panel.begin { response in
            if response == .OK, let url = panel.url { try? data.write(to: url, options: .atomic) }
        }
    }
}

/// Pagina normale o tela infinita, secondo il tipo.
struct AnyPageView: View {
    let page: Page
    let workspace: Workspace

    var body: some View {
        if page.isBoard { BoardView(page: page, workspace: workspace) } else { PageView(page: page, workspace: workspace) }
    }
}

/// Sfondo della tela: si disegna solo la parte visibile.
private struct BoardGrid: View {
    let style: PaperStyle
    let origin: CGPoint
    let zoom: CGFloat

    var body: some View {
        if let kind = style.kind {
            Canvas { context, size in
                var step = style.spacing * zoom
                while step < 14 { step *= 2 }
                var x0 = origin.x.truncatingRemainder(dividingBy: step), y0 = origin.y.truncatingRemainder(dividingBy: step)
                if x0 < 0 { x0 += step }
                if y0 < 0 { y0 += step }
                var path = Path()
                if kind == .dots {
                    for y in stride(from: y0, to: size.height, by: step) {
                        for x in stride(from: x0, to: size.width, by: step) { path.addRect(CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)) }
                    }
                    context.fill(path, with: .color(.primary.opacity(0.2)))
                } else {
                    for y in stride(from: y0, to: size.height, by: step) { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)) }
                    if kind == .grid {
                        for x in stride(from: x0, to: size.width, by: step) { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)) }
                    }
                    context.stroke(path, with: .color(.primary.opacity(0.08)), lineWidth: 1)
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// Inchiostro della parte visibile, disegnato fuori dal thread principale quando ci si ferma.
private struct BoardInk: View {
    let data: Data
    let area: CGRect
    let scale: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var rendered: (image: NSImage, rect: CGRect)?

    private struct Key: Equatable { let data: Data; let area: CGRect; let scale: CGFloat; let dark: Bool }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let rendered {
                Image(nsImage: rendered.image).resizable().frame(width: rendered.rect.width, height: rendered.rect.height)
                    .offset(x: rendered.rect.minX, y: rendered.rect.minY)
            }
        }
        .frame(width: 1, height: 1, alignment: .topLeading)
        .accessibilityHidden(true)
        .task(id: Key(data: data, area: area, scale: scale, dark: colorScheme == .dark)) {
            guard !area.isInfinite else { return }
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let dark = colorScheme == .dark, data = data, area = area, wanted = scale * displayScale
            let result = await Task.detached(priority: .userInitiated) { () -> (NSImage, CGRect)? in
                guard let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
                let rect = drawing.bounds.insetBy(dx: -4, dy: -4).intersection(area)
                guard !rect.isNull, rect.width > 1, rect.height > 1 else { return nil }
                let k = min(wanted, 6000 / max(rect.width, rect.height))
                var image: NSImage?
                NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance { image = drawing.image(from: rect, scale: k) }
                return image.map { ($0, rect) }
            }.value
            if !Task.isCancelled { rendered = result.map { (image: $0.0, rect: $0.1) } }
        }
    }
}

/// Mouse, trackpad e tastiera della tela.
private struct BoardMouse: NSViewRepresentable {
    let model: BoardModel
    let toBoard: (CGPoint) -> CGPoint
    let pan: (CGFloat, CGFloat) -> Void
    let magnify: (CGFloat, CGPoint) -> Void
    let pasteImage: (Data) -> Void
    let tolerance: CGFloat

    func makeNSView(context: Context) -> MouseView { MouseView() }
    func updateNSView(_ view: MouseView, context: Context) { view.config = self }

    final class MouseView: NSView {
        var config: BoardMouse?
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        private var dragging = false

        private func local(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

        /// Mentre si scrive in un elemento il mouse lì dentro sceglie il testo.
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let config, let superview else { return super.hitTest(point) }
            if let item = config.model.item(config.model.editing), item.frame.contains(config.toBoard(convert(point, from: superview))) { return nil }
            return super.hitTest(point)
        }

        override func scrollWheel(with event: NSEvent) {
            let fine = event.hasPreciseScrollingDeltas, dx = event.scrollingDeltaX * (fine ? 1 : 12), dy = event.scrollingDeltaY * (fine ? 1 : 12)
            if event.modifierFlags.contains(.command) { config?.magnify(exp(dy * 0.005), local(event)) } else { config?.pan(dx, dy) }
        }

        override func magnify(with event: NSEvent) { config?.magnify(1 + event.magnification, local(event)) }

        override func mouseDown(with event: NSEvent) {
            guard let config else { return }
            window?.makeFirstResponder(self)
            let p = config.toBoard(local(event))
            if event.clickCount == 2 { config.model.doubleTap(p, tolerance: config.tolerance); return }
            dragging = false
            config.model.beginDrag(p, tolerance: config.tolerance, extend: event.modifierFlags.contains(.shift), marquee: true)
        }

        override func mouseDragged(with event: NSEvent) {
            guard let config else { return }
            dragging = true
            let free = event.modifierFlags.contains(.command)
            config.model.updateDrag(config.toBoard(local(event)), snap: free ? 0 : 6 / 8 * config.tolerance, proportional: event.modifierFlags.contains(.shift))
        }

        override func mouseUp(with event: NSEvent) {
            guard let config else { return }
            config.model.endDrag()
            if !dragging, event.clickCount == 1 {
                config.model.tap(config.toBoard(local(event)), tolerance: config.tolerance, extend: event.modifierFlags.contains(.shift))
            }
            dragging = false
        }

        override func keyDown(with event: NSEvent) {
            guard let model = config?.model else { return super.keyDown(with: event) }
            let step = event.modifierFlags.contains(.shift) ? 10.0 : 1.0, command = event.modifierFlags.contains(.command)
            switch event.specialKey {
            case .delete, .deleteForward, .backspace: model.delete()
            case .leftArrow: model.nudge(-step, 0)
            case .rightArrow: model.nudge(step, 0)
            case .upArrow: model.nudge(0, -step)
            case .downArrow: model.nudge(0, step)
            case .carriageReturn, .enter: if model.selection.count == 1, let id = model.selection.first { model.beginEditing(id) }
            default:
                if event.keyCode == 53 { model.selection = [] }
                else if command, event.charactersIgnoringModifiers == "d" { model.duplicate() }
                else { super.keyDown(with: event) }
            }
        }

        override func selectAll(_ sender: Any?) { config?.model.selectAll() }

        @objc func paste(_ sender: Any?) {
            let board = NSPasteboard.general
            if let data = board.data(forType: .png) ?? board.data(forType: .tiff) { config?.pasteImage(data) } else { NSSound.beep() }
        }
    }
}
#endif
