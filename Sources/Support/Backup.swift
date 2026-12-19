#if os(macOS)
import AppKit
import Foundation
import SQLite3
import SwiftData

/// Backup su disco: una copia completa del database (per ripristinare tutto)
/// più tutte le pagine in Markdown (leggibili anche senza Quaderno).
@Observable
final class BackupManager {
    static let shared = BackupManager()

    private let defaults = UserDefaults.standard
    var isRunning = false
    var lastError: String?

    /// Cartella scelta in Impostazioni (anche su un disco esterno).
    var folderPath: String? {
        get { access(keyPath: \.folderPath); return defaults.string(forKey: "backupFolder") }
        set { withMutation(keyPath: \.folderPath) { defaults.set(newValue, forKey: "backupFolder") } }
    }

    var automatic: Bool {
        get { access(keyPath: \.automatic); return defaults.object(forKey: "backupAutomatic") as? Bool ?? true }
        set { withMutation(keyPath: \.automatic) { defaults.set(newValue, forKey: "backupAutomatic") } }
    }

    /// Quante copie tenere: le più vecchie si eliminano.
    var keep: Int {
        get { access(keyPath: \.keep); return defaults.object(forKey: "backupKeep") as? Int ?? 10 }
        set { withMutation(keyPath: \.keep) { defaults.set(newValue, forKey: "backupKeep") } }
    }

    var lastBackup: Date? {
        get { access(keyPath: \.lastBackup); return defaults.object(forKey: "backupLast") as? Date }
        set { withMutation(keyPath: \.lastBackup) { defaults.set(newValue, forKey: "backupLast") } }
    }

    static var storeURL: URL {
        URL.applicationSupportDirectory.appending(path: "Quaderno.store")
    }

