import PencilKit
import SwiftUI

// La barra della penna: penne, gomma, lazo, righello e colori in una riga sola. È la stessa nelle pagine, nella tela, nei disegni
// e nei PDF. Spessore, linea e trasparenza stanno nel pannello, che si apre dal campione del tratto o ritoccando lo strumento in mano.

/// Per le pagine, i disegni e i PDF; nella tela gli stessi strumenti stanno nella barra della tela.
struct PadPenBar: View {
    /// Torna alla scrittura del testo; nil dove a chiudere è già un altro pulsante.
    var done: (() -> Void)?
    /// Falso dove annulla e ripeti sono già in alto (i PDF).
    var hasUndo = true
    @State private var narrow = false

    var body: some View {
        WriteBarShell(showPanel: PadPen.shared.showsPanel, scrolls: false) { PadPenPanel() } tools: {
            HStack(spacing: 0) {
                if hasUndo {
                    WriteBarButton(title: "Annulla", symbol: "arrow.uturn.backward") { PadPen.shared.undo() }
                    WriteBarButton(title: "Ripristina", symbol: "arrow.uturn.forward") { PadPen.shared.redo() }
                    BoardBarRule()
                }
                PadPenTools()
            }
        } side: {
            if let done { PadPenToggle(isOn: true, title: "Smetti di scrivere a mano", onGlass: true, action: done) }
        }
        .environment(\.barIsNarrow, narrow)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Bool.self) { $0.size.width < WriteBarSize.hit * 12 } action: { narrow = $0 }
        .tint(.primary)
        .onDisappear { PadPen.shared.showsPanel = false }
    }
}

/// La penna che accende la scrittura a mano; accesa diventa la spunta gialla, nello stesso punto.
struct PadPenToggle: View {
    let isOn: Bool
    let title: String
    /// Cerchio di vetro a sé accanto alla barra (nelle pagine), oppure pulsante dentro la barra (nella tela).
    var onGlass = false
    let action: () -> Void
    @Environment(\.barIsVertical) private var vertical

    var body: some View {
        let filled = isOn || onGlass
        Menu {
            Button { PadPenSettings.shared.requestSheet?() } label: { Label("Personalizza strumenti penna…", systemImage: "paintpalette") }
        } label: {
            Image(systemName: isOn ? "checkmark" : "pencil.tip.crop.circle")
                .font(.system(size: WriteBarSize.icon, weight: .semibold))
                .foregroundStyle(filled ? AnyShapeStyle(Look.onAccent) : AnyShapeStyle(.primary))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: onGlass || vertical ? WriteBarSize.hit : 44, height: vertical ? 44 : WriteBarSize.hit)
                .background { if filled, !onGlass { Circle().fill(Look.accent).frame(width: 40, height: 40) } }
                .contentShape(.rect)
        } primaryAction: {
            action()
        }
        .accessibilityLabel(title)
        .modifier(PenGlass(on: onGlass))
    }

    private struct PenGlass: ViewModifier {
        let on: Bool
        func body(content: Content) -> some View {
            if on { content.glassEffect(.regular.tint(Look.accent).interactive(), in: .circle) } else { content }
        }
    }
}

/// Gli strumenti in fila. Se le penne sono tante scorrono solo loro: gomma, lazo, righello, colori e tratto restano in vista.
/// In una finestra molto stretta scorre tutta la fila.
struct PadPenTools: View {
    @Environment(\.barIsVertical) private var vertical
    @State private var room: CGFloat = .infinity

    static let inks: [(name: String, hex: String)] = [("Nero", "000000"), ("Blu", "1E6BF2"), ("Rosso", "E53935"), ("Verde", "2E9E4D"), ("Viola", "8E44D6")]
    static let markers: [(name: String, hex: String)] = [("Giallo", "FFCC00"), ("Verde", "7ED957"), ("Azzurro", "64D2FF"), ("Rosa", "FF7EB6"), ("Arancione", "FFA340")]

    var body: some View {
        let pen = PadPen.shared, pens = pen.pens, others = pen.others
        let line = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let all = CGFloat(pens.count) * 44
        let rest = CGFloat(others.count) * 44 + (others.isEmpty ? 11 : 22) + 32 * 5 + 38 + 44
        ScrollViewReader { reader in
            Group {
                if room >= rest + min(all, 88) {
                    line {
                        FittingScroll(vertical: vertical) { line { row(pens, from: 0) } }
                            .mask { edge(cut: room < rest + all) }
                        line { tail(others, from: pens.count) }.fixedSize()
                    }
                } else {
                    FittingScroll(vertical: vertical) { line { row(pens, from: 0); tail(others, from: pens.count) } }
                }
            }
            .onAppear { reader.scrollTo(pen.selected) }
            .onChange(of: pen.selected) { _, id in withAnimation(.snappy) { reader.scrollTo(id) } }
        }
        .frame(maxWidth: vertical ? nil : all + rest, maxHeight: vertical ? all + rest : nil, alignment: vertical ? .top : .leading)
        .onGeometryChange(for: CGFloat.self) { vertical ? $0.size.height : $0.size.width } action: { room = $0 }
    }

