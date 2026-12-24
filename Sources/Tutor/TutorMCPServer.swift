#if os(macOS)
import Foundation
import Network

/// Connettore MCP di Quaderno: un piccolo server HTTP solo su questo Mac (127.0.0.1),
/// protetto da un codice casuale, che dà all'agente gli strumenti sugli appunti.
/// Gli strumenti lavorano sul contenuto dell'app aperta, quindi le modifiche si vedono subito.
nonisolated final class TutorMCPServer: @unchecked Sendable {
    private var listener: NWListener?
    private(set) var port: UInt16 = 0
    let token = UUID().uuidString + UUID().uuidString
    private let queue = DispatchQueue(label: "quaderno.mcp")
    /// Esegue uno strumento sul thread principale e restituisce il testo del risultato.
    var handleTool: @MainActor (_ name: String, _ arguments: [String: Any]) async -> TutorTools.Output = { _, _ in TutorTools.Output(text: "", isError: true) }

    var url: String { "http://127.0.0.1:\(port)/mcp" }

    func start() async throws {
        guard listener == nil else { return }
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        let port: UInt16 = try await withCheckedThrowingContinuation { cont in
            nonisolated(unsafe) var resumed = false
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if !resumed { resumed = true; cont.resume(returning: listener.port?.rawValue ?? 0) }
                case .failed(let error):
                    if !resumed { resumed = true; cont.resume(throwing: error) }
                default: break
                }
            }
            listener.start(queue: queue)
        }
        self.port = port
    }

    // MARK: HTTP

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, complete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if buffer.count > 20_000_000 { connection.cancel(); return }
            if let request = HTTPRequest(buffer) {
                self.respond(to: request, on: connection)
            } else if complete || error != nil {
                connection.cancel()
            } else {
                self.receive(connection, buffer: buffer)
            }
        }
    }

    private func respond(to request: HTTPRequest, on connection: NWConnection) {
        guard request.headers["authorization"] == "Bearer \(token)" else {
            send(connection, status: "401 Unauthorized", body: nil); return
        }
        guard request.method == "POST" else {
            send(connection, status: "405 Method Not Allowed", body: nil); return
        }
        guard let json = try? JSONSerialization.jsonObject(with: request.body) as? [String: Any] else {
            send(connection, status: "400 Bad Request", body: nil); return
        }
        // Le notifiche non hanno risposta.
        if json["id"] == nil { send(connection, status: "202 Accepted", body: nil); return }
        let body = request.body

        Task { @MainActor in
            let json = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
            let id = json["id"]
            let method = json["method"] as? String ?? ""
            let params = json["params"] as? [String: Any] ?? [:]
            let result: [String: Any]
            switch method {
            case "initialize":
                result = [
                    "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                    "capabilities": ["tools": [:]],
                    "serverInfo": ["name": "quaderno", "version": "1.1"],
                ]
            case "ping":
                result = [:]
            case "tools/list":
                result = ["tools": TutorTools.definitions]
            case "tools/call":
                let name = params["name"] as? String ?? ""
                let args = params["arguments"] as? [String: Any] ?? [:]
                let out = await self.handleTool(name, args)
                var content: [[String: Any]] = [["type": "text", "text": out.text]]
                if let image = out.image { content.append(["type": "image", "data": image.base64EncodedString(), "mimeType": "image/jpeg"]) }
                result = ["content": content, "isError": out.isError]
            default:
                let error: [String: Any] = ["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": -32601, "message": "Metodo sconosciuto: \(method)"]]
                self.send(connection, status: "200 OK", body: try? JSONSerialization.data(withJSONObject: error))
                return
            }
            let response: [String: Any] = ["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result]
            self.send(connection, status: "200 OK", body: try? JSONSerialization.data(withJSONObject: response))
        }
    }

    private func send(_ connection: NWConnection, status: String, body: Data?) {
        var head = "HTTP/1.1 \(status)\r\nConnection: close\r\nContent-Length: \(body?.count ?? 0)\r\n"
        if body != nil { head += "Content-Type: application/json\r\n" }
        head += "\r\n"
        var data = Data(head.utf8)
        if let body { data.append(body) }
        connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
    }
}

/// Richiesta HTTP completa (intestazioni + corpo di Content-Length byte), o nil se ne mancano pezzi.
nonisolated private struct HTTPRequest {
    let method: String
    let headers: [String: String]
    let body: Data

    init?(_ data: Data) {
        guard let range = data.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: data[..<range.lowerBound], encoding: .utf8) else { return nil }
        var lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        method = requestLine.first.map(String.init) ?? ""
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        self.headers = headers
        // Una lunghezza negativa farebbe chiudere l'app.
        let length = max(0, Int(headers["content-length"] ?? "0") ?? 0)
        let bodyStart = range.upperBound
        guard data.count - bodyStart >= length else { return nil }
        body = data[bodyStart..<(bodyStart + length)]
    }
}
#endif
