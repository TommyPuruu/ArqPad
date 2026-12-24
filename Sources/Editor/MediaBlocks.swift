#if os(macOS)
import AppKit
import AVKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

// MARK: - Dati dei file

extension Block {
    /// Copia del file su disco (per i lettori video/audio e per aprirlo con altre app).
    func localFileURL() -> URL? {
        guard let data = fileData else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("QuadernoMedia", isDirectory: true)
            .appendingPathComponent(id.uuidString, isDirectory: true)
        let name = (fileName?.isEmpty == false ? fileName! : "file").replacingOccurrences(of: "/", with: "-")
        let url = folder.appendingPathComponent(name)
        // Un PDF con le scritte della penna si riscrive ogni volta: possono essere cambiate.
        let ink = pdfInk
        if kind == .pdf || !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? PDFInk.merged(data, ink: ink).write(to: url)
        }
        return url
    }

    func loadFile(from url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        fileData = data
        // Le scritte erano sulle pagine del PDF di prima.
        if kind == .pdf { pdfInk = [:] }
        fileName = url.lastPathComponent
        if kind == .recording, text.isEmpty { text = url.deletingPathExtension().lastPathComponent }
        urlString = nil
        mediaWidth = 0
    }

    var fileSizeText: String {
        guard let fileData else { return "" }
        return ByteCountFormatter.string(fromByteCount: Int64(fileData.count), countStyle: .file)
    }
}

// MARK: - Vista del blocco

