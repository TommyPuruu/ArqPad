import SwiftUI
#if !os(macOS)
import PencilKit
#endif

/// Editor del grafico: a sinistra le formule, a destra il piano. Le formule si scrivono a mano o con la tastiera.
struct GraphEditor: View {
    @State private var document: GraphDocument
    @State private var notes: [GraphScene.Note] = []
    @State private var writing: Bool
    @State private var draft = ""
    @State private var editing: UUID?
    @State private var plotSize = CGSize.zero
    @State private var fitted: Bool
    /// L'ultima inquadratura scelta dall'app: non è chi usa il grafico ad averlo spostato.
    @State private var automatic: GraphWindow?
    @FocusState private var focus: UUID?
    /// Dove sta il cursore nella formula che si sta scrivendo.
    @State private var cursor: TextSelection?
    /// Tratti presi dalla pagina, da leggere appena si apre.
    private let strokes: [[CGPoint]]
    /// Misura del disegno dove il grafico finirà.
    private let target: CGSize
    let onSave: (GraphDocument) -> Void
    let onClose: () -> Void

    init(document: GraphDocument, strokes: [[CGPoint]] = [], target: CGSize = CGSize(width: 600, height: 320), onSave: @escaping (GraphDocument) -> Void, onClose: @escaping () -> Void) {
        _document = State(initialValue: document)
        #if os(macOS)
        _writing = State(initialValue: !strokes.isEmpty)
        #else
        _writing = State(initialValue: document.items.isEmpty || !strokes.isEmpty)
        #endif
        _fitted = State(initialValue: !document.items.isEmpty && document != GraphDocument(text: document.text, data: nil).keepingIDs(of: document))
        self.strokes = strokes
        self.target = target
        self.onSave = onSave
        self.onClose = onClose
    }

