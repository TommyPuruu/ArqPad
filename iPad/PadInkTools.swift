import PencilKit
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

// Scrittura a mano, come in GoodNotes, pensata per Apple Pencil senza gesti (USB-C):
// - la penna scrive appena tocca la pagina, il dito scorre e scrive il testo;
// - uno scarabocchio veloce sopra dei tratti li cancella appena si alza la penna;
// - tocco con due dita annulla, con tre dita ripete;
// - la barra della penna (PadPenBar) con solo gli strumenti scelti.

/// Uno strumento della barra della penna, come lo si sceglie in "Personalizza strumenti".
struct PadPenTool: Codable, Identifiable, Hashable {
    var id: String
    /// pen, pencil, marker, monoline, fountainPen, watercolor, crayon, reed, eraser, lasso, ruler
    var kind: String
    var enabled = true
    /// Colore con cui parte lo strumento (solo per le penne), in esadecimale.
    var color: String?
    /// Penna aggiunta in più (per avere più colori pronti, come i preferiti di GoodNotes).
    var extra = false

    static let inkKinds = ["pen", "monoline", "fountainPen", "pencil", "marker", "markerFlat", "watercolor", "crayon", "reed"]

    var isInk: Bool { Self.inkKinds.contains(kind) }

    var title: String { Self.title(kind) }
    static func title(_ kind: String) -> String {
        switch kind {
        case "pen": "Penna"
        case "monoline": "Monolinea"
        case "fountainPen": "Stilografica"
        case "pencil": "Matita"
        case "marker": "Evidenziatore"
        case "markerFlat": "Evidenziatore a punta dritta"
        case "watercolor": "Acquerello"
        case "crayon": "Pastello"
        case "reed": "Calamo"
        case "eraser": "Gomma"
        case "lasso": "Lazo"
        default: "Righello"
        }
    }

    var symbol: String {
        switch kind {
        // Una sagoma diversa per ogni penna: due punte simili non si distinguevano.
        case "pen": "pencil.and.scribble"
        case "monoline": "pencil.line"
        case "fountainPen": "pencil.tip"
        case "reed": "scribble.variable"
        case "pencil": "pencil"
        case "crayon": "scribble"
        case "marker", "markerFlat": "highlighter"
        case "watercolor": "paintbrush.pointed"
        case "eraser": "eraser"
        case "lasso": "lasso"
        default: "ruler"
        }
    }

    var inkType: PKInkingTool.InkType? {
        switch kind {
        case "pen": .pen
        case "monoline": .monoline
        case "fountainPen": .fountainPen
        case "pencil": .pencil
        case "marker", "markerFlat": .marker
        case "watercolor": .watercolor
        case "crayon": .crayon
        case "reed": .reed
        default: nil
        }
    }

    static let defaults: [PadPenTool] = [
        .init(id: "pen", kind: "pen", color: "000000"),
        .init(id: "monoline", kind: "monoline", color: "1E6BF2"),
        .init(id: "fountainPen", kind: "fountainPen", color: "000000"),
        .init(id: "pencil", kind: "pencil", color: "3A3A3C"),
        .init(id: "marker", kind: "marker", color: "FFCC00"),
        .init(id: "markerFlat", kind: "markerFlat", color: "7ED957"),
        .init(id: "watercolor", kind: "watercolor", color: "E53935"),
        .init(id: "crayon", kind: "crayon", color: "2E9E4D"),
        .init(id: "reed", kind: "reed", color: "000000"),
        .init(id: "eraser", kind: "eraser"),
        .init(id: "lasso", kind: "lasso"),
        .init(id: "ruler", kind: "ruler")
    ]
}

/// Strumenti della barra della penna scelti in "Personalizza strumenti": quali, in che ordine, con che colore.
@Observable
final class PadPenSettings {
    static let shared = PadPenSettings()
    private static let key = "penTools"

