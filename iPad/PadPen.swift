import PencilKit
import SwiftUI

/// Lo strumento in mano: quale penna, con che colore, spessore e linea. È uno solo per pagine, tele, disegni e PDF;
/// ogni tela aperta riceve da qui il suo strumento.
@Observable
final class PadPen {
    static let shared = PadPen()

    struct Style: Codable, Equatable {
        /// Colore di partenza scelto in "Personalizza strumenti": se cambia lì, vale di nuovo quello.
        var base: String
        var color: String
        var opacity = 1.0
        var width: Double?
    }

    private(set) var selected: String
    private(set) var ruler = false
    /// La gomma toglie solo i punti che tocca, invece del tratto intero.
    private(set) var erasesPoints: Bool
    private(set) var eraserWidth: Double
    /// Il pannello del tratto, aperto dalla barra.
    var showsPanel = false
    private var styles: [String: Style]
    private var dashes: [String: String]
    @ObservationIgnored private let canvases = NSHashTable<PadInkCanvasView>.weakObjects()

    func closePanel() { if showsPanel { withAnimation(.snappy) { showsPanel = false } } }

    private static let eraserRange = PKEraserTool.EraserType.bitmap.validWidthRange

    private init() {
        let saved = UserDefaults.standard
        selected = saved.string(forKey: "penSelected") ?? "pen"
        erasesPoints = saved.bool(forKey: "penErasesPoints")
        eraserWidth = saved.object(forKey: "penEraserWidth") as? Double ?? PKEraserTool.EraserType.bitmap.defaultWidth
        styles = saved.data(forKey: "penStyles").flatMap { try? JSONDecoder().decode([String: Style].self, from: $0) } ?? [:]
        dashes = saved.dictionary(forKey: "penDash") as? [String: String] ?? [:]
        checkSelected()
    }

    // MARK: Strumenti

    var pens: [PadPenTool] { PadPenSettings.shared.tools.filter { $0.enabled && $0.isInk } }
    var others: [PadPenTool] { PadPenSettings.shared.tools.filter { $0.enabled && !$0.isInk } }

    var current: PadPenTool? { PadPenSettings.shared.tools.first { $0.id == selected } }
    /// Gomma e lazo non scrivono.
    var writes: Bool { current?.isInk != false }

    /// Uno strumento spento in "Personalizza strumenti" non può restare in mano.
    private func checkSelected() {
        guard !(pens + others).contains(where: { $0.id == selected && $0.kind != "ruler" }) else { return }
        selected = pens.first?.id ?? "pen"
    }

    func settingsChanged() {
        checkSelected()
        if ruler, !others.contains(where: { $0.kind == "ruler" }) { ruler = false }
        applyAll()
    }

    func select(_ id: String) {
        selected = id
        UserDefaults.standard.set(id, forKey: "penSelected")
        applyAll()
    }

    func toggleRuler() {
        ruler.toggle()
        applyAll()
    }

    func setErasesPoints(_ on: Bool) {
        erasesPoints = on
        UserDefaults.standard.set(on, forKey: "penErasesPoints")
        applyAll()
    }

    func setEraserWidth(_ width: Double) {
        eraserWidth = width
        UserDefaults.standard.set(width, forKey: "penEraserWidth")
        applyAll()
    }

    // MARK: Colore, spessore, linea

    func style(_ tool: PadPenTool) -> Style {
        let base = tool.color ?? "000000"
        guard var saved = styles[tool.id] else { return Style(base: base, color: base) }
        if saved.base != base { saved.base = base; saved.color = base; saved.opacity = 1 }
        return saved
    }

    func dash(_ tool: PadPenTool) -> BoardDash { dashes[tool.id].flatMap(BoardDash.init(rawValue:)) ?? .solid }

    func width(_ tool: PadPenTool) -> Double {
        guard let type = tool.inkType else { return 1 }
        let range = type.validWidthRange
        return min(max(style(tool).width ?? type.defaultWidth, range.lowerBound), range.upperBound)
    }

    /// Cinque spessori attorno a quello normale dello strumento, dentro i suoi limiti.
    func widths(_ tool: PadPenTool) -> [Double] {
        guard let type = tool.inkType else { return [] }
        let range = type.validWidthRange, normal = type.defaultWidth
        let thin = max(range.lowerBound, normal * 0.5), thick = min(range.upperBound, normal * 5)
        return [thin, (thin + normal) / 2, normal, (normal * thick).squareRoot(), thick].reduce(into: []) { list, w in
            if list.last.map({ w - $0 > 0.15 }) ?? true { list.append(w) }
        }
    }

    static let eraserWidths: [Double] = [0, 0.15, 0.35, 0.6, 1].map { eraserRange.lowerBound + (eraserRange.upperBound - eraserRange.lowerBound) * $0 }

    func setColor(_ hex: String, opacity: Double? = nil) { change { $0.color = hex; if let opacity { $0.opacity = opacity } } }
    func setOpacity(_ value: Double) { change { $0.opacity = value } }
    func setWidth(_ value: Double) { change { $0.width = value } }

