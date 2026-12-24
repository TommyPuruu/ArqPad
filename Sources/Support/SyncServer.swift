#if os(macOS)
import CryptoKit
import Foundation
import Network
import SwiftData
import SwiftUI

/// iPad abbinato a questo Mac.
struct PairedDevice: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    var lastSync: Date?
}

/// Lato Mac della sincronizzazione: aspetta l'iPad sulla rete locale, decide cosa scambiare e unisce.
/// Il Mac ricorda per ogni iPad le impronte dell'ultima sincronizzazione (in un file accanto al database).
@Observable
final class SyncServer {
    static let shared = SyncServer()

    private(set) var devices: [PairedDevice] = []
    /// Cosa sta succedendo, per Impostazioni.
    var status: String?
    var isSyncing = false

    // Abbinamento in corso
    var isPairing = false
    var pairingCode: String?
    var pairingDeviceName: String?
    var pairingError: String?

    @ObservationIgnored private var workspace: Workspace?
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var pairingListener: NWListener?
    @ObservationIgnored private var pairingChannel: SyncChannel?
    @ObservationIgnored private var pairingConfirm: CheckedContinuation<Bool, Never>?

    private init() {
        if let data = UserDefaults.standard.data(forKey: SyncConfig.keyPrefix + "Devices"),
           let list = try? JSONDecoder().decode([PairedDevice].self, from: data) {
            devices = list
        }
    }

    private var syncKey: Data {
        if let key = SyncKeychain.load("mac") { return key }
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        SyncKeychain.save(key, for: "mac")
        return key
    }

    private func saveDevices() {
        if let data = try? JSONEncoder().encode(devices) {
            UserDefaults.standard.set(data, forKey: SyncConfig.keyPrefix + "Devices")
        }
    }

    // MARK: Avvio

    /// Da chiamare all'avvio: se c'è almeno un iPad abbinato, il Mac resta in ascolto (costo quasi nullo).
    func start(_ workspace: Workspace) {
        self.workspace = workspace
        if !devices.isEmpty { startListening() }
        #if DEBUG
        // Prove con il database di prova: abbinamento senza clic (il codice si conferma da solo).
        if SyncConfig.testFolder != nil, ProcessInfo.processInfo.arguments.contains("-abbina-automatico") { beginPairing() }
        #endif
    }