    var tools: [PadPenTool] { didSet { save() } }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([PadPenTool].self, from: data), !saved.isEmpty {
            // Strumenti arrivati con una versione nuova di ArqPad: accanto a quello che li precede di solito.
            var merged = saved
            for (i, tool) in PadPenTool.defaults.enumerated() where !merged.contains(where: { $0.id == tool.id }) {
                let before = i > 0 ? merged.firstIndex { $0.id == PadPenTool.defaults[i - 1].id } : nil
                merged.insert(tool, at: before.map { $0 + 1 } ?? merged.count)
            }
            tools = merged
        } else {
            tools = PadPenTool.defaults
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tools) { UserDefaults.standard.set(data, forKey: Self.key) }
        PadPen.shared.settingsChanged()
    }

    func reset() { tools = PadPenTool.defaults }

    /// Apre il foglio "Strumenti penna" (lo collega PadStore).
    var requestSheet: (() -> Void)?

    func remove(_ id: String) { tools = tools.filter { $0.id != id } }

    func addPen() {
        tools.insert(PadPenTool(id: "extra-" + UUID().uuidString, kind: "pen", color: "1E6BF2", extra: true),
                     at: tools.firstIndex { !$0.isInk } ?? tools.count)
    }
}

extension UIColor {
    convenience init(hex: String) {
        let value = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        self.init(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
}

/// Menu "…" → Personalizza strumenti penna: quali strumenti, in che ordine e con che colore partono.
struct PadPenSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PadPenSettingsList()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { PadDoneButton { dismiss() } }
                }
        }
    }
}

/// Il contenuto, nel suo foglio o dentro le Impostazioni.
struct PadPenSettingsList: View {
    @Bindable private var settings = PadPenSettings.shared

