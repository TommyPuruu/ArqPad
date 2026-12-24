import SwiftData
import SwiftUI

@main
struct QuadernoPadApp: App {
    let container: ModelContainer
    @State private var store: PadStore
    @Environment(\.scenePhase) private var phase

    init() {
        let schema = Schema([Page.self, Block.self, StudyItem.self, Subject.self, TutorChat.self])
        let configuration = ModelConfiguration("Quaderno", schema: schema, cloudKitDatabase: CloudSync.database)
        do {
            container = try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("Impossibile aprire il database: \(error)")
        }
        _store = State(initialValue: PadStore(context: container.mainContext))
    }

    var body: some Scene {
        WindowGroup {
            PadRootView()
                .environment(store)
                // Come in Note: pulsanti delle barre e menu bianchi (neri nel tema chiaro).
                // Il giallo resta dentro la pagina e nell'elenco (cursore, spunte, selezione): PadAccent.
                .tint(Color(.label))
                .onOpenURL { store.handle($0) }
                .onChange(of: phase, initial: true) { _, phase in
                    // Aprendo si raccoglie quello che è arrivato da Condividi; lasciando si aggiornano i widget.
                    if phase == .active { store.collectShared() }
                    if phase == .background { ShareInbox.publish(store.context) }
                }
        }
        .modelContainer(container)
    }
}