    private func startListening() {
        guard listener == nil else { return }
        do {
            let listener = try NWListener(using: SyncTLS.parameters(key: syncKey))
            listener.service = NWListener.Service(name: SyncConfig.testFolder == nil ? Host.current().localizedName ?? "Mac" : "Mac", type: SyncConfig.service,
                                                  txtRecord: NWTXTRecord(["id": SyncConfig.deviceID.uuidString]))
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated { self?.accept(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    if case .failed(let error) = state {
                        self?.status = "Sincronizzazione non disponibile: \(error.localizedDescription)"
                        self?.listener?.cancel()
                        self?.listener = nil
                    }
                }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            status = "Sincronizzazione non disponibile: \(error.localizedDescription)"
        }
    }

    private func stopListening() {
        listener?.cancel()
        listener = nil
    }

    func forget(_ device: PairedDevice) {
        devices.removeAll { $0.id == device.id }
        saveDevices()
        try? FileManager.default.removeItem(at: baseURL(for: device.id))
        try? FileManager.default.removeItem(at: baseURL(for: device.id, study: true))
        if devices.isEmpty {
            // Nessun iPad: la chiave si butta, il prossimo abbinamento ne crea una nuova.
            stopListening()
            SyncKeychain.delete("mac")
        }
    }

    // MARK: Abbinamento

    func beginPairing() {
        cancelPairing()
        pairingError = nil
        isPairing = true
        do {
            let listener = try NWListener(using: SyncTLS.pairingParameters)
            listener.service = NWListener.Service(name: SyncConfig.testFolder == nil ? Host.current().localizedName ?? "Mac" : "Mac", type: SyncConfig.pairingService,
                                                  txtRecord: NWTXTRecord(["id": SyncConfig.deviceID.uuidString]))
            listener.newConnectionHandler = { [weak self] connection in
                MainActor.assumeIsolated {
                    guard let self, self.pairingChannel == nil else { connection.cancel(); return }
                    Task { await self.pair(SyncChannel(connection)) }
                }
            }
            listener.start(queue: .main)
            pairingListener = listener
        } catch {
            pairingError = error.localizedDescription
        }
    }

    func cancelPairing() {
        pairingConfirm?.resume(returning: false)
        pairingConfirm = nil
        pairingListener?.cancel()
        pairingListener = nil
        pairingChannel?.close()
        pairingChannel = nil
        pairingCode = nil
        pairingDeviceName = nil
        isPairing = false
    }

    /// Il codice sul Mac e sull'iPad è lo stesso: si manda la chiave.
    func confirmPairing(_ accepted: Bool) {
        pairingConfirm?.resume(returning: accepted)
        pairingConfirm = nil
    }

    private func pair(_ channel: SyncChannel) async {
        pairingChannel = channel
        defer { if pairingChannel === channel { pairingChannel = nil } }
        do {
            try await channel.start()
            guard case .pairHello(let commitment, let padID, let padName) = try await channel.receive(limit: 64_000) else { throw SyncError.unexpected }
            let mine = Curve25519.KeyAgreement.PrivateKey()
            let macID = SyncConfig.deviceID
            try await channel.send(.pairKey(publicKey: mine.publicKey.rawRepresentation, deviceID: macID,
                                            name: SyncConfig.testFolder == nil ? Host.current().localizedName ?? "Mac" : "Mac"))
            guard case .pairReveal(let padKeyData) = try await channel.receive(limit: 64_000),
                  SyncPairing.commitment(padKeyData, padID: padID) == commitment else { throw SyncError.unexpected }
            let secret = try mine.sharedSecretFromKeyAgreement(with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: padKeyData))
            pairingCode = SyncPairing.code(secret, macID: macID, padID: padID)
            pairingDeviceName = padName
            var accepted: Bool
            #if DEBUG
            if SyncConfig.testFolder != nil, ProcessInfo.processInfo.arguments.contains("-abbina-automatico") {
                accepted = true
            } else {
                accepted = await withCheckedContinuation { pairingConfirm = $0 }
            }
            #else
            accepted = await withCheckedContinuation { pairingConfirm = $0 }
            #endif
            guard accepted else {
                try? await channel.send(.pairRefused)
                channel.close()
                return
            }
            let sealed = try ChaChaPoly.seal(syncKey, using: SyncPairing.wrappingKey(secret, macID: macID, padID: padID))
            try await channel.send(.pairSealed(sealed.combined))
            // L'iPad conferma di aver letto la chiave prima che il Mac lo segni come abbinato.
            guard case .done = try await channel.receive(limit: 64_000) else { throw SyncError.unexpected }
            devices.removeAll { $0.id == padID }
            devices.append(PairedDevice(id: padID, name: padName))
            saveDevices()
            try? FileManager.default.removeItem(at: baseURL(for: padID))
            try? FileManager.default.removeItem(at: baseURL(for: padID, study: true))
            channel.close()
            cancelPairing()
            status = "\(padName) abbinato. Ora puoi sincronizzare dall'iPad."
            startListening()
        } catch {
            channel.close()
            pairingCode = nil
            pairingDeviceName = nil
            if isPairing { pairingError = error.localizedDescription }
        }
    }

    // MARK: Sincronizzazione

    private var folder: URL {
        (SyncConfig.testFolder ?? URL.applicationSupportDirectory).appending(path: "Arqpad Sincronizzazione", directoryHint: .isDirectory)
    }

    /// Impronte dell'ultima sincronizzazione: pagine e, a parte, studio.
    private func baseURL(for device: UUID, study: Bool = false) -> URL {
        folder.appending(path: (study ? "ultima-studio-" : "ultima-") + "\(device.uuidString).plist")
    }

    /// Dopo un ripristino il confronto riparte da zero: le pagine diverse si tengono tutte.
    static func forgetLastSync() {
        let files = (try? FileManager.default.contentsOfDirectory(at: shared.folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.lastPathComponent.hasPrefix("ultima-") { try? FileManager.default.removeItem(at: file) }
    }

    private func loadBase(_ device: UUID, study: Bool = false) -> SyncManifest {
        guard let data = try? Data(contentsOf: baseURL(for: device, study: study)) else { return [:] }
        return (try? PropertyListDecoder().decode(SyncManifest.self, from: data)) ?? [:]
    }

    private func saveBase(_ base: SyncManifest, for device: UUID, study: Bool = false) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try? encoder.encode(base).write(to: baseURL(for: device, study: study), options: [.atomic, .completeFileProtection])
    }

    /// Copia del database prima di scrivere ciò che arriva dall'iPad (ne restano 5).
    private func safetyCopy() throws {
        let root = folder.appending(path: "Copie prima della sincronizzazione", directoryHint: .isDirectory)
        let stamp = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: false).timeSeparator(.omitted))
        let dest = root.appending(path: stamp, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let store = (SyncConfig.testFolder?.appending(path: "Quaderno.store")) ?? BackupManager.storeURL
        try StoreFiles.copy(store, to: dest)
        let old = ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for url in old.dropFirst(5) { try? FileManager.default.removeItem(at: url) }
    }