    var body: some View {
        List {
            Section {
                ForEach($settings.tools) { $tool in
                    HStack(spacing: 12) {
                        // Spento si vede appena: non è nella barra.
                        PadInkSample(tool: tool).opacity(tool.enabled ? 1 : 0.35)
                        if tool.extra {
                            Picker("Tipo", selection: $tool.kind) {
                                ForEach(PadPenTool.inkKinds, id: \.self) { Text(PadPenTool.title($0)).tag($0) }
                            }
                            .labelsHidden()
                            .fixedSize()
                            .tint(.primary)
                            .padding(.leading, -12)
                        } else {
                            Text(tool.title).foregroundStyle(tool.enabled ? .primary : .secondary)
                        }
                        Spacer()
                        if tool.isInk {
                            ColorPicker("Colore", selection: Binding(
                                get: { Color(UIColor(hex: tool.color ?? "000000")) },
                                set: { tool.color = UIColor($0).hexString }
                            ), supportsOpacity: false)
                            .labelsHidden()
                        }
                        if tool.extra {
                            // L'id si legge prima: leggerlo dalla riga mentre l'elenco cambia chiudeva l'app.
                            let id = tool.id
                            Button(role: .destructive) { settings.remove(id) } label: {
                                Image(systemName: "trash").foregroundStyle(.red)
                                    .frame(width: 63, height: 44).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Togli questa penna")
                        } else {
                            Toggle(tool.title, isOn: $tool.enabled).labelsHidden()
                        }
                    }
                    .frame(minHeight: 44)
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                }
                .onMove { settings.tools.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                Text("Strumenti nella barra della penna")
            } footer: {
                Text("Il colore è quello con cui parte lo strumento: nella barra puoi sempre cambiarlo. Trascina per cambiare l'ordine.")
            }
            Section {
                Button { settings.addPen() } label: { Label("Aggiungi una penna", systemImage: "plus") }
            } footer: {
                Text("Una penna in più con il suo colore, sempre pronta nella barra (per esempio una penna nera, una blu e una rossa).")
            }
            Section {
                Button("Ripristina gli strumenti predefiniti", role: .destructive) { settings.reset() }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Strumenti penna")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Evidenziatore e tratteggio sono due passi (il tratto e la sua sistemazione): si ripetono insieme, anche dal pulsante della tavolozza.
nonisolated final class PadInkUndoManager: UndoManager, @unchecked Sendable {
    static let arrange = "Tratto"
    /// Appena ripetuto qualcosa: il cambio che arriva non è un tratto nuovo della penna.
    private(set) var justRedone = false

    override func redo() {
        justRedone = true
        super.redo()
        DispatchQueue.main.async { self.finishRedo() }
    }

    private func finishRedo() {
        if canRedo, redoActionName == Self.arrange { super.redo() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.justRedone = false }
    }
}

/// Tela che sa riconoscere la penna e lo scarabocchio per cancellare.
final class PadInkCanvasView: PKCanvasView {
    /// Il foglio non riceve testo: senza questa vista vuota, aprire un menu mentre si scrive faceva comparire la tastiera.
    private let noKeyboard = UIView()
    override var inputView: UIView? { noKeyboard }

    /// Fuori dalla modalità penna i tocchi del dito passano al testo sotto; la penna scrive sempre.
    var fingerPassesThrough = true
    /// Tela infinita: riceve anche le dita (scorrono; la penna scrive).
    var takesFingers = false
    /// La penna ha toccato la tela (per accendere la modalità penna e mostrare la barra).
    var onPencilTouch: (() -> Void)?
    private var strokeCount = 0
    private var erasing = false

    /// Cronologia di annullamento di questa tela soltanto: quella comune della finestra teneva i tratti di tele
    /// già chiuse (altre pagine, o prima di uno spostamento dell'inchiostro) e annullarli faceva chiudere l'app.
    private let ownUndoManager = PadInkUndoManager()

    func redo() { if ownUndoManager.canRedo { ownUndoManager.redo() } }
    override var undoManager: UndoManager? { ownUndoManager }

    /// Lo zoom lo decide la pagina: il pizzico proprio della tela (che ingrandiva solo l'inchiostro) non parte mai.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === pinchGestureRecognizer { return false }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        let touches = event?.allTouches ?? []
        if touches.contains(where: { $0.type == .pencil }) {
            onPencilTouch?()
            return hit
        }
        if takesFingers { quietTaps(); return hit }
        #if targetEnvironment(simulator)
        // Nel simulatore non c'è la penna: in modalità penna disegna anche il puntatore.
        return fingerPassesThrough ? nil : hit
        #else
        // Il dito passa sempre al testo e allo scorrimento; se il tipo di tocco non si conosce ancora,
        // decide la modalità penna.
        if touches.isEmpty { return fingerPassesThrough ? nil : hit }
        return nil
        #endif
    }

    /// PencilKit apre il suo menu (Incolla, Seleziona tutto) a ogni tocco del dito, anche casuale. Resta solo quando serve:
    /// con il lazo o con dei tratti già selezionati.
    private func quietTaps() {
        var wanted = tool is PKLassoTool
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-tocchi-pencilkit") { return }
        #endif
        if #available(iOS 27, *), !selection.isEmpty { wanted = true }
        func visit(_ view: UIView) {
            for case let tap as UITapGestureRecognizer in view.gestureRecognizers ?? [] where tap.isEnabled != wanted { tap.isEnabled = wanted }
            view.subviews.forEach(visit)
        }
        subviews.forEach(visit)
    }

    func resetStrokeCount() { strokeCount = drawing.strokes.count }

    // MARK: Cerchia e tocca per selezionare (come GoodNotes)

    /// Modalità penna accesa su questa tela: il righello si vede solo allora.
    var penActive = false {
        didSet {
            guard penActive != oldValue else { return }
            if penActive { PadPen.shared.active = self }
            PadPen.shared.apply(to: self)
        }
    }
    /// La linea tratteggiata mentre la si scrive.
    let live = PadDashLive()
    /// Come deve diventare il prossimo tratto quando la penna si alza (nil: resta com'è).
    var pendingInk: (ink: PKInk, dash: BoardDash, width: Double)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, live.view == nil else { return }
        addGestureRecognizer(live)
        PadPencilTap.shared.install(on: self)
        PadPen.shared.attach(self)
    }

    private var toolBeforeSelection: String?
    private var switchingToLasso = false

    /// I tratti selezionati con il lazo, come punti (senza evidenziatore).
    private var selectedPoints: [[CGPoint]] {
        guard #available(iOS 27, *), !selection.isEmpty else { return [] }
        return drawing.strokes.filter { selection.contains($0.id) && $0.ink.inkType != .marker }.map { InkPath.points($0) }
    }

    /// La selezione è cambiata: PencilKit avvisa solo quando la cambia chi scrive, non quando la imposta l'app.
    var onSelection: (([[CGPoint]]) -> Void)?

    /// Selezione finita (tocco fuori): si torna allo strumento con cui si scriveva.
    func selectionDidChange() {
        onSelection?(selectedPoints)
        guard #available(iOS 27, *), !switchingToLasso, selection.isEmpty, let previous = toolBeforeSelection else { return }
        toolBeforeSelection = nil
        PadPen.shared.select(previous)
    }

    /// Cerchio appena disegnato attorno ad altri tratti: tenendo premuto sul suo bordo, subito dopo, si selezionano.
    private var loop: (polygon: [CGPoint], inside: [UUID], circle: UUID, date: Date)?
    /// Quanto si può aspettare tra la fine del cerchio e la pressione sul bordo.
    static let loopTime: TimeInterval = 3

    // MARK: Cerchia, poi tieni premuto sul bordo

    /// Penna (o dito) ferma sullo schermo, in coordinate del disegno. Il cerchio da solo non seleziona niente: resta un disegno.
    /// Seleziona solo chi, subito dopo averlo finito, tiene premuto sulla sua linea.
    /// Restituisce vero se ha selezionato qualcosa (il tratto in corso non va tenuto).
    func selectHolding(path: [CGPoint], since start: Date) -> Bool {
        guard let point = path.last else { return false }
        let scale = max(zoomScale, 0.1)
        // Ferma dall'inizio: se si è mossa sta scrivendo.
        guard path.allSatisfy({ hypot($0.x - point.x, $0.y - point.y) * scale < 12 }) else { return false }
        // Ferma su un "=": si legge la formula.
        if let onEquals, let found = InkEquals.find(in: drawing, at: point, reach: 14 / scale, scale: scale) {
            equalsDate = Date()
            cancelStroke()
            onEquals(found)
            return true
        }
        guard #available(iOS 27, *), let loop, start.timeIntervalSince(loop.date) < Self.loopTime else { return false }
        guard loop.polygon.contains(where: { hypot($0.x - point.x, $0.y - point.y) * scale < 22 }) else { return false }
        cancelStroke()
        select(loop.inside, removing: [loop.circle])
        return true
    }

    /// La penna ha premuto su un uguale scritto a mano.
    var onEquals: ((InkEquals.Found) -> Void)?
    private var equalsDate = Date.distantPast
    var justFoundEquals: Bool { Date().timeIntervalSince(equalsDate) < 1 }

    /// Un puntino appena messo sopra un "=" non è scrittura: è la penna che lo tocca.
    private func handleEqualsTap(_ last: PKStroke) -> Bool {
        guard let onEquals, last.ink.inkType != .marker else { return false }
        let scale = max(zoomScale, 0.1), box = InkStroke(InkPath.points(last, step: 3 / scale))?.box ?? .null
        let size = max(box.width, box.height) * scale
        // Una mano vera striscia sempre un po'. Fuori dall'uguale però solo un puntino conta: un trattino lì accanto è un meno.
        guard !box.isNull, size < 10,
              let found = InkEquals.find(in: drawing, at: CGPoint(x: box.midX, y: box.midY), reach: (size < 4 ? 16 : 2) / scale, scale: scale, skipping: true) else { return false }
        equalsDate = Date()
        strokeCount = drawing.strokes.count
        loop = nil
        pendingInk = nil
        let date = last.path.creationDate
        // Il puntino si toglie con "annulla", appena PencilKit ha chiuso il suo passo: la cronologia resta pulita.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            if drawing.strokes.last?.path.creationDate == date, ownUndoManager.canUndo { ownUndoManager.undo() }
            if drawing.strokes.last?.path.creationDate == date { replaceDrawing(PKDrawing(strokes: drawing.strokes.dropLast())) }
            onEquals(found)
        }
        return true
    }

    /// Il tratto in corso si butta: la penna sta selezionando, non scrivendo.
    private func cancelStroke() {
        drawingGestureRecognizer.isEnabled = false
        drawingGestureRecognizer.isEnabled = true
        live.drop()
        live.clear()
        onStrokeCancelled?()
    }
    var onStrokeCancelled: (() -> Void)?

    @available(iOS 27, *)
    private func select(_ ids: [UUID], removing: Set<UUID>) {
        loop = nil
        if !removing.isEmpty {
            let before = drawing
            replaceDrawing(PKDrawing(strokes: drawing.strokes.filter { !removing.contains($0.id) }))
            undoManager?.registerUndo(withTarget: self) { $0.replaceDrawing(before) }
        }
        // Il riquadro di selezione di Apple (sposta, menu) compare con il lazo.
        // Cambiare strumento toglie la selezione: prima il lazo, poi (appena applicato) la selezione.
        switchingToLasso = true
        if toolBeforeSelection == nil { toolBeforeSelection = PadPen.shared.selected }
        PadPen.shared.select("lasso")
        tool = PKLassoTool()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            self.selection = Set(ids)
            self.switchingToLasso = false
            self.onSelection?(self.selectedPoints)
            UISelectionFeedbackGenerator().selectionChanged()
            #if DEBUG
            PadInkLog.write("SELEZIONE \(self.selection.count) tratti=\(self.drawing.strokes.count) strumento=\(type(of: self.tool))")
            #endif
        }
    }

    /// Ridisegna tutto l'inchiostro: dentro un PDF, accendendo la penna, PencilKit lasciava vuota la pagina fino al tratto dopo.
    func redrawAll() {
        let all = drawing
        guard !all.strokes.isEmpty else { return }
        replaceDrawing(PKDrawing())
        replaceDrawing(all)
    }

    /// Cambia il disegno da codice, senza che venga preso per un tratto nuovo.
    private func replaceDrawing(_ new: PKDrawing) {
        erasing = true
        drawing = new
        erasing = false
        strokeCount = new.strokes.count
    }

    // MARK: Evidenziatore sotto i tratti, linee tratteggiate

    /// Esegue subito, o appena la penna si alza (mentre si scrive la tela non si tocca).
    var whenIdle: ((@escaping () -> Void) -> Void)?
    /// Tratti da sistemare, riconosciuti dalla data: nel frattempo il loro posto può cambiare.
    private var newMarkers: [(date: Date, flat: Bool, real: (ink: PKInk, dash: BoardDash, width: Double)?)] = []

    /// Sistema subito i tratti in attesa: prima di salvare, un tratteggio non deve restare invisibile.
    func settle() {
        let pending = newMarkers
        newMarkers = []
        guard !pending.isEmpty else { return }
        defer { live.clear() }

        let before = drawing
        var strokes = before.strokes
        var changed = false
        for (date, flat, real) in pending {
            guard let index = strokes.lastIndex(where: { $0.path.creationDate == date }) else { continue }
            if flat, strokes[index].ink.inkType == .marker { strokes[index] = PadInkOrder.flattened(strokes[index]); changed = true }
            if let real { strokes[index] = PadDash.apply(real.dash, to: strokes[index], ink: real.ink, width: real.width); changed = true }
        }
        if let sorted = PadInkOrder.markersBelow(strokes) { strokes = sorted; changed = true }
        guard changed else { return }
        let after = PKDrawing(strokes: strokes)
        replaceDrawing(after)
        arrangeUndo(before, after)
    }

    /// Un solo "annulla" toglie tutto: prima si torna al tratto di PencilKit, poi si annulla anche quello.
    private func arrangeUndo(_ before: PKDrawing, _ after: PKDrawing) {
        let manager = ownUndoManager
        manager.registerUndo(withTarget: self) { canvas in
            canvas.replaceDrawing(before)
            manager.registerUndo(withTarget: canvas) { canvas in
                canvas.replaceDrawing(after)
                canvas.arrangeUndo(before, after)
            }
            manager.setActionName(PadInkUndoManager.arrange)
            // Se i due passi erano finiti nello stesso gruppo il tratto è già sparito: non se ne toglie un altro.
            DispatchQueue.main.async { if manager.canUndo, canvas.drawing.strokes.count >= before.strokes.count { manager.undo() } }
        }
        manager.setActionName(PadInkUndoManager.arrange)
    }

    /// Da chiamare a ogni cambio del disegno: scarabocchio che cancella, cerchio che prepara la selezione.
    func handleDrawingChange() {
        guard !erasing else { return }
        // Solo un tratto da sistemare tiene in vista la sua linea provvisoria.
        defer { if newMarkers.isEmpty { live.clear() } }
        // "Ripeti" rimette il tratto di PencilKit: subito dopo si ripete anche la sistemazione dell'evidenziatore.
        if ownUndoManager.isRedoing || ownUndoManager.justRedone {
            strokeCount = drawing.strokes.count
            return
        }
        guard drawing.strokes.count == strokeCount + 1, let last = drawing.strokes.last else {
            strokeCount = drawing.strokes.count
            return
        }
        if handleEqualsTap(last) || handleScribbleErase(last) { return }
        loop = nil
        strokeCount = drawing.strokes.count
        if last.ink.inkType == .marker || pendingInk != nil {
            newMarkers.append((last.path.creationDate, PadPen.shared.isFlatMarker, pendingInk))
            // Un attimo dopo, così PencilKit ha chiuso il suo passo di "annulla" e questo resta separato.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                guard let self else { return }
                if let whenIdle { whenIdle { [weak self] in self?.settle() } } else { settle() }
            }
        }
        if last.ink.inkType == .marker { return }
        if #available(iOS 27, *) {
            let polygon = PadScribble.points(last)
            if PadScribble.isClosedLoop(polygon) {
                let inside = PadScribble.inside(polygon, drawing.strokes).filter { $0 != strokeCount - 1 }
                if !inside.isEmpty { loop = (polygon, inside.map { drawing.strokes[$0].id }, last.id, Date()) }
            }
        }
    }

