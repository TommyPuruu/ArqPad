import PDFKit
import PencilKit
import SwiftUI

// Scritte con la penna sopra un PDF. Il file resta com'era: i tratti stanno a parte (Block.pdfInk) e si aggiungono
// come annotazioni solo per mostrarli sul Mac e per esportare il PDF.

/// I tratti di una pagina, disegnati al loro posto.
nonisolated final class PDFInkAnnotation: PDFAnnotation {
    private var picture: CGImage?
    private var area = CGRect.zero
    private var place = CGAffineTransform.identity

    convenience init?(_ drawing: PKDrawing, on page: PDFPage) {
        let place = PDFInk.transform(for: page)
        let area = drawing.bounds.insetBy(dx: -6, dy: -6)
        guard !drawing.strokes.isEmpty, area.width.isFinite, area.height.isFinite, area.width < 20_000, area.height < 20_000 else { return nil }
        self.init(bounds: area.applying(place), forType: .stamp, withProperties: nil)
        self.area = area
        self.place = place
        // La carta di un PDF è sempre bianca: i colori sono quelli dell'aspetto chiaro.
        let scale = min(3, 4000 / max(area.width, area.height, 1))
        #if os(macOS)
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            picture = drawing.image(from: area, scale: scale).cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        #else
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { picture = drawing.image(from: area, scale: scale).cgImage }
        #endif
    }

    override func draw(with box: PDFDisplayBox, in context: CGContext) { draw(in: context, place) }

    func draw(in context: CGContext, _ place: CGAffineTransform) {
        guard let picture else { return }
        context.saveGState()
        context.concatenate(place)
        // Nelle misure dei tratti la y scende: l'immagine va raddrizzata.
        context.translateBy(x: area.minX, y: area.maxY)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        context.draw(picture, in: CGRect(origin: .zero, size: area.size))
        context.restoreGState()
    }
}

nonisolated enum PDFInk {
    /// Dalle misure dei tratti (pagina come si vede, origine in alto a sinistra) a quelle del PDF.
    static func transform(for page: PDFPage) -> CGAffineTransform {
        let box = page.bounds(for: .cropBox)
        return switch ((page.rotation % 360) + 360) % 360 {
        case 90: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: box.minX, ty: box.minY)
        case 180: CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: box.maxX, ty: box.minY)
        case 270: CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: box.maxX, ty: box.maxY)
        default: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: box.minX, ty: box.maxY)
        }
    }

    /// Il documento con le scritte sopra.
    static func document(_ data: Data, ink: [Int: Data]) -> PDFDocument? {
        guard let document = PDFDocument(data: data) else { return nil }
        apply(ink, to: document)
        return document
    }

    /// Mette (o aggiorna) le scritte di un documento già aperto.
    static func apply(_ ink: [Int: Data], to document: PDFDocument) {
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            for old in page.annotations where old is PDFInkAnnotation { page.removeAnnotation(old) }
            guard let data = ink[index], let drawing = try? PKDrawing(data: data), let note = PDFInkAnnotation(drawing, on: page) else { continue }
            page.addAnnotation(note)
        }
    }

    /// Il PDF da condividere, con le scritte stampate sopra; senza scritte è il file originale.
    /// Si ridisegnano solo le pagine scritte (il testo resta testo); le altre restano quelle del file.
    static func merged(_ data: Data, ink: [Int: Data]) -> Data {
        guard !ink.isEmpty, let document = PDFDocument(data: data) else { return data }
        for (index, raw) in ink {
            guard let page = document.page(at: index), let drawing = try? PKDrawing(data: raw), let note = PDFInkAnnotation(drawing, on: page) else { continue }
            let size = page.bounds(for: .cropBox).size
            var box = CGRect(origin: .zero, size: page.rotation % 180 == 0 ? size : CGSize(width: size.height, height: size.width))
            let out = NSMutableData()
            guard let consumer = CGDataConsumer(data: out), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { continue }
            context.beginPDFPage(nil)
            context.saveGState()
            page.draw(with: .cropBox, to: context)
            context.restoreGState()
            // Pagina già raddrizzata: dai tratti al foglio basta capovolgere la y.
            note.draw(in: context, CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: box.height))
            context.endPDFPage()
            context.closePDF()
            guard let new = PDFDocument(data: out as Data)?.page(at: 0) else { continue }
            document.removePage(at: index)
            document.insert(new, at: index)
        }
        return document.dataRepresentation() ?? data
    }
}
