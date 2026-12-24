#if os(macOS)
import CryptoKit
import Foundation
import SwiftData

/// Qualcosa che il tutor può leggere: il testo di una pagina o un allegato (PDF, foto, scrittura a mano, registrazione, file).
struct StudySource: Identifiable {
    enum Kind: Equatable {
        case page, recording
        case media(StudyReader.Kind)
    }
    /// Pagina: il suo id. Allegato: l'id del blocco. Scrittura a mano sulla pagina: id della pagina e "-penna".
    var id: String
    var pageID: UUID?
    var blockID: UUID?
    var kind: Kind
    var title: String
    /// Cambia quando cambia il contenuto.
    var stamp: String

    var name: String {
        switch kind {
        case .page: "pagina"
        case .recording: "registrazione «\(title)»"
        case .media(.pdf): "PDF «\(title)»"
        case .media(.image): "immagine «\(title)»"
        case .media(.drawing): "scrittura a mano «\(title)»"
        case .media(.file): "file «\(title)»"
        }
    }
}

/// Catalogo di tutto quello che si può leggere negli appunti. I testi estratti restano su questo Mac, nella cache dell'app:
/// un documento si legge una volta sola e solo quando il tutor si usa davvero, così all'avvio non costa nulla.
@MainActor
final class StudyLibrary {
    static let shared = StudyLibrary()

    let search = StudySearch()
    private var documents: [String: (stamp: String, document: StudyDocument)] = [:]
    private var reading: [String: (stamp: String, task: Task<StudyDocument, Never>)] = [:]
    /// File del Mac allegati alla chat: restano fino alla chiusura dell'app.
    private(set) var files: [String: (url: URL, title: String)] = [:]
    /// Impronta del contenuto di ogni allegato già letto: così al prossimo avvio non serve nemmeno ricaricarlo.
    private lazy var known: [String: Known] = loadKnown()
    private var cleaned = false
    private var preparation: Task<Void, Never>?

    private struct Known: Codable { var stamp: String; var hash: String }

    // MARK: Catalogo

    /// Le fonti di una pagina: il suo testo per primo, poi gli allegati nell'ordine in cui compaiono.
    func sources(of page: Page) -> [StudySource] {
        let changed = String(page.updatedAt.timeIntervalSinceReferenceDate)
        let blocks = page.sortedBlocks
        var out = [StudySource(id: page.id.uuidString, pageID: page.id, kind: .page, title: page.displayTitle, stamp: "\(changed)|\(blocks.count)|\(page.title)")]
        if page.inkData != nil {
            out.append(StudySource(id: page.id.uuidString + "-penna", pageID: page.id, kind: .media(.drawing), title: "sulla pagina", stamp: changed))
        }
        for block in blocks {
            let id = block.id.uuidString, name = block.fileName ?? ""
            func add(_ kind: StudySource.Kind, _ title: String) {
                out.append(StudySource(id: id, pageID: page.id, blockID: block.id, kind: kind, title: title,
                                       stamp: "\(changed)|\(block.updatedAt.timeIntervalSinceReferenceDate)|\(name)"))
            }
            switch block.kind {
            case .recording: if block.transcriptData != nil { add(.recording, block.text.isEmpty ? "Registrazione" : block.text) }
            case .pdf: if block.urlString == nil { add(.media(.pdf), name.isEmpty ? "documento.pdf" : name) }
            case .image: if block.urlString == nil { add(.media(.image), name.isEmpty ? "immagine" : name) }
            case .drawing: add(.media(.drawing), "disegno")
            case .file:
                if StudyReader.extensions.contains((name as NSString).pathExtension.lowercased()) { add(.media(StudyReader.kind(ofFile: name)), name) }
            default: break
            }
        }
        return out
    }

    func source(_ raw: String, in workspace: Workspace) -> StudySource? {
        let id = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().replacingOccurrences(of: "-PENNA", with: "-penna")
        if let file = files[id] { return fileSource(id, file) }
        guard let uuid = UUID(uuidString: String(id.prefix(36))) else { return nil }
        let page = workspace.page(with: uuid) ?? workspace.blockWith(uuid)?.page
        guard let page, workspace.isInCurrentSpace(page), !page.isEffectivelyTrashed else { return nil }
        return sources(of: page).first { $0.id == id }
    }

    private func fileSource(_ id: String, _ file: (url: URL, title: String)) -> StudySource {
        StudySource(id: id, kind: .media(StudyReader.kind(ofFile: file.title)), title: file.title, stamp: id)
    }

    /// Un file del Mac da far leggere al tutor. Restituisce il suo id.
    func add(_ url: URL, title: String) -> UUID {
        let id = UUID()
        files[id.uuidString] = (url, title)
        return id
    }

