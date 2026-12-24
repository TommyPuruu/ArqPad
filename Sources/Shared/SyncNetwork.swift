import CryptoKit
import Foundation
import Network
import Security

// Sincronizzazione Mac ↔ iPad, parte di rete (comune alle due app).
//
// Sicurezza:
// - Abbinamento (una volta sola): i due dispositivi si scambiano chiavi pubbliche Curve25519 e
//   calcolano lo stesso segreto; da questo nasce un codice di 6 cifre mostrato su tutti e due gli schermi.
//   Se i codici coincidono nessuno si è messo in mezzo; allora il Mac manda la chiave di
//   sincronizzazione (32 byte casuali) cifrata con ChaChaPoly usando il segreto comune.
// - Sincronizzazione: TLS con chiave condivisa (PSK) uguale alla chiave di sincronizzazione.
//   Chi non ha la chiave non riesce nemmeno ad aprire il collegamento. La chiave sta nel Portachiavi.

enum SyncConfig {
    /// Servizio Bonjour della sincronizzazione (TLS) e dell'abbinamento.
    static let service = "_arqpad._tcp"
    static let pairingService = "_arqpad-pair._tcp"
    /// 2: anche materie e materiali di studio.
    static let protocolVersion = 2
    /// Pagine per gruppo quando si scrivono quelle arrivate.
    static let batchSize = 25

    /// Prove sul Mac: `-archivio-prova <cartella>` usa un database e uno stato di sincronizzazione a parte.
    static let testFolder: URL? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-archivio-prova"), i + 1 < args.count else { return nil }
        return URL(filePath: args[i + 1], directoryHint: .isDirectory)
    }()

    static var keyPrefix: String { testFolder == nil ? "sync" : "syncProva" }

    /// Identità di questo dispositivo, inventata la prima volta.
    static var deviceID: UUID {
        let key = keyPrefix + "DeviceID"
        if let raw = UserDefaults.standard.string(forKey: key), let id = UUID(uuidString: raw) { return id }
        let id = UUID()
        UserDefaults.standard.set(id.uuidString, forKey: key)
        return id
    }
}

// MARK: Messaggi

nonisolated enum SyncMessage: Codable, Sendable {
    // Abbinamento
    /// L'iPad manda prima solo l'impronta della sua chiave, e la chiave dopo aver visto quella del Mac.
    case pairHello(commitment: Data, deviceID: UUID, name: String)
    case pairReveal(publicKey: Data)
    case pairKey(publicKey: Data, deviceID: UUID, name: String)
    case pairSealed(Data)
    case pairRefused
    // Sincronizzazione
    case hello(deviceID: UUID, name: String, version: Int, manifest: SyncManifest)
    case request([UUID])
    case page(SyncPage)
    case pagesDone
    case finish(delete: [UUID])
    case done(manifest: SyncManifest)
    // Studio, dopo le pagine: impronte dell'iPad, record chiesti dal Mac, record, fine, eliminazioni, impronte finali.
    case studyHello(SyncManifest)
    case studyRequest([UUID])
    case study(SyncStudyRecord)
    case studyDone
    case studyFinish(delete: [UUID])
    case studyFinal(SyncManifest)
    case failure(String)
}

enum SyncError: LocalizedError {
    case closed, timeout, unexpected, refused, notPaired, notRead, notSaved
    case remote(String)

    var errorDescription: String? {
        switch self {
        case .closed: "Il collegamento si è interrotto."
        case .timeout: "L'altro dispositivo non risponde. Controlla che sia acceso, con ArqPad aperto e sulla stessa rete Wi-Fi."
        case .unexpected: "Risposta inattesa dall'altro dispositivo. Aggiorna ArqPad su tutti e due."
        case .refused: "Abbinamento annullato."
        case .notPaired: "Il dispositivo non è abbinato."
        case .notRead: "Non riesco a leggere le pagine su questo dispositivo. Chiudi e riapri ArqPad, poi riprova."
        case .notSaved: "Non riesco a salvare su questo dispositivo. Controlla che ci sia spazio libero, poi riprova."
        case .remote(let text): text
        }
    }
}

// MARK: Portachiavi

enum SyncKeychain {
    private static var service: String { "Arqpad " + SyncConfig.keyPrefix }

    static func load(_ account: String) -> Data? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func save(_ data: Data, for account: String) {
        delete(account)
        let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account, kSecValueData as String: data,
                                   kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(item as CFDictionary, nil)
    }

    static func delete(_ account: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: Abbinamento

enum SyncPairing {
    /// Codice di 6 cifre ricavato dal segreto comune: uguale sui due schermi solo se nessuno sta in mezzo.
    static func code(_ secret: SharedSecret, macID: UUID, padID: UUID) -> String {
        let key = secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data((macID.uuidString + padID.uuidString).utf8),
                                                 sharedInfo: Data("Arqpad codice".utf8), outputByteCount: 8)
        let value = key.withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) } % 1_000_000
        let digits = String(format: "%06llu", value)
        return digits.prefix(3) + " " + digits.suffix(3)
    }

    /// Senza questo impegno, chi sta in mezzo sulla rete potrebbe provare chiavi finché i due codici di 6 cifre coincidono.
    static func commitment(_ publicKey: Data, padID: UUID) -> Data {
        Data(SHA256.hash(data: Data("Arqpad impegno".utf8) + Data(padID.uuidString.utf8) + publicKey))
    }

    static func wrappingKey(_ secret: SharedSecret, macID: UUID, padID: UUID) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data((macID.uuidString + padID.uuidString).utf8),
                                       sharedInfo: Data("Arqpad chiave".utf8), outputByteCount: 32)
    }
}