struct MediaBlockView: View {
    @Bindable var block: Block
    let editor: EditorController
    let metrics: BlockMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !block.hasMedia {
                MediaPlaceholder(block: block, editor: editor)
            } else {
                content
            }
            if block.hasCaption && block.hasMedia {
                EditableText(
                    text: block.text,
                    style: captionStyle,
                    placeholder: "Scrivi una didascalia…",
                    alwaysShowPlaceholder: true,
                    focusRequest: editor.request(for: .block(block.id)),
                    runs: block.runs,
                    onChange: { text, runs, _ in
                        block.text = text
                        block.runs = runs
                        editor.page.touch()
                    },
                    onCommand: { command in
                        switch command {
                        case .returnKey:
                            let next = editor.insertBlock(after: block)
                            editor.focus(next, caret: .start)
                            return true
                        case .escape:
                            editor.selectBlock(block)
                            return true
                        case .up(let first): return first ? editor.focusPrevious(from: block) : false
                        case .down(let last): return last ? editor.focusNext(from: block) : false
                        default: return false
                        }
                    },
                    onFocusHandled: { editor.focusHandled($0) }
                )
                .padding(.horizontal, 2)
            }
        }
        .padding(.vertical, 4)
    }

    private var captionStyle: TextStyle {
        var style = metrics.style(for: .text, checked: false)
        style.font = NSFont.systemFont(ofSize: style.font.pointSize * 0.875)
        style.color = Palette.secondaryText
        return style
    }

    @ViewBuilder
    private var content: some View {
        switch block.kind {
        case .image:
            ResizableMedia(block: block) {
                MediaImageView(block: block)
            }
        case .video:
            if let data = block.localFileURL() ?? block.url.flatMap({ MediaKindInfo.isDirectFile($0, kind: .video) ? $0 : nil }) {
                ResizableMedia(block: block) {
                    LazyPlayer(url: data, isVideo: true)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            } else if let url = block.url {
                ResizableMedia(block: block) {
                    WebEmbedView(url: MediaKindInfo.embedURL(for: url))
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
        case .audio:
            if let url = block.localFileURL() ?? block.url.flatMap({ MediaKindInfo.isDirectFile($0, kind: .audio) ? $0 : nil }) {
                LazyPlayer(url: url, isVideo: false)
                    .frame(height: 54)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else if let url = block.url {
                WebEmbedView(url: MediaKindInfo.embedURL(for: url))
                    .frame(height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        case .pdf:
            PDFPagedView(block: block, editor: editor)
        case .file:
            FileCard(block: block)
        case .bookmark:
            BookmarkCard(block: block)
        default:
            if let url = block.url, let place = MapPlace(url: url) {
                ResizableMedia(block: block) {
                    MapEmbedView(place: place)
                        .frame(height: 360)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            } else if let url = block.url {
                ResizableMedia(block: block) {
                    WebEmbedView(url: MediaKindInfo.embedURL(for: url))
                        .frame(height: 420)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.divider))
                }
            }
        }
    }
}

// MARK: - Segnaposto "Aggiungi…"

struct MediaPlaceholder: View {
    @Bindable var block: Block
    let editor: EditorController

    var body: some View {
        Button {
            editor.mediaInputBlockID = block.id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isMap ? "map" : block.kind.symbol)
                    .font(.system(size: 17))
                Text(isMap ? "Cerca un luogo da mostrare sulla mappa" : MediaKindInfo.emptyLabel(block.kind))
                    .font(.system(size: 14))
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.secondaryText)
            .padding(.horizontal, 12)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: Binding(
            get: { editor.mediaInputBlockID == block.id },
            set: { if !$0, editor.mediaInputBlockID == block.id { editor.mediaInputBlockID = nil } }
        ), arrowEdge: .bottom) {
            if isMap {
                MapSearchPanel { link in
                    block.setLink(link)
                    editor.mediaInputBlockID = nil
                    editor.page.touch()
                }
            } else {
            MediaInputPanel(kind: block.kind) { url in
                block.loadFile(from: url)
                editor.mediaInputBlockID = nil
                editor.page.touch()
            } onLink: { link in
                block.setLink(link)
                editor.mediaInputBlockID = nil
                editor.page.touch()
                if block.kind == .bookmark { BookmarkFetcher.fetch(for: block) }
            }
            }
        }
    }

    private var isMap: Bool { block.kind == .embed && block.language == "map" }
}

struct MediaInputPanel: View {
    let kind: BlockKind
    let onFile: (URL) -> Void
    let onLink: (String) -> Void

    @State private var tab = 0
    @State private var link = ""
    @FocusState private var linkFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if MediaKindInfo.allowsUpload(kind) {
                Picker("", selection: $tab) {
                    Text("Carica").tag(0)
                    Text("Incorpora link").tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if MediaKindInfo.allowsUpload(kind) && tab == 0 {
                Button {
                    chooseFile()
                } label: {
                    Text("Scegli un file")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                Text(kind == .image ? "Puoi anche incollare un'immagine o trascinarla nella pagina." : "Il file viene salvato dentro ArqPad.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
            } else {
                TextField("Incolla il link…", text: $link)
                    .textFieldStyle(.roundedBorder)
                    .focused($linkFocused)
                    .onSubmit { if !link.isEmpty { onLink(link) } }
                Button {
                    onLink(link)
                } label: {
                    Text(MediaKindInfo.linkButton(kind)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
                Text(kind == .embed ? "Funziona con YouTube, Google Maps, Figma, Spotify e molti altri." : "Funziona con qualsiasi link.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(14)
        .frame(width: 420)
        .onAppear {
            if !MediaKindInfo.allowsUpload(kind) { tab = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if tab == 1 { linkFocused = true } }
        }
        .onChange(of: tab) { _, value in
            if value == 1 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { linkFocused = true } }
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = MediaKindInfo.contentTypes(kind)
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { onFile(url) }
    }
}

// MARK: - Immagine ridimensionabile

struct ResizableMedia<Content: View>: View {
    @Bindable var block: Block
    @ViewBuilder let content: Content

    @State private var available: CGFloat = 600
    @State private var dragStart: CGFloat?
    @State private var liveWidth: CGFloat?
    @State private var hovering = false

    private var width: CGFloat {
        if let liveWidth { return liveWidth }
        return block.mediaWidth > 0 ? available * block.mediaWidth : available
    }

    var body: some View {
        HStack {
            Spacer(minLength: 0)
            content
                .frame(width: max(80, min(width, available)))
                .allowsHitTesting(dragStart == nil)
                .overlay(alignment: .leading) { handle(sign: -1) }
                .overlay(alignment: .trailing) { handle(sign: 1) }
                .onHover { hovering = $0 }
            Spacer(minLength: 0)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = max(100, $0) }
    }

    private func handle(sign: CGFloat) -> some View {
        Capsule()
            .fill(.regularMaterial)
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .frame(width: 6, height: 44)
            .padding(.horizontal, 6)
            .contentShape(Rectangle().inset(by: -6))
            .opacity(hovering || dragStart != nil ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: hovering)
            .pointerStyle(.frameResize(position: sign < 0 ? .leading : .trailing))
            .gesture(
                // Coordinate globali: la maniglia si sposta con il bordo, quindi misurare
                // nel suo spazio farebbe tremare la larghezza.
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = dragStart ?? width
                        dragStart = start
                        // Centrata: ogni lato si allarga della stessa quantità.
                        let proposed = max(80, min(available, start + sign * value.translation.width * 2))
                        var t = Transaction()
                        t.disablesAnimations = true
                        withTransaction(t) { liveWidth = proposed.rounded() }
                    }
                    .onEnded { _ in
                        if let liveWidth { block.mediaWidth = Double(liveWidth / available) }
                        withAnimation(.snappy(duration: 0.2)) {
                            liveWidth = nil
                            dragStart = nil
                        }
                    }
            )
    }
}

struct MediaImageView: View {
    let block: Block
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Theme.chip)
                    .frame(height: 200)
                    .overlay(ProgressView().controlSize(.small))
            }
        }
        .task(id: "\(block.id)-\(block.fileData?.count ?? 0)-\(block.urlString ?? "")") {
            let key = "\(block.id)-\(block.fileData?.count ?? 0)-\(block.urlString ?? "")" as NSString
            if let hit = ImageCache.shared.object(forKey: key) { image = hit; return }
            var data = block.fileData
            if data == nil, let url = block.url { data = await SafeNet.data(from: url) }
            guard let data else { return }
            let decoded = await Task.detached(priority: .userInitiated) { ImageCache.downsample(data, maxPixels: 2400) }.value
            if let decoded {
                ImageCache.shared.setObject(decoded, forKey: key, cost: Int(decoded.size.width * decoded.size.height * 4))
                image = decoded
            }
        }
    }
}

/// Cache delle immagini ridotte: si svuota da sola quando il Mac ha poca memoria.
enum ImageCache {
    nonisolated(unsafe) static let shared: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.totalCostLimit = 120 * 1024 * 1024
        return cache
    }()

    /// Decodifica direttamente alla dimensione massima utile (più leggero che aprire l'originale intero).
    nonisolated static func downsample(_ data: Data, maxPixels: Int) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return NSImage(data: data)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return NSImage(data: data) }
        // Punti = pixel / 2: sugli schermi Retina resta nitida.
        return NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2))
    }
}