    private func accept(_ connection: NWConnection) {
        guard !isSyncing, let workspace else { connection.cancel(); return }
        Task { await serve(SyncChannel(connection), workspace: workspace) }
    }

    private func serve(_ channel: SyncChannel, workspace: Workspace) async {
        isSyncing = true
        defer { isSyncing = false; channel.close() }
        let context = workspace.context
        do {
            try await channel.start()
            guard case .hello(let padID, let padName, let version, let padManifest) = try await channel.receive() else { throw SyncError.unexpected }
            guard version == SyncConfig.protocolVersion else {
                try? await channel.send(.failure("Versioni di ArqPad diverse sul Mac e sull'iPad: aggiorna tutte e due."))
                return
            }
            guard devices.contains(where: { $0.id == padID }) else {
                try? await channel.send(.failure("Questo iPad non è più abbinato al Mac. Abbinalo di nuovo."))
                return
            }
            status = "Sincronizzazione con \(padName)…"
            try SyncData.save(context)
            let macManifest = try SyncData.manifest(context)
            // Se una delle due parti non ha più nessuna delle pagine sincronizzate l'ultima volta, l'archivio è ripartito da zero
            // (app reinstallata, database perso): non sono eliminazioni volute, quindi si unisce tutto senza togliere niente.
            let base = loadBase(padID)
            let startOver = [macManifest, padManifest].contains { side in !base.keys.contains { side[$0] != nil } }
            var plan = SyncPlan.make(mac: macManifest, pad: padManifest, base: startOver ? [:] : base)

            // 1. Pagine dall'iPad
            try await channel.send(.request(Array(plan.fromPad)))
            if !plan.fromPad.isEmpty || !plan.deleteOnMac.isEmpty { try safetyCopy() }
            var copiesForPad: [UUID] = []
            let parents = try await SyncStream.receivePages(over: channel, transform: { dto in
                let current = try SyncData.page(dto.id, in: context)
                // Modificata qui anche durante la sincronizzazione: è un conflitto anche se prima non lo era.
                let changedHere = current.map { SyncData.fingerprint($0) != macManifest[dto.id] } ?? false
                guard let current, plan.conflicts.contains(dto.id) || changedHere else { return [dto] }
                if dto.updatedAt >= current.updatedAt {
                    // Vince l'iPad; la versione del Mac resta come copia, anche sull'iPad.
                    let copy = SyncData.conflictCopy(SyncData.export(current), from: "Mac")
                    copiesForPad.append(copy.id)
                    return [dto, copy]
                } else {
                    // Vince il Mac; la versione dell'iPad resta come copia.
                    plan.toPad.insert(dto.id)
                    let copy = SyncData.conflictCopy(dto, from: padName)
                    copiesForPad.append(copy.id)
                    return [copy]
                }
            }, write: { try SyncData.upsert($0, in: context) }, progress: { status = "Ricevute \($0) pagine da \(padName)…" })
            try SyncData.link(parents: parents, in: context)
            // Una pagina eliminata sull'iPad ma modificata qui durante la sincronizzazione resta.
            let deletions = try plan.deleteOnMac.filter { id in try SyncData.page(id, in: context).map { SyncData.fingerprint($0) == macManifest[id] } ?? false }
            try SyncData.delete(Set(deletions), in: context)

            // 2. Pagine per l'iPad: prima i genitori, così l'iPad le collega subito.
            let outgoing = Array(plan.toPad.union(copiesForPad))
            try await SyncStream.sendPages(outgoing, lookup: { try SyncData.page($0, in: context) }, over: channel,
                                           progress: { status = "Inviate \($0) di \(outgoing.count) pagine a \(padName)…" })
            try await channel.send(.pagesDone)
            try await channel.send(.finish(delete: Array(plan.deleteOnPad)))

            // Studio: materie e materiali. Se tutti e due li hanno cambiati vince il più recente (la materia del Mac).
            guard case .studyHello(let padStudy) = try await channel.receive() else { throw SyncError.unexpected }
            let macStudy = try SyncStudy.manifest(context)
            var studyPlan = SyncPlan.make(mac: macStudy, pad: padStudy, base: startOver ? [:] : loadBase(padID, study: true))
            try await channel.send(.studyRequest(Array(studyPlan.fromPad)))
            if !studyPlan.fromPad.isEmpty || !studyPlan.deleteOnMac.isEmpty { try safetyCopy() }
            let studyIn = try await SyncStudy.receive(over: channel).filter { record in
                guard studyPlan.conflicts.contains(record.id), let mine = try SyncStudy.export(record.id, in: context) else { return true }
                if !record.isSubject && record.updatedAt >= mine.updatedAt { return true }
                studyPlan.toPad.insert(record.id)
                return false
            }
            try SyncStudy.upsert(studyIn, in: context)
            try SyncStudy.delete(studyPlan.deleteOnMac, in: context)
            try await SyncStudy.send(Array(studyPlan.toPad), from: context, over: channel)
            try await channel.send(.studyFinish(delete: Array(studyPlan.deleteOnPad)))
            guard case .studyFinal(let padStudyFinal) = try await channel.receive() else { throw SyncError.unexpected }
            let macStudyFinal = try SyncStudy.manifest(context)
            saveBase(macStudyFinal.filter { padStudyFinal[$0.key] == $0.value }, for: padID, study: true)

            // 3. Le impronte uguali da tutte e due le parti diventano il punto di partenza della prossima volta.
            guard case .done(let padFinal) = try await channel.receive() else { throw SyncError.unexpected }
            try SyncData.save(context)
            let macFinal = try SyncData.manifest(context)
            saveBase(macFinal.filter { padFinal[$0.key] == $0.value }, for: padID)
            // Cercato di nuovo: nel frattempo l'iPad può essere stato tolto da Impostazioni.
            if let index = devices.firstIndex(where: { $0.id == padID }) {
                devices[index].lastSync = Date()
                devices[index].name = padName
            }
            saveDevices()
            let received = plan.fromPad.count + deletions.count + studyIn.count + studyPlan.deleteOnMac.count
            let sent = outgoing.count + plan.deleteOnPad.count + studyPlan.toPad.count + studyPlan.deleteOnPad.count
            status = received + sent == 0
                ? "\(padName) è già aggiornato."
                : "Sincronizzato con \(padName): \(received) modifiche ricevute, \(sent) inviate."
            if received > 0 { workspace.didSync() }
        } catch {
            status = "Sincronizzazione interrotta: \(error.localizedDescription)"
            try? await channel.send(.failure("Il Mac ha interrotto la sincronizzazione: \(error.localizedDescription)"))
        }
    }
}

