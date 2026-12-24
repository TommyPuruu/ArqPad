import CryptoKit
import Network
import SwiftData
import SwiftUI

/// Mac trovato sulla rete locale.
struct PadFoundMac: Identifiable, Hashable {
    var id: UUID
    var name: String
    var endpoint: NWEndpoint
}

/// Lato iPad della sincronizzazione: trova il Mac abbinato, manda le impronte e scambia le pagine.
/// La ricerca sulla rete parte solo quando serve (abbinamento o "Sincronizza"), per non consumare batteria.
@Observable
final class PadSync {
    static let shared = PadSync()

    private(set) var macID: UUID?
    private(set) var macName: String?
    private(set) var lastSync: Date?
    var status: String?
    var error: String?
    var isWorking = false

    // Abbinamento
    private(set) var found: [PadFoundMac] = []
    var pairingCode: String?
    var isBrowsing = false

    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        macID = defaults.string(forKey: "syncMacID").flatMap(UUID.init(uuidString:))
        macName = defaults.string(forKey: "syncMacName")
        lastSync = defaults.object(forKey: "syncLast") as? Date
        if macID != nil, SyncKeychain.load("pad") == nil { macID = nil }
    }

    var isPaired: Bool { macID != nil }

    private var deviceName: String { UIDevice.current.name }

    // MARK: Ricerca

    func browse(_ service: String) {
        stopBrowsing()
        found = []
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: service, domain: nil), using: NWParameters())
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                self?.found = results.compactMap { result in
                    guard case .service(let name, _, _, _) = result.endpoint,
                          case .bonjour(let txt) = result.metadata,
                          let raw = txt["id"], let id = UUID(uuidString: raw) else { return nil }
                    return PadFoundMac(id: id, name: name, endpoint: result.endpoint)
                }
                .sorted { $0.name < $1.name }
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                if case .failed(let error) = state { self?.error = "Ricerca sulla rete non riuscita: \(error.localizedDescription)" }
            }
        }
        browser.start(queue: .main)
        self.browser = browser
        isBrowsing = true
    }

    func stopBrowsing() {
        browser?.cancel()
        browser = nil
        isBrowsing = false
    }

    // MARK: Abbinamento

    func pair(with mac: PadFoundMac) async {
        error = nil
        isWorking = true
        defer { isWorking = false; pairingCode = nil }
        let channel = SyncChannel(NWConnection(to: mac.endpoint, using: SyncTLS.pairingParameters))
        defer { channel.close() }
        do {
            try await channel.start()
            let mine = Curve25519.KeyAgreement.PrivateKey()
            let padID = SyncConfig.deviceID
            try await channel.send(.pairHello(commitment: SyncPairing.commitment(mine.publicKey.rawRepresentation, padID: padID), deviceID: padID, name: deviceName))
            guard case .pairKey(let macKeyData, let macID, let name) = try await channel.receive(limit: 64_000) else { throw SyncError.unexpected }
            try await channel.send(.pairReveal(publicKey: mine.publicKey.rawRepresentation))
            let secret = try mine.sharedSecretFromKeyAgreement(with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: macKeyData))
            pairingCode = SyncPairing.code(secret, macID: macID, padID: padID)
            status = "Conferma sul Mac che il codice è lo stesso."
            // Il Mac aspetta la conferma: nessun limite di tempo qui, chi abbina sta guardando i due schermi.
            switch try await channel.receive(limit: 64_000) {
            case .pairSealed(let sealed):
                let box = try ChaChaPoly.SealedBox(combined: sealed)
                let key = try ChaChaPoly.open(box, using: SyncPairing.wrappingKey(secret, macID: macID, padID: padID))
                SyncKeychain.save(key, for: "pad")
                try await channel.send(.done(manifest: [:]))
                defaults.set(macID.uuidString, forKey: "syncMacID")
                defaults.set(name, forKey: "syncMacName")
                defaults.removeObject(forKey: "syncLast")
                self.macID = macID
                macName = name
                lastSync = nil
                status = "Abbinato a \(name)."
                stopBrowsing()
            case .pairRefused:
                throw SyncError.refused
            default:
                throw SyncError.unexpected
            }
        } catch {
            status = nil
            self.error = error.localizedDescription
        }
    }

    func forget() {
        SyncKeychain.delete("pad")
        for key in ["syncMacID", "syncMacName", "syncLast"] { defaults.removeObject(forKey: key) }
        macID = nil
        macName = nil
        lastSync = nil
        status = nil
    }

    // MARK: Sincronizzazione

    /// Trova il Mac abbinato sulla rete (al massimo qualche secondo).
    private func locateMac() async throws -> NWEndpoint {
        guard let macID else { throw SyncError.notPaired }
        browse(SyncConfig.service)
        defer { stopBrowsing() }
        for _ in 0..<40 {
            if let mac = found.first(where: { $0.id == macID }) { return mac.endpoint }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw SyncError.remote("\(macName ?? "Il Mac") non si trova sulla rete. Apri ArqPad sul Mac e controlla che Mac e iPad siano sulla stessa rete Wi-Fi.")
    }

    func sync(_ store: PadStore) async {
        guard !isWorking, let key = SyncKeychain.load("pad") else { return }
        error = nil
        isWorking = true
        defer { isWorking = false }
        // Si smette di scrivere: quello che arriva dal Mac non deve scontrarsi con una modifica a metà.
        store.focus(nil)
        store.inkMode = false
        let context = store.context
        do {
            try SyncData.save(context)
            status = "Ricerca di \(macName ?? "Mac")…"
            let endpoint = try await locateMac()
            let channel = SyncChannel(NWConnection(to: endpoint, using: SyncTLS.parameters(key: key)))
            defer { channel.close() }
            try await channel.start()
            status = "Confronto delle pagine…"
            try await channel.send(.hello(deviceID: SyncConfig.deviceID, name: deviceName, version: SyncConfig.protocolVersion,
                                          manifest: try SyncData.manifest(context)))
            guard case .request(let wanted) = try await channel.receive() else { throw SyncError.unexpected }
            try await SyncStream.sendPages(wanted, lookup: { try SyncData.page($0, in: context) }, over: channel,
                                           progress: { status = "Inviate \($0) di \(wanted.count) pagine…" })
            try await channel.send(.pagesDone)
            let parents = try await SyncStream.receivePages(over: channel, write: { try SyncData.upsert($0, in: context) },
                                                            progress: { status = "Ricevute \($0) pagine…" })
            try SyncData.link(parents: parents, in: context)
            guard case .finish(let deleted) = try await channel.receive() else { throw SyncError.unexpected }
            try SyncData.delete(Set(deleted), in: context)
            // Studio: materie e materiali, con lo stesso confronto delle pagine.
            status = "Confronto dello studio…"
            try await channel.send(.studyHello(try SyncStudy.manifest(context)))
            guard case .studyRequest(let wantedStudy) = try await channel.receive() else { throw SyncError.unexpected }
            try await SyncStudy.send(wantedStudy, from: context, over: channel)
            let studyIn = try await SyncStudy.receive(over: channel)
            try SyncStudy.upsert(studyIn, in: context)
            guard case .studyFinish(let studyDeleted) = try await channel.receive() else { throw SyncError.unexpected }
            try SyncStudy.delete(Set(studyDeleted), in: context)
            try await channel.send(.studyFinal(try SyncStudy.manifest(context)))
            try await channel.send(.done(manifest: try SyncData.manifest(context)))
            lastSync = Date()
            defaults.set(lastSync, forKey: "syncLast")
            let received = parents.count + deleted.count + studyIn.count + studyDeleted.count
            status = received + wanted.count + wantedStudy.count == 0
                ? "Tutto aggiornato."
                : "Sincronizzato: \(received) modifiche ricevute dal Mac, \(wanted.count + wantedStudy.count) inviate."
            store.didSync()
        } catch {
            status = nil
            self.error = error.localizedDescription
            store.didSync()
        }
    }
}

