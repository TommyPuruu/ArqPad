#if os(macOS)
import AppKit
import PDFKit
import SwiftUI

extension Block {
    /// Pagine scelte (da 1), vuoto = tutte.
    var pdfPages: [Int] {
        get { pdfPagesRaw.split(separator: ",").compactMap { Int($0) } }
        set { pdfPagesRaw = Array(Set(newValue)).sorted().map(String.init).joined(separator: ",") }
    }
}

/// PDF mostrato una pagina alla volta, intera, con scorrimento a scatto e indicatore delle pagine.
struct PDFPagedView: View {
    @Bindable var block: Block
    let editor: EditorController
    @State private var document: PDFDocument?
    @State private var position: Int?
    @State private var showPicker = false
    @State private var hovering = false

    /// Indici (da 0) delle pagine da mostrare.
    private var shown: [Int] {
        guard let document else { return [] }
        let all = Array(0..<document.pageCount)
        let picked = block.pdfPages.map { $0 - 1 }.filter { all.contains($0) }
        return picked.isEmpty ? all : picked
    }

    private var aspect: CGFloat {
        guard let document, let first = shown.first, let page = document.page(at: first) else { return 1 / 1.414 }
        let r = page.bounds(for: .cropBox)
        let rotated = page.rotation % 180 != 0
        let w = rotated ? r.height : r.width, h = rotated ? r.width : r.height
        return h > 0 ? w / h : 1 / 1.414
    }

    private var currentIndex: Int { position ?? shown.first ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if document != nil {
                pages
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.divider.opacity(0.6), lineWidth: 0.5))
        .task(id: "\(block.fileData?.count ?? 0)-\(block.transcriptData?.hashValue ?? 0)") { await load() }
        .onChange(of: block.pdfPagesRaw) { _, _ in position = shown.first }
    }

    // Barra in alto: nome, numero di pagine, scelta delle pagine, apertura in Anteprima
    private var toolbar: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.richtext").foregroundStyle(.red.opacity(0.8))
            Text(block.fileName ?? "Documento PDF")
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
            if let document {
                Text(block.pdfPages.isEmpty ? "\(document.pageCount) pagine" : "\(shown.count) di \(document.pageCount) pagine")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
            }
            Spacer()
            if shown.count > 1, let pos = shown.firstIndex(of: currentIndex) {
                HStack(spacing: 2) {
                    Button { go(pos - 1) } label: { Image(systemName: "chevron.left").frame(width: 20, height: 20).contentShape(Rectangle()) }
                        .disabled(pos == 0).help("Pagina precedente")
                    Text("\(pos + 1) di \(shown.count)")
                        .font(.system(size: 12).monospacedDigit())
                        .frame(minWidth: 44)
                    Button { go(pos + 1) } label: { Image(systemName: "chevron.right").frame(width: 20, height: 20).contentShape(Rectangle()) }
                        .disabled(pos == shown.count - 1).help("Pagina successiva")
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.secondaryText)
                .font(.system(size: 11, weight: .semibold))
            }
            Button { showPicker = true } label: {
                Label("Pagine", systemImage: "square.grid.2x2").font(.system(size: 12))
            }
            .buttonStyle(.plain).foregroundStyle(Theme.secondaryText)
            .disabled(document == nil)
            .popover(isPresented: $showPicker, arrowEdge: .bottom) {
                if let document { PDFPagePicker(document: document, block: block) }
            }
            Menu {
                Button("Apri in Anteprima") { openInPreview() }
                if canDetach {
                    Button("Sposta in un file PDF a parte") { detach() }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                    .frame(width: 22, height: 20).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 34)
    }

    // Pagine affiancate: lo scorrimento si ferma sempre su una pagina intera.
    private var pages: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(shown, id: \.self) { index in
                    PDFPageImage(document: document!, index: index)
                        .id(ObjectIdentifier(document!))
                        .padding(14)
                        .containerRelativeFrame(.horizontal)
                        .id(index)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $position)
        .scrollIndicators(.never)
        .aspectRatio(aspect, contentMode: .fit)
        .overlay(alignment: .bottom) { pageIndicator }
        .overlay { arrows }
        .onHover { hovering = $0 }
    }

    @ViewBuilder
    private var pageIndicator: some View {
        if shown.count > 1, let pos = shown.firstIndex(of: currentIndex) {
            Text("Pagina \(pos + 1) di \(shown.count)")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(.black.opacity(0.55)))
                .padding(.bottom, 22)
        }
    }

    @ViewBuilder
    private var arrows: some View {
        if shown.count > 1, let pos = shown.firstIndex(of: currentIndex) {
            HStack {
                arrow("chevron.left", enabled: pos > 0) { go(pos - 1) }
                Spacer()
                arrow("chevron.right", enabled: pos < shown.count - 1) { go(pos + 1) }
            }
            .padding(.horizontal, 6)
            .opacity(hovering ? 1 : 0.011)
        }
    }

    private func arrow(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 18, height: 18)
        }
        .buttonStyle(.glass).buttonBorderShape(.circle).tint(nil).controlSize(.large)
        .opacity(enabled ? 1 : 0)
        .disabled(!enabled)
        .help(icon == "chevron.left" ? "Pagina precedente" : "Pagina successiva")
    }

    private func go(_ pos: Int) {
        guard shown.indices.contains(pos) else { return }
        withAnimation(.easeOut(duration: 0.25)) { position = shown[pos] }
    }

    // Caricamento e azioni

    private func load() async {
        if let data = block.fileData {
            document = PDFInk.document(data, ink: block.pdfInk)
        } else if let url = block.url, let data = await SafeNet.data(from: url) {
            document = PDFDocument(data: data)
        }
        if position == nil || !shown.contains(position!) { position = shown.first }
    }

    private func openInPreview() {
        guard let data = block.fileData.map({ PDFInk.merged($0, ink: block.pdfInk) }) ?? document?.dataRepresentation() else { return }
        let name = (block.fileName ?? "Documento.pdf").hasSuffix(".pdf") ? (block.fileName ?? "Documento.pdf") : (block.fileName ?? "Documento") + ".pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
        try? data.write(to: url)
        NSWorkspace.shared.open(url)
    }

    /// Un PDF allegato in una pagina con altro contenuto può diventare un file a sé.
    private var canDetach: Bool {
        guard let page = block.page else { return false }
        return page.sortedBlocks.contains { $0.id != block.id && !($0.kind == .text && $0.text.isEmpty) }
    }

    private func detach() {
        guard let page = block.page else { return }
        let ws = editor.workspace
        let title = (block.fileName ?? "Documento").replacingOccurrences(of: ".pdf", with: "", options: [.caseInsensitive, .anchored, .backwards])
        let file = ws.createPage(in: page, title: title, open: false, addLink: false)
        file.icon = "sf:doc.richtext:red"
        for b in file.blocks ?? [] { ws.context.delete(b) }
        // Il blocco PDF passa nel nuovo file; al suo posto resta un collegamento.
        let link = Block(kind: .linkToPage, sortIndex: block.sortIndex)
        link.linkedPageID = file.id
        ws.context.insert(link)
        link.page = page
        block.page = file
        block.sortIndex = 0
        page.touch()
        ws.save()
    }
}