    /// Se l'ultimo tratto è uno scarabocchio sopra altri tratti, li cancella.
    private func handleScribbleErase(_ last: PKStroke) -> Bool {
        guard last.ink.inkType != .marker, PadScribble.isScribble(last) else { return false }
        let others = Array(drawing.strokes.dropLast())
        let hit = PadScribble.strokesHit(by: last, in: others)
        // Uno scarabocchio che non tocca niente resta (può essere un'ombreggiatura).
        guard !hit.isEmpty else { return false }
        let before = drawing
        let after = PKDrawing(strokes: others.enumerated().filter { !hit.contains($0.offset) }.map(\.element))
        erasing = true
        drawing = after
        erasing = false
        undoManager?.registerUndo(withTarget: self) { canvas in
            canvas.erasing = true
            canvas.drawing = before
            canvas.erasing = false
            canvas.resetStrokeCount()
        }
        undoManager?.setActionName("Cancella con lo scarabocchio")
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        strokeCount = drawing.strokes.count
        loop = nil
        return true
    }
}

/// Riconoscimento dello scarabocchio: avanti e indietro veloce, molte inversioni sulla direzione più lunga.
enum PadScribble {
    static func points(_ stroke: PKStroke) -> [CGPoint] {
        stroke.path.interpolatedPoints(by: .distance(3)).map { $0.location.applying(stroke.transform) }
    }

