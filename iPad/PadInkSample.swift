import PencilKit
import SwiftUI

/// Un tratto vero dello strumento, con il suo colore: nell'elenco si riconosce da come scrive, non dall'icona.
struct PadInkSample: View {
    let tool: PadPenTool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    static let size = CGSize(width: 56, height: 32)
    private static var cache: [String: UIImage] = [:]

    private var key: String { "\(tool.kind)-\(tool.color ?? "")-\(colorScheme == .dark)" }

    var body: some View {
        ZStack {
            if tool.isInk {
                if let image { Image(uiImage: image) }
            } else {
                Image(systemName: tool.symbol).font(.title3).foregroundStyle(.secondary)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
        .task(id: key) { await load() }
    }

    private func load() async {
        guard let drawing = Self.drawing(tool) else { return }
        let key = key
        if let ready = Self.cache[key] { image = ready; return }
        // Fuori dal thread principale: l'elenco si apre subito e i tratti arrivano un attimo dopo.
        let data = drawing.dataRepresentation(), dark = colorScheme == .dark, scale = displayScale, size = Self.size
        let made = await DrawingRender.inLine { Self.render(data, size: size, dark: dark, scale: scale) }
        guard let made, !Task.isCancelled else { return }
        Self.cache[key] = made
        image = made
    }

    nonisolated private static func render(_ data: Data, size: CGSize, dark: Bool, scale: CGFloat) -> UIImage? {
        guard let drawing = try? PKDrawing(data: data) else { return nil }
        var image: UIImage?
        // L'inchiostro nero diventa bianco nel tema scuro, come sulla pagina.
        UITraitCollection(userInterfaceStyle: dark ? .dark : .light).performAsCurrent {
            image = drawing.image(from: CGRect(origin: .zero, size: size), scale: scale)
        }
        return image
    }

    /// Una piccola onda; gli evidenziatori fanno una riga dritta.
    private static func drawing(_ tool: PadPenTool) -> PKDrawing? {
        guard let type = tool.inkType else { return nil }
        let marker = type == .marker
        let width: CGFloat = switch tool.kind {
        case "marker", "markerFlat": 10
        case "watercolor": 5
        case "crayon": 6
        case "reed", "fountainPen": 5
        default: 3
        }
        // Stilografica e calamo cambiano spessore lungo il tratto.
        let varies = tool.kind == "reed" || tool.kind == "fountainPen"
        let steps = 24
        let points = (0...steps).map { i in
            let t = CGFloat(i) / CGFloat(steps)
            let y = size.height / 2 - (marker ? 0 : sin(t * 2 * .pi) * 7)
            let side = varies ? width * (0.45 + 0.55 * abs(cos(t * 2 * .pi))) : width
            return PKStrokePoint(location: CGPoint(x: 9 + t * (size.width - 18), y: y), timeOffset: Double(t) * 0.4,
                                 size: CGSize(width: side, height: side), opacity: 1, force: 1, azimuth: .pi / 4, altitude: .pi / 3)
        }
        let stroke = PKStroke(ink: PKInk(type, color: UIColor(hex: tool.color ?? "000000")),
                              path: PKStrokePath(controlPoints: points, creationDate: .distantPast))
        return PKDrawing(strokes: [tool.kind == "markerFlat" ? PadInkOrder.flattened(stroke) : stroke])
    }
}
