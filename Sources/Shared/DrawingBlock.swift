import PencilKit
import SwiftUI

// Blocco Disegno: i tratti di PencilKit salvati nel blocco. Nella pagina si mostra come immagine
// (disegnata fuori dal thread principale e tenuta in memoria), così lo scorrimento resta leggero.

enum DrawingRender {
    private nonisolated(unsafe) static let cache: NSCache<NSString, PlatformImage> = {
        let cache = NSCache<NSString, PlatformImage>()
        cache.countLimit = 40
        return cache
    }()

    /// Un disegno alla volta: molti insieme, sui thread di Swift, si aspettano a vicenda e PencilKit si blocca per sempre.
    private nonisolated static let queue = DispatchQueue(label: "arqpad.disegni", qos: .userInitiated)

    nonisolated static func inLine<T>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { (done: CheckedContinuation<Box<T>, Never>) in
            queue.async { done.resume(returning: Box(value: work())) }
        }.value
    }

    private nonisolated struct Box<T>: @unchecked Sendable { let value: T }

    nonisolated static func key(_ data: Data, dark: Bool) -> NSString {
        "\(data.count)-\(data.hashValue)-\(dark ? 1 : 0)" as NSString
    }

    static func cached(_ data: Data, dark: Bool) -> PlatformImage? { cache.object(forKey: key(data, dark: dark)) }

    /// Area del disegno: parte dall'angolo in alto a sinistra della tela, come l'ha lasciato chi disegna.
    nonisolated static func canvasRect(_ drawing: PKDrawing) -> CGRect {
        let bounds = drawing.bounds
        return CGRect(x: 0, y: 0, width: max(bounds.maxX + 16, 320), height: max(bounds.maxY + 16, 60))
    }

    nonisolated static func render(_ data: Data, dark: Bool, scale: CGFloat) -> PlatformImage? {
        guard let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
        let rect = canvasRect(drawing)
        var image: PlatformImage?
        // L'inchiostro nero diventa bianco nel tema scuro, come in Note.
        #if os(macOS)
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            image = drawing.image(from: rect, scale: scale)
        }
        #else
        UITraitCollection(userInterfaceStyle: dark ? .dark : .light).performAsCurrent {
            image = drawing.image(from: rect, scale: scale)
        }
        #endif
        if let image { cache.setObject(image, forKey: key(data, dark: dark)) }
        return image
    }
}

/// Anteprima del disegno nella pagina.
struct DrawingPreview: View {
    let data: Data?
    var placeholder = "Disegno vuoto"
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var image: PlatformImage?

    var body: some View {
        Group {
            if let image {
                #if os(macOS)
                Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: image.size.width, alignment: .leading)
                #else
                Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: image.size.width, alignment: .leading)
                #endif
            } else {
                // Un foglietto vuoto: si vede dove finisce il disegno e dove toccare.
                Label(placeholder, systemImage: "pencil.tip")
                    .font(Look.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .background(.primary.opacity(0.04), in: .rect(cornerRadius: 14))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(data?.count ?? 0)-\(colorScheme == .dark)") {
            guard let data, !data.isEmpty else { image = nil; return }
            let dark = colorScheme == .dark
            if let hit = DrawingRender.cached(data, dark: dark) { image = hit; return }
            let scale = displayScale
            image = await DrawingRender.inLine { DrawingRender.render(data, dark: dark, scale: scale) }
        }
    }
}

/// Inchiostro scritto sopra la pagina (Page.inkData), in coordinate della colonna di testo:
/// x = 0 è l'inizio del testo, y = 0 l'inizio della pagina. Solo da guardare.
struct PageInkOverlay: View {
    let data: Data
    /// Fin dove arriva l'inchiostro, perché la pagina sia lunga abbastanza da mostrarlo tutto.
    var onBottom: (CGFloat) -> Void = { _ in }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale
    @State private var rendered: (image: PlatformImage, rect: CGRect)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let rendered {
                #if os(macOS)
                Image(nsImage: rendered.image).resizable()
                    .frame(width: rendered.rect.width, height: rendered.rect.height)
                    .offset(x: rendered.rect.minX, y: rendered.rect.minY)
                #else
                Image(uiImage: rendered.image).resizable()
                    .frame(width: rendered.rect.width, height: rendered.rect.height)
                    .offset(x: rendered.rect.minX, y: rendered.rect.minY)
                #endif
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: "\(data.count)-\(data.hashValue)-\(colorScheme == .dark)") {
            let dark = colorScheme == .dark, scale = displayScale, data = data
            let result = await DrawingRender.inLine { () -> (PlatformImage, CGRect)? in
                guard let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return nil }
                let rect = drawing.bounds.insetBy(dx: -4, dy: -4)
                var image: PlatformImage?
                #if os(macOS)
                NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
                    image = drawing.image(from: rect, scale: scale)
                }
                #else
                UITraitCollection(userInterfaceStyle: dark ? .dark : .light).performAsCurrent {
                    image = drawing.image(from: rect, scale: scale)
                }
                #endif
                return image.map { ($0, rect) }
            }
            rendered = result.map { (image: $0.0, rect: $0.1) }
            onBottom(result?.1.maxY ?? 0)
        }
    }
}