    /// Quello che si vede: le formule più quella che si sta scrivendo a mano.
    private var preview: GraphDocument {
        guard writing, !draft.isEmpty else { return document }
        var d = document
        d.add(draft)
        return d
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 760
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                if wide {
                    side.frame(width: min(400, geo.size.width * 0.4))
                    Divider()
                    plot
                } else {
                    plot.frame(height: geo.size.height * 0.42)
                    Divider()
                    side
                }
            }
        }
        .onAppear {
            if document.items.isEmpty, !writing { addLine() }
        }
        .onChange(of: document.items.map(\.text)) { _, _ in if !fitted { fit() } }
        .onChange(of: draft) { _, _ in if !fitted { fit() } }
        .toolbar {
            #if os(macOS)
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { onClose() } }
            ToolbarItem(placement: .confirmationAction) { Button("Fine") { finish() }.buttonStyle(.glassProminent) }
            #else
            ToolbarItem(placement: .cancellationAction) { Button("Annulla", systemImage: "xmark") { onClose() } }
            ToolbarItem(placement: .confirmationAction) { PadDoneButton { finish() } }
            #endif
        }
        #if os(iOS)
        .tint(.primary)
        #endif
        .navigationTitle("Grafico")
    }

    private func finish() {
        var done = document
        if writing, !draft.isEmpty { done.add(GraphText.typed(draft)) }
        done.items.removeAll { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        // Una formula per riga: gli a capo nel testo spezzerebbero il blocco.
        for i in done.items.indices { done.items[i].text = done.items[i].text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces) }
        if plotSize.width > 1 { done.aspect = plotSize.height / plotSize.width }
        // Inquadratura automatica: si rifà per il riquadro dove il grafico finirà, che ha altre proporzioni.
        guard !fitted, !done.items.isEmpty else { onSave(done); return }
        let size = target
        Task {
            done.window = await GraphEngine.fitted(done, size: size)
            done.aspect = size.height / size.width
            onSave(done)
        }
    }

    private func fit() {
        guard plotSize.width > 20 else { return }
        let current = preview, size = plotSize
        Task {
            let window = await GraphEngine.fitted(current, size: size)
            automatic = window
            withAnimation(.smooth(duration: 0.25)) { document.window = window }
        }
    }

    // MARK: Piano

    private var plot: some View {
        GraphPlot(document: preview, window: $document.window, interactive: true) { notes = $0 }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { plotSize = $0; if !fitted { fit() } }
            .onChange(of: document.window) { old, new in if new != automatic, old.width != new.width || old.x != new.x { fitted = fitted || focus == nil && draft.isEmpty } }
            .overlay(alignment: .topTrailing) { controls }
    }

    private var controls: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                button("Ingrandisci", "plus.magnifyingglass") { zoom(1.5) }
                button("Riduci", "minus.magnifyingglass") { zoom(1 / 1.5) }
                button("Adatta alle curve", "arrow.up.left.and.arrow.down.right") { fit() }
                Menu {
                    Toggle("Griglia", systemImage: "grid", isOn: $document.grid)
                    Toggle("Punti notevoli", systemImage: "smallcircle.filled.circle", isOn: $document.points)
                    Toggle("Asse x in multipli di π", systemImage: "ruler", isOn: $document.piAxis)
                    Divider()
                    Button("Stesse unità sui due assi", systemImage: "square") { withAnimation { document.window.stretch = 1 } }
                    Button("Torna all'origine", systemImage: "scope") { withAnimation { document.window = GraphWindow() } }
                    Divider()
                    Button("Dimentica la mia calligrafia", systemImage: "eraser", role: .destructive) { InkMemory.shared.forget() }
                        .disabled(InkMemory.shared.isEmpty)
                } label: { Label("Opzioni", systemImage: "ellipsis").labelStyle(.iconOnly).frame(width: Self.side, height: Self.side) }
                    .menuIndicator(.hidden)
                    .buttonStyle(.glass).buttonBorderShape(.circle)
                    .help("Opzioni del grafico")
            }
        }
        .padding(12)
    }

    #if os(macOS)
    private static let side = 16.0
    #else
    private static let side = 26.0
    #endif

    private func button(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: Self.side, height: Self.side) }
            .buttonStyle(.glass).buttonBorderShape(.circle)
            .help(title).accessibilityLabel(title)
    }

    private func zoom(_ factor: Double) {
        fitted = true
        withAnimation(.smooth(duration: 0.2)) { document.window = document.window.zoomed(factor, at: CGPoint(x: plotSize.width / 2, y: plotSize.height / 2), plotSize) }
    }

    // MARK: Formule

    private var side: some View {
        VStack(spacing: 0) {
            Picker("Come scrivere", selection: $writing) {
                Label("A mano", systemImage: "pencil.and.scribble").tag(true)
                Label("Tastiera", systemImage: "keyboard").tag(false)
            }
            .pickerStyle(.segmented).labelsHidden()
            .padding(12)
            if writing {
                GraphInkPad(initial: strokes, draft: $draft, note: draft.isEmpty || !notes.indices.contains(document.items.count) ? .none : notes[document.items.count]) { text in
                    document.add(GraphText.typed(text))
                    draft = ""
                }
                Divider()
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach($document.items) { $item in
                        row($item)
                        Divider().padding(.leading, Look.target + 20)
                    }
                    Button { addLine() } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "plus").frame(width: Look.target)
                            Text("Aggiungi formula")
                            Spacer(minLength: 0)
                        }
                        .font(Look.body).foregroundStyle(.secondary)
                        .frame(minHeight: Look.target + 10).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 10)
                }
            }
            if !writing {
                GraphKeys { insert($0) } example: { text in
                    // Al posto della riga vuota, se c'è.
                    if let i = document.items.firstIndex(where: { $0.text.isEmpty }) { document.items[i].text = text } else { document.add(text) }
                    editing = nil; focus = nil
                    document.addSliders()
                }
            }
        }
        .onChange(of: writing) { _, now in
            if now { focus = nil; editing = nil; document.addSliders() }
            if !now, !draft.isEmpty { document.add(GraphText.typed(draft)); draft = "" }
        }
    }

    private func addLine() {
        writing = false
        if let empty = document.items.first(where: { $0.text.isEmpty }) { focus = empty.id; editing = empty.id; return }
        document.add("")
        cursor = nil
        editing = document.items.last?.id
        let id = editing
        Task { focus = id }
    }

    private func insert(_ snippet: GraphSnippet) {
        // Nessuna riga aperta: se ne comincia una nuova.
        if editing.flatMap({ id in document.items.firstIndex { $0.id == id } }) == nil { addLine() }
        guard let id = editing, let i = document.items.firstIndex(where: { $0.id == id }) else { return }
        let old = document.items[i].text
        var range = old.utf16.count..<old.utf16.count
        if let cursor, focus == id, case .selection(let r) = cursor.indices, r.upperBound <= old.endIndex {
            range = old.utf16.distance(from: old.startIndex, to: r.lowerBound)..<old.utf16.distance(from: old.startIndex, to: r.upperBound)
        }
        let made = snippet.insert(in: old, at: range)
        // Un cursore calcolato sul testo vecchio non vale più: si rimette quando il campo ha il testo nuovo.
        cursor = nil
        document.items[i].text = made.text
        focus = id
        Task {
            guard editing == id, let now = document.items.first(where: { $0.id == id })?.text, now == made.text else { return }
            cursor = TextSelection(insertionPoint: String.Index(utf16Offset: made.cursor, in: now))
        }
    }

    private func note(_ id: UUID) -> GraphScene.Note {
        guard let i = document.items.firstIndex(where: { $0.id == id }), notes.indices.contains(i) else { return .none }
        return notes[i]
    }

    /// Una costante scritta come numero (a = 2) ha il cursore.
    private func constant(_ text: String) -> (name: String, value: Double)? {
        guard let s = try? GraphParser.parse(text), case .constant(let name, let e) = s else { return nil }
        if case .num(let v) = e { return (name, v) }
        if case .neg(.num(let v)) = e { return (name, -v) }
        return nil
    }

    private func row(_ item: Binding<GraphItem>) -> some View {
        let id = item.wrappedValue.id, note = note(id), constant = constant(item.wrappedValue.text)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Menu {
                    Toggle("Mostra", systemImage: "eye", isOn: Binding { !item.wrappedValue.hidden } set: { item.wrappedValue.hidden = !$0 })
                    Picker("Colore", selection: item.color) {
                        ForEach(GraphPalette.names.indices, id: \.self) { i in
                            Label(GraphPalette.names[i], systemImage: "circle.fill").tint(GraphPalette.color(i)).tag(i)
                        }
                    }
                    Divider()
                    Button("Elimina", systemImage: "trash", role: .destructive) { remove(id) }
                } label: {
                    Image(systemName: item.wrappedValue.hidden ? "circle" : "circle.fill")
                        .font(.system(size: 17)).foregroundStyle(GraphPalette.color(item.wrappedValue.color))
                        .frame(width: Look.target, height: Look.target).contentShape(Rectangle())
                }
                .menuIndicator(.hidden).buttonStyle(.plain)
                .accessibilityLabel("Colore e visibilità")
                if editing == id {
                    TextField("y = x^2", text: item.text, selection: $cursor)
                        .textFieldStyle(.plain)
                        .font(.system(.body, design: .monospaced))
                        .focused($focus, equals: id)
                        .autocorrectionDisabled()
                        #if !os(macOS)
                        .textInputAutocapitalization(.never)
                        .keyboardType(.asciiCapable)
                        #endif
                        .onSubmit { commit() }
                } else {
                    GraphFormula(text: item.wrappedValue.text)
                        .frame(maxWidth: .infinity, minHeight: Look.target, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { item.wrappedValue.text = GraphText.typed(item.wrappedValue.text); writing = false; cursor = nil; editing = id; Task { focus = id } }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Modifica la formula")
                }
                Button { remove(id) } label: { Image(systemName: "xmark").font(Look.detail).imageScale(.small).foregroundStyle(.secondary).frame(width: Look.target, height: Look.target).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Elimina la formula")
            }
            if let constant {
                HStack(spacing: 8) {
                    Text(GraphText.number(item.wrappedValue.low, digits: 3)).font(.caption).foregroundStyle(.secondary)
                    Slider(value: Binding { min(max(constant.value, item.wrappedValue.low), item.wrappedValue.high) } set: { v in
                        let step = (item.wrappedValue.high - item.wrappedValue.low) / 200
                        let round = (v / step).rounded() * step
                        item.wrappedValue.text = "\(constant.name) = " + GraphText.number(round, digits: 4).replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "−", with: "-")
                    }, in: item.wrappedValue.low...item.wrappedValue.high)
                    .accessibilityLabel("Valore di \(constant.name)")
                    Text(GraphText.number(item.wrappedValue.high, digits: 3)).font(.caption).foregroundStyle(.secondary)
                }
                .tint(GraphPalette.color(item.wrappedValue.color))
                .padding(.leading, Look.target + 10)
                .onAppear { widen(item, constant.value) }
            }
            switch note {
            case .value(let v): Text(GraphText.value(v)).font(Look.body.monospacedDigit()).textSelection(.enabled).padding(.leading, Look.target + 10)
            case .error(let e) where !item.wrappedValue.text.isEmpty && editing != id: Label(e, systemImage: "exclamationmark.circle").font(Look.detail).foregroundStyle(.secondary).padding(.leading, Look.target + 10)
            default: EmptyView()
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .onChange(of: focus) { old, new in if old == id, new != id { commit() } }
    }

    private func widen(_ item: Binding<GraphItem>, _ value: Double) {
        if value.isFinite, value < item.wrappedValue.low || value > item.wrappedValue.high {
            item.wrappedValue.low = -abs(value) * 2; item.wrappedValue.high = abs(value) * 2
        }
    }

    private func commit() {
        if focus == nil || editing != focus { editing = focus }
        document.addSliders()
    }

    private func remove(_ id: UUID) {
        if editing == id { editing = nil; focus = nil }
        withAnimation(.snappy) { document.items.removeAll { $0.id == id } }
    }
}

