import SwiftUI

// Il menu delle funzioni sotto la formula: gruppi, tasti grandi, inserimento dove sta il cursore, esempi pronti.

/// Quello che un tasto scrive. "▮" è il posto del cursore; se c'è del testo selezionato finisce lì.
nonisolated struct GraphSnippet: Identifiable, Hashable, Sendable {
    let label: String
    let text: String
    let title: String
    var id: String { title }

    init(_ label: String, _ text: String, _ title: String) { self.label = label; self.text = text; self.title = title }

    /// Il testo con lo snippet al posto di `range`, e dove va il cursore (in caratteri UTF-16).
    func insert(in old: String, at range: Range<Int>) -> (text: String, cursor: Int) {
        let source = old as NSString
        let low = min(max(range.lowerBound, 0), source.length), high = min(max(range.upperBound, low), source.length)
        let chosen = source.substring(with: NSRange(location: low, length: high - low))
        let parts = text.components(separatedBy: "▮")
        let head = parts[0], tail = parts.count > 1 ? parts[1] : ""
        // Senza un posto per il testo selezionato, lo snippet va subito dopo.
        let piece = parts.count > 1 ? head + chosen + tail : chosen + head
        let new = source.replacingCharacters(in: NSRange(location: low, length: high - low), with: piece)
        let cursor = parts.count > 1 && chosen.isEmpty ? low + head.utf16.count : low + piece.utf16.count
        return (new, cursor)
    }
}

nonisolated enum GraphSnippetGroup: String, CaseIterable, Identifiable, Sendable {
    case base = "Base", functions = "Funzioni", analysis = "Analisi", signs = "Segni", examples = "Esempi"
    var id: String { rawValue }

    var snippets: [GraphSnippet] {
        switch self {
        case .base: [
            .init("x", "x", "x"), .init("y =", "y = ", "y uguale"), .init("f(x) =", "f(x) = ", "f di x uguale"),
            .init("x²", "^2", "Al quadrato"), .init("x³", "^3", "Al cubo"), .init("xⁿ", "^(▮)", "Potenza"), .init("a/b", "(▮)/()", "Frazione"),
            .init("√", "sqrt(▮)", "Radice quadrata"), .init("∛", "root(3, ▮)", "Radice cubica"), .init("|x|", "abs(▮)", "Valore assoluto"),
            .init("( )", "(▮)", "Parentesi"), .init("π", "pi", "Pi greco"), .init("e", "e", "Numero di Nepero"), .init("a", "a", "Parametro con il cursore"),
        ]
        case .functions: [
            .init("sin", "sin(▮)", "Seno"), .init("cos", "cos(▮)", "Coseno"), .init("tan", "tan(▮)", "Tangente"),
            .init("ln", "ln(▮)", "Logaritmo naturale"), .init("log", "log(▮)", "Logaritmo in base 10"), .init("eˣ", "e^(▮)", "Esponenziale"),
            .init("arcsin", "arcsin(▮)", "Arcoseno"), .init("arccos", "arccos(▮)", "Arcocoseno"), .init("arctan", "arctan(▮)", "Arcotangente"),
            .init("sinh", "sinh(▮)", "Seno iperbolico"), .init("cosh", "cosh(▮)", "Coseno iperbolico"), .init("tanh", "tanh(▮)", "Tangente iperbolica"),
            .init("sgn", "sign(▮)", "Segno"), .init("⌊x⌋", "floor(▮)", "Parte intera"),
        ]
        case .analysis: [
            .init("d/dx", "d/(d x) (▮)", "Derivata"), .init("∫", "integral_0^x ▮ dif x", "Integrale da 0 a x"), .init("∫ₐᵇ", "integral_0^1 ▮ dif x", "Integrale definito"),
            .init("lim", "lim_(x -> 0) ▮", "Limite"), .init("Σ", "sum_(n=1)^10 ▮", "Sommatoria"), .init("Σ∞", "sum_(n=1)^oo ▮", "Serie"), .init("Π", "product_(n=1)^5 ▮", "Produttoria"),
            .init("∞", "oo", "Infinito"), .init("{ }", "cases(▮ \"se\" x < 0, x^2 \"se\" x >= 0)", "Funzione a tratti"),
        ]
        case .signs: [
            .init("=", " = ", "Uguale"), .init("<", " < ", "Minore"), .init(">", " > ", "Maggiore"), .init("≤", " <= ", "Minore o uguale"), .init("≥", " >= ", "Maggiore o uguale"),
            .init("+", " + ", "Più"), .init("−", " - ", "Meno"), .init("·", " * ", "Per"), .init("!", "!", "Fattoriale"),
            .init("θ", "theta", "Theta"), .init("α", "alpha", "Alfa"), .init("β", "beta", "Beta"), .init("λ", "lambda", "Lambda"), .init("ω", "omega", "Omega"),
        ]
        case .examples: [
            .init("Retta", "y = 2x + 1", "Retta"), .init("Parabola", "y = x^2 - 4x + 3", "Parabola"), .init("Cubica", "y = x^3 - 3x", "Cubica"),
            .init("Iperbole", "y = 1/x", "Iperbole"), .init("Radice", "y = sqrt(x + 2)", "Funzione con radice"), .init("Seno", "y = 2sin(x)", "Sinusoide"),
            .init("Esponenziale", "y = e^x", "Crescita esponenziale"), .init("Logaritmo", "y = ln(x)", "Curva del logaritmo"), .init("Gaussiana", "y = e^(-x^2)", "Gaussiana"),
            .init("Circonferenza", "x^2 + y^2 = 9", "Circonferenza"), .init("Ellisse", "x^2/9 + y^2/4 = 1", "Ellisse"), .init("Valore assoluto", "y = abs(x - 1)", "Modulo"),
            .init("A tratti", "y = cases(-x \"se\" x < 0, x^2 \"se\" x >= 0)", "Funzione a due tratti"), .init("Fascio di rette", "y = m x + 1", "Fascio di rette"), .init("Cardioide", "r = 1 + cos(theta)", "Cardioide"),
            .init("Semipiano", "y < x + 1", "Semipiano"),
        ]
        }
    }
}

