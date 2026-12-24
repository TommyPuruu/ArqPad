import SwiftUI

// La barra della tela infinita, su Mac e iPad: la stessa capsula di vetro delle pagine, ma si trascina dalla maniglia
// e si aggancia al lato più vicino. A destra e a sinistra si mette in verticale. Il posto scelto resta ricordato.

enum BarEdge: String, CaseIterable, Identifiable {
    case bottom, top, leading, trailing
    var id: String { rawValue }

    var title: String {
        switch self {
        case .bottom: "In basso"
        case .top: "In alto"
        case .leading: "A sinistra"
        case .trailing: "A destra"
        }
    }

    var symbol: String {
        switch self {
        case .bottom: "dock.rectangle"
        case .top: "menubar.rectangle"
        case .leading: "sidebar.left"
        case .trailing: "sidebar.right"
        }
    }

    var isVertical: Bool { self == .leading || self == .trailing }

    var alignment: Alignment {
        switch self {
        case .bottom: .bottom
        case .top: .top
        case .leading: .leading
        case .trailing: .trailing
        }
    }

    /// Dove si mette la barra della tela. La chiave è nuova: chi teneva la vecchia barra in basso riparte dall'alto.
    static let key = "posto-barra-tela"
    static var saved: BarEdge { UserDefaults.standard.string(forKey: key).flatMap(BarEdge.init(rawValue:)) ?? .top }

    /// Spazio occupato dalla barra sul suo lato: "Mostra tutto" non ci mette sotto niente.
    static var covered: (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        let edge = saved
        let side = WriteBarSize.hit + WriteBarSize.bottom
        // In alto c'è sempre la riga, anche quando la barra sta su un altro lato.
        return (side, edge == .leading ? side : 0, edge == .bottom ? side : 0, edge == .trailing ? side : 0)
    }

    /// Il lato più vicino a un punto dello spazio della tela.
    static func nearest(to p: CGPoint, in size: CGSize) -> BarEdge {
        let distances: [(BarEdge, CGFloat)] = [(.bottom, size.height - p.y), (.top, p.y), (.leading, p.x), (.trailing, size.width - p.x)]
        return distances.min { $0.1 < $1.1 }?.0 ?? .bottom
    }
}

/// Che cosa mostra la barra: cambia solo il contenuto, mai la misura o il posto.
enum BoardBarMode: Hashable { case add, selection, pen, locked }

/// La riga unica della tela, in alto: `lead` (titolo, annulla e ripeti), la barra degli strumenti e `trail` (il menu "Altro").
/// Nella barra `tools` cambiano con quello che si fa e scorrono se non ci stanno; a destra, sempre nello stesso punto, `side` (la penna
/// dell'iPad) e il pulsante che la riduce a un cerchio con `symbol`. La barra si trascina dalla maniglia a uno dei quattro lati: il
/// resto della riga non si muove. Con `boardOnly` sparisce tutto e resta un solo pulsante.
struct BoardBar<Tools: View, Panel: View, Side: View, Lead: View, Trail: View>: View {
    let mode: BoardBarMode
    /// L'icona della barra ridotta: quella di ciò che si sta facendo.
    let symbol: String
    let boardOnly: Bool
    let setBoardOnly: (Bool) -> Void
    /// Il pannello dello stile o del tratto, aperto verso il centro della tela.
    var showsPanel = false
    @ViewBuilder let tools: Tools
    @ViewBuilder let panel: Panel
    @ViewBuilder let side: Side
    @ViewBuilder let lead: Lead
    @ViewBuilder let trail: Trail

    // Stato e non AppStorage, che cambia senza animazione: la barra saltava invece di chiudersi.
    @State private var edge = BarEdge.saved
    @State private var collapsed = UserDefaults.standard.bool(forKey: Self.collapsedKey)
    @State private var drag: CGSize = .zero
    @State private var target: BarEdge?
    @State private var leadWidth: CGFloat = 0
    @State private var trailWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var calm

    private static var collapsedKey: String { "barra-tela-ridotta" }
    private static var space: String { "tela-barra" }
    private let margin = WriteBarSize.bottom
    #if os(macOS)
    private static var length: CGFloat { 520 }
    private static var rowMargin: CGFloat { 14 }
    private static var rowTop: CGFloat { 12 }
    #else
    private static var length: CGFloat { 792 }
    private static var rowMargin: CGFloat { 10 }
    /// Sotto l'ora e la batteria, come la barra di sistema.
    private static var rowTop: CGFloat { 4 }
    #endif
    private static var gap: CGFloat { 6 }