    static func isScribble(_ stroke: PKStroke) -> Bool {
        let pts = points(stroke)
        guard pts.count > 12 else { return false }
        let xs = pts.map(\.x), ys = pts.map(\.y)
        let width = (xs.max() ?? 0) - (xs.min() ?? 0), height = (ys.max() ?? 0) - (ys.min() ?? 0)
        let horizontal = width >= height
        let extent = max(width, height)
        guard extent > 14 else { return false }
        // Inversioni di direzione lungo l'asse principale, ignorando i tremolii.
        let values = horizontal ? xs : ys
        let minSwing = max(8, extent * 0.3)
        var reversals = 0
        var direction = 0
        var anchor = values[0]
        for v in values.dropFirst() {
            let delta = v - anchor
            if abs(delta) >= minSwing {
                let d = delta > 0 ? 1 : -1
                if direction != 0 && d != direction { reversals += 1 }
                direction = d
                anchor = v
            } else if (direction > 0 && v > anchor) || (direction < 0 && v < anchor) {
                anchor = v
            }
        }
        var length: CGFloat = 0
        for i in 1..<pts.count { length += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y) }
        // Almeno quattro andate e ritorni, e tanta strada in poco spazio.
        return reversals >= 4 && length > extent * 3.5
    }

    /// Cerchio (o forma chiusa) abbastanza grande da contenere qualcosa. A mano l'inizio e la fine non combaciano mai:
    /// basta che l'ultimo pezzo ripassi vicino al primo, anche se la linea prosegue un po' oltre.
    static func isClosedLoop(_ pts: [CGPoint]) -> Bool {
        guard pts.count > 8 else { return false }
        let xs = pts.map(\.x), ys = pts.map(\.y)
        let width = (xs.max() ?? 0) - (xs.min() ?? 0), height = (ys.max() ?? 0) - (ys.min() ?? 0)
        guard width > 24, height > 16 else { return false }
        var length: CGFloat = 0
        for i in 1..<pts.count { length += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y) }
        let box = width + height
        guard length > box * 1.2, length < box * 3.2 else { return false }
        let piece = max(1, pts.count / 4), step = max(1, piece / 24)
        let reach = max(24, max(width, height) * 0.25)
        for i in stride(from: 0, to: piece, by: step) {
            for j in stride(from: pts.count - 1, to: pts.count - 1 - piece, by: -step)
            where hypot(pts[i].x - pts[j].x, pts[i].y - pts[j].y) < reach { return area(pts) > width * height * 0.35 }
        }
        return false
    }

    /// Area racchiusa dalla linea: una spirale o una riga ripassata racchiudono poco.
    private static func area(_ pts: [CGPoint]) -> CGFloat {
        var sum: CGFloat = 0
        var j = pts.count - 1
        for i in pts.indices {
            sum += (pts[j].x + pts[i].x) * (pts[j].y - pts[i].y)
            j = i
        }
        return abs(sum / 2)
    }

    /// Tratti quasi tutti dentro la linea chiusa (indici).
    static func inside(_ polygon: [CGPoint], _ strokes: [PKStroke]) -> [Int] {
        let xs = polygon.map(\.x), ys = polygon.map(\.y)
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return [] }
        let box = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        return strokes.indices.filter { strokes[$0].renderBounds.intersects(box) && isInside(strokes[$0], polygon) }
    }

    /// Punto dentro un poligono (regola pari-dispari).
    static func contains(_ polygon: [CGPoint], _ p: CGPoint) -> Bool {
        var inside = false
        var j = polygon.count - 1
        for i in polygon.indices {
            let a = polygon[i], b = polygon[j]
            if (a.y > p.y) != (b.y > p.y), p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }

    /// Tratto quasi tutto dentro il cerchio.
    static func isInside(_ stroke: PKStroke, _ polygon: [CGPoint]) -> Bool {
        let pts = points(stroke)
        guard !pts.isEmpty else { return false }
        let inside = pts.filter { contains(polygon, $0) }.count
        return Double(inside) / Double(pts.count) >= 0.6
    }

    /// Tratti toccati dallo scarabocchio (indici).
    static func strokesHit(by scribble: PKStroke, in strokes: [PKStroke]) -> Set<Int> {
        let pts = points(scribble)
        let area = scribble.renderBounds.insetBy(dx: -6, dy: -6)
        let radius: CGFloat = 9
        var hit = Set<Int>()
        for (index, stroke) in strokes.enumerated() where stroke.renderBounds.intersects(area) {
            let reach = radius + (stroke.path.first?.size.width ?? 2) / 2
            let candidates = points(stroke).filter { area.contains($0) }
            if candidates.contains(where: { c in pts.contains { hypot($0.x - c.x, $0.y - c.y) < reach } }) {
                hit.insert(index)
            }
        }
        return hit
    }
}

