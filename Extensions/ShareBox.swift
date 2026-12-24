import Foundation

// Cartella in comune tra ArqPad, "Condividi → ArqPad" e i widget. L'app ci scrive solo i nomi delle materie, le date
// degli esami e quante carte ci sono da ripassare; Condividi ci lascia i file, che l'app raccoglie appena si apre.
// Su iPad è un gruppo di app; sul Mac una cartella di ArqPad in Application Support, leggibile dalle sue estensioni.

nonisolated enum ShareBox {
    struct Subject: Codable, Equatable, Identifiable, Sendable {
        var id: UUID
        var name: String
        var color: String
        var exam: Date?

        /// Giorni all'esame visti da un certo giorno.
        func days(from day: Date) -> Int? {
            guard let exam else { return nil }
            let calendar = Calendar.current
            return calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: exam)).day
        }
    }

    /// Carte che scadono in un giorno.
    struct Due: Codable, Equatable, Sendable { var subject: UUID; var day: Date; var count: Int }

    struct Summary: Codable, Equatable, Sendable {
        var subjects: [Subject] = []
        var due: [Due] = []

        func nextExams(from day: Date) -> [Subject] {
            subjects.filter { ($0.days(from: day) ?? -1) >= 0 }.sorted { ($0.exam ?? .distantFuture) < ($1.exam ?? .distantFuture) }
        }

        /// Carte da ripassare entro la fine di quel giorno.
        func cards(on day: Date, subject: UUID? = nil) -> Int {
            let end = Calendar.current.startOfDay(for: day).addingTimeInterval(86_400)
            return due.filter { $0.day < end && (subject == nil || $0.subject == subject) }.reduce(0) { $0 + $1.count }
        }
    }

    /// Una cosa condivisa, in attesa che ArqPad si apra.
    struct Item: Codable, Sendable {
        struct Line: Codable, Sendable { var kind: String; var text: String }
        var title: String
        var subject: UUID?
        var url: String?
        var summary: String?
        var lines: [Line] = []
        /// Nomi dei file accanto a questa scheda.
        var files: [String] = []
        var date = Date()
    }

    static let group = "group.com.personal.quaderno"
    /// Solo per le prove sul Mac: una cartella a parte.
    nonisolated(unsafe) static var testFolder: URL?

    static var folder: URL? {
        if let testFolder { return testFolder.appending(path: "Condivisi", directoryHint: .isDirectory) }
        #if os(macOS)
        // Dentro un'estensione la "home" è quella isolata: serve quella vera.
        guard let home = getpwuid(getuid())?.pointee.pw_dir.map({ String(cString: $0) }) else { return nil }
        return URL(filePath: home).appending(path: "Library/Application Support/ArqPad", directoryHint: .isDirectory)
        #else
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        #endif
    }

    private static var summaryFile: URL? { folder?.appending(path: "Studio.json") }
    static var inbox: URL? { folder?.appending(path: "Arrivi", directoryHint: .isDirectory) }

    static func read() -> Summary {
        summaryFile.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Summary.self, from: $0) } ?? Summary()
    }

    /// Vero se qualcosa è cambiato davvero (solo allora i widget si aggiornano).
    static func write(_ summary: Summary) -> Bool {
        guard let folder, let summaryFile, summary != read() || !FileManager.default.fileExists(atPath: summaryFile.path) else { return false }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(summary) else { return false }
        return (try? data.write(to: summaryFile, options: .atomic)) != nil
    }

    /// Mette una cosa condivisa tra gli arrivi. Prima in una cartella nascosta: l'app non la vede mai a metà.
    static func leave(_ item: Item, files: [URL]) throws {
        guard let inbox else { throw CocoaError(.fileNoSuchFile) }
        let name = UUID().uuidString, manager = FileManager.default
        let draft = inbox.appending(path: "." + name, directoryHint: .isDirectory)
        do {
            try manager.createDirectory(at: draft, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var item = item
            for file in files {
                var name = file.lastPathComponent, n = 2
                while item.files.contains(name) || name == "scheda.json" { name = "\(n) " + file.lastPathComponent; n += 1 }
                try manager.copyItem(at: file, to: draft.appending(path: name))
                item.files.append(name)
            }
            try JSONEncoder().encode(item).write(to: draft.appending(path: "scheda.json"))
            try manager.moveItem(at: draft, to: inbox.appending(path: name, directoryHint: .isDirectory))
        } catch {
            try? manager.removeItem(at: draft)
            throw error
        }
    }

    static func waiting() -> [(folder: URL, item: Item)] {
        guard let inbox, let folders = try? FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { return [] }
        return folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appending(path: "scheda.json")), let item = try? JSONDecoder().decode(Item.self, from: data) else { return nil }
            return (folder, item)
        }
        .sorted { $0.item.date < $1.item.date }
    }
}