/// Foglio della sincronizzazione: abbinamento la prima volta, poi "Sincronizza ora".
struct PadSyncSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PadSyncList()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        PadDoneButton { dismiss() }.disabled(PadSync.shared.isWorking)
                    }
                }
        }
    }
}

/// Il contenuto, nel suo foglio o dentro le Impostazioni.
struct PadSyncList: View {
    @Environment(PadStore.self) private var store
    private var sync = PadSync.shared

    var body: some View {
        List {
            if sync.isPaired {
                pairedSection
            } else {
                pairingSection
            }
            if let error = sync.error {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
            }
        }
        .navigationTitle("Sincronizza con il Mac")
        .navigationBarTitleDisplayMode(.inline)
        // Mentre lavora non si esce a metà.
        .navigationBarBackButtonHidden(sync.isWorking)
        .interactiveDismissDisabled(sync.isWorking)
        .onAppear { if !sync.isPaired { sync.browse(SyncConfig.pairingService) } }
        .onDisappear { sync.stopBrowsing() }
    }

    private var pairedSection: some View {
        Group {
            Section {
                LabeledContent {
                    Text(sync.lastSync.map { $0.formatted(.relative(presentation: .named)) } ?? "Mai")
                } label: {
                    Label(sync.macName ?? "Mac", systemImage: "macbook")
                }
                Button {
                    Task { await sync.sync(store) }
                } label: {
                    HStack {
                        Label("Sincronizza ora", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        if sync.isWorking { ProgressView() }
                    }
                }
                .disabled(sync.isWorking)
                if let status = sync.status {
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("Tieni ArqPad aperto anche sul Mac, sulla stessa rete Wi-Fi. Se una pagina è stata cambiata sia qui sia sul Mac, restano tutte e due le versioni.")
            }
            Section {
                Button("Dimentica questo Mac", role: .destructive) { sync.forget(); sync.browse(SyncConfig.pairingService) }
                    .disabled(sync.isWorking)
            }
        }
    }

    private var pairingSection: some View {
        Section {
            if let code = sync.pairingCode {
                VStack(spacing: 10) {
                    Text("Codice di abbinamento").font(.headline)
                    Text(code).font(.system(size: 44, weight: .semibold, design: .rounded).monospacedDigit())
                    Text("Sul Mac deve comparire lo stesso codice: se coincide, conferma sul Mac.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            } else if sync.found.isEmpty {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Ricerca dei Mac sulla rete…").foregroundStyle(.secondary)
                }
            } else {
                ForEach(sync.found) { mac in
                    Button {
                        Task { await sync.pair(with: mac) }
                    } label: {
                        HStack {
                            Label(mac.name, systemImage: "macbook")
                            Spacer()
                            if sync.isWorking { ProgressView() }
                        }
                    }
                    .disabled(sync.isWorking)
                }
            }
        } header: {
            Text("Abbina un Mac")
        } footer: {
            Text("Sul Mac apri ArqPad → Impostazioni → iPad → Abbina un iPad. Mac e iPad devono essere sulla stessa rete Wi-Fi. Il collegamento è cifrato con una chiave che hanno solo questi due dispositivi.")
        }
    }
}
