import CryptoKit
import Foundation
import SwiftData

// Sincronizzazione Mac ↔ iPad, parte dei dati (comune alle due app).
// L'unità è la pagina con tutti i suoi blocchi: ogni pagina ha un'impronta (SHA-256 del contenuto)
// e il Mac ricorda le impronte dell'ultima sincronizzazione con ogni iPad. Confrontando le tre
// impronte (Mac, iPad, ultima volta) si capisce chi ha cambiato cosa, senza orologi da allineare.
// Restano fuori lo stato solo locale (pagina aperta di recente, cartelle espanse nella barra laterale)
// e le chat del tutor. Materie e materiali di studio passano in una seconda fase (SyncStudy).

nonisolated struct SyncBlock: Codable, Sendable {
    var id: UUID
    var kindRaw: String
    var text: String
    var isChecked: Bool
    var isCollapsed: Bool
    var indent: Int
    var sortIndex: Double
    var calloutIcon: String
    var language: String
    var linkedPageID: UUID?
    var formatting: Data?
    var color: String?
    var isToggleHeading: Bool
    var tableData: Data?
    var fileData: Data?
    var fileName: String?
    var urlString: String?
    var mediaWidth: Double
    var hasCaption: Bool
    var bookmarkData: Data?
    var columnGroup: UUID?
    var columnIndex: Int
    var transcriptData: Data?
    var transcriptEnabled: Bool
    var transcriptLanguage: String
    var pdfPagesRaw: String
    var updatedAt: Date
}

nonisolated struct SyncPage: Codable, Sendable {
    var id: UUID
    var parentID: UUID?
    var title: String
    var icon: String
    var cover: String
    var coverData: Data?
    var inkData: Data?
    var coverPosition: Double
    var commentsData: Data?
    var isFolder: Bool
    var folderStyle: String
    var colorTagsRaw: String
    var summary: String
    var createdAt: Date
    var updatedAt: Date
    var isFavorite: Bool
    var isTrashed: Bool
    var trashedAt: Date?
    var sortIndex: Double
    var fontStyleRaw: String
    var smallText: Bool
    var fullWidth: Bool
    var databaseData: Data?
    var propertiesData: Data?
    var isDatabaseTemplate: Bool
    var isTeamspace: Bool
    var isLocked: Bool
    var studyStatus: String
    var versionsData: Data?
    var lastVersionAt: Date?
    var rowNumber: Int
    /// Facoltativo: manca nei pacchetti delle versioni precedenti.
    var paperRaw: String?
    var blocks: [SyncBlock]
}

/// Impronta del contenuto: ogni campo entra con la sua lunghezza, così due contenuti diversi non si confondono.
nonisolated struct SyncFingerprint {
    private var hasher = SHA256()

    mutating func add(_ value: String) { add(Data(value.utf8)) }
    mutating func add(_ value: Data?) {
        guard let value else { add(Int(-1)); return }
        add(value.count)
        hasher.update(data: value)
    }
    mutating func add(_ value: Int) { withUnsafeBytes(of: Int64(value).littleEndian) { hasher.update(bufferPointer: $0) } }
    mutating func add(_ value: Double) { withUnsafeBytes(of: value.bitPattern.littleEndian) { hasher.update(bufferPointer: $0) } }
    mutating func add(_ value: Bool) { add(value ? 1 : 0) }
    mutating func add(_ value: Date?) { if let value { add(value.timeIntervalSinceReferenceDate) } else { add(Int(-1)) } }
    mutating func add(_ value: UUID?) { add(value?.uuidString ?? "-") }
    mutating func add(_ value: String?) { if let value { add(value) } else { add(Int(-1)) } }

    func finish() -> Data { Data(hasher.finalize()) }
}

/// Impronte di tutte le pagine di un dispositivo: id → SHA-256.
typealias SyncManifest = [UUID: Data]

enum SyncData {
    // MARK: Lettura

