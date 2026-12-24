#if os(macOS)
import Foundation
import SQLite3

/// Il database su disco è fatto di più file: `Quaderno.store`, i due file di lavoro di SQLite (-wal e -shm) e la cartella
/// nascosta `.Quaderno_SUPPORT`, dove SwiftData mette foto, PDF, registrazioni e disegni più grandi.
/// Qui si copiano e si sostituiscono sempre tutti insieme.
nonisolated enum StoreFiles {
    struct Failure: LocalizedError {
        var errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }

    private static let suffixes = ["-shm", "-wal", ""]
    private static var fm: FileManager { .default }

    static func support(of store: URL) -> URL {
        store.deletingLastPathComponent()
            .appending(path: ".\(store.deletingPathExtension().lastPathComponent)_SUPPORT", directoryHint: .isDirectory)
    }

    /// Copia completa in una cartella, anche ad app aperta.
    static func copy(_ store: URL, to folder: URL) throws {
        let dest = folder.appending(path: store.lastPathComponent)
        try copyDatabase(from: store, to: dest)
        try addFiles(from: support(of: store), to: support(of: dest))
    }

    /// Sostituisce il database con quello di un backup. Da chiamare ad app appena avviata, prima di aprirlo.
    /// Prima si prepara e si controlla la copia, poi si salva quello attuale in `saved`, e solo alla fine si scambiano:
    /// se qualcosa non riesce resta tutto com'era.
    static func restore(_ backup: URL, over store: URL, saving saved: URL) throws {
        let ready = work("ripristino", store), replaced = work("sostituito", store)
        try? fm.removeItem(at: ready)
        try fm.createDirectory(at: ready, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: ready) }
        let fresh = ready.appending(path: store.lastPathComponent)
        try copyDatabase(from: backup, to: fresh)

        let current = suffixes.map { URL(filePath: store.path + $0) }.filter { fm.fileExists(atPath: $0.path) }
        do {
            try fm.createDirectory(at: saved, withIntermediateDirectories: true)
            // Copia dei file così come sono: funziona anche se il database attuale è rovinato.
            for file in current { try fm.copyItem(at: file, to: saved.appending(path: file.lastPathComponent)) }
            try addFiles(from: support(of: store), to: support(of: saved.appending(path: store.lastPathComponent)))
        } catch {
            try? fm.removeItem(at: saved)
            throw error
        }

        // I file grandi hanno nomi unici e non cambiano mai: si aggiungono quelli del backup senza togliere gli altri.
        // Così tornano anche con i backup vecchi, che non li contenevano, se sono ancora sul Mac.
        try addFiles(from: support(of: backup), to: support(of: store))

        try fm.createDirectory(at: replaced, withIntermediateDirectories: true)
        do {
            for file in current { try fm.moveItem(at: file, to: replaced.appending(path: file.lastPathComponent)) }
            try fm.moveItem(at: fresh, to: store)
        } catch {
            try recover(store)
            throw error
        }
        try? fm.removeItem(at: replaced)
    }

    /// Se l'app si è chiusa a metà di uno scambio, rimette a posto il database di prima.
    static func recover(_ store: URL) throws {
        let replaced = work("sostituito", store)
        guard fm.fileExists(atPath: replaced.path) else { return }
        // Il file principale si sposta per ultimo: se è di là e qui ce n'è uno, lo scambio era finito.
        let swapped = fm.fileExists(atPath: replaced.appending(path: store.lastPathComponent).path)
        if !(swapped && fm.fileExists(atPath: store.path)) {
            for suffix in suffixes.reversed() {
                let old = replaced.appending(path: store.lastPathComponent + suffix), home = URL(filePath: store.path + suffix)
                guard fm.fileExists(atPath: old.path) else { continue }
                try? fm.removeItem(at: home)
                try fm.moveItem(at: old, to: home)
            }
        }
        try fm.removeItem(at: replaced)
    }

    /// Cartella di lavoro accanto al database (stesso disco: gli spostamenti sono immediati).
    private static func work(_ name: String, _ store: URL) -> URL {
        store.deletingLastPathComponent().appending(path: "\(store.lastPathComponent)-\(name)", directoryHint: .isDirectory)
    }

    /// Copia i file che nella destinazione non ci sono ancora.
    private static func addFiles(from source: URL, to dest: URL) throws {
        guard fm.fileExists(atPath: source.path) else { return }
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        for item in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isDirectoryKey]) {
            let target = dest.appending(path: item.lastPathComponent)
            if try item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                try addFiles(from: item, to: target)
            } else if !fm.fileExists(atPath: target.path) {
                // Tolto dall'app proprio adesso: non serve più.
                do { try fm.copyItem(at: item, to: target) } catch where !fm.fileExists(atPath: item.path) { continue }
            }
        }
    }

    /// Copia coerente anche ad app aperta (API di backup di SQLite), controllata prima di considerarla buona.
    private static func copyDatabase(from source: URL, to dest: URL) throws {
        var src: OpaquePointer?
        var dst: OpaquePointer?
        defer { sqlite3_close(src); sqlite3_close(dst) }
        guard sqlite3_open_v2(source.path, &src, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_open(dest.path, &dst) == SQLITE_OK,
              let backup = sqlite3_backup_init(dst, "main", src, "main") else {
            throw Failure("non riesco a leggere il database.")
        }
        var step = sqlite3_backup_step(backup, -1)
        // Occupato per un attimo da un salvataggio: si riprova per due secondi al massimo.
        for _ in 0..<40 where step == SQLITE_BUSY || step == SQLITE_LOCKED {
            sqlite3_sleep(50)
            step = sqlite3_backup_step(backup, -1)
        }
        sqlite3_backup_finish(backup)
        if step == SQLITE_NOTADB || step == SQLITE_CORRUPT { throw Failure("il database è danneggiato.") }
        guard step == SQLITE_DONE else { throw Failure("la copia del database si è interrotta (codice \(step)).") }

        var check: OpaquePointer?
        defer { sqlite3_finalize(check) }
        guard sqlite3_prepare_v2(dst, "SELECT count(*) FROM sqlite_master WHERE name = 'Z_METADATA'", -1, &check, nil) == SQLITE_OK,
              sqlite3_step(check) == SQLITE_ROW, sqlite3_column_int(check, 0) == 1 else {
            throw Failure("il file non contiene un archivio di ArqPad.")
        }
        var quick: OpaquePointer?
        defer { sqlite3_finalize(quick) }
        guard sqlite3_prepare_v2(dst, "PRAGMA quick_check(1)", -1, &quick, nil) == SQLITE_OK, sqlite3_step(quick) == SQLITE_ROW,
              let answer = sqlite3_column_text(quick, 0), String(cString: answer) == "ok" else {
            throw Failure("il database è danneggiato.")
        }
    }
}
#endif