    private var morph: Animation { calm ? .easeOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.84) }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if boardOnly {
                    Button { setBoardOnly(false) } label: { icon("eye") }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .help("Mostra tutti i comandi").accessibilityLabel("Mostra tutti i comandi")
                        .opacity(0.8)
                        .padding(margin)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .transition(calm ? .opacity : .opacity.combined(with: .scale(scale: 0.4, anchor: .bottomTrailing)))
                } else {
                    commands(in: geo.size).transition(calm ? .opacity : .opacity.combined(with: .offset(away)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .coordinateSpace(.named(Self.space))
        }
        .onChange(of: edge) { _, new in UserDefaults.standard.set(new.rawValue, forKey: BarEdge.key) }
        .onChange(of: collapsed) { _, new in UserDefaults.standard.set(new, forKey: Self.collapsedKey) }
    }

    /// La barra se ne va verso il suo lato.
    private var away: CGSize {
        switch edge {
        case .top: CGSize(width: 0, height: -40)
        case .bottom: CGSize(width: 0, height: 40)
        case .leading: CGSize(width: -40, height: 0)
        case .trailing: CGSize(width: 40, height: 0)
        }
    }

    private func commands(in size: CGSize) -> some View {
        ZStack {
            // Mentre si trascina, una traccia mostra il lato dove si aggancerà.
            if let target {
                Capsule().fill(Look.accent.opacity(0.6))
                    .frame(width: target.isVertical ? 5 : 160, height: target.isVertical ? 160 : 5)
                    .padding(4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: target.alignment)
                    .allowsHitTesting(false)
            }
            HStack(spacing: 0) {
                lead.fixedSize().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { leadWidth = $0 }
                Spacer(minLength: 0)
                trail.fixedSize().onGeometryChange(for: CGFloat.self) { $0.size.width } action: { trailWidth = $0 }
            }
            .frame(height: WriteBarSize.hit)
            .padding(.horizontal, Self.rowMargin).padding(.top, Self.rowTop)
            .frame(maxHeight: .infinity, alignment: .top)
            if mode != .locked {
                bar(in: size)
                    .offset(drag)
                    .padding(insets)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: edge.alignment)
                // In alto il pannello sta sotto la riga e può essere più largo della barra.
                if edge == .top, showsPanel, !collapsed {
                    openPanel
                        .padding(.horizontal, Self.rowMargin).padding(.top, Self.rowTop + WriteBarSize.hit + 10)
                        .environment(\.barIsNarrow, size.width < WriteBarSize.hit * 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
    }

    /// In alto la barra riempie lo spazio tra i due gruppi della riga; ai lati comincia sotto la riga.
    private var insets: EdgeInsets {
        switch edge {
        case .top: EdgeInsets(top: Self.rowTop, leading: beside(leadWidth), bottom: 0, trailing: beside(trailWidth))
        case .bottom: EdgeInsets(top: 0, leading: margin, bottom: margin, trailing: margin)
        case .leading, .trailing: EdgeInsets(top: Self.rowTop + WriteBarSize.hit + Self.gap, leading: margin, bottom: margin, trailing: margin)
        }
    }

    private func beside(_ width: CGFloat) -> CGFloat { Self.rowMargin + (width > 0 ? width + Self.gap : 0) }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: WriteBarSize.icon, weight: .medium)).foregroundStyle(.primary)
            .frame(width: WriteBarSize.hit, height: WriteBarSize.hit).contentShape(.circle)
    }

    private func bar(in size: CGSize) -> some View {
        let vertical = edge.isVertical
        let free = vertical ? size.height - insets.top - insets.bottom : size.width - insets.leading - insets.trailing
        let full = min(Self.length, max(free, 0))
        let long = collapsed ? WriteBarSize.hit : full
        let stack = vertical ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
        let open = showsPanel && !collapsed
        return stack {
            if open, edge == .bottom || edge == .trailing { openPanel }
            ZStack {
                if collapsed {
                    Button { withAnimation(morph) { collapsed = false } } label: { icon(symbol) }
                        .buttonStyle(.plain)
                        .highPriorityGesture(dragging(in: size))
                        .contextMenu { sidePicker }
                        .help("Apri la barra").accessibilityLabel("Apri la barra")
                        .transition(.opacity.combined(with: .scale(scale: 0.3)))
                } else {
                    strip(vertical: vertical, size: size)
                        .frame(width: vertical ? nil : full, height: vertical ? full : nil)
                        .transition(.opacity.combined(with: .scale(scale: calm ? 1 : 0.6)))
                }
            }
            // Il contenuto resta della sua misura e il vetro gli si chiude intorno: la capsula diventa un cerchio.
            .frame(width: vertical ? WriteBarSize.hit : long, height: vertical ? long : WriteBarSize.hit)
            .clipShape(.capsule)
            .background { Color.clear.glassEffect(.regular, in: .capsule) }
            if open, edge == .leading { openPanel }
        }
        .environment(\.barIsVertical, vertical)
        .environment(\.barIsNarrow, size.width - (vertical ? WriteBarSize.hit + 40 : 0) < WriteBarSize.hit * 12)
    }

    private func strip(vertical: Bool, size: CGSize) -> some View {
        let line = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        return line {
            grip(vertical: vertical, size: size)
            Group {
                Group {
                    // La penna ha la sua fila, che scorre da sola.
                    if mode == .pen { tools } else {
                        FittingScroll(vertical: vertical) {
                            line {
                                Group(subviews: tools) { items in
                                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in item.modifier(BarPop(index: index)) }
                                }
                            }
                        }
                    }
                }
                .id(mode)
                .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.1))))
                .frame(maxWidth: vertical ? nil : .infinity, maxHeight: vertical ? .infinity : nil, alignment: vertical ? .top : .leading)
                // Dove gli strumenti continuano, l'ultimo sfuma invece di restare tagliato.
                .mask {
                    line {
                        Rectangle()
                        LinearGradient(colors: [.black, .clear], startPoint: vertical ? .top : .leading, endPoint: vertical ? .bottom : .trailing)
                            .frame(width: vertical ? nil : 14, height: vertical ? 14 : nil)
                    }
                }
                // Disegnata come un pezzo solo: sopra il vetro, in una finestra stretta, il sistema ne perdeva dei pulsanti.
                .compositingGroup()
            }
            side
            BarSmallButton(title: "Riduci la barra", symbol: shrinkSymbol) { withAnimation(morph) { collapsed = true } }
        }
        .padding(vertical ? .bottom : .trailing, 4)
    }

    private var openPanel: some View {
        let anchor: UnitPoint = switch edge {
        case .top: .top
        case .bottom: .bottom
        case .leading: .leading
        case .trailing: .trailing
        }
        return WriteBarPanel { panel }.transition(.opacity.combined(with: .scale(scale: calm ? 1 : 0.94, anchor: anchor)))
    }

    /// La freccia punta verso il lato dove la barra è agganciata.
    private var shrinkSymbol: String {
        switch edge {
        case .bottom: "chevron.down"
        case .top: "chevron.up"
        case .leading: "chevron.left"
        case .trailing: "chevron.right"
        }
    }

    private var sidePicker: some View {
        Picker("Posizione della barra", selection: Binding(get: { edge }, set: { new in withAnimation(morph) { edge = new } })) {
            ForEach(BarEdge.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
        }
        .pickerStyle(.inline)
    }

    private func dragging(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { value in
                drag = value.translation
                target = BarEdge.nearest(to: value.location, in: size)
            }
            .onEnded { value in
                let new = BarEdge.nearest(to: value.location, in: size)
                withAnimation(morph) { edge = new; drag = .zero; target = nil }
            }
    }

    /// La maniglia: si trascina la barra; tenendola premuta (o con il tasto destro) si sceglie il lato da un menu.
    private func grip(vertical: Bool, size: CGSize) -> some View {
        Capsule().fill(.primary.opacity(0.5))
            .frame(width: vertical ? 20 : 4, height: vertical ? 4 : 20)
            .frame(width: vertical ? WriteBarSize.hit : WriteBarSize.hit * 0.44, height: vertical ? WriteBarSize.hit * 0.44 : WriteBarSize.hit)
            .contentShape(.rect)
            .contextMenu { sidePicker }
            .highPriorityGesture(dragging(in: size))
            .help("Trascina per spostare la barra")
            .accessibilityElement()
            .accessibilityLabel("Sposta la barra")
            .accessibilityValue(edge.title)
            .accessibilityIdentifier("maniglia-barra")
            .accessibilityActions {
                ForEach(BarEdge.allCases) { side in Button(side.title) { edge = side } }
            }
    }
}