/// Sfondo a quadretti, a puntini o a righe, come la carta di Note e GoodNotes. Scorre con la pagina ed è diviso
/// in fogli (proporzioni di un A4): la fine di ogni foglio è segnata appena, e il PDF va a capo lì.
/// Si salva in Page.paperRaw come "tipo" o "tipo:passo" ("grid", "dots:25", "lines:30"); "gridLarge" è il vecchio
/// "quadretti grandi" e resta valido.
nonisolated struct PaperStyle: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case grid, dots, lines
        var id: String { rawValue }

        var title: String {
            switch self {
            case .grid: "Quadretti"
            case .dots: "Puntini"
            case .lines: "Righe"
            }
        }

        var symbol: String {
            switch self {
            case .grid: "squareshape.split.3x3"
            case .dots: "circle.grid.3x3"
            case .lines: "line.3.horizontal"
            }
        }

        var defaultSpacing: CGFloat { self == .lines ? 30 : 20 }
    }

    /// nil = pagina bianca.
    var kind: Kind?
    /// Distanza tra le righe (o i quadretti) in punti; divide sempre l'altezza del foglio.
    var spacing: CGFloat

    static let none = PaperStyle(kind: nil, spacing: 0)

    /// Altezza di un foglio: 848 × 1200 pt è un A4; è un multiplo di ogni passo,
    /// così ogni foglio comincia su una riga.
    static let sheetHeight: CGFloat = 1200

    /// Passi possibili, dal più fitto al più largo (tutti dividono 1200).
    static let sizes: [CGFloat] = [15, 20, 25, 30, 40, 50]

    static func sizeTitle(_ size: CGFloat) -> String {
        switch size {
        case ..<16: "Molto piccola"
        case ..<21: "Piccola"
        case ..<26: "Media"
        case ..<31: "Grande"
        case ..<41: "Molto grande"
        default: "Enorme"
        }
    }

    init(kind: Kind?, spacing: CGFloat) {
        self.kind = kind
        self.spacing = kind == nil ? 0 : spacing
    }

    init(raw: String) {
        if raw == "gridLarge" { self.init(kind: .grid, spacing: 40); return }
        let parts = raw.split(separator: ":")
        guard let first = parts.first, let kind = Kind(rawValue: String(first)) else { self.init(kind: nil, spacing: 0); return }
        var spacing = kind.defaultSpacing
        if parts.count > 1, let value = Double(parts[1]), Self.sizes.contains(CGFloat(value)) { spacing = CGFloat(value) }
        self.init(kind: kind, spacing: spacing)
    }

    var raw: String {
        guard let kind else { return "" }
        return spacing == kind.defaultSpacing ? kind.rawValue : "\(kind.rawValue):\(Int(spacing))"
    }

    var isNone: Bool { kind == nil }

    /// Quanti fogli servono per un contenuto alto così (almeno uno). Il mezzo punto di tolleranza evita
    /// che un arrotondamento aggiunga un foglio intero, e con lui un nuovo giro di impaginazione.
    static func sheets(for height: CGFloat) -> Int { max(1, Int(((height - 0.5) / sheetHeight).rounded(.up))) }
}

struct PaperBackground: View {
    let style: PaperStyle
    /// Dove cade una linea (di solito l'inizio del primo blocco): le altre seguono ogni `spacing`.
    var phase: CGFloat = 0

    var body: some View {
        if !style.isNone {
            Canvas(rendersAsynchronously: true) { context, size in
                let step = style.spacing
                var path = Path()
                var y = phase.truncatingRemainder(dividingBy: step)
                if y <= 0 { y += step }
                while y < size.height {
                    path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y))
                    y += step
                }
                if style.kind == .dots {
                    // Puntini agli incroci, al posto delle righe.
                    var dots = Path()
                    var dy = phase.truncatingRemainder(dividingBy: step)
                    if dy <= 0 { dy += step }
                    while dy < size.height {
                        var x = step
                        while x < size.width {
                            dots.addEllipse(in: CGRect(x: x - 1.1, y: dy - 1.1, width: 2.2, height: 2.2))
                            x += step
                        }
                        dy += step
                    }
                    context.fill(dots, with: .color(.primary.opacity(0.22)))
                } else {
                    if style.kind == .grid {
                        var x = step
                        while x < size.width {
                            path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height))
                            x += step
                        }
                    }
                    context.stroke(path, with: .color(.primary.opacity(0.09)), lineWidth: 1)
                }

                // Fine del foglio: la griglia continua, ma la riga è un po' più marcata,
                // un'ombra leggerissima la accompagna e a destra c'è il numero del foglio dopo.
                var sheet = 1
                var top = PaperStyle.sheetHeight
                while top < size.height - 1 {
                    let shade = CGRect(x: 0, y: top - 18, width: size.width, height: 18)
                    context.fill(Path(shade), with: .linearGradient(
                        Gradient(colors: [.primary.opacity(0), .primary.opacity(0.05)]),
                        startPoint: CGPoint(x: 0, y: shade.minY), endPoint: CGPoint(x: 0, y: shade.maxY)))
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: top)); line.addLine(to: CGPoint(x: size.width, y: top))
                    context.stroke(line, with: .color(.primary.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                    sheet += 1
                    context.draw(Text("\(sheet)").font(.caption2.monospacedDigit()).foregroundStyle(.tertiary),
                                 at: CGPoint(x: size.width - 14, y: top + 10), anchor: .trailing)
                    top += PaperStyle.sheetHeight
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
