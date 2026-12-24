#if os(macOS)
import SwiftUI
import PDFKit

extension Page {
    /// Pagina creata da un PDF importato "a parte": contiene solo il PDF (e al massimo righe vuote).
    var standalonePDFBlock: Block? {
        guard !isDatabase, !isFolder, !isDatabaseRow else { return nil }
        let blocks = sortedBlocks
        let pdfs = blocks.filter { $0.kind == .pdf && $0.fileData != nil }
        guard pdfs.count == 1 else { return nil }
        let others = blocks.filter { $0.id != pdfs[0].id }
        guard others.allSatisfy({ $0.kind == .text && $0.text.isEmpty }) else { return nil }
        return pdfs[0]
    }
}

/// Un PDF aperto da solo, come in Anteprima: tutte le pagine una sotto l'altra, a tutta finestra.
struct StandalonePDFView: View {
    @Bindable var page: Page
    @Bindable var block: Block
    let workspace: Workspace
    @State private var pageIndex = 0
    @State private var pageCount = 0
    @State private var scaleCommand: PDFScaleCommand?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "doc.richtext.fill").foregroundStyle(.red)
                TextField("PDF", text: $page.title).textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .semibold)).frame(maxWidth: 320)
                if pageCount > 0 {
                    Text("Pagina \(pageIndex + 1) di \(pageCount)")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondaryText).monospacedDigit()
                }
                Spacer()
                ControlGroup {
                    Button { scaleCommand = .smaller } label: { Image(systemName: "minus.magnifyingglass") }
                        .help("Riduci")
                    Button { scaleCommand = .fit } label: { Image(systemName: "arrow.up.left.and.down.right.magnifyingglass") }
                        .help("Adatta alla finestra")
                    Button { scaleCommand = .larger } label: { Image(systemName: "plus.magnifyingglass") }
                        .help("Ingrandisci")
                }
                .fixedSize()
                Button {
                    // Aggiunge sotto al PDF una riga per gli appunti: da qui in poi è una pagina normale.
                    let note = Block(kind: .heading2, text: "Appunti", sortIndex: (page.blocks?.map(\.sortIndex).max() ?? 0) + 1)
                    workspace.context.insert(note)
                    note.page = page
                    page.touch()
                } label: { Label("Aggiungi appunti", systemImage: "square.and.pencil") }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                .help("Trasforma in una pagina con il PDF e i tuoi appunti")
                Button {
                    if let url = block.localFileURL() { SafeOpen.open(url) }
                } label: { Image(systemName: "arrow.up.forward.app") }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                .help("Apri in Anteprima")
            }
            .padding(.horizontal, 16).frame(height: 48)
            Divider()
            PDFKitView(data: block.fileData, ink: block.pdfInk, pageIndex: $pageIndex, pageCount: $pageCount, command: $scaleCommand)
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }
}

enum PDFScaleCommand { case larger, smaller, fit }

struct PDFKitView: NSViewRepresentable {
    let data: Data?
    /// Scritte fatte sull'iPad: qui si guardano.
    var ink: [Int: Data] = [:]
    @Binding var pageIndex: Int
    @Binding var pageCount: Int
    @Binding var command: PDFScaleCommand?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.backgroundColor = .underPageBackgroundColor
        if let data, let document = PDFInk.document(data, ink: ink) {
            context.coordinator.ink = ink
            view.document = document
            DispatchQueue.main.async { pageCount = document.pageCount }
        }
        context.coordinator.observer = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { _ in
            MainActor.assumeIsolated {
                if let current = view.currentPage, let index = view.document?.index(for: current) { pageIndex = index }
            }
        }
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        // Arrivate altre scritte con la sincronizzazione: si aggiornano senza riaprire il documento.
        if context.coordinator.ink != ink, let document = view.document {
            context.coordinator.ink = ink
            PDFInk.apply(ink, to: document)
            view.layoutDocumentView()
        }
        guard let command else { return }
        switch command {
        case .larger: view.zoomIn(nil)
        case .smaller: view.zoomOut(nil)
        case .fit: view.autoScales = true
        }
        DispatchQueue.main.async { self.command = nil }
    }

    static func dismantleNSView(_ view: PDFView, coordinator: Coordinator) {
        if let observer = coordinator.observer { NotificationCenter.default.removeObserver(observer) }
    }

    final class Coordinator {
        var observer: NSObjectProtocol?
        var ink: [Int: Data] = [:]
    }
}
#endif