/// I pulsanti della barra compaiono uno dopo l'altro, con un piccolo rimbalzo.
struct BarPop: ViewModifier {
    let index: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var calm

    func body(content: Content) -> some View {
        content
            .scaleEffect(shown || calm ? 1 : 0.7)
            .offset(y: shown || calm ? 0 : 9)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.34, dampingFraction: 0.68).delay(calm ? 0 : Double(min(index, 16)) * 0.016)) { shown = true } }
    }
}

extension EnvironmentValues {
    @Entry var barIsVertical = false
    /// Poco spazio ai lati: finestra stretta o due app affiancate.
    @Entry var barIsNarrow = false
}

/// La linea sottile tra i gruppi, orizzontale se la barra è in verticale.
struct BoardBarRule: View {
    @Environment(\.barIsVertical) private var vertical

    var body: some View {
        Capsule().fill(.primary.opacity(0.14))
            .frame(width: vertical ? WriteBarSize.hit * 0.44 : 1, height: vertical ? 1 : WriteBarSize.hit * 0.44)
            .padding(vertical ? .vertical : .horizontal, 5)
    }
}

/// Quello che si può aggiungere alla tela.
struct BoardInsertTools: View {
    let add: (BoardShape) -> Void
    let addImage: () -> Void

    var body: some View {
        button(.note)
        button(.text)
        menu("Forme", "square.on.circle", BoardShape.shapes)
        menu("Linee", BoardShape.arrow.symbol, BoardShape.lines)
        BoardBarRule()
        button(.graph)
        WriteBarButton(title: "Immagine", symbol: BoardShape.image.symbol, action: addImage)
    }