/// Un tasto: lo stesso per i simboli da inserire, quelli letti e quelli tra cui scegliere.
struct GraphKey: View {
    let text: String
    var isOn = false
    /// Riempie la cella della griglia.
    var wide = false

    var body: some View {
        Text(text).font(Look.body).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 6)
            .frame(minWidth: Look.target + 4, maxWidth: wide ? .infinity : nil, minHeight: Look.target)
            .background(isOn ? AnyShapeStyle(Look.selection) : AnyShapeStyle(.primary.opacity(0.07)), in: .rect(cornerRadius: Look.target * 0.3, style: .continuous))
            .contentShape(.rect)
    }
}

/// I gruppi del menu, uno scelto alla volta.
private struct GraphTabs<Item: Hashable>: View {
    let items: [Item]
    let title: (Item) -> String
    @Binding var chosen: Item

    var body: some View {
        // Tutti in vista, senza scorrere: un gruppo nascosto non lo trova nessuno.
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                Button { chosen = item } label: {
                    Text(title(item)).font(.system(size: 13, weight: item == chosen ? .semibold : .regular)).lineLimit(1).fixedSize()
                        .foregroundStyle(item == chosen ? .primary : .secondary)
                        .padding(.horizontal, 7).frame(minHeight: Look.target * 0.82)
                        .background(item == chosen ? AnyShapeStyle(.primary.opacity(0.1)) : AnyShapeStyle(.clear), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain).focusable(false)
                .accessibilityAddTraits(item == chosen ? .isSelected : [])
                if item != items.last { Spacer(minLength: 0) }
            }
        }
    }
}