// MARK: - Lettori

/// Finché non premi Play c'è solo un'anteprima: nessun lettore, nessun download, nessun buffer in memoria.
struct LazyPlayer: View {
    let url: URL
    let isVideo: Bool
    @State private var active = false

    var body: some View {
        if active {
            PlayerView(url: url, autoplay: true)
        } else {
            if isVideo {
                // Copertina nera con il pulsante Riproduci in vetro di sistema al centro.
                ZStack {
                    Rectangle().fill(Color.black)
                        .contentShape(Rectangle())
                        .onTapGesture { active = true }
                    Button { active = true } label: {
                        Image(systemName: "play.fill")
                    }
                    .buttonStyle(.glass).buttonBorderShape(.circle).tint(nil).controlSize(.extraLarge)
                    .help("Riproduci")
                }
            } else {
                Button { active = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill").font(.system(size: 14))
                        Text(url.deletingPathExtension().lastPathComponent).font(.system(size: 13)).lineLimit(1)
                        Spacer()
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.chip)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Riproduci")
            }
        }
    }
}

struct PlayerView: NSViewRepresentable {
    let url: URL
    var autoplay = false

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        let player = AVPlayer(url: url)
        // Buffer corto: meno memoria e meno rete durante la riproduzione.
        player.currentItem?.preferredForwardBufferDuration = 10
        view.player = player
        if autoplay { player.play() }
        return view
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player?.replaceCurrentItem(with: nil)
        view.player = nil
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if (view.player?.currentItem?.asset as? AVURLAsset)?.url != url {
            view.player = AVPlayer(url: url)
        }
    }
}

struct WebEmbedView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.load(URLRequest(url: url))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        if view.url == nil || (view.url != url && context.coordinator.loaded != url) {
            context.coordinator.loaded = url
            view.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var loaded: URL?
    }
}

struct PDFBlockView: NSViewRepresentable {
    let block: Block

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.backgroundColor = .clear
        load(into: view)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {}

    private func load(into view: PDFView) {
        if let data = block.fileData {
            view.document = PDFInk.document(data, ink: block.pdfInk)
        } else if let url = block.url {
            Task {
                if let data = await SafeNet.data(from: url) {
                    view.document = PDFDocument(data: data)
                }
            }
        }
    }
}

// MARK: - File e segnalibri

struct FileCard: View {
    let block: Block
    @State private var hovering = false

    private var fileIcon: NSImage {
        let ext = (block.fileName ?? block.url?.lastPathComponent ?? "").split(separator: ".").last.map(String.init) ?? ""
        if let type = UTType(filenameExtension: ext) { return NSWorkspace.shared.icon(for: type) }
        return NSWorkspace.shared.icon(for: .data)
    }

    var body: some View {
        Button {
            if let url = block.localFileURL() ?? block.url { SafeOpen.open(url) }
        } label: {
            // Allegato come in Note: icona del file del Finder, nome e dimensione in una scheda.
            HStack(spacing: 10) {
                Image(nsImage: fileIcon).resizable().frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(block.fileName ?? block.url?.lastPathComponent ?? "File")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(block.fileData != nil ? block.fileSizeText : (block.url?.host ?? ""))
                        .foregroundStyle(Theme.secondaryText)
                        .font(.system(size: 11))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 52)
            .frame(maxWidth: 420)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Theme.chip : Color(nsColor: .quaternarySystemFill)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct BookmarkCard: View {
    let block: Block
    @State private var hovering = false

    var body: some View {
        Button {
            if let url = block.url { SafeOpen.open(url) }
        } label: {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(block.bookmark?.title ?? block.urlString ?? "")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    if let summary = block.bookmark?.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(2)
                    }
                    HStack(spacing: 6) {
                        if let data = block.fileData, let icon = NSImage(data: data) {
                            Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                        }
                        Text(block.urlString ?? "")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 70)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hovering ? Theme.chip : Color(nsColor: .quaternarySystemFill)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .task(id: block.urlString) {
            if block.bookmark == nil { BookmarkFetcher.fetch(for: block) }
        }
    }
}

#endif