    // MARK: Lettura

    /// Il testo di una fonte. Aspetta al massimo `seconds`: nil se la lettura (per esempio di una lunga scansione) non è finita.
    func document(for source: StudySource, in workspace: Workspace, wait seconds: Double) async -> StudyDocument? {
        if let hit = ready(source) { return hit }
        start(source, in: workspace)
        let limit = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < limit {
            if let hit = ready(source) { return hit }
            try? await Task.sleep(for: .milliseconds(60))
        }
        return ready(source)
    }

    private func ready(_ source: StudySource) -> StudyDocument? {
        documents[source.id].flatMap { $0.stamp == source.stamp ? $0.document : nil }
    }

    private func start(_ source: StudySource, in workspace: Workspace) {
        if ready(source) != nil || reading[source.id]?.stamp == source.stamp { return }
        let task: Task<StudyDocument, Never>
        switch source.kind {
        case .page:
            let text = source.pageID.flatMap { workspace.page(with: $0) }.map { pageText($0, workspace) } ?? ""
            task = Task { StudyDocument(sections: Self.headed(text)) }
        case .recording:
            let words = source.blockID.flatMap { workspace.blockWith($0) }?.transcript ?? []
            task = Task { Self.minutes(words) }
        case .media(let kind):
            let title = source.title
            let old = known[source.id].flatMap { $0.stamp == source.stamp ? $0.hash : nil }
            task = Task {
                // Già letto in un altro momento: basta la cache, senza caricare il file.
                if let old, let saved = await Self.load(old) { return saved }
                let data = data(of: source, in: workspace)
                guard let data else { return StudyDocument() }
                let hash = await Self.hash(data, kind: kind)
                if source.pageID != nil { known[source.id] = Known(stamp: source.stamp, hash: hash) }
                if let saved = await Self.load(hash) { return saved }
                let document = await StudyReader.read(data, name: title, kind: kind)
                await Self.save(document, hash)
                return document
            }
        }
        reading[source.id] = (source.stamp, task)
        Task {
            let document = await task.value
            if reading[source.id]?.stamp == source.stamp { reading[source.id] = nil }
            finish(source, document)
        }
    }

    private func finish(_ source: StudySource, _ document: StudyDocument) {
        documents[source.id] = (source.stamp, document)
    }