    func setDash(_ dash: BoardDash) {
        guard let tool = penToChange() else { return }
        dashes[tool.id] = dash == .solid ? nil : dash.rawValue
        UserDefaults.standard.set(dashes, forKey: "penDash")
        applyAll()
    }

    /// Scegliere un colore con la gomma o il lazo in mano fa tornare all'ultima penna.
    private func penToChange() -> PadPenTool? {
        if let current, current.isInk { return current }
        let id = UserDefaults.standard.string(forKey: "penLast")
        guard let pen = pens.first(where: { $0.id == id }) ?? pens.first else { return nil }
        select(pen.id)
        return pen
    }

    private func change(_ edit: (inout Style) -> Void) {
        guard let tool = penToChange() else { return }
        var new = style(tool)
        edit(&new)
        styles[tool.id] = new
        if let data = try? JSONEncoder().encode(styles) { UserDefaults.standard.set(data, forKey: "penStyles") }
        applyAll()
    }

    // MARK: Tele

    func attach(_ canvas: PadInkCanvasView) {
        canvases.add(canvas)
        apply(to: canvas)
    }

    /// La tela su cui si sta scrivendo, per annulla e ripeti dalla barra.
    @ObservationIgnored weak var active: PadInkCanvasView?

    func undo() { if let manager = active?.undoManager, manager.canUndo { manager.undo() } }
    func redo() { active?.redo() }

    private func applyAll() {
        if let current, current.isInk { UserDefaults.standard.set(current.id, forKey: "penLast") }
        canvases.allObjects.forEach(apply)
    }

    func apply(to canvas: PadInkCanvasView) {
        let rulerOn = ruler && canvas.penActive
        if canvas.isRulerActive != rulerOn { canvas.isRulerActive = rulerOn }
        canvas.live.style = nil
        canvas.pendingInk = nil
        guard let tool = current, let type = tool.inkType else {
            canvas.tool = current?.kind == "lasso" ? PKLassoTool()
                : erasesPoints ? PKEraserTool(.bitmap, width: eraserWidth) : PKEraserTool(.vector)
            return
        }
        let style = style(tool), width = width(tool), dash = dash(tool)
        let color = UIColor(hex: style.color).withAlphaComponent(style.opacity)
        // Con il righello il tratto si appoggia al bordo e solo PencilKit sa dove: lì il tratteggio arriva alla fine.
        guard dash != .solid, !rulerOn else {
            canvas.tool = PKInkingTool(type, color: color, width: width)
            if dash != .solid { canvas.pendingInk = (PKInk(type, color: color), dash, width) }
            return
        }
        canvas.tool = PKInkingTool(type, color: color.withAlphaComponent(0), width: width)
        canvas.pendingInk = (PKInk(type, color: color), dash, width)
        canvas.live.style = .init(dash: dash, color: Self.shown(color), opacity: type == .marker ? 0.5 : 1, width: width)
    }

    /// Il colore come lo mostra PencilKit: con il tema scuro il nero diventa bianco.
    static func shown(_ color: UIColor) -> UIColor {
        // Calcolato prima: SwiftUI chiede il colore anche fuori dal thread principale, mentre anima.
        let dark = PKInkingTool.convertColor(color, from: .light, to: .dark)
        return UIColor { @Sendable in $0.userInterfaceStyle == .dark ? dark : color }
    }

    /// Punta dritta: la lama verticale dell'evidenziatore.
    var isFlatMarker: Bool { current?.kind == "markerFlat" }

    #if DEBUG
    /// Prova: "-prima-penna" sceglie la prima penna, "-poi-strumento <id>" passa a un'altra dopo 6 secondi.
    func debugStart() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-prima-penna"), let first = pens.first { select(first.id) }
        if let i = args.firstIndex(of: "-poi-strumento"), i + 1 < args.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.select(args[i + 1]); PadInkLog.write("STRUMENTO \(args[i + 1])") }
        }
    }
    #endif
}

/// Doppio tocco sulla Apple Pencil che lo prevede: fa quello che si è scelto nelle Impostazioni dell'iPad.
final class PadPencilTap: NSObject, UIPencilInteractionDelegate {
    static let shared = PadPencilTap()
    private var previous: String?

    func install(on canvas: PadInkCanvasView) { canvas.addInteraction(UIPencilInteraction(delegate: self)) }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) { act(UIPencilInteraction.preferredTapAction) }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        if squeeze.phase == .ended { act(UIPencilInteraction.preferredSqueezeAction) }
    }

    private func act(_ action: UIPencilPreferredAction) {
        let pen = PadPen.shared
        switch action {
        case .switchEraser:
            if pen.selected == "eraser" { pen.select(previous ?? pen.pens.first?.id ?? "pen") } else { previous = pen.selected; pen.select("eraser") }
        case .switchPrevious:
            let now = pen.selected
            pen.select(previous ?? "eraser")
            previous = now
        case .showColorPalette, .showInkAttributes, .showContextualPalette:
            withAnimation(.snappy) { pen.showsPanel.toggle() }
        default: break
        }
    }
}