    /// Una lettura non riuscita ferma la sincronizzazione: un elenco vuoto sembrerebbe "tutto eliminato".
    static func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>, in context: ModelContext) throws -> [T] {
        do { return try context.fetch(descriptor) } catch { throw SyncError.notRead }
    }

    /// Anche un salvataggio non riuscito la ferma: le impronte segnate come sincronizzate devono essere davvero su disco.
    static func save(_ context: ModelContext) throws {
        do { try context.save() } catch { throw SyncError.notSaved }
    }

    static func allPages(_ context: ModelContext) throws -> [Page] {
        try fetch(FetchDescriptor<Page>(), in: context)
    }

    static func fingerprint(_ page: Page) -> Data {
        var f = SyncFingerprint()
        f.add(page.id); f.add(page.parent?.id); f.add(page.title); f.add(page.icon); f.add(page.cover)
        f.add(page.coverData); f.add(page.inkData); f.add(page.coverPosition); f.add(page.commentsData)
        f.add(page.isFolder); f.add(page.folderStyle); f.add(page.colorTagsRaw); f.add(page.summary)
        f.add(page.createdAt); f.add(page.updatedAt); f.add(page.isFavorite); f.add(page.isTrashed)
        f.add(page.trashedAt); f.add(page.sortIndex); f.add(page.fontStyleRaw); f.add(page.smallText)
        f.add(page.fullWidth); f.add(page.databaseData); f.add(page.propertiesData); f.add(page.isDatabaseTemplate)
        f.add(page.isTeamspace); f.add(page.isLocked); f.add(page.studyStatus); f.add(page.versionsData)
        f.add(page.lastVersionAt); f.add(page.rowNumber)
        // Solo se c'è: così le impronte delle pagine senza sfondo restano quelle di prima.
        if !page.paperRaw.isEmpty { f.add("paper"); f.add(page.paperRaw) }
        let blocks = (page.blocks ?? []).sorted { $0.id.uuidString < $1.id.uuidString }
        f.add(blocks.count)
        for b in blocks {
            f.add(b.id); f.add(b.kindRaw); f.add(b.text); f.add(b.isChecked); f.add(b.isCollapsed); f.add(b.indent)
            f.add(b.sortIndex); f.add(b.calloutIcon); f.add(b.language); f.add(b.linkedPageID); f.add(b.formatting)
            f.add(b.color); f.add(b.isToggleHeading); f.add(b.tableData); f.add(b.fileData); f.add(b.fileName)
            f.add(b.urlString); f.add(b.mediaWidth); f.add(b.hasCaption); f.add(b.bookmarkData); f.add(b.columnGroup)
            f.add(b.columnIndex); f.add(b.transcriptData); f.add(b.transcriptEnabled); f.add(b.transcriptLanguage)
            f.add(b.pdfPagesRaw); f.add(b.updatedAt)
        }
        return f.finish()
    }

    static func manifest(_ context: ModelContext) throws -> SyncManifest {
        var result = SyncManifest()
        for page in try allPages(context) { result[page.id] = fingerprint(page) }
        return result
    }

    static func export(_ page: Page) -> SyncPage {
        SyncPage(
            id: page.id, parentID: page.parent?.id, title: page.title, icon: page.icon, cover: page.cover,
            coverData: page.coverData, inkData: page.inkData, coverPosition: page.coverPosition,
            commentsData: page.commentsData, isFolder: page.isFolder, folderStyle: page.folderStyle,
            colorTagsRaw: page.colorTagsRaw, summary: page.summary, createdAt: page.createdAt, updatedAt: page.updatedAt,
            isFavorite: page.isFavorite, isTrashed: page.isTrashed, trashedAt: page.trashedAt, sortIndex: page.sortIndex,
            fontStyleRaw: page.fontStyleRaw, smallText: page.smallText, fullWidth: page.fullWidth,
            databaseData: page.databaseData, propertiesData: page.propertiesData, isDatabaseTemplate: page.isDatabaseTemplate,
            isTeamspace: page.isTeamspace, isLocked: page.isLocked, studyStatus: page.studyStatus,
            versionsData: page.versionsData, lastVersionAt: page.lastVersionAt, rowNumber: page.rowNumber,
            paperRaw: page.paperRaw.isEmpty ? nil : page.paperRaw,
            blocks: (page.blocks ?? []).map { b in
                SyncBlock(id: b.id, kindRaw: b.kindRaw, text: b.text, isChecked: b.isChecked, isCollapsed: b.isCollapsed,
                          indent: b.indent, sortIndex: b.sortIndex, calloutIcon: b.calloutIcon, language: b.language,
                          linkedPageID: b.linkedPageID, formatting: b.formatting, color: b.color,
                          isToggleHeading: b.isToggleHeading, tableData: b.tableData, fileData: b.fileData,
                          fileName: b.fileName, urlString: b.urlString, mediaWidth: b.mediaWidth, hasCaption: b.hasCaption,
                          bookmarkData: b.bookmarkData, columnGroup: b.columnGroup, columnIndex: b.columnIndex,
                          transcriptData: b.transcriptData, transcriptEnabled: b.transcriptEnabled,
                          transcriptLanguage: b.transcriptLanguage, pdfPagesRaw: b.pdfPagesRaw, updatedAt: b.updatedAt)
            })
    }

    // MARK: Scrittura

    /// Scrive pagine arrivate dall'altro dispositivo (a gruppi, per non tenere tutto in memoria).
    /// I blocchi esistenti si aggiornano sul posto (stessi oggetti), così una pagina aperta non perde i riferimenti.
    static func upsert(_ incoming: [SyncPage], in context: ModelContext) throws {
        guard !incoming.isEmpty else { return }
        let ids = Set(incoming.map(\.id))
        let found = try fetch(FetchDescriptor<Page>(predicate: #Predicate { ids.contains($0.id) }), in: context)
        var byID = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for dto in incoming {
            let page: Page
            if let existing = byID[dto.id] {
                page = existing
            } else {
                page = Page(title: dto.title)
                page.id = dto.id
                context.insert(page)
                byID[dto.id] = page
            }
            write(dto, into: page, context: context)
        }
        try SyncData.save(context)
    }

    /// Collega le pagine arrivate ai loro genitori, quando tutte le pagine nuove esistono.
    static func link(parents: [UUID: UUID?], in context: ModelContext) throws {
        guard !parents.isEmpty else { return }
        let byID = Dictionary(try allPages(context).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for (id, parentID) in parents {
            guard let page = byID[id] else { continue }
            let parent = parentID.flatMap { byID[$0] }
            if page.parent?.id != parent?.id { page.parent = parent }
        }
        try SyncData.save(context)
    }

    /// Elimina le pagine eliminate dall'altra parte. Le sottopagine che non vanno eliminate
    /// (nuove da questa parte) salgono in cima invece di sparire con il genitore.
    static func delete(_ ids: Set<UUID>, in context: ModelContext) throws {
        guard !ids.isEmpty else { return }
        let found = try fetch(FetchDescriptor<Page>(predicate: #Predicate { ids.contains($0.id) }), in: context)
        for page in found {
            for child in page.children ?? [] where !ids.contains(child.id) { child.parent = nil }
        }
        for page in found { context.delete(page) }
        try SyncData.save(context)
    }

    static func page(_ id: UUID, in context: ModelContext) throws -> Page? {
        try fetch(FetchDescriptor<Page>(predicate: #Predicate { $0.id == id }), in: context).first
    }

    private static func write(_ dto: SyncPage, into page: Page, context: ModelContext) {
        page.title = dto.title; page.icon = dto.icon; page.cover = dto.cover
        if page.coverData != dto.coverData { page.coverData = dto.coverData }
        if page.inkData != dto.inkData { page.inkData = dto.inkData }
        page.coverPosition = dto.coverPosition; page.commentsData = dto.commentsData
        page.isFolder = dto.isFolder; page.folderStyle = dto.folderStyle; page.colorTagsRaw = dto.colorTagsRaw
        page.summary = dto.summary; page.createdAt = dto.createdAt; page.updatedAt = dto.updatedAt
        page.isFavorite = dto.isFavorite; page.isTrashed = dto.isTrashed; page.trashedAt = dto.trashedAt
        page.sortIndex = dto.sortIndex; page.fontStyleRaw = dto.fontStyleRaw; page.smallText = dto.smallText
        page.fullWidth = dto.fullWidth; page.databaseData = dto.databaseData; page.propertiesData = dto.propertiesData
        page.isDatabaseTemplate = dto.isDatabaseTemplate; page.isTeamspace = dto.isTeamspace; page.isLocked = dto.isLocked
        page.studyStatus = dto.studyStatus
        if page.versionsData != dto.versionsData { page.versionsData = dto.versionsData }
        page.lastVersionAt = dto.lastVersionAt; page.rowNumber = dto.rowNumber
        page.paperRaw = dto.paperRaw ?? ""

        var existing = Dictionary((page.blocks ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for b in dto.blocks {
            let block: Block
            if let found = existing.removeValue(forKey: b.id) {
                block = found
            } else {
                block = Block(kind: BlockKind(rawValue: b.kindRaw) ?? .text, text: b.text, sortIndex: b.sortIndex)
                block.id = b.id
                block.page = page
                context.insert(block)
            }
            block.kindRaw = b.kindRaw; block.text = b.text; block.isChecked = b.isChecked; block.isCollapsed = b.isCollapsed
            block.indent = b.indent; block.sortIndex = b.sortIndex; block.calloutIcon = b.calloutIcon; block.language = b.language
            block.linkedPageID = b.linkedPageID; block.formatting = b.formatting; block.color = b.color
            block.isToggleHeading = b.isToggleHeading; block.tableData = b.tableData
            if block.fileData != b.fileData { block.fileData = b.fileData }
            block.fileName = b.fileName; block.urlString = b.urlString; block.mediaWidth = b.mediaWidth
            block.hasCaption = b.hasCaption; block.bookmarkData = b.bookmarkData; block.columnGroup = b.columnGroup
            block.columnIndex = b.columnIndex
            if block.transcriptData != b.transcriptData { block.transcriptData = b.transcriptData }
            block.transcriptEnabled = b.transcriptEnabled; block.transcriptLanguage = b.transcriptLanguage
            block.pdfPagesRaw = b.pdfPagesRaw; block.updatedAt = b.updatedAt
        }
        for leftover in existing.values { context.delete(leftover) }
    }

    /// Copia di una pagina in conflitto: id nuovi per la pagina e i blocchi, titolo con la provenienza.
    static func conflictCopy(_ dto: SyncPage, from device: String) -> SyncPage {
        var copy = dto
        copy.id = UUID()
        copy.title = (dto.title.isEmpty ? "Nuova pagina" : dto.title) + " (versione di \(device))"
        copy.isFavorite = false
        var groups: [UUID: UUID] = [:]
        copy.blocks = dto.blocks.map { b in
            var nb = b
            nb.id = UUID()
            if let g = b.columnGroup {
                if groups[g] == nil { groups[g] = UUID() }
                nb.columnGroup = groups[g]
            }
            return nb
        }
        return copy
    }
}

/// Cosa fare per ogni pagina, deciso dal Mac confrontando le impronte.
nonisolated struct SyncPlan: Sendable {
    /// Pagine da chiedere all'iPad (cambiate là, o in conflitto).
    var fromPad: Set<UUID> = []
    /// Pagine da mandare all'iPad.
    var toPad: Set<UUID> = []
    var deleteOnMac: Set<UUID> = []
    var deleteOnPad: Set<UUID> = []
    /// Cambiate da tutte e due le parti: si tiene la più recente, l'altra diventa una copia.
    var conflicts: Set<UUID> = []

    var isEmpty: Bool { fromPad.isEmpty && toPad.isEmpty && deleteOnMac.isEmpty && deleteOnPad.isEmpty }

    static func make(mac: SyncManifest, pad: SyncManifest, base: SyncManifest) -> SyncPlan {
        var plan = SyncPlan()
        for id in Set(mac.keys).union(pad.keys) {
            let m = mac[id], p = pad[id], b = base[id]
            if m == p { continue }
            let macChanged = m != b, padChanged = p != b
            switch (macChanged, padChanged) {
            case (false, true):
                if p == nil { plan.deleteOnMac.insert(id) } else { plan.fromPad.insert(id) }
            case (true, false):
                if m == nil { plan.deleteOnPad.insert(id) } else { plan.toPad.insert(id) }
            default:
                // Cambiata da tutte e due: chi l'ha eliminata perde contro chi l'ha modificata.
                if m == nil { plan.fromPad.insert(id) }
                else if p == nil { plan.toPad.insert(id) }
                else { plan.fromPad.insert(id); plan.conflicts.insert(id) }
            }
        }
        return plan
    }
}

// MARK: - Studio: materie e materiali

/// Una materia o un materiale di studio da mandare all'altro dispositivo.
nonisolated struct SyncStudyRecord: Codable, Sendable {
    var id: UUID
    var isSubject: Bool
    var updatedAt: Date
    // Materia
    var name = ""
    var examDate: Date?
    var cfu = 0
    var colorID = "blue"
    var pageIDsRaw = ""
    var spaceID: UUID?
    var sortIndex: Double = 0
    var createdAt = Date()
    var chatData: Data?
    // Materiale o "non capito"
    var kind = ""
    var text = ""
    var pageID: UUID?
    var blockID: UUID?
    var resolvedAt: Date?
    var subjectID: UUID?
    var title = ""
    var payload: Data?
    var failure: String?
    var request = ""
}

enum SyncStudy {
    static func subjects(_ context: ModelContext) throws -> [Subject] { try SyncData.fetch(FetchDescriptor<Subject>(), in: context) }
    static func items(_ context: ModelContext) throws -> [StudyItem] { try SyncData.fetch(FetchDescriptor<StudyItem>(), in: context) }

    static func fingerprint(_ s: Subject) -> Data {
        var f = SyncFingerprint()
        f.add("materia"); f.add(s.id); f.add(s.name); f.add(s.examDate); f.add(s.cfu); f.add(s.colorID)
        f.add(s.pageIDsRaw); f.add(s.spaceID); f.add(s.sortIndex); f.add(s.createdAt); f.add(s.chatData)
        return f.finish()
    }

    static func fingerprint(_ i: StudyItem) -> Data {
        var f = SyncFingerprint()
        f.add("studio"); f.add(i.id); f.add(i.kind); f.add(i.text); f.add(i.pageID); f.add(i.blockID); f.add(i.createdAt)
        f.add(i.resolvedAt); f.add(i.subjectID); f.add(i.title); f.add(i.payload); f.add(i.updatedAt); f.add(i.failure); f.add(i.request)
        return f.finish()
    }

    static func manifest(_ context: ModelContext) throws -> SyncManifest {
        var result = SyncManifest()
        for s in try subjects(context) { result[s.id] = fingerprint(s) }
        for i in try items(context) { result[i.id] = fingerprint(i) }
        return result
    }

    static func export(_ id: UUID, in context: ModelContext) throws -> SyncStudyRecord? {
        if let s = try SyncData.fetch(FetchDescriptor<Subject>(predicate: #Predicate { $0.id == id }), in: context).first {
            return SyncStudyRecord(id: s.id, isSubject: true, updatedAt: s.createdAt, name: s.name, examDate: s.examDate, cfu: s.cfu,
                                   colorID: s.colorID, pageIDsRaw: s.pageIDsRaw, spaceID: s.spaceID, sortIndex: s.sortIndex,
                                   createdAt: s.createdAt, chatData: s.chatData)
        }
        if let i = try SyncData.fetch(FetchDescriptor<StudyItem>(predicate: #Predicate { $0.id == id }), in: context).first {
            return SyncStudyRecord(id: i.id, isSubject: false, updatedAt: i.updatedAt, createdAt: i.createdAt, kind: i.kind, text: i.text,
                                   pageID: i.pageID, blockID: i.blockID, resolvedAt: i.resolvedAt, subjectID: i.subjectID,
                                   title: i.title, payload: i.payload, failure: i.failure, request: i.request)
        }
        return nil
    }

    static func upsert(_ records: [SyncStudyRecord], in context: ModelContext) throws {
        for r in records {
            let id = r.id
            if r.isSubject {
                let s = try SyncData.fetch(FetchDescriptor<Subject>(predicate: #Predicate { $0.id == id }), in: context).first ?? {
                    let n = Subject(name: r.name, spaceID: r.spaceID); n.id = r.id; context.insert(n); return n
                }()
                s.name = r.name; s.examDate = r.examDate; s.cfu = r.cfu; s.colorID = r.colorID; s.pageIDsRaw = r.pageIDsRaw
                s.spaceID = r.spaceID; s.sortIndex = r.sortIndex; s.createdAt = r.createdAt
                if s.chatData != r.chatData { s.chatData = r.chatData }
            } else {
                let i = try SyncData.fetch(FetchDescriptor<StudyItem>(predicate: #Predicate { $0.id == id }), in: context).first ?? {
                    let n = StudyItem(kind: r.kind, text: r.text, pageID: r.pageID, blockID: r.blockID); n.id = r.id; context.insert(n); return n
                }()
                i.kind = r.kind; i.text = r.text; i.pageID = r.pageID; i.blockID = r.blockID; i.createdAt = r.createdAt
                i.resolvedAt = r.resolvedAt; i.subjectID = r.subjectID; i.title = r.title
                if i.payload != r.payload { i.payload = r.payload }
                i.updatedAt = r.updatedAt; i.failure = r.failure; i.request = r.request
            }
        }
        try SyncData.save(context)
    }

    static func delete(_ ids: Set<UUID>, in context: ModelContext) throws {
        guard !ids.isEmpty else { return }
        for s in try subjects(context) where ids.contains(s.id) { context.delete(s) }
        for i in try items(context) where ids.contains(i.id) { context.delete(i) }
        try SyncData.save(context)
    }

    /// Manda i record chiesti e chiude con `studyDone`.
    static func send(_ ids: [UUID], from context: ModelContext, over channel: SyncChannel) async throws {
        for id in ids {
            if let record = try export(id, in: context) { try await channel.send(.study(record)) }
        }
        try await channel.send(.studyDone)
    }

    /// Riceve record fino a `studyDone`.
    static func receive(over channel: SyncChannel) async throws -> [SyncStudyRecord] {
        var records: [SyncStudyRecord] = []
        while true {
            switch try await channel.receive() {
            case .study(let record): records.append(record)
            case .studyDone: return records
            default: throw SyncError.unexpected
            }
        }
    }
}