    private static let prefix = "Quaderno "
    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return f
    }()

    // MARK: Backup

    /// Backup automatico: al massimo uno al giorno (o forzato, per esempio alla chiusura).
    func runAutomaticIfNeeded(_ workspace: Workspace, minimumInterval: TimeInterval = 24 * 3600) {
        // Con il database di prova della sincronizzazione i backup automatici restano spenti.
        guard automatic, folderPath != nil, SyncConfig.testFolder == nil else { return }
        if let last = lastBackup, Date().timeIntervalSince(last) < minimumInterval { return }
        backupNow(workspace)
    }

    /// Backup quotidiano mentre si lavora: la copia del database sta fuori dal thread principale e le pagine si scrivono
    /// poche alla volta, così chi sta scrivendo non si accorge di nulla.
    func runAutomaticInBackground(_ workspace: Workspace) async {
        guard automatic, let folderPath, SyncConfig.testFolder == nil, !isRunning else { return }
        if let last = lastBackup, Date().timeIntervalSince(last) < 24 * 3600 { return }
        isRunning = true
        defer { isRunning = false }
        workspace.save()
        let root = URL(filePath: folderPath), dest = root.appending(path: Self.prefix + Self.dateFormat.string(from: Date()))
        let store = Self.storeURL
        do {
            try await Task.detached(priority: .utility) {
                try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                try Self.sqliteCopy(from: store, to: dest.appending(path: "Quaderno.store"))
            }.value
            for (index, file) in try markdownFiles(workspace, in: dest.appending(path: "Pagine")).enumerated() {
                if index % 5 == 4 { try await Task.sleep(for: .milliseconds(15)) }
                guard let page = workspace.page(with: file.id) else { continue }
                try workspace.markdown(of: page).write(to: file.url, atomically: true, encoding: .utf8)
            }
            try Self.readme.write(to: dest.appending(path: "LEGGIMI.txt"), atomically: true, encoding: .utf8)
            lastBackup = Date()
            lastError = nil
            prune(in: root)
        } catch {
            try? FileManager.default.removeItem(at: dest)
            lastError = "Backup non riuscito: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func backupNow(_ workspace: Workspace) -> URL? {
        guard let folderPath else { lastError = "Scegli prima una cartella per i backup."; return nil }
        isRunning = true
        defer { isRunning = false }
        workspace.save()
        let root = URL(filePath: folderPath)
        let name = Self.prefix + Self.dateFormat.string(from: Date())
        let dest = root.appending(path: name)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dest, withIntermediateDirectories: true)
            // Copia coerente del database anche ad app aperta (API di backup di SQLite).
            try Self.sqliteCopy(from: Self.storeURL, to: dest.appending(path: "Quaderno.store"))
            try writeMarkdown(workspace, to: dest.appending(path: "Pagine"))
            try Self.readme.write(to: dest.appending(path: "LEGGIMI.txt"), atomically: true, encoding: .utf8)
            lastBackup = Date()
            lastError = nil
            prune(in: root)
            return dest
        } catch {
            try? fm.removeItem(at: dest)
            lastError = "Backup non riuscito: \(error.localizedDescription)"
            return nil
        }
    }

    /// Backup presenti nella cartella, dal più recente.
    func backups() -> [URL] {
        guard let folderPath else { return [] }
        let items = (try? FileManager.default.contentsOfDirectory(at: URL(filePath: folderPath), includingPropertiesForKeys: nil)) ?? []
        return items
            .filter { $0.lastPathComponent.hasPrefix(Self.prefix) && FileManager.default.fileExists(atPath: $0.appending(path: "Quaderno.store").path) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private func prune(in root: URL) {
        let list = backups()
        guard list.count > keep else { return }
        for old in list.dropFirst(max(1, keep)) {
            try? FileManager.default.trashItem(at: old, resultingItemURL: nil)
        }
    }

    /// Ogni spazio è una cartella, ogni pagina un file .md dentro la cartella del genitore.
    private func writeMarkdown(_ workspace: Workspace, to root: URL) throws {
        for file in try markdownFiles(workspace, in: root) {
            guard let page = workspace.page(with: file.id) else { continue }
            try workspace.markdown(of: page).write(to: file.url, atomically: true, encoding: .utf8)
        }
    }

    /// Crea le cartelle e dice dove va ogni pagina.
    private func markdownFiles(_ workspace: Workspace, in root: URL) throws -> [(id: UUID, url: URL)] {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let pages = workspace.allPagesEverywhere().filter { !$0.isEffectivelyTrashed && !$0.isDatabaseTemplate }
        var used = Set<String>(), files: [(id: UUID, url: URL)] = []
        for page in pages where !page.isTeamspace {
            var folder = root
            folder.append(path: Self.safe(page.teamspace?.displayTitle ?? "Personale"))
            for ancestor in page.pathAncestors { folder.append(path: Self.safe(ancestor.displayTitle)) }
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let base = Self.safe(page.displayTitle)
            var file = folder.appending(path: base + ".md")
            var n = 2
            while used.contains(file.path) { file = folder.appending(path: "\(base) \(n).md"); n += 1 }
            used.insert(file.path)
            files.append((page.id, file))
        }
        return files
    }

    private static var readme: String {
        "Backup di ArqPad del \(Date().formatted(date: .long, time: .shortened)).\n\n"
            + "Quaderno.store: tutto il contenuto, da ripristinare con Impostazioni → Backup → Ripristina.\n"
            + "Pagine: le pagine in Markdown, leggibili con qualsiasi editor di testo.\n"
    }

    private static func safe(_ name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Un titolo come ".." porterebbe fuori dalla cartella del backup.
        let dots = cleaned.allSatisfy { $0 == "." }
        return String((dots ? "Senza titolo" : cleaned).prefix(80))
    }

    nonisolated static func sqliteCopy(from source: URL, to dest: URL) throws {
        var src: OpaquePointer?
        var dst: OpaquePointer?
        defer { sqlite3_close(src); sqlite3_close(dst) }
        guard sqlite3_open_v2(source.path, &src, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_open(dest.path, &dst) == SQLITE_OK,
              let backup = sqlite3_backup_init(dst, "main", src, "main") else {
            throw NSError(domain: "Backup", code: 1, userInfo: [NSLocalizedDescriptionKey: "impossibile leggere il database"])
        }
        let step = sqlite3_backup_step(backup, -1)
        sqlite3_backup_finish(backup)
        guard step == SQLITE_DONE else {
            throw NSError(domain: "Backup", code: Int(step), userInfo: [NSLocalizedDescriptionKey: "copia del database interrotta"])
        }
    }

    // MARK: Ripristino

    /// Il ripristino avviene al prossimo avvio, prima di aprire il database.
    func scheduleRestore(from backup: URL) {
        defaults.set(backup.path, forKey: "backupPendingRestore")
        let app = Bundle.main.bundleURL
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        // Riapre Quaderno appena questa istanza si è chiusa.
        let task = Process()
        task.executableURL = URL(filePath: "/bin/sh")
        // Il percorso è un parametro, non testo del comando: un nome di cartella strano non può eseguire nulla.
        task.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "arqpad",
                          String(ProcessInfo.processInfo.processIdentifier), app.path]
        try? task.run()
        NSApp.terminate(nil)
    }

    /// Da chiamare all'avvio, prima di creare il ModelContainer.
    /// Il database attuale non si cancella: finisce nella cartella dei backup come "Prima del ripristino".
    static func applyPendingRestore() {
        let defaults = UserDefaults.standard
        guard let path = defaults.string(forKey: "backupPendingRestore") else { return }
        defaults.removeObject(forKey: "backupPendingRestore")
        let fm = FileManager.default
        let backupStore = URL(filePath: path).appending(path: "Quaderno.store")
        guard fm.fileExists(atPath: backupStore.path) else { return }
        let parent = URL(filePath: path).deletingLastPathComponent()
        let saved = parent.appending(path: "Prima del ripristino " + dateFormat.string(from: Date()))
        try? fm.createDirectory(at: saved, withIntermediateDirectories: true)
        for suffix in ["", "-shm", "-wal"] {
            let file = URL(filePath: storeURL.path + suffix)
            if fm.fileExists(atPath: file.path) {
                try? fm.moveItem(at: file, to: saved.appending(path: "Quaderno.store" + suffix))
            }
        }
        try? fm.copyItem(at: backupStore, to: storeURL)
    }
}
#endif