/// Immagine nitida di una pagina, disegnata quando serve.
struct PDFPageImage: View {
    let document: PDFDocument
    let index: Int
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                Rectangle().fill(.white.opacity(0.9))
            }
        }
        .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
        .onAppear { render() }
    }

    private func render() {
        guard image == nil, let page = document.page(at: index) else { return }
        let r = page.bounds(for: .cropBox)
        let scale = 1600 / max(r.width, r.height, 1)
        image = page.thumbnail(of: CGSize(width: r.width * scale, height: r.height * scale), for: .cropBox)
    }
}

/// Griglia di miniature per scegliere quali pagine mostrare.
struct PDFPagePicker: View {
    let document: PDFDocument
    @Bindable var block: Block

    private var selected: Set<Int> { Set(block.pdfPages) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Pagine da mostrare").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("Tutte") { block.pdfPages = [] }
                    .disabled(selected.isEmpty)
            }
            Text(selected.isEmpty ? "Sono mostrate tutte le pagine. Seleziona quelle da tenere." : "\(selected.count) selezionate · le altre restano nel file ma non si vedono.")
                .font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 10)], spacing: 12) {
                    ForEach(0..<document.pageCount, id: \.self) { i in
                        let number = i + 1
                        let on = selected.contains(number)
                        Button { toggle(number) } label: {
                            VStack(spacing: 4) {
                                PDFThumb(document: document, index: i)
                                    .frame(width: 84, height: 108)
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(on ? Theme.accent : Theme.divider, lineWidth: on ? 2.5 : 1))
                                    .overlay(alignment: .topTrailing) {
                                        Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 15))
                                            .foregroundStyle(on ? Theme.accent : Theme.tertiaryText)
                                            .background(Circle().fill(Theme.background))
                                            .padding(4)
                                    }
                                Text("\(number)").font(.system(size: 11).monospacedDigit()).foregroundStyle(Theme.secondaryText)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
            }
            .frame(maxHeight: 360)
        }
        .padding(14)
        .frame(width: 420)
    }

    private func toggle(_ number: Int) {
        var pages = Set(block.pdfPages)
        if pages.contains(number) { pages.remove(number) } else { pages.insert(number) }
        // Tutte selezionate equivale a "tutte".
        block.pdfPages = pages.count == document.pageCount ? [] : Array(pages)
    }
}

struct PDFThumb: View {
    let document: PDFDocument
    let index: Int
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.white)
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit) }
        }
        .onAppear {
            if image == nil { image = document.page(at: index)?.thumbnail(of: CGSize(width: 200, height: 260), for: .cropBox) }
        }
    }
}
#endif