    private func row(_ tools: [PadPenTool], from first: Int) -> some View {
        ForEach(Array(tools.enumerated()), id: \.element.id) { index, tool in
            button(tool).modifier(BarPop(index: first + index)).id(tool.id)
        }
    }

    @ViewBuilder
    private func tail(_ others: [PadPenTool], from first: Int) -> some View {
        if !others.isEmpty { BoardBarRule() }
        row(others, from: first)
        BoardBarRule()
        let pen = PadPen.shared, current = pen.current.flatMap { $0.isInk ? $0 : nil }
        let style = current.map(pen.style), after = first + others.count
        let colors = current?.inkType == .marker ? Self.markers : Self.inks
        ForEach(Array(colors.enumerated()), id: \.offset) { index, color in
            swatch(color.name, color.hex, isOn: style?.color.uppercased() == color.hex).modifier(BarPop(index: after + index))
        }
        wheel(style).modifier(BarPop(index: after + 5))
        sample(current).modifier(BarPop(index: after + 6))
    }

    /// Dove le penne continuano, l'ultima sfuma.
    private func edge(cut: Bool) -> some View {
        LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.88), .init(color: cut ? .clear : .black, location: 1)],
                       startPoint: vertical ? .top : .leading, endPoint: vertical ? .bottom : .trailing)
    }

    private func button(_ tool: PadPenTool) -> some View {
        let pen = PadPen.shared, isOn = tool.kind == "ruler" ? pen.ruler : pen.selected == tool.id
        return Button {
            if tool.kind == "ruler" { pen.toggleRuler() }
            else if isOn { if tool.kind != "lasso" { withAnimation(.snappy) { pen.showsPanel.toggle() } } }
            else {
                pen.select(tool.id)
                if tool.kind == "lasso" { pen.closePanel() }
            }
        } label: {
            Image(systemName: tool.symbol)
                .font(.system(size: WriteBarSize.icon, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: vertical ? WriteBarSize.hit : 44, height: vertical ? 44 : WriteBarSize.hit)
                .background { if isOn { Capsule().fill(Look.selection).padding(vertical ? .horizontal : .vertical, 4) } }
                .overlay(alignment: .bottom) {
                    // La linea del suo colore: due penne uguali si distinguono da qui.
                    if tool.isInk {
                        Capsule().fill(Color(uiColor: PadPen.shown(UIColor(hex: pen.style(tool).color))))
                            .overlay { Capsule().strokeBorder(.primary.opacity(0.18), lineWidth: 0.5) }
                            .frame(width: 18, height: 4).padding(.bottom, vertical ? 4 : 7)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Section(tool.title) { Button { PadPenSettings.shared.requestSheet?() } label: { Label("Personalizza strumenti penna…", systemImage: "paintpalette") } }
        }
        .accessibilityLabel(tool.title)
        .accessibilityIdentifier("penna-" + tool.id)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func swatch(_ name: String, _ hex: String, isOn: Bool) -> some View {
        Button { PadPen.shared.setColor(hex) } label: {
            Circle().fill(Color(uiColor: PadPen.shown(UIColor(hex: hex))))
                .overlay { Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.5) }
                .frame(width: isOn ? 18 : 24, height: isOn ? 18 : 24)
                .overlay { if isOn { Circle().strokeBorder(.primary.opacity(0.8), lineWidth: 2).frame(width: 27, height: 27) } }
                .frame(width: vertical ? WriteBarSize.hit : 32, height: vertical ? 32 : WriteBarSize.hit)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityIdentifier("colore-" + name)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Tutti gli altri colori, dal selettore di Apple (griglia, spettro, preferiti, contagocce).
    private func wheel(_ style: PadPen.Style?) -> some View {
        ColorPicker("Altri colori", selection: Binding {
            Color(uiColor: UIColor(hex: style?.color ?? "000000").withAlphaComponent(style?.opacity ?? 1))
        } set: { color in
            let picked = UIColor(color)
            PadPen.shared.setColor(picked.hexString, opacity: Double(picked.cgColor.alpha))
        }, supportsOpacity: true)
        .labelsHidden()
        .frame(width: vertical ? WriteBarSize.hit : 38, height: vertical ? 38 : WriteBarSize.hit)
    }

    /// Com'è il tratto adesso; un tocco apre spessore, linea e trasparenza.
    private func sample(_ tool: PadPenTool?) -> some View {
        let pen = PadPen.shared
        return Button { withAnimation(.snappy) { pen.showsPanel.toggle() } } label: {
            PadLineSample(dash: tool.map(pen.dash) ?? .solid, width: tool.map { PadPenPanel.shown(pen.width($0), of: $0) } ?? 3)
                .frame(width: vertical ? WriteBarSize.hit : 44, height: vertical ? 44 : WriteBarSize.hit)
                .background { if pen.showsPanel { Capsule().fill(Look.selection).padding(vertical ? .horizontal : .vertical, 4) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(pen.current?.kind == "lasso").opacity(pen.current?.kind == "lasso" ? 0.35 : 1)
        .accessibilityLabel("Tratto")
        .accessibilityAddTraits(pen.showsPanel ? .isSelected : [])
    }
}

/// Spessore, linea e trasparenza dello strumento in mano; per la gomma, come cancella.
struct PadPenPanel: View {
    var body: some View {
        let pen = PadPen.shared
        VStack(alignment: .leading, spacing: 2) {
            if let name = pen.current?.title {
                Text(name).font(Look.row).padding(.horizontal, 12).padding(.top, 6).accessibilityAddTraits(.isHeader)
            }
            if let tool = pen.current, tool.isInk {
                let width = pen.width(tool), widths = pen.widths(tool), dash = pen.dash(tool)
                let nearest = widths.min { abs($0 - width) < abs($1 - width) }
                BarPanelRow(title: "Spessore") {
                    ForEach(Array(widths.enumerated()), id: \.offset) { index, w in
                        dot(CGFloat(5 + index * 4), isOn: w == nearest, label: "Spessore \(w.formatted(.number.precision(.fractionLength(0...1))))") { pen.setWidth(w) }
                    }
                }
                BarPanelRow(title: "Linea") {
                    ForEach(BoardDash.allCases) { option in
                        choice(isOn: option == dash, label: option.title) { pen.setDash(option) } content: { PadLineSample(dash: option, width: 3) }
                    }
                }
                BarPanelRow(title: "Opacità") {
                    Slider(value: Binding(get: { pen.style(tool).opacity }, set: { pen.setOpacity($0) }), in: 0.1...1)
                        .tint(Look.accent).frame(width: 190, height: WriteBarSize.hit - 4)
                        .accessibilityLabel("Opacità")
                    Text(pen.style(tool).opacity, format: .percent.precision(.fractionLength(0)))
                        .font(Look.detail).monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
                }
            } else if pen.current?.kind == "eraser" {
                BarPanelRow(title: "Cancella") {
                    WriteBarWord(title: "Tratto intero", isOn: !pen.erasesPoints) { pen.setErasesPoints(false) }
                    WriteBarWord(title: "Solo dove tocchi", isOn: pen.erasesPoints) { pen.setErasesPoints(true) }
                }
                if pen.erasesPoints {
                    let nearest = PadPen.eraserWidths.min { abs($0 - pen.eraserWidth) < abs($1 - pen.eraserWidth) }
                    BarPanelRow(title: "Misura") {
                        ForEach(Array(PadPen.eraserWidths.enumerated()), id: \.offset) { index, w in
                            dot(CGFloat(6 + index * 5), isOn: w == nearest, label: "Misura \(index + 1)") { pen.setEraserWidth(w) }
                        }
                    }
                }
            }
            WriteBarWord(title: "Personalizza strumenti…") { PadPenSettings.shared.requestSheet?() }
        }
    }

    /// Spessore da disegnare nei campioni: quello vero, ma un evidenziatore riempirebbe il pulsante.
    static func shown(_ width: Double, of tool: PadPenTool) -> CGFloat {
        guard let normal = tool.inkType?.defaultWidth, normal > 0 else { return 3 }
        return min(max(3 * (width / normal).squareRoot(), 1.2), 9)
    }

    private func dot(_ size: CGFloat, isOn: Bool, label: String, action: @escaping () -> Void) -> some View {
        choice(isOn: isOn, label: label, action: action) { Image(systemName: "circle.fill").font(.system(size: size)).foregroundStyle(.primary) }
    }

    private func choice<Content: View>(isOn: Bool, label: String, action: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        Button(action: action) {
            content()
                .frame(width: WriteBarSize.hit + 6, height: WriteBarSize.hit - 4)
                .background(isOn ? Look.selection : .clear, in: .capsule)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Un piccolo tratto a onda: continuo, tratteggiato o punteggiato.
struct PadLineSample: View {
    let dash: BoardDash
    let width: CGFloat

    var body: some View {
        let lengths: [CGFloat] = switch dash {
        case .solid: []
        case .dashed: [width + 3, width + 5]
        case .dotted: [0.01, width * 1.4 + 2.5]
        }
        Wave().stroke(.primary, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: lengths))
            .frame(width: 28, height: 13)
    }

    private nonisolated struct Wave: Shape {
        func path(in r: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: r.minX, y: r.maxY))
                p.addCurve(to: CGPoint(x: r.maxX, y: r.minY), control1: CGPoint(x: r.width * 0.42, y: r.minY - r.height * 0.9),
                           control2: CGPoint(x: r.width * 0.58, y: r.maxY + r.height * 0.9))
            }
        }
    }
}