// MARK: Collegamento

enum SyncTLS {
    /// TLS 1.2 con chiave condivisa: entrambi i lati devono avere la stessa chiave di sincronizzazione.
    static func parameters(key: Data) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let psk = HMAC<SHA256>.authenticationCode(for: Data("Arqpad sincronizzazione".utf8), using: SymmetricKey(data: key))
        let pskData = Data(psk).withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data("Arqpad".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, pskData as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions,
                                                    tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        let tcp = NWProtocolTCP.Options()
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    /// Abbinamento: TCP semplice, la protezione è nello scambio di chiavi e nel codice.
    static var pairingParameters: NWParameters {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        return parameters
    }
}

/// Un collegamento che manda e riceve messaggi interi (lunghezza + contenuto).
/// La codifica dei messaggi grandi (foto, PDF) avviene fuori dal thread principale.
final class SyncChannel {
    let connection: NWConnection
    private var readyContinuation: CheckedContinuation<Void, Error>?

    init(_ connection: NWConnection) { self.connection = connection }

    func start(timeout: Duration = .seconds(12)) async throws {
        // Se non si collega entro il tempo, si chiude: l'attesa finisce con "non risponde".
        let timer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            self?.resumeReady(SyncError.timeout)
            self?.connection.cancel()
        }
        defer { timer.cancel() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            readyContinuation = continuation
            connection.stateUpdateHandler = { [weak self] state in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    switch state {
                    case .ready: self.resumeReady(nil)
                    case .failed(let error): self.resumeReady(error)
                    case .cancelled: self.resumeReady(SyncError.closed)
                    case .waiting(let error): if case .tls = error { self.resumeReady(error) }
                    default: break
                    }
                }
            }
            connection.start(queue: .main)
        }
    }

    private func resumeReady(_ error: Error?) {
        guard let continuation = readyContinuation else { return }
        readyContinuation = nil
        if let error { continuation.resume(throwing: error) } else { continuation.resume() }
    }

    func send(_ message: SyncMessage) async throws {
        let body = try await Task.detached(priority: .userInitiated) {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            return try encoder.encode(message)
        }.value
        var frame = Data()
        withUnsafeBytes(of: UInt64(body.count).bigEndian) { frame.append(contentsOf: $0) }
        frame.append(body)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: frame, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    /// `limit`: durante l'abbinamento, prima di sapere chi c'è dall'altra parte, si accettano solo messaggi piccoli.
    func receive(limit: UInt64 = 2_000_000_000) async throws -> SyncMessage {
        let header = try await read(8)
        let length = header.withUnsafeBytes { UInt64(bigEndian: $0.loadUnaligned(as: UInt64.self)) }
        // Un messaggio più grande di 2 GB non è nostro: si chiude.
        guard length < limit else { throw SyncError.unexpected }
        let body = length == 0 ? Data() : try await read(Int(length))
        let message = try await Task.detached(priority: .userInitiated) {
            try PropertyListDecoder().decode(SyncMessage.self, from: body)
        }.value
        if case .failure(let text) = message { throw SyncError.remote(text) }
        return message
    }

    private func read(_ count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, isComplete, error in
                if let error { continuation.resume(throwing: error) }
                else if let data, data.count == count { continuation.resume(returning: data) }
                else if isComplete { continuation.resume(throwing: SyncError.closed) }
                else { continuation.resume(throwing: SyncError.unexpected) }
            }
        }
    }

    func close() { connection.cancel() }
}

/// Pagine da mandare una alla volta, preparate al momento (così si manda il contenuto più recente).
enum SyncStream {
    static func sendPages(_ ids: [UUID], lookup: (UUID) throws -> Page?, over channel: SyncChannel,
                          progress: (Int) -> Void) async throws {
        for (index, id) in ids.enumerated() {
            guard let page = try lookup(id) else { continue }
            try await channel.send(.page(SyncData.export(page)))
            progress(index + 1)
        }
    }

    /// Riceve pagine fino a `pagesDone`, scrivendole a gruppi. Restituisce id → genitore.
    static func receivePages(over channel: SyncChannel, transform: (SyncPage) throws -> [SyncPage] = { [$0] },
                             write: ([SyncPage]) throws -> Void, progress: (Int) -> Void) async throws -> [UUID: UUID?] {
        var parents: [UUID: UUID?] = [:]
        var batch: [SyncPage] = []
        var batchBytes = 0
        var count = 0
        while true {
            let message = try await channel.receive()
            switch message {
            case .page(let page):
                for item in try transform(page) {
                    parents[item.id] = item.parentID
                    batch.append(item)
                    batchBytes += item.blocks.reduce(0) { $0 + ($1.fileData?.count ?? 0) } + (item.coverData?.count ?? 0)
                }
                count += 1
                progress(count)
                if batch.count >= SyncConfig.batchSize || batchBytes > 64_000_000 {
                    try write(batch)
                    batch = []
                    batchBytes = 0
                }
            case .pagesDone:
                try write(batch)
                return parents
            default:
                throw SyncError.unexpected
            }
        }
    }
}