// MARK: - Scrittura a mano

/// Si scrive, l'app legge e il grafico compare. Se un simbolo è letto male si tocca e si corregge: la volta dopo lo riconosce.
struct GraphInkPad: View {
    let initial: [[CGPoint]]
    @Binding var draft: String
    /// Il risultato di quello che si sta scrivendo.
    var note = GraphScene.Note.none
    let onAdd: (String) -> Void

    @State private var strokes: [[CGPoint]] = []
    @State private var reading: InkReading?
    @State private var fixed: [Set<Int>: String] = [:]
    @State private var loaded = false
    @State private var picking: InkReading.Symbol?
    /// Il riquadro per scegliere si apre accanto alla scrittura o sotto, dove si è toccato.
    @State private var onInk = false
    /// Un tocco sulla scrittura corregge il simbolo invece di scrivere.
    @State private var correcting = false

    private struct Key: Equatable { var strokes: [[CGPoint]]; var fixed: [Set<Int>: String] }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                InkSurface(strokes: $strokes)
                if correcting, let reading { marks(reading) }
                if strokes.isEmpty {
                    Text("Scrivi qui, per esempio  f(x) = x² − 3x").font(Look.body).foregroundStyle(.tertiary).padding(14).allowsHitTesting(false)
                }
            }
            .frame(height: 210)
            .overlay(alignment: .bottomTrailing) {
                HStack(spacing: 8) {
                    pad(correcting ? "Scrivi" : "Correggi toccando la scrittura", correcting ? "pencil.tip" : "hand.tap") { correcting.toggle() }
                    pad("Annulla l'ultimo tratto", "arrow.uturn.backward") { strokes.removeLast(); trimFixes() }
                    pad("Cancella tutto", "trash") { clear() }
                }
                .disabled(strokes.isEmpty)
                .padding(8)
            }
            if let reading, !reading.symbols.isEmpty { result(reading) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            // Una volta sola: i tratti della pagina entrano per intero nel riquadro.
            if width > 60, !loaded { loaded = true; if !initial.isEmpty { strokes = Self.fit(initial, width: width); correcting = true } }
        }
        .task(id: Key(strokes: strokes, fixed: fixed)) { await read() }
    }

    /// I simboli letti, sopra la scrittura: si tocca quello sbagliato. In arancione quelli di cui la lettura è meno sicura.
    private func marks(_ reading: InkReading) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(.rect)
            // Prima i segni grandi (radici, linee di frazione): quelli piccoli che ci stanno dentro restano toccabili.
            ForEach(reading.symbols.sorted { $0.box.width * $0.box.height > $1.box.width * $1.box.height }) { symbol in
                let small: CGFloat = 26, box = symbol.box.insetBy(dx: -max(3, (small - symbol.box.width) / 2), dy: -max(3, (small - symbol.box.height) / 2))
                let doubt = isDoubtful(symbol), color = doubt ? Color.orange : Look.accent
                Button { onInk = true; picking = symbol } label: {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.opacity(doubt ? 0.2 : 0.07))
                        .strokeBorder(color.opacity(doubt ? 0.8 : 0.25))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .frame(width: box.width, height: box.height)
                .popover(isPresented: chosen(symbol, onInk: true)) { picker(symbol) }
                .offset(x: box.minX, y: box.minY)
                .accessibilityLabel("Scritto: \(InkSymbolPicker.name(symbol.label))")
                .accessibilityHint(doubt ? "Lettura incerta, tocca per correggere" : "Tocca per correggere")
            }
        }
    }

    /// Un altro simbolo ci somiglia quasi altrettanto.
    private func isDoubtful(_ symbol: InkReading.Symbol) -> Bool {
        guard fixed[Set(symbol.strokes)] == nil, let mine = symbol.options.first(where: { $0.label == symbol.label })?.cost,
              let other = symbol.options.filter({ $0.label != symbol.label }).map(\.cost).min() else { return false }
        return other < mine + 0.006
    }

    private func chosen(_ symbol: InkReading.Symbol, onInk ink: Bool) -> Binding<Bool> {
        Binding { onInk == ink && picking?.id == symbol.id } set: { if !$0, picking?.id == symbol.id { picking = nil } }
    }

    private func picker(_ symbol: InkReading.Symbol) -> some View {
        InkSymbolPicker(symbol: symbol, split: symbol.strokes.count > 1 ? { split(symbol) } : nil, join: next(symbol).map { other in { join(symbol, other) } }) { label in correct(symbol, label) }
    }

    private func pad(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 20, height: 20) }
            .buttonStyle(.glass).buttonBorderShape(.circle).help(title).accessibilityLabel(title)
    }

    /// I tratti presi dalla pagina, portati nel riquadro.
    private static func fit(_ strokes: [[CGPoint]], width: CGFloat) -> [[CGPoint]] {
        let all = strokes.joined()
        guard let minX = all.map(\.x).min(), let maxX = all.map(\.x).max(), let minY = all.map(\.y).min(), let maxY = all.map(\.y).max() else { return [] }
        let k = min(1.6, (width - 36) / max(maxX - minX, 1), 150 / max(maxY - minY, 1))
        return strokes.map { $0.map { CGPoint(x: ($0.x - minX) * k + 16, y: ($0.y - minY) * k + 20) } }
    }

    private func read() async {
        guard !strokes.isEmpty else { reading = nil; draft = ""; return }
        // Si aspetta la fine del simbolo: leggere a ogni tratto sarebbe solo batteria sprecata.
        try? await Task.sleep(for: .milliseconds(reading == nil || !fixed.isEmpty ? 150 : 350))
        guard !Task.isCancelled else { return }
        let made = await Self.recognize(strokes, fixed, InkMemory.shared.templates)
        guard !Task.isCancelled else { return }
        reading = made
        draft = made.isValid ? made.latex : ""
        #if DEBUG
        // Prova: "-correggi <simbolo>" corregge l'ultimo simbolo, come se lo si scegliesse dal riquadro.
        let args = ProcessInfo.processInfo.arguments
        if fixed.isEmpty, let i = args.firstIndex(of: "-correggi"), i + 1 < args.count, let last = made.symbols.last { correct(last, args[i + 1]) }
        #endif
    }

    @concurrent private nonisolated static func recognize(_ strokes: [[CGPoint]], _ fixed: [Set<Int>: String], _ own: [InkSymbols.Template]) async -> InkReading {
        // Gli indici devono restare quelli dei tratti: nessuno viene scartato.
        InkReader(own: own).read(strokes.map { InkStroke($0) ?? InkStroke([.zero])! }, fixed: fixed)
    }

    private func result(_ reading: InkReading) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                GraphFormula(text: reading.latex, size: 19).frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                Button("Aggiungi", systemImage: "plus") { onAdd(reading.latex); clear() }
                    .buttonStyle(.glass)
                    .disabled(!reading.isValid)
            }
            switch note {
            case .value(let v): Text(GraphText.value(v)).font(.title3.monospacedDigit().weight(.medium)).textSelection(.enabled)
            case .error(let e): Label(e, systemImage: "exclamationmark.circle").font(Look.detail).foregroundStyle(.secondary)
            case .none: EmptyView()
            }
            if !reading.isValid {
                Text(correcting ? "Tocca nella scrittura il simbolo letto male. In arancione quelli incerti." : "Tocca il simbolo letto male per correggerlo, o continua a scrivere.").font(Look.detail).foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(reading.symbols) { symbol in
                        Button { onInk = false; picking = symbol } label: { GraphKey(text: InkSymbolPicker.name(symbol.label)) }
                            .buttonStyle(.plain)
                            .popover(isPresented: chosen(symbol, onInk: false)) { picker(symbol) }
                            .accessibilityHint("Correggi questo simbolo")
                    }
                }
            }
        }
        .padding(12)
    }

    private func clear() { strokes = []; fixed = [:]; reading = nil; draft = ""; picking = nil; correcting = false }

    private func trimFixes() { fixed = fixed.filter { $0.key.allSatisfy { $0 < strokes.count } } }

    /// Ogni tratto diventa un simbolo a sé.
    private func split(_ symbol: InkReading.Symbol) {
        picking = nil
        fixed = fixed.filter { $0.key.isDisjoint(with: symbol.strokes) }
        for i in symbol.strokes where strokes.indices.contains(i) { if let label = Self.likely([strokes[i]]) { fixed[[i]] = label } }
    }

    /// Il simbolo subito a destra, se insieme possono farne uno solo.
    private func next(_ symbol: InkReading.Symbol) -> InkReading.Symbol? {
        guard let reading, let at = reading.symbols.firstIndex(where: { $0.id == symbol.id }), at + 1 < reading.symbols.count else { return nil }
        let other = reading.symbols[at + 1], all = (symbol.strokes + other.strokes).sorted()
        guard all.count <= 4, let low = all.first, let high = all.last, high - low == all.count - 1 else { return nil }
        return other
    }

    private func join(_ symbol: InkReading.Symbol, _ other: InkReading.Symbol) {
        picking = nil
        let all = Set(symbol.strokes + other.strokes)
        guard let label = Self.likely(all.sorted().compactMap { strokes.indices.contains($0) ? strokes[$0] : nil }) else { return }
        fixed = fixed.filter { $0.key.isDisjoint(with: all) }
        fixed[all] = label
    }

    private static func likely(_ lines: [[CGPoint]]) -> String? {
        let boxes = lines.compactMap { InkStroke($0)?.box }
        if lines.count == 1, let b = boxes.first, b.width > 3 * b.height { return "-" }
        return InkSymbols.guess(lines, own: InkMemory.shared.templates, count: 1).first?.label
    }

    private func correct(_ symbol: InkReading.Symbol, _ label: String) {
        picking = nil
        fixed = fixed.filter { $0.key.isDisjoint(with: symbol.strokes) }
        InkMemory.shared.learn(symbol.strokes.compactMap { strokes.indices.contains($0) ? strokes[$0] : nil }, as: label)
        fixed[Set(symbol.strokes)] = label
    }
}

