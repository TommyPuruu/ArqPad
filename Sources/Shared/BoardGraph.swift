import SwiftUI

// Il grafico come elemento della tela infinita: si sposta, si ridimensiona e si apre come nelle pagine.

/// Grafico della tela aperto nell'editor. Senza `item` è uno nuovo, con il centro in `at`.
struct BoardGraphEdit: Identifiable {
    let id = UUID()
    var item: UUID?
    var at: CGPoint = .zero
    var strokes: [[CGPoint]] = []
}

extension BoardItem {
    nonisolated var graphDocument: GraphDocument { graph ?? GraphDocument(text: text, data: nil) }
}

struct BoardGraph: View {
    /// Tutto calcolato: curve e formule già disegnate.
    struct Ready {
        struct Row: Identifiable { var id: UUID; var color: Int; var text: String; var picture: MathPicture?; var value: String? }
        var scene: GraphScene
        var rows: [Row]
    }

    let item: BoardItem
    let scale: CGFloat
    /// Per il PDF: già pronto, perché lì non si può aspettare.
    var ready: Ready?
    @State private var made: Ready?
    @Environment(\.colorScheme) private var colorScheme

    private struct Key: Equatable { var document: GraphDocument; var size: CGSize; var dark: Bool }

    private static let pad = 12.0, row = 26.0

    /// La legenda lascia al disegno almeno metà del riquadro.
    private static func rows(_ item: BoardItem) -> Int {
        min(item.graphDocument.items.filter { !$0.hidden && !$0.text.isEmpty }.count, max(0, Int((item.h * 0.45 - pad) / row)))
    }

    private static func plotSize(_ item: BoardItem) -> CGSize {
        let count = Double(rows(item))
        return CGSize(width: max(30, item.w - pad * 2), height: max(30, item.h - pad * 2 - (count > 0 ? count * row + 6 : 0)))
    }

    /// Misura del disegno, con una riga di legenda.
    static func target(_ item: BoardItem?) -> CGSize {
        let size = item.map { CGSize(width: $0.w, height: $0.h) } ?? BoardShape.graph.defaultSize
        return CGSize(width: max(30, size.width - pad * 2), height: max(30, size.height - pad * 2 - row - 6))
    }

    static func prepare(_ item: BoardItem, dark: Bool) async -> Ready {
        var document = item.graphDocument
        let size = plotSize(item)
        document.window = document.window(in: size)
        let scene = await GraphEngine.build(document, size: size)
        var rows: [Ready.Row] = []
        for (n, one) in document.items.enumerated() where !one.hidden && !one.text.isEmpty && rows.count < Self.rows(item) {
            var value: String?
            if scene.notes.indices.contains(n), case .value(let v) = scene.notes[n] { value = GraphText.value(v) }
            // Disegnata grande il doppio: resta nitida anche ingrandendo.
            rows.append(.init(id: one.id, color: one.color, text: one.text, picture: await MathPicture.render(GraphText.tex(one.text), display: true, size: 28, dark: dark), value: value))
        }
        return Ready(scene: scene, rows: rows)
    }

    var body: some View {
        let size = Self.plotSize(item), document = item.graphDocument, k = scale, shown = ready ?? made
        VStack(alignment: .leading, spacing: 6 * k) {
            GraphPlot(document: document, window: .constant(document.window(in: size)), ready: shown?.scene ?? GraphScene(), scale: k)
                .frame(width: size.width * k, height: size.height * k)
                .clipShape(.rect(cornerRadius: 8 * k))
            if let shown, !shown.rows.isEmpty {
                VStack(alignment: .leading, spacing: 0) { ForEach(shown.rows) { legend($0, k, size.width) } }
            }
        }
        .padding(Self.pad * k)
        .frame(width: item.w * k, height: item.h * k, alignment: .topLeading)
        .background(.background, in: .rect(cornerRadius: 14 * k, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14 * k, style: .continuous).strokeBorder(.primary.opacity(0.18), lineWidth: max(1, k)))
        .task(id: Key(document: document, size: size, dark: colorScheme == .dark)) {
            guard ready == nil else { return }
            let new = await Self.prepare(item, dark: colorScheme == .dark)
            if !Task.isCancelled { made = new }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Grafico, \(document.items.map(\.text).joined(separator: ", "))")
    }

    private func legend(_ row: Ready.Row, _ k: CGFloat, _ width: Double) -> some View {
        HStack(spacing: 7 * k) {
            Circle().fill(GraphPalette.color(row.color)).frame(width: 9 * k, height: 9 * k)
            if let picture = row.picture {
                // Mai più alta della riga né più larga del riquadro.
                let s = picture.size, fit = min(0.5, (Self.row - 4) / max(s.height, 1), (width - 90) / max(s.width, 1))
                picture.image.resizable().frame(width: s.width * fit * k, height: s.height * fit * k)
            } else {
                Text(row.text).font(.system(size: 13 * k, design: .monospaced)).lineLimit(1)
            }
            if let value = row.value { Text(value).font(.system(size: 14 * k).monospacedDigit()).foregroundStyle(.secondary).lineLimit(1) }
        }
        .frame(height: Self.row * k, alignment: .leading)
    }
}

/// L'editor aperto dalla tela.
struct BoardGraphScreen: View {
    let model: BoardModel
    let edit: BoardGraphEdit

    var body: some View {
        NavigationStack {
            GraphEditor(document: model.item(edit.item)?.graphDocument ?? GraphDocument(), strokes: edit.strokes, target: BoardGraph.target(model.item(edit.item))) { document in
                model.save(document, edit)
                model.graphEdit = nil
            } onClose: { model.graphEdit = nil }
            #if !os(macOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }
}

extension BoardModel {
    /// Cosa si può fare con una formula scritta sulla tela: il grafico va sotto la riga.
    func offer(near box: CGRect) -> GraphOfferActions {
        let place = CGPoint(x: box.midX, y: box.maxY + 24 + BoardShape.graph.defaultSize.height / 2)
        let closest = items.filter { $0.shape == .graph && !$0.locked }.min { hypot($0.center.x - box.midX, $0.center.y - box.midY) < hypot($1.center.x - box.midX, $1.center.y - box.midY) }
        return GraphOfferActions(add: { [weak self] in self?.addGraph($0, at: place) },
                                 extend: closest.map { item in { [weak self] in self?.extend(item.id, with: $0) } },
                                 edit: { [weak self] in self?.graphEdit = BoardGraphEdit(at: place, strokes: $0) })
    }

    func addGraph(_ text: String, at p: CGPoint) {
        Task {
            let document = await GraphDocument.made(text, size: BoardGraph.target(nil))
            save(document, BoardGraphEdit(at: p))
        }
    }

    private func extend(_ id: UUID, with text: String) {
        guard var document = item(id)?.graphDocument, document.items.count < 40 else { return }
        document.add(text)
        save(document, BoardGraphEdit(item: id))
    }
}