/// Il menu delle funzioni, sotto le formule scritte con la tastiera.
struct GraphKeys: View {
    let insert: (GraphSnippet) -> Void
    /// Un esempio è una formula intera: si aggiunge come riga nuova.
    let example: (String) -> Void
    @AppStorage("gruppo-tasti-grafico") private var group: GraphSnippetGroup = .base

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GraphTabs(items: GraphSnippetGroup.allCases, title: \.rawValue, chosen: $group)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: group == .examples ? 112 : Look.target + 12), spacing: 6)], spacing: 6) {
                    ForEach(group.snippets) { snippet in
                        Button { if group == .examples { example(snippet.text) } else { insert(snippet) } } label: {
                            GraphKey(text: snippet.label, wide: true)
                        }
                        .buttonStyle(.plain).focusable(false)
                        .help(snippet.title).accessibilityLabel(snippet.title)
                        .accessibilityIdentifier("tasto-" + snippet.title)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: Look.target * 3 + 12)
        }
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: 20, style: .continuous))
        .padding(10)
    }
}

// MARK: - Correggere un simbolo letto a mano

/// Gruppi di simboli tra cui scegliere quando la lettura è sbagliata.
private enum InkSymbolGroup: String, CaseIterable {
    case digits = "Cifre", letters = "Lettere", signs = "Segni", greek = "Greco e analisi"

    var labels: [String] {
        switch self {
        case .digits: "0123456789".map(String.init)
        case .letters: "xytabcdefghiklmnopqrsuvwzF".map(String.init)
        case .signs: ["+", "-", "=", "/", "(", ")", "[", "]", "<", ">", "\\le", "\\ge", "\\sqrt"]
        case .greek: ["\\pi", "\\theta", "\\alpha", "\\beta", "\\lambda", "\\int", "\\sum", "\\to", "\\infty"]
        }
    }

    static func holding(_ label: String) -> InkSymbolGroup { allCases.first { $0.labels.contains(label) } ?? .digits }
}

struct InkSymbolPicker: View {
    let symbol: InkReading.Symbol
    let pick: (String) -> Void
    /// Solo se si può: due lettere lette come una, o una letta come due.
    var split: (() -> Void)?
    var join: (() -> Void)?
    @State private var group: InkSymbolGroup

    init(symbol: InkReading.Symbol, split: (() -> Void)? = nil, join: (() -> Void)? = nil, pick: @escaping (String) -> Void) {
        self.symbol = symbol
        self.split = split
        self.join = join
        self.pick = pick
        _group = State(initialValue: .holding(symbol.label))
    }

    static func name(_ label: String) -> String {
        let names = ["\\sum": "Σ", "\\int": "∫", "\\sqrt": "√", "\\pi": "π", "\\theta": "θ", "\\alpha": "α", "\\beta": "β", "\\lambda": "λ", "\\infty": "∞", "\\to": "→", "\\le": "≤", "\\ge": "≥", "\\cdot": "·", "-": "−", ".": "."]
        return names[label] ?? label.replacingOccurrences(of: "\\", with: "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Che simbolo è?").font(.headline)
            let likely = symbol.options.map(\.label).filter { $0 != symbol.label }.prefix(6)
            if !likely.isEmpty {
                HStack(spacing: 6) { ForEach(Array(likely), id: \.self) { key($0) } }
                Divider()
            }
            GraphTabs(items: InkSymbolGroup.allCases, title: \.rawValue, chosen: $group)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(Look.target + 8), spacing: 6), count: 7), alignment: .leading, spacing: 6) {
                ForEach(group.labels, id: \.self) { key($0) }
            }
            .frame(minHeight: Look.target * 2 + 6, alignment: .top)
            if split != nil || join != nil {
                Divider()
                HStack(spacing: 8) {
                    if let split { Button("Sono simboli separati", systemImage: "arrow.left.and.right", action: split) }
                    if let join { Button("Unisci al simbolo dopo", systemImage: "arrow.right.and.line.vertical.and.arrow.left", action: join) }
                }
                .buttonStyle(.glass).font(Look.detail)
            }
        }
        .padding(14)
        .frame(width: (Look.target + 14) * 7 + 22)
    }

    private func key(_ label: String) -> some View {
        Button { pick(label) } label: { GraphKey(text: Self.name(label), isOn: label == symbol.label) }
            .buttonStyle(.plain).accessibilityLabel(Self.name(label))
    }
}