#if os(macOS)
/// Sul Mac si scrive con il mouse o il trackpad. Vista AppKit: riceve tutti i punti del movimento, anche nei tratti veloci.
private struct InkSurface: NSViewRepresentable {
    @Binding var strokes: [[CGPoint]]

    func makeNSView(context: Context) -> Surface { Surface() }

    func updateNSView(_ view: Surface, context: Context) {
        view.onStroke = { strokes.append($0) }
        if view.strokes != strokes { view.strokes = strokes; view.needsDisplay = true }
    }

    final class Surface: NSView {
        var strokes: [[CGPoint]] = []
        var onStroke: ([CGPoint]) -> Void = { _ in }
        private var current: [CGPoint] = []

        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityLabel() -> String? { "Area per scrivere a mano" }

        override func mouseDown(with event: NSEvent) {
            NSEvent.isMouseCoalescingEnabled = false
            // Tolto il fuoco al campo di testo: la formula che si stava scrivendo si conferma.
            window?.makeFirstResponder(nil)
            current = [convert(event.locationInWindow, from: nil)]
            needsDisplay = true
        }

        override func mouseDragged(with event: NSEvent) {
            let p = convert(event.locationInWindow, from: nil)
            guard let last = current.last, hypot(p.x - last.x, p.y - last.y) >= 1 else { return }
            current.append(p)
            needsDisplay = true
        }