/// Ordine dei tratti: l'evidenziatore sta sotto la penna, come su un libro vero.
enum PadInkOrder {
    /// Evidenziatori prima di tutto il resto, senza cambiare altro. nil se è già così (non serve ridisegnare).
    static func markersBelow(_ strokes: [PKStroke]) -> [PKStroke]? {
        guard let firstPen = strokes.firstIndex(where: { $0.ink.inkType != .marker }),
              strokes[firstPen...].contains(where: { $0.ink.inkType == .marker }) else { return nil }
        return strokes.filter { $0.ink.inkType == .marker } + strokes.filter { $0.ink.inkType != .marker }
    }

    static func arranged(_ drawing: PKDrawing) -> PKDrawing {
        markersBelow(drawing.strokes).map { PKDrawing(strokes: $0) } ?? drawing
    }

    /// Punta dritta: una lama verticale, stretta e alta sempre uguale. La riga è piena, con i bordi netti e le estremità dritte.
    static func flattened(_ stroke: PKStroke) -> PKStroke {
        let height = stroke.path.map { max($0.size.width, $0.size.height) }.max() ?? 20
        let points = stroke.path.map { p in
            PKStrokePoint(location: p.location, timeOffset: p.timeOffset, size: CGSize(width: 2, height: height), opacity: p.opacity,
                          force: 1, azimuth: .pi / 2, altitude: .pi / 2)
        }
        return PKStroke(ink: stroke.ink, path: PKStrokePath(controlPoints: points, creationDate: stroke.path.creationDate),
                        transform: stroke.transform, mask: stroke.mask)
    }
}