    /// Il contenuto di un allegato. Si legge con un contesto usa e getta: i file grandi non restano in memoria.
    func data(of source: StudySource, in workspace: Workspace) -> Data? {
        if let file = files[source.id] { return try? Data(contentsOf: file.url, options: .mappedIfSafe) }
        if workspace.context.hasChanges { workspace.save() }
        let context = ModelContext(workspace.context.container)
        context.autosaveEnabled = false
        if let blockID = source.blockID {
            return try? context.fetch(FetchDescriptor<Block>(predicate: #Predicate { $0.id == blockID })).first?.fileData
        }
        guard let pageID = source.pageID else { return nil }
        return try? context.fetch(FetchDescriptor<Page>(predicate: #Predicate { $0.id == pageID })).first?.inkData
    }

    func pageText(_ page: Page, _ workspace: Workspace) -> String {
        var text = workspace.markdown(of: page)
        if page.isDatabase {
            let rows = workspace.tableRows(of: page)
            text += "\n\n" + rows.enumerated().map { index, row in
                "| " + row.map(StudyParser.escapedCell).joined(separator: " | ") + " |" + (index == 0 ? "\n|" + String(repeating: " --- |", count: max(1, row.count)) : "")
            }.joined(separator: "\n")
        }
        return text
    }

    /// Una sezione per titolo; l'etichetta è il percorso dei titoli ("Integrali › Per parti").
    nonisolated static func headed(_ text: String) -> [StudyDocument.Section] {
        var out: [StudyDocument.Section] = [], path: [String] = [], lines: [Substring] = [], code = false
        func flush() {
            let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.isEmpty { out.append(.init(label: path.filter { !$0.isEmpty }.joined(separator: " › "), text: body)) }
            lines = []
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("```") { code.toggle() }
            let level = line.prefix { $0 == "#" }.count
            if !code, (1...3).contains(level), line.dropFirst(level).first == " " {
                flush()
                path = Array(path.prefix(level - 1)) + Array(repeating: "", count: max(0, level - 1 - path.count))
                path.append(line.dropFirst(level + 1).trimmingCharacters(in: .whitespaces))
            }
            lines.append(line)
        }
        flush()
        return out
    }

    /// La trascrizione a pezzi di due minuti, con il momento in cui iniziano.
    nonisolated static func minutes(_ words: [TranscriptWord]) -> StudyDocument {
        var out: [StudyDocument.Section] = [], slot = -1
        for word in words {
            let here = Int(max(0, word.start) / 120)
            if here != slot || out.isEmpty {
                slot = here
                out.append(.init(label: "min \(here * 2)", text: word.text))
            } else {
                out[out.count - 1].text += " " + word.text
            }
        }
        return StudyDocument(sections: out)
    }

    // MARK: Indice

    /// Prepara la ricerca su queste pagine. Restituisce le fonti cercabili e quelle ancora in lettura allo scadere del tempo.
    func index(_ pages: [Page], in workspace: Workspace, wait seconds: Double) async -> (ready: [String: StudySource], pending: [StudySource]) {
        cleanOnce(workspace)
        let limit = ContinuousClock.now + .seconds(seconds)
        var all: [StudySource] = []
        for (n, page) in pages.enumerated() {
            all += sources(of: page)
            if n % 40 == 39 { await Task.yield() }
        }
        all += files.map { fileSource($0.key, $0.value) }
        var ready: [String: StudySource] = [:]
        var waiting = all
        while true {
            // Due documenti pesanti alla volta: il Mac resta libero per il resto.
            var heavy = reading.keys.count { known[$0] == nil }
            var left: [StudySource] = []
            for (n, source) in waiting.enumerated() {
                if case .media = source.kind {
                    let cached = known[source.id]?.stamp == source.stamp
                    if self.ready(source) == nil, reading[source.id] == nil, cached || heavy < 2 {
                        start(source, in: workspace)
                        if !cached { heavy += 1 }
                    }
                } else {
                    start(source, in: workspace)
                }
                if let document = self.ready(source) {
                    await search.update(source.id, stamp: source.stamp, title: indexTitle(source, workspace), document: document)
                    ready[source.id] = source
                } else {
                    left.append(source)
                }
                if n % 40 == 39 { await Task.yield() }
            }
            waiting = left
            if waiting.isEmpty || ContinuousClock.now >= limit || Task.isCancelled { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        saveKnown()
        return (ready, waiting)
    }

    private func indexTitle(_ source: StudySource, _ workspace: Workspace) -> String {
        guard source.kind != .page, let page = source.pageID.flatMap({ workspace.page(with: $0) }) else { return source.title }
        return source.title + " " + page.displayTitle
    }

    /// Comincia a leggere gli allegati mentre l'utente scrive o il tutor risponde. In Risparmio energetico si legge solo quello che serve.
    func prepare(_ workspace: Workspace) {
        guard preparation == nil, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        preparation = Task(priority: .utility) {
            _ = await index(TutorTools.pages(workspace), in: workspace, wait: 1800)
            preparation = nil
        }
    }

    // MARK: Cache

    private nonisolated static let folder: URL = {
        let base = URL.cachesDirectory.appending(path: Bundle.main.bundleIdentifier ?? "ArqPad").appending(path: "Testi degli allegati", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return base
    }()

    /// Da cambiare quando cambia il modo di leggere i file: quelli vecchi si rileggono.
    private nonisolated static let version = 1

    @concurrent private nonisolated static func hash(_ data: Data, kind: StudyReader.Kind) async -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() + "-\(kind.rawValue)-\(version)"
    }

    @concurrent private nonisolated static func load(_ hash: String) async -> StudyDocument? {
        guard let data = try? Data(contentsOf: folder.appending(path: hash + ".json")) else { return nil }
        return try? JSONDecoder().decode(StudyDocument.self, from: data)
    }

    @concurrent private nonisolated static func save(_ document: StudyDocument, _ hash: String) async {
        try? JSONEncoder().encode(document).write(to: folder.appending(path: hash + ".json"), options: .atomic)
    }

    private func loadKnown() -> [String: Known] {
        guard let data = try? Data(contentsOf: Self.folder.appending(path: "indice.json")) else { return [:] }
        return (try? JSONDecoder().decode([String: Known].self, from: data)) ?? [:]
    }

    private func saveKnown() {
        try? JSONEncoder().encode(known).write(to: Self.folder.appending(path: "indice.json"), options: .atomic)
    }

    /// Una volta per avvio: via dalla cache i testi di allegati che non ci sono più.
    private func cleanOnce(_ workspace: Workspace) {
        guard !cleaned else { return }
        cleaned = true
        let alive = Set(workspace.allPagesEverywhere().flatMap { sources(of: $0) }.map(\.id))
        guard !alive.isEmpty else { return }
        known = known.filter { alive.contains($0.key) }
        let hashes = Set(known.values.map { $0.hash + ".json" }).union(["indice.json"])
        for file in (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? [] where !hashes.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
#endif
