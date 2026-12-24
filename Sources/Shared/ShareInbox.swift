import Foundation
import SwiftData
import UniformTypeIdentifiers
import WidgetKit

/// La parte di ArqPad che parla con "Condividi" e con i widget.
enum ShareInbox {
    /// Materie, esami e carte da ripassare per i widget. Si fa aprendo e lasciando l'app, non mentre si scrive.
    static func publish(_ context: ModelContext) {
        prepare()
        let subjects = (try? context.fetch(FetchDescriptor<Subject>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        let kind = MaterialKind.flashcards.rawValue
        let decks = (try? context.fetch(FetchDescriptor<StudyItem>(predicate: #Predicate { $0.kind == kind }))) ?? []
        var due: [ShareBox.Due] = []
        let today = Calendar.current.startOfDay(for: .now), known = Set(subjects.map(\.id))
        var counts: [UUID: [Date: Int]] = [:]
        for deck in decks {
            guard let id = deck.subjectID, known.contains(id) else { continue }
            for card in deck.decode([Flashcard].self) ?? [] {
                let day = card.due.map { max(today, Calendar.current.startOfDay(for: $0)) } ?? today
                counts[id, default: [:]][day, default: 0] += 1
            }
        }
        for subject in subjects { for (day, count) in (counts[subject.id] ?? [:]).sorted(by: { $0.key < $1.key }) { due.append(.init(subject: subject.id, day: day, count: count)) } }
        let summary = ShareBox.Summary(subjects: subjects.map { .init(id: $0.id, name: $0.name, color: $0.colorID, exam: $0.examDate) }, due: due)
        if ShareBox.write(summary) { WidgetCenter.shared.reloadAllTimelines() }
    }

    private static func prepare() { if ShareBox.testFolder == nil { ShareBox.testFolder = SyncConfig.testFolder } }

    /// Trasforma in pagine quello che è arrivato da Condividi. `create` crea una pagina vuota dentro un'altra (o nella radice).
    /// Restituisce l'ultima pagina creata.
    @discardableResult
    static func collect(_ context: ModelContext, page find: (UUID) -> Page?, create: (Page?) -> Page) -> Page? {
        prepare()
        var last: Page?
        for (folder, item) in ShareBox.waiting() {
            let id = item.subject
            let subject = id.flatMap { id in try? context.fetch(FetchDescriptor<Subject>(predicate: #Predicate { $0.id == id })).first }
            // Se la materia ha una cartella la pagina va lì dentro; altrimenti si collega da sola alla materia.
            let home = subject?.pageIDs.lazy.compactMap(find).first { $0.isFolder && !$0.isEffectivelyTrashed }
            var made: [Page] = []
            // Ogni documento è una pagina a sé, come importandolo; le immagini stanno insieme.
            let files = item.files.map { folder.appending(path: URL(filePath: $0).lastPathComponent) }
            let images = files.filter { kind(of: $0) == .image }
            func new(_ title: String, icon: String) -> Page {
                let page = create(home ?? subject?.spaceID.flatMap(find))
                for block in page.blocks ?? [] { context.delete(block) }
                page.title = title
                page.icon = icon
                made.append(page)
                return page
            }
            var order = 0.0
            func add(_ block: Block, to page: Page) { block.sortIndex = order; order += 1; context.insert(block); block.page = page }
            func add(_ file: URL, to page: Page) {
                guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return }
                let block = Block(kind: kind(of: file))
                block.fileData = data
                block.fileName = file.lastPathComponent
                add(block, to: page)
            }
            let documents = files.filter { kind(of: $0) != .image }
            for file in documents {
                let name = file.deletingPathExtension().lastPathComponent
                let page = new(documents.count == 1 && images.isEmpty && !item.title.isEmpty ? item.title : name, icon: kind(of: file) == .pdf ? "sf:doc.richtext:red" : "")
                add(file, to: page)
                add(Block(kind: .text), to: page)
            }
            if !images.isEmpty || item.url != nil || !item.lines.isEmpty {
                let page = new(item.title.isEmpty ? "Condiviso" : item.title, icon: item.url == nil ? "" : "sf:safari:blue")
                if let raw = item.url, let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased()) {
                    let block = Block(kind: .bookmark)
                    block.urlString = raw
                    block.bookmark = BookmarkInfo(title: item.title, summary: String((item.summary ?? "").prefix(300)), host: url.host() ?? "")
                    add(block, to: page)
                }
                for image in images { add(image, to: page) }
                let allowed: Set<BlockKind> = [.heading1, .heading2, .heading3, .text, .bullet, .quote, .code]
                for line in item.lines {
                    let kind = BlockKind(rawValue: line.kind).flatMap { allowed.contains($0) ? $0 : nil } ?? .text
                    add(Block(kind: kind, text: line.text), to: page)
                }
                add(Block(kind: .text), to: page)
            }
            if home == nil, let subject { subject.pageIDs += made.map(\.id) }
            // La cartella degli arrivi si svuota solo quando le pagine sono salvate davvero.
            do { try context.save() } catch { return last }
            try? FileManager.default.removeItem(at: folder)
            last = made.last ?? last
        }
        return last
    }

    private static func kind(of file: URL) -> BlockKind {
        guard let type = UTType(filenameExtension: file.pathExtension) else { return .file }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) { return .video }
        if type.conforms(to: .audio) { return .audio }
        return .file
    }
}