/// Penna (o dito) tenuta ferma: non ruba mai il tocco, avvisa soltanto.
final class PadHoldRecognizer: UIGestureRecognizer {
    /// Punti toccati finora, nella vista del riconoscitore. Vero = fatto, non avvisare più per questo tocco.
    var onHold: (([CGPoint], Date) -> Bool)?
    private var began = Date()
    private var path: [CGPoint] = []
    private var anchor: CGPoint = .zero
    private var timer: Timer?
    private weak var tracked: UITouch?

    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard tracked == nil, let touch = touches.first, numberOfTouches <= 1 else { stop(); state = .failed; return }
        tracked = touch
        anchor = touch.location(in: nil)
        path = [touch.location(in: view)]
        began = Date()
        restart()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        // Tutti i campioni della penna, non uno per fotogramma: un cerchio veloce ne avrebbe troppo pochi.
        path += (event.coalescedTouches(for: touch) ?? [touch]).map { $0.location(in: view) }
        let now = touch.location(in: nil)
        // La mano trema sempre un po': sotto i 7 punti la penna è ferma.
        if hypot(now.x - anchor.x, now.y - anchor.y) > 7 { anchor = now; restart() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { stop(); state = .failed }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { stop(); state = .failed }
    override func reset() { super.reset(); stop(); tracked = nil; path = [] }

    private func stop() { timer?.invalidate(); timer = nil }

    private func restart() {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.path.isEmpty else { return }
                if self.onHold?(self.path, self.began) == true { self.state = .failed }
            }
        }
    }
}