/// Impostazioni → iPad.
struct SyncSettingsSection: View {
    private var server = SyncServer.shared

    var body: some View {
        Section {
            if server.devices.isEmpty {
                Text("Nessun iPad abbinato.").foregroundStyle(.secondary)
            }
            ForEach(server.devices) { device in
                LabeledContent {
                    Button("Dimentica", role: .destructive) { server.forget(device) }
                } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text(device.name)
                            Text(device.lastSync.map { "Ultima sincronizzazione \($0.formatted(.relative(presentation: .named)))" } ?? "Mai sincronizzato")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "ipad.landscape")
                    }
                }
            }
            if server.isSyncing {
                HStack { ProgressView().controlSize(.small); Text(server.status ?? "Sincronizzazione…") }
            } else if let status = server.status {
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
            Button("Abbina un iPad…") { server.beginPairing() }
                .sheet(isPresented: Binding(get: { server.isPairing }, set: { if !$0 { server.cancelPairing() } })) {
                    SyncPairingSheet()
                }
        } header: {
            Text("Sincronizzazione con iPad")
        } footer: {
            SettingsNote("Mac e iPad si scambiano le pagine sulla stessa rete Wi-Fi, senza iCloud: tocca Sincronizza sull'iPad con ArqPad aperto anche qui. Il collegamento è cifrato e prima di ogni sincronizzazione il Mac fa una copia del database. Se una pagina è stata cambiata su tutti e due, restano entrambe le versioni.")
        }
    }
}

struct SyncPairingSheet: View {
    private var server = SyncServer.shared

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "ipad.and.arrow.forward")
                .font(.system(size: 40))
                .foregroundStyle(.tint)
            if let code = server.pairingCode {
                Text("Abbinare \(server.pairingDeviceName ?? "l'iPad")?").font(.title2.bold())
                Text("Controlla che sull'iPad compaia lo stesso codice.")
                    .foregroundStyle(.secondary)
                Text(code)
                    .font(.system(size: 40, weight: .semibold, design: .rounded).monospacedDigit())
                    .textSelection(.disabled)
                HStack {
                    Button("Non coincide", role: .cancel) { server.confirmPairing(false) }
                    Button("Il codice coincide") { server.confirmPairing(true) }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.glassProminent)
                }
            } else {
                Text("Abbina un iPad").font(.title2.bold())
                Text("Sull'iPad apri ArqPad, tocca il pulsante di sincronizzazione in alto nella barra laterale e scegli questo Mac. Tieni Mac e iPad sulla stessa rete Wi-Fi.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let error = server.pairingError {
                    Text(error).foregroundStyle(.red).font(.footnote)
                } else {
                    ProgressView().controlSize(.small)
                }
                Button("Annulla", role: .cancel) { server.cancelPairing() }
            }
        }
        .padding(28)
        .frame(width: 400)
    }
}
#endif