        override func mouseUp(with event: NSEvent) {
            NSEvent.isMouseCoalescingEnabled = true
            if !current.isEmpty, strokes.count < 160 { strokes.append(current); onStroke(current) }
            current = []
            needsDisplay = true
        }

        #if DEBUG
        /// Prova: "-tratti-mouse <file>" scrive con eventi del mouse veri, che passano dalla finestra.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let args = CommandLine.arguments
            guard window != nil, let i = args.firstIndex(of: "-tratti-mouse"), i + 1 < args.count, let raw = try? Data(contentsOf: URL(filePath: args[i + 1])),
                  let lines = try? JSONDecoder().decode([[CGPoint]].self, from: raw) else { return }
            let all = lines.joined(), x0 = all.map(\.x).min() ?? 0, y0 = all.map(\.y).min() ?? 0
            let k = min(280 / ((all.map(\.x).max() ?? 1) - x0), 150 / ((all.map(\.y).max() ?? 1) - y0))
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                for line in lines {
                    guard let self, let window = self.window else { return }
                    func send(_ type: NSEvent.EventType, _ p: CGPoint) {
                        let at = self.convert(CGPoint(x: (p.x - x0) * k + 16, y: (p.y - y0) * k + 20), to: nil)
                        if let e = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { window.sendEvent(e) }
                    }
                    send(.leftMouseDown, line[0]); line.dropFirst().forEach { send(.leftMouseDragged, $0) }; send(.leftMouseUp, line[line.count - 1])
                    try? await Task.sleep(for: .milliseconds(60))
                }
            }
        }
        #endif

        override func draw(_ dirtyRect: NSRect) {
            NSColor.textBackgroundColor.setFill()
            bounds.fill()
            NSColor.labelColor.setStroke()
            for line in strokes + (current.isEmpty ? [] : [current]) {
                let path = NSBezierPath()
                path.lineWidth = 2.5
                path.lineCapStyle = .round
                path.lineJoinStyle = .round
                path.move(to: line[0])
                if line.count == 1 { path.line(to: CGPoint(x: line[0].x + 0.1, y: line[0].y)) }
                for p in line.dropFirst() { path.line(to: p) }
                path.stroke()
            }
        }
    }
}
#else
/// Sull'iPad si scrive con Apple Pencil (o con il dito).
private struct InkSurface: UIViewRepresentable {
    @Binding var strokes: [[CGPoint]]

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawingPolicy = .anyInput
        canvas.isScrollEnabled = false
        // Nero: PencilKit lo schiarisce da solo con il tema scuro.
        canvas.tool = PKInkingTool(.pen, color: .black, width: 4)
        canvas.backgroundColor = .systemBackground
        canvas.accessibilityLabel = "Area per scrivere a mano"
        canvas.delegate = context.coordinator
        return canvas
    }

    func updateUIView(_ canvas: PKCanvasView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard coordinator.known != strokes else { return }
        // Cambiati da fuori: annulla, cancella o tratti presi dalla pagina.
        coordinator.known = strokes
        coordinator.changing = true
        if strokes.count < canvas.drawing.strokes.count {
            canvas.drawing = PKDrawing(strokes: Array(canvas.drawing.strokes.prefix(strokes.count)))
        } else {
            canvas.drawing = PKDrawing(strokes: strokes.map { line in
                PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: line.enumerated().map {
                    PKStrokePoint(location: $1, timeOffset: Double($0) * 0.01, size: CGSize(width: 4, height: 4), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                }, creationDate: Date()))
            })
        }
        coordinator.changing = false
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: InkSurface
        var known: [[CGPoint]] = []
        var changing = false
        init(_ parent: InkSurface) { self.parent = parent }

        func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
            guard !changing else { return }
            let drawn = canvas.drawing.strokes
            // I tratti già letti non cambiano: si aggiungono solo quelli nuovi.
            known = Array(known.prefix(drawn.count)) + drawn.dropFirst(known.count).map { InkPath.points($0) }
            parent.strokes = known
        }
    }
}
#endif
