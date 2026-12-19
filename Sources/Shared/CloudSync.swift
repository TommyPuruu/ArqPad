import Foundation
import SwiftData

/// Sincronizzazione con iCloud (CloudKit), pronta ma spenta.
///
/// Per accenderla, con un account sviluppatore Apple:
/// 1. in project.yml aggiungere le capability iCloud (CloudKit) e Background Modes (notifiche remote)
///    con il contenitore qui sotto;
/// 2. impostare `containerID`.
/// Il modello dei dati segue già le regole di CloudKit (vedi Models.swift).
enum CloudSync {
    /// nil = sincronizzazione spenta. Per accenderla: "iCloud.com.personal.quaderno".
    static let containerID: String? = nil

    static var isEnabled: Bool { containerID != nil }

    static var database: ModelConfiguration.CloudKitDatabase {
        containerID.map { .private($0) } ?? .none
    }

    /// Apre lo schema con CloudKit su un database temporaneo: SwiftData rifiuta i modelli non compatibili.
    static func verifySchema(_ schema: Schema) -> Never {
        let folder = FileManager.default.temporaryDirectory.appending(path: "QuadernoVerificaCloudKit-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = ModelConfiguration("Verifica", schema: schema, url: folder.appending(path: "Verifica.store"),
                                        cloudKitDatabase: .private("iCloud.com.personal.quaderno"))
        do {
            _ = try ModelContainer(for: schema, configurations: config)
            print("CLOUDKIT_OK: lo schema è compatibile con CloudKit")
        } catch {
            print("CLOUDKIT_ERRORE: \(error)")
        }
        try? FileManager.default.removeItem(at: folder)
        exit(0)
    }
}
