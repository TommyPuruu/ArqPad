import AVFoundation
import AVKit
import PDFKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension Block {
    /// File del blocco su disco (temporaneo), per i lettori di sistema che vogliono un indirizzo.
    func padFileURL() -> URL? {
        guard let data = fileData else { return nil }
        let folder = FileManager.default.temporaryDirectory.appending(path: "QuadernoMedia/\(id.uuidString)", directoryHint: .isDirectory)
        let name = (fileName?.isEmpty == false ? fileName! : "file").replacingOccurrences(of: "/", with: "-")
        let url = folder.appending(path: name)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? data.write(to: url, options: [.completeFileProtection])
        }
        return url
    }
}

// MARK: - PDF

/// PDF nella pagina: anteprima della prima pagina, a schermo intero con un tocco.
/// Il documento si apre solo quando serve, così la pagina resta leggera.
struct PadPDFBlock: View {
    let block: Block
    @State private var thumbnail: UIImage?
    @State private var pageCount = 0
    @State private var showViewer = false

    var body: some View {
        Button { showViewer = true } label: {
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if let thumbnail {
                        Image(uiImage: thumbnail).resizable().scaledToFit()
                    } else {
                        Image(systemName: "doc.richtext").font(.largeTitle).foregroundStyle(.red)
                    }
                }
                .frame(width: 90, height: 120)
                .background(.background.secondary, in: .rect(cornerRadius: 6))
                .clipShape(.rect(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 4) {
                    Text(block.fileName ?? "PDF").font(.headline).lineLimit(2)
                    if pageCount > 0 {
                        Text(pageCount == 1 ? "1 pagina" : "\(pageCount) pagine").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Label("Apri", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline).foregroundStyle(.tint).padding(.top, 6)
                }
                Spacer()
            }
            .padding(12)
            .background(.background.secondary, in: .rect(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
        .task(id: block.id) { await loadThumbnail() }
        .fullScreenCover(isPresented: $showViewer) {
            PadPDFViewer(block: block)
        }
    }

    private func loadThumbnail() async {
        guard let data = block.fileData else { return }
        let result = await Task.detached(priority: .utility) { () -> (UIImage?, Int) in
            guard let document = PDFDocument(data: data), let first = document.page(at: 0) else { return (nil, 0) }
            return (first.thumbnail(of: CGSize(width: 180, height: 240), for: .mediaBox), document.pageCount)
        }.value
        thumbnail = result.0
        pageCount = result.1
    }
}

struct PadPDFViewer: View {
    let block: Block
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PadPDFKitView(data: block.fileData)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(block.fileName ?? "PDF")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Fine") { dismiss() }
                    }
                    if let url = block.padFileURL() {
                        ToolbarItem(placement: .primaryAction) {
                            ShareLink(item: url)
                        }
                    }
                }
        }
    }
}

struct PadPDFKitView: UIViewRepresentable {
    let data: Data?

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.usePageViewController(false)
        if let data { view.document = PDFDocument(data: data) }
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}

// MARK: - Video

/// Video: il lettore si crea solo al tocco su "Riproduci", non per ogni video della pagina.
struct PadVideoBlock: View {
    let block: Block
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            if let player {
                VideoPlayer(player: player)
            } else {
                Rectangle().fill(.black)
                Button {
                    if let url = block.padFileURL() ?? block.url {
                        let player = AVPlayer(url: url)
                        self.player = player
                        player.play()
                    }
                } label: {
                    Image(systemName: "play.fill").font(.title).frame(width: 64, height: 64)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(block.fileData == nil && block.url == nil)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 10))
        .padding(.vertical, 4)
        .onDisappear { player?.pause() }
    }
}

// MARK: - Audio e registrazioni

/// Audio e registrazioni: riproduzione con avanzamento e, per le registrazioni, la trascrizione.
struct PadAudioBlock: View {
    let block: Block
    @State private var player: AVAudioPlayer?
    @State private var isPlaying = false
    @State private var progress: Double = 0
    @State private var showTranscript = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Button(action: toggle) {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.title3).frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .disabled(block.fileData == nil)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.headline).lineLimit(1)
                    ProgressView(value: progress)
                }
            }
            if block.kind == .recording, !block.transcriptText.isEmpty {
                DisclosureGroup("Trascrizione", isExpanded: $showTranscript) {
                    Text(block.transcriptText)
                        .font(.callout).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                }
                .font(.subheadline)
            }
        }
        .padding(14)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
        .padding(.vertical, 4)
        // L'avanzamento si aggiorna solo mentre suona: nessun lavoro in pausa.
        .task(id: isPlaying) {
            while isPlaying, !Task.isCancelled {
                if let player {
                    progress = player.duration > 0 ? player.currentTime / player.duration : 0
                    if !player.isPlaying { isPlaying = false; if progress > 0.99 { progress = 0 } }
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        .onDisappear { player?.stop(); isPlaying = false }
    }

    private var title: String {
        if !block.text.isEmpty { return block.text }
        return block.fileName ?? (block.kind == .recording ? "Registrazione" : "Audio")
    }

    private func toggle() {
        if player == nil, let data = block.fileData {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            player = try? AVAudioPlayer(data: data)
            player?.prepareToPlay()
        }
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
        } else {
            try? AVAudioSession.sharedInstance().setActive(true)
            player.play()
            isPlaying = true
        }
    }
}

// MARK: - File

struct PadFileBlock: View {
    let block: Block

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "doc").font(.title2).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.fileName ?? "File").lineLimit(1)
                if let size = block.fileData?.count {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let url = block.padFileURL() {
                ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
            }
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 10))
        .padding(.vertical, 4)
    }
}

// MARK: - Scelta dei file

extension View {
    /// Foto per le immagini, app File per il resto; il file si legge fuori dal thread principale.
    func padMediaPickers() -> some View { modifier(PadMediaPickers()) }
}

private struct PadMediaPickers: ViewModifier {
    @Environment(PadStore.self) private var store
    @State private var photo: PhotosPickerItem?
    /// Blocco che riceverà il file: resta anche dopo che il selettore si chiude.
    @State private var pending: PadMediaRequest?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: binding(for: true), selection: $photo, matching: .images)
            .fileImporter(isPresented: binding(for: false), allowedContentTypes: types) { result in
                guard let request = pending else { return }
                pending = nil
                guard case .success(let url) = result else { return }
                Task {
                    let data = await Task.detached(priority: .userInitiated) { () -> Data? in
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        return try? Data(contentsOf: url, options: .mappedIfSafe)
                    }.value
                    if let data { store.attach(data, name: url.lastPathComponent, to: request.blockID) }
                }
            }
            .onChange(of: store.mediaRequest) { _, request in
                if let request { pending = request }
            }
            .onChange(of: photo) { _, item in
                guard let item, let request = pending else { return }
                pending = nil
                photo = nil
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                        store.attach(data, name: "Immagine.\(ext)", to: request.blockID)
                    }
                }
            }
    }

    private func binding(for image: Bool) -> Binding<Bool> {
        Binding(
            get: { store.mediaRequest.map { ($0.kind == .image) == image } ?? false },
            set: { if !$0 { store.mediaRequest = nil } }
        )
    }

    private var types: [UTType] {
        switch store.mediaRequest?.kind {
        case .video: [.movie]
        case .audio: [.audio]
        case .pdf: [.pdf]
        default: [.item]
        }
    }
}