    private func button(_ shape: BoardShape) -> some View {
        WriteBarButton(title: shape.title, symbol: shape.symbol) { add(shape) }
    }

    private func menu(_ title: String, _ symbol: String, _ shapes: [BoardShape]) -> some View {
        Menu {
            ForEach(shapes) { shape in Button { add(shape) } label: { Label(shape.title, systemImage: shape.symbol) } }
        } label: { WriteBarIcon(symbol: symbol) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .help(title).accessibilityLabel(title)
    }
}

/// Un pulsante stretto della riga: annulla, ripeti, riduci.
struct BarSmallButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.barIsVertical) private var vertical

    #if os(macOS)
    static let step: CGFloat = 34
    #else
    static let step: CGFloat = 44
    #endif

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: WriteBarSize.icon - 1, weight: .medium)).foregroundStyle(.primary)
                .frame(width: vertical ? WriteBarSize.hit : Self.step, height: vertical ? Self.step : WriteBarSize.hit)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(title).accessibilityLabel(title)
    }
}

/// Zoom, "Solo tela" e sfondo, nel menu "Altro" della tela.
struct BoardViewItems: View {
    let zoom: CGFloat
    let fit: () -> Void
    let setZoom: (CGFloat) -> Void
    let hideAll: () -> Void
    /// nil se la tela è bloccata.
    let paper: Binding<PaperStyle>?

    var body: some View {
        Section {
            Button(action: hideAll) { Label("Solo tela", systemImage: "eye.slash") }
            Menu {
                Button(action: fit) { Label("Mostra tutto", systemImage: "arrow.up.left.and.down.right.magnifyingglass") }
                ForEach([0.25, 0.5, 1.0, 2.0], id: \.self) { z in Button("\(Int(z * 100))%") { setZoom(z) } }
            } label: { Label("Zoom: \(Int((zoom * 100).rounded()))%", systemImage: "plus.magnifyingglass") }
            if let paper {
                Menu {
                    Picker("Sfondo", selection: Binding(get: { paper.wrappedValue.kind }, set: { kind in
                        let spacing = paper.wrappedValue.spacing
                        paper.wrappedValue = PaperStyle(kind: kind, spacing: spacing > 0 ? spacing : kind?.defaultSpacing ?? 0)
                    })) {
                        Label("Niente", systemImage: "rectangle").tag(PaperStyle.Kind?.none)
                        ForEach(PaperStyle.Kind.allCases) { Label($0.title, systemImage: $0.symbol).tag(Optional($0)) }
                    }
                    .pickerStyle(.inline)
                    if let kind = paper.wrappedValue.kind {
                        Picker("Dimensione", selection: Binding(get: { paper.wrappedValue.spacing }, set: { paper.wrappedValue = PaperStyle(kind: kind, spacing: $0) })) {
                            ForEach(PaperStyle.sizes, id: \.self) { Text(PaperStyle.sizeTitle($0)).tag($0) }
                        }
                        .pickerStyle(.menu)
                    }
                } label: { Label("Sfondo", systemImage: (paper.wrappedValue.kind ?? .dots).symbol) }
            }
        }
    }
}