/// Tocco con due dita annulla, con tre dita ripete (solo mentre si scrive a mano).
final class PadInkGestures: NSObject, UIGestureRecognizerDelegate {
    private var recognizers: [UIGestureRecognizer] = []
    weak var canvas: PKCanvasView?
    var isEnabled = false
    /// La penna sta scrivendo: il palmo non deve annullare né selezionare.
    var isPaused = false

    func install(on view: UIView, canvas: PKCanvasView) {
        self.canvas = canvas
        guard recognizers.isEmpty else { return }
        #if DEBUG
        // Prova: "-annulla-ogni-3s" annulla da solo, come il tocco con due dita.
        if ProcessInfo.processInfo.arguments.contains("-annulla-ogni-3s") {
            Task { [weak self] in
                while true {
                    try? await Task.sleep(for: .seconds(3))
                    guard let self else { return }
                    if self.isEnabled { self.undo() }
                }
            }
        }
        #endif
        // Tenere premuto sul bordo di un cerchio: con la penna sempre, con il dito solo mentre si scrive a mano.
        let hold = PadHoldRecognizer()
        hold.cancelsTouchesInView = false
        hold.delegate = self
        hold.onHold = { [weak self, weak view] path, start in
            guard let self, let view, let canvas = self.canvas as? PadInkCanvasView, canvas.isUserInteractionEnabled else { return false }
            return canvas.selectHolding(path: path.map {
                let p = view.convert($0, to: canvas)
                return CGPoint(x: p.x / canvas.zoomScale, y: p.y / canvas.zoomScale)
            }, since: start)
        }
        view.addGestureRecognizer(hold)
        recognizers.append(hold)
        for (fingers, action) in [(2, #selector(undo)), (3, #selector(redo))] {
            let tap = UITapGestureRecognizer(target: self, action: action)
            tap.numberOfTouchesRequired = fingers
            tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            tap.delegate = self
            view.addGestureRecognizer(tap)
            recognizers.append(tap)
        }
    }

    func remove() {
        for r in recognizers { r.view?.removeGestureRecognizer(r) }
        recognizers = []
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer is PadHoldRecognizer else { return true }
        return touch.type == .pencil || isEnabled
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard isEnabled, !isPaused else { return false }
        return true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func undo() {
        guard let manager = canvas?.undoManager, manager.canUndo else { return }
        manager.undo()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @objc private func redo() {
        guard let manager = canvas?.undoManager, manager.canRedo else { return }
        if let own = canvas as? PadInkCanvasView { own.redo() } else { manager.redo() }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
