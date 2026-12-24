import CryptoKit
import Foundation
import PencilKit
import SwiftData
import SwiftUI
import Vision

// Cercare nella scrittura a mano: le parole scritte con la penna si riconoscono sul dispositivo (Vision) e restano in una
// piccola cache. Non si sincronizzano: ogni dispositivo le rilegge da sé, solo quando i tratti cambiano davvero.

/// Una riga scritta a mano, con gli altri modi in cui si potrebbe leggere e dove si trova nel disegno.
nonisolated struct InkLine: Codable, Sendable {
    var text: String
    var others: [String] = []
    var rect: CGRect

    func contains(_ query: String) -> Bool {
        ([text] + others).contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

/// Dai tratti alle parole.
nonisolated enum HandwritingReader {
    struct Piece: Sendable { var image: CGImage; var rect: CGRect }

    /// I tratti di Apple Pencil su fondo bianco, a pezzi se la pagina è lunga.
    static func pieces(_ data: Data) -> [Piece] {
        guard let drawing = try? PKDrawing(data: data), !drawing.strokes.isEmpty else { return [] }
        let bounds = drawing.bounds.insetBy(dx: -20, dy: -20)
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 1, bounds.height > 1 else { return [] }
        let scale = min(2, 3000 / bounds.width), step = max(1400, bounds.height / 40)
        var out: [Piece] = []
        var y = bounds.minY
        while y < bounds.maxY {
            // Un po' di sovrapposizione, così una riga a cavallo non va persa.
            let rect = CGRect(x: bounds.minX, y: y, width: bounds.width, height: min(step + 80, bounds.maxY - y))
            y += step
            guard drawing.strokes.contains(where: { $0.renderBounds.intersects(rect) }) else { continue }
            autoreleasepool {
                let width = Int(rect.width * scale), height = Int(rect.height * scale)
                guard width > 0, height > 0, let ink = picture(drawing, rect, scale),
                      let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
                let full = CGRect(x: 0, y: 0, width: width, height: height)
                context.setFillColor(CGColor(gray: 1, alpha: 1))
                context.fill(full)
                context.draw(ink, in: full)
                if let image = context.makeImage() { out.append(Piece(image: image, rect: rect)) }
            }
        }
        return out
    }

    /// Sempre come con l'aspetto chiaro: in scuro l'inchiostro nero diventerebbe bianco su bianco.
    private static func picture(_ drawing: PKDrawing, _ rect: CGRect, _ scale: CGFloat) -> CGImage? {
        #if os(macOS)
        var ink: NSImage?
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance { ink = drawing.image(from: rect, scale: scale) }
        return ink?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
        var ink: UIImage?
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { ink = drawing.image(from: rect, scale: scale) }
        return ink?.cgImage
        #endif
    }

    /// Le righe di testo di un'immagine; `rect` è la parte del disegno che l'immagine mostra.
    static func lines(_ image: CGImage, in rect: CGRect = .zero) -> [InkLine] {
        autoreleasepool {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["it-IT", "en-US"]
            request.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: image).perform([request])
            return (request.results ?? []).compactMap { found in
                let readings = found.topCandidates(4).map(\.string)
                guard let first = readings.first else { return nil }
                let box = found.boundingBox
                return InkLine(text: first, others: Array(readings.dropFirst()),
                               rect: CGRect(x: rect.minX + box.minX * rect.width, y: rect.minY + (1 - box.maxY) * rect.height,
                                            width: box.width * rect.width, height: box.height * rect.height))
            }
        }
    }

    @concurrent static func lines(of ink: Data) async -> [InkLine] {
        var out: [InkLine] = []
        for piece in pieces(ink) where !Task.isCancelled { out += lines(piece.image, in: piece.rect) }
        return out
    }

    @concurrent static func hash(_ data: Data) async -> String {
        SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

/// Le parole scritte a mano di tutte le pagine.
@Observable
final class InkText {
    /// Il segno di quello che è scritto a mano.
    static let symbol = "pencil.and.scribble"
    static let shared = InkText()

    private struct Entry: Codable {
        var page: UUID
        /// Ultima modifica già guardata e impronta dei tratti letti.
        var stamp: Double
        var hash: String
        var lines: [InkLine]
    }

    /// Per pagina (l'inchiostro sulla pagina) o per blocco (disegni, scritte sui PDF).
    private var entries: [UUID: Entry] = [:]
    private var byPage: [UUID: [UUID]] = [:]
    /// Quante cose restano da leggere (0 = finito): la ricerca lo dice, così un risultato che manca non sembra un errore.
    private(set) var remaining = 0
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var scanningAll = false
    @ObservationIgnored private var loaded = false

    /// Riga appena aperta dalla ricerca: la pagina la mostra e la accende per un momento.
    private(set) var target: (page: UUID, rect: CGRect)?

    private static let file: URL = {
        if let test = SyncConfig.testFolder { return test.appending(path: "Scrittura.json") }
        let base = URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "ArqPad")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return base.appending(path: "Scrittura.json")
    }()

    func line(in page: UUID, matching query: String) -> InkLine? {
        for id in byPage[page] ?? [] { if let hit = entries[id]?.lines.first(where: { $0.contains(query) }) { return hit } }
        return nil
    }

    /// Da chiamare aprendo un risultato: se la parola è nell'inchiostro della pagina, la si fa vedere.
    func reveal(_ query: String, in page: UUID) {
        guard let hit = entries[page]?.lines.first(where: { $0.contains(query) }) else { return }
        target = (page, hit.rect)
        Task {
            try? await Task.sleep(for: .seconds(4))
            if target?.page == page { withAnimation(.easeOut(duration: 0.6)) { target = nil } }
        }
    }

    /// Legge in sottofondo quello che è cambiato, una cosa alla volta. Con `page` solo quella pagina.
    func refresh(_ container: ModelContainer, page: UUID? = nil) {
        // Lasciando una pagina con la batteria in risparmio si rimanda alla prossima ricerca.
        if page != nil, work != nil || ProcessInfo.processInfo.isLowPowerModeEnabled { return }
        if page == nil, work != nil, scanningAll { return }
        scanningAll = page == nil
        work?.cancel()
        work = Task(priority: .utility) {
            await load()
            await scan(container, only: page)
            guard !Task.isCancelled else { return }
            remaining = 0
            work = nil
        }
    }

    private func load() async {
        guard !loaded else { return }
        let file = Self.file
        let saved = await Task.detached { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([UUID: Entry].self, from: $0) } }.value
        guard !loaded else { return }
        loaded = true
        entries = saved ?? [:]
        arrange()
    }

    private func arrange() { byPage = Dictionary(grouping: entries.keys) { entries[$0]!.page } }

    private struct Item { var id: UUID; var page: UUID; var stamp: Double; var kind: BlockKind? }

    private func scan(_ container: ModelContainer, only: UUID?) async {
        // Contesti usa e getta: i disegni grandi non restano in memoria.
        func context() -> ModelContext { let c = ModelContext(container); c.autosaveEnabled = false; return c }
        var items: [Item] = []
        do {
            let c = context()
            var pages = FetchDescriptor<Page>(predicate: #Predicate { $0.inkData != nil && !$0.isTrashed })
            pages.propertiesToFetch = [\.id, \.updatedAt]
            items += ((try? c.fetch(pages)) ?? []).map { Item(id: $0.id, page: $0.id, stamp: $0.updatedAt.timeIntervalSinceReferenceDate) }
            let drawing = BlockKind.drawing.rawValue, pdf = BlockKind.pdf.rawValue
            var blocks = FetchDescriptor<Block>(predicate: #Predicate { $0.kindRaw == drawing || ($0.kindRaw == pdf && $0.transcriptData != nil) })
            blocks.propertiesToFetch = [\.id, \.updatedAt, \.kindRaw]
            items += ((try? c.fetch(blocks)) ?? []).compactMap { block in
                guard let page = block.page, !page.isTrashed else { return nil }
                return Item(id: block.id, page: page.id, stamp: max(block.updatedAt, page.updatedAt).timeIntervalSinceReferenceDate, kind: block.kind)
            }
        }
        if let only {
            items.removeAll { $0.page != only }
        } else {
            let alive = Set(items.map(\.id))
            if entries.keys.contains(where: { !alive.contains($0) }) { entries = entries.filter { alive.contains($0.key) }; arrange() }
        }
        let todo = items.filter { entries[$0.id]?.stamp != $0.stamp }.sorted { $0.stamp > $1.stamp }
        remaining = todo.count
        guard !todo.isEmpty else { return }
        for item in todo {
            guard !Task.isCancelled else { break }
            let id = item.id
            let inks: [Data] = {
                let c = context()
                guard let kind = item.kind else { return [(try? c.fetch(FetchDescriptor<Page>(predicate: #Predicate { $0.id == id })))?.first?.inkData].compactMap { $0 } }
                guard let block = (try? c.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })))?.first else { return [] }
                return kind == .pdf ? block.pdfInk.sorted { $0.key < $1.key }.map(\.value) : [block.fileData].compactMap { $0 }
            }()
            let hash = await HandwritingReader.hash(inks.reduce(into: Data()) { $0 += $1 })
            var entry = entries[id] ?? Entry(page: item.page, stamp: 0, hash: "", lines: [])
            // La pagina è cambiata ma i tratti no: non si rilegge niente.
            if entry.hash != hash {
                var lines: [InkLine] = []
                for ink in inks { lines += await HandwritingReader.lines(of: ink) }
                guard !Task.isCancelled else { break }
                entry.lines = lines
                entry.hash = hash
            }
            entry.page = item.page
            entry.stamp = item.stamp
            entries[id] = entry
            if byPage[item.page]?.contains(id) != true { byPage[item.page, default: []].append(id) }
            remaining = max(0, remaining - 1)
        }
        let all = entries, file = Self.file
        Task.detached(priority: .utility) { try? JSONEncoder().encode(all).write(to: file, options: .atomic) }
    }
}

/// Perché una pagina compare tra i risultati.
enum SearchHit {
    case title, text, ink(String)

    static func find(_ query: String, in page: Page) -> SearchHit? {
        if page.displayTitle.localizedCaseInsensitiveContains(query) { return .title }
        if page.plainText.localizedCaseInsensitiveContains(query) { return .text }
        if let line = InkText.shared.line(in: page.id, matching: query) { return .ink(line.text) }
        return nil
    }
}

/// Avviso tra i risultati mentre la scrittura a mano viene ancora letta.
struct InkReadingNotice: View {
    var body: some View {
        Label("Lettura della scrittura a mano…", systemImage: InkText.symbol).font(Look.detail).foregroundStyle(.secondary)
    }
}

/// Accende la riga scritta a mano trovata con la ricerca; sta nelle stesse coordinate dell'inchiostro.
struct InkHitLayer: View {
    static let anchor = "riga-trovata"
    let page: Page
    let color: Color

    var body: some View {
        if let target = InkText.shared.target, target.page == page.id {
            // Lo spazio sopra è una vista a parte: con un margine la riga da centrare comprendeva anche quello.
            VStack(alignment: .leading, spacing: 0) {
                Color.clear.frame(width: 1, height: max(0, target.rect.minY - 5))
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(0.28)).strokeBorder(color, lineWidth: 1.5)
                    .frame(width: target.rect.width + 16, height: target.rect.height + 10)
                    .id(Self.anchor)
            }
                .padding(.leading, max(0, target.rect.minX - 8))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }
}

#if DEBUG
import CoreText
extension InkText {
    /// Prova: una riga scritta come con la penna (i contorni di un carattere sottile).
    static func demo(_ text: String, at origin: CGPoint) -> PKDrawing {
        let font = CTFontCreateWithName("BradleyHandITCTT-Bold" as CFString, 44, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font]))
        var strokes: [PKStroke] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            for i in 0..<CTRunGetGlyphCount(run) {
                var glyph = CGGlyph(), place = CGPoint.zero
                CTRunGetGlyphs(run, CFRange(location: i, length: 1), &glyph)
                CTRunGetPositions(run, CFRange(location: i, length: 1), &place)
                let face = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName as String] as! CTFont
                guard let path = CTFontCreatePathForGlyph(face, glyph, nil) else { continue }
                Path(path).applying(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: origin.x + place.x, ty: origin.y)).cgPath.flattened(threshold: 0.5)
                    .componentsSeparated().forEach { part in
                        var points: [PKStrokePoint] = []
                        part.applyWithBlock { e in
                            guard e.pointee.type != .closeSubpath else { return }
                            points.append(PKStrokePoint(location: e.pointee.points[0], timeOffset: 0, size: CGSize(width: 2.5, height: 2.5), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2))
                        }
                        if points.count > 1 { strokes.append(PKStroke(ink: PKInk(.monoline, color: .black), path: PKStrokePath(controlPoints: points, creationDate: .now))) }
                    }
            }
        }
        return PKDrawing(strokes: strokes)
    }
}
#endif
