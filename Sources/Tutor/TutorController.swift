#if os(macOS)
import AppKit
import Foundation
import SwiftUI

/// Agenti che il tutor può usare. Per ora solo Claude, con l'abbonamento tramite Claude Code.
enum TutorAgent: String, CaseIterable, Identifiable {
    case claude, chatgpt, gemini
    var id: String { rawValue }
    var name: String {
        switch self {
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        case .gemini: "Gemini"
        }
    }
    /// Tutti si possono scegliere: se lo strumento non è installato la chat spiega come installarlo.
    var available: Bool { true }

    static var current: TutorAgent {
        TutorAgent(rawValue: UserDefaults.standard.string(forKey: "tutorAgent") ?? "") ?? .claude
    }

    /// Lo strumento a riga di comando ufficiale, che usa l'abbonamento dell'utente.
    var toolName: String {
        switch self {
        case .claude: "Claude Code"
        case .chatgpt: "Codex"
        case .gemini: "Gemini CLI"
        }
    }

    private var executable: String {
        switch self {
        case .claude: "claude"
        case .chatgpt: "codex"
        case .gemini: "gemini"
        }
    }

    func executablePath() -> String? {
        if self == .claude { return TutorController.claudePath() }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin"]
            .map { "\($0)/\(executable)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Come installarlo e fare l'accesso, in parole semplici.
    var setupText: String {
        switch self {
        case .claude: "Claude Code non è installato su questo Mac."
        case .chatgpt: "Per usare ChatGPT installa Codex dal Terminale con: brew install codex (oppure npm install -g @openai/codex), poi scrivi codex e accedi con il tuo account ChatGPT."
        case .gemini: "Per usare Gemini installa Gemini CLI dal Terminale con: brew install gemini-cli (oppure npm install -g @google/gemini-cli), poi scrivi gemini e accedi con il tuo account Google."
        }
    }
}

/// Modelli di Claude tra cui scegliere (alias di Claude Code: sempre l'ultima versione).
enum TutorModel: String, CaseIterable, Identifiable {
    case standard = "", fable, opus, sonnet, haiku
    var id: String { rawValue }
    var name: String {
        switch self {
        case .standard: "Predefinito"
        case .fable: "Fable"
        case .opus: "Opus"
        case .sonnet: "Sonnet"
        case .haiku: "Haiku"
        }
    }
    var detail: String {
        switch self {
        case .standard: "quello del tuo account"
        case .fable: "il più capace"
        case .opus: "molto capace"
        case .sonnet: "veloce e bravo"
        case .haiku: "il più veloce"
        }
    }
}

/// Quanto ragiona il modello prima di rispondere: più alto = risposte più curate ma più lente.
enum TutorEffort: String, CaseIterable, Identifiable {
    case standard = "", low, medium, high, xhigh, max
    var id: String { rawValue }
    var name: String {
        switch self {
        case .standard: "Predefinito"
        case .low: "Basso"
        case .medium: "Medio"
        case .high: "Alto"
        case .xhigh: "Molto alto"
        case .max: "Massimo"
        }
    }
}

struct TutorMessage: Identifiable, Codable {
    enum Role: String, Codable { case user, assistant }
    enum Part: Identifiable, Codable {
        case text(id: UUID, String)
        case tool(id: UUID, String)
        var id: UUID {
            switch self {
            case .text(let id, _), .tool(let id, _): id
            }
        }
    }
    var id = UUID()
    let role: Role
    var parts: [Part]
    var error: String?
    /// Allegati del messaggio (solo titoli, per mostrarli).
    var attachments: [TutorAttachment]? = nil
}

/// Comandi che si scrivono nella chat con la barra: non vanno al tutor.
enum TutorCommand: String, CaseIterable, Identifiable {
    case clear, help, allega, cartella
    var id: String { rawValue }
    var detail: String {
        switch self {
        case .clear: "Cancella questa chat e ricomincia"
        case .help: "Mostra i comandi"
        case .allega: "Allega la pagina aperta"
        case .cartella: "Allega una cartella di file del Mac"
        }
    }
    var symbol: String {
        switch self {
        case .clear: "trash"
        case .help: "questionmark.circle"
        case .allega: "paperclip"
        case .cartella: "folder"
        }
    }
}

/// La conversazione con il tutor: avvia Claude Code con il connettore di ArqPad e legge le risposte mentre arrivano.
@MainActor
@Observable
final class TutorController {
    var messages: [TutorMessage] = []
    var isRunning = false
    var setupProblem: String?
    /// Testo che si sta scrivendo: ogni chat ha il suo.
    var draft = ""
    /// Allegati pronti per il prossimo messaggio.
    var attachments: [TutorAttachment] = []
    @ObservationIgnored private var sessionID: String?
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private let server = TutorMCPServer()
    @ObservationIgnored private var lineBuffer = Data()
    /// Testo arrivato ma non ancora mostrato: si aggiorna la chat poche volte al secondo, non a ogni parola.
    @ObservationIgnored private var pendingText = ""
    @ObservationIgnored private var flushTask: Task<Void, Never>?
    /// Ultima richiesta, per poterla rifare se qualcosa va storto.
    @ObservationIgnored private var lastRequest: (prompt: String, display: String?, attachments: [TutorAttachment])?
    @ObservationIgnored weak var workspace: Workspace?
    /// Contesto in più per il prompt di sistema (es. la materia).
    @ObservationIgnored var context: (() -> String)?
    /// Chiamato a fine risposta e a nuova conversazione, per salvare la chat.
    @ObservationIgnored var onSave: (([TutorMessage], String?) -> Void)?

    init(workspace: Workspace) {
        self.workspace = workspace
        server.handleTool = { [weak self] name, args in
            guard let self, let workspace = self.workspace else { return TutorTools.Output(text: "ArqPad non è pronto.", isError: true) }
            self.describe(TutorTools.activity(name, args, workspace), tool: name)
            return await TutorTools.run(name, args, workspace: workspace)
        }
    }

    // MARK: Claude Code

    /// Dove cercare Claude Code: il percorso scelto in Impostazioni, poi i posti dove lo installa il suo installatore.
    static func claudePath() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates: [String] = []
        if let custom = UserDefaults.standard.string(forKey: "tutorClaudePath"), !custom.isEmpty { candidates.append(custom) }
        candidates += ["\(home)/.local/bin/claude", "\(home)/.claude/local/claude", "/opt/homebrew/bin/claude",
                       "/usr/local/bin/claude", "\(home)/.npm-global/bin/claude", "\(home)/.bun/bin/claude"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// `display`: testo da mostrare nella chat al posto della richiesta completa (es. dal menu "Tutor").
    /// Gli allegati in attesa partono con questo messaggio.
    func send(_ text: String, display: String? = nil) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty, !isRunning else { return }
        if display == nil, text.hasPrefix("/"), !text.contains(" ") {
            runCommand(text)
            return
        }
        let agent = TutorAgent.current
        guard let toolPath = agent.executablePath() else {
            setupProblem = agent.setupText
            return
        }
        // Intanto che il tutor parte si leggono gli allegati nuovi: alla prima ricerca sono già pronti.
        if let workspace { StudyLibrary.shared.prepare(workspace) }
        let history = conversationText()
        setupProblem = nil
        let attached = attachments
        attachments = []
        lastRequest = (text, display, attached)
        var prompt = text.isEmpty ? "Guarda gli allegati e dimmi cosa ne pensi, in breve." : text
        if !attached.isEmpty {
            prompt += "\n\n" + attached.map(\.prompt).joined(separator: "\n\n")
        }
        let method = TutorMethod.current.instruction
        if !method.isEmpty { prompt += "\n\n" + method }
        var message = TutorMessage(role: .user, parts: text.isEmpty && display == nil ? [] : [.text(id: UUID(), display ?? text)])
        if !attached.isEmpty { message.attachments = attached.map(\.forDisplay) }
        messages.append(message)
        messages.append(TutorMessage(role: .assistant, parts: []))
        isRunning = true
        if agent == .claude {
            Task { await run(claude: toolPath, prompt: prompt) }
        } else {
            Task { await runOther(agent, path: toolPath, prompt: prompt, history: history) }
        }
    }

    /// La conversazione fin qui come testo: ChatGPT e Gemini non riprendono le sessioni come Claude Code.
    private func conversationText() -> String {
        let lines = messages.compactMap { message -> String? in
            let text = message.parts.compactMap { if case .text(_, let t) = $0 { t } else { nil } }.joined(separator: "\n\n")
            guard !text.isEmpty else { return nil }
            return (message.role == .user ? "Utente: " : "Tutor: ") + text
        }
        return String(lines.joined(separator: "\n\n").suffix(12000))
    }

    // MARK: ChatGPT (Codex) e Gemini (Gemini CLI)

    private func runOther(_ agent: TutorAgent, path: String, prompt: String, history: String) async {
        do {
            try await server.start()
        } catch {
            finish(error: "Non riesco ad avviare il connettore di ArqPad: \(error.localizedDescription)")
            return
        }
        appendPart(.tool(id: UUID(), "\(agent.name) sta scrivendo"))
        let system = TutorPrompt.system + (context.map { "\n\n" + $0() } ?? "")
            + "\n\nGli strumenti per leggere gli appunti sono nel server MCP \"quaderno\"."
        var full = system + "\n\n"
        if !history.isEmpty { full += "Conversazione finora:\n\(history)\n\n" }
        full += "Nuovo messaggio dell'utente:\n\(prompt)"
        let (folder, args) = otherInvocation(agent, prompt: full)
        do {
            let (data, status) = try await Self.runOnce(path: path, args: args, folder: folder, environment: Self.environment, name: agent.toolName)
            guard isRunning else { return }
            // Toglie la riga "sta scrivendo".
            if let index = messages.indices.last { messages[index].parts.removeAll { if case .tool = $0 { true } else { false } } }
            let text = Self.parseOtherOutput(data)
            if text.isEmpty {
                finish(error: status == 0 ? "\(agent.toolName) non ha risposto." : "\(agent.toolName) si è chiuso con un errore. Controlla di aver fatto l'accesso: apri il Terminale e scrivi \(agent == .chatgpt ? "codex" : "gemini").")
            } else {
                appendPart(.text(id: UUID(), text.withoutEmoji))
                finish(error: nil)
            }
        } catch {
            finish(error: error.localizedDescription)
        }
    }

    /// Cartella e argomenti: in entrambi solo il connettore di ArqPad, senza accesso ai file del Mac.
    private func otherInvocation(_ agent: TutorAgent, prompt: String) -> (URL, [String]) {
        let folder = Self.workFolder.appending(path: agent.rawValue)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        switch agent {
        case .gemini:
            // Gemini CLI legge i server MCP dalle impostazioni della cartella in cui parte.
            let settings: [String: Any] = ["mcpServers": ["quaderno": [
                "httpUrl": server.url, "headers": ["Authorization": "Bearer \(server.token)"], "trust": true,
            ]]]
            let dir = folder.appending(path: ".gemini")
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let data = try? JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted]) {
                try? data.write(to: dir.appending(path: "settings.json"))
            }
            return (folder, ["-p", prompt, "--output-format", "json"])
        default:
            return (folder, ["exec", "--skip-git-repo-check", "--sandbox", "read-only", "--json",
                             "-c", "mcp_servers.quaderno.url=\"\(server.url)\"",
                             "-c", "mcp_servers.quaderno.http_headers={Authorization=\"Bearer \(server.token)\"}",
                             prompt])
        }
    }

    /// Testo della risposta: JSON di Gemini ("response"), eventi JSONL di Codex (messaggi dell'agente) o testo semplice.
    nonisolated static func parseOtherOutput(_ data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let response = json["response"] as? String {
            return response.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let raw = String(decoding: data, as: UTF8.self)
        var messages: [String] = []
        var sawJSON = false
        for line in raw.split(separator: "\n") {
            guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            sawJSON = true
            let item = (json["item"] as? [String: Any]) ?? (json["msg"] as? [String: Any]) ?? json
            let type = item["type"] as? String ?? ""
            if type == "agent_message" || type == "assistant_message" {
                if let text = (item["text"] as? String) ?? (item["message"] as? String) { messages.append(text) }
            }
        }
        if let last = messages.last { return last.trimmingCharacters(in: .whitespacesAndNewlines) }
        return sawJSON ? "" : raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func attach(_ attachment: TutorAttachment) {
        if attachment.kind == .page, attachments.contains(where: { $0.kind == .page && $0.content == attachment.content }) { return }
        attachments.append(attachment)
    }

    /// /clear, /help, /allega.
    private func runCommand(_ text: String) {
        let name = String(text.dropFirst()).lowercased().trimmingCharacters(in: .whitespaces)
        switch TutorCommand(rawValue: name) {
        case .clear:
            newConversation()
        case .help:
            let list = TutorCommand.allCases.map { "- **/\($0.rawValue)**: \($0.detail)" }.joined(separator: "\n")
            localReply("Comandi della chat:\n\n\(list)\n\nPuoi allegare pagine, righe, blocchi o file con il pulsante + accanto al campo di testo, oppure dal menu del tasto destro su un testo selezionato o su un blocco.")
        case .allega:
            if let page = workspace?.currentEditor?.page {
                attach(TutorAttachment(kind: .page, title: page.displayTitle, content: page.id.uuidString))
            } else {
                localReply("Non c'è una pagina aperta da allegare.")
            }
        case .cartella:
            pickFolder()
        case nil:
            localReply("Non conosco il comando «\(text)». Scrivi /help per vedere i comandi.")
        }
    }

    /// Sceglie una cartella del Mac e la allega: il tutor legge il testo dei file dentro.
    func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Allega"
        panel.message = "Scegli una cartella: il tutor leggerà i PDF, i testi e i documenti al suo interno"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let (attachment, count) = TutorAttachment.folder(at: url) {
            attach(attachment)
            workspace?.showToast(count == 1 ? "Cartella allegata: 1 file" : "Cartella allegata: \(count) file")
        } else {
            workspace?.showToast("Nella cartella non ci sono file di cui so leggere il testo")
        }
    }

    /// Risposta scritta dall'app, senza chiedere al tutor.
    private func localReply(_ text: String) {
        messages.append(TutorMessage(role: .assistant, parts: [.text(id: UUID(), text)]))
    }

    /// L'ultima risposta è una risposta del tutor a una richiesta (non un messaggio dell'app come /help).
    var hasAnswer: Bool {
        guard !isRunning, messages.count >= 2, let last = messages.last else { return false }
        return last.role == .assistant && messages[messages.count - 2].role == .user && (last.error != nil || !last.parts.isEmpty)
    }

    var canRetry: Bool { messages.last?.error != nil && lastRequest != nil }

    var lastAnswer: String { lastAssistantText.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Rifà l'ultima richiesta dopo un errore.
    func retry() {
        guard !isRunning, hasAnswer, let request = lastRequest else { return }
        messages.removeLast(2)
        attachments = request.attachments + attachments
        send(request.prompt, display: request.display)
    }

    func stop() {
        process?.terminate()
    }

    func newConversation() {
        stop()
        messages = []
        sessionID = nil
        onSave?([], nil)
    }

    /// Riprende una chat salvata.
    func restore(messages: [TutorMessage], sessionID: String?) {
        self.messages = messages
        self.sessionID = sessionID
    }

    private func run(claude: String, prompt: String) async {
        do {
            try await server.start()
        } catch {
            finish(error: "Non riesco ad avviare il connettore di ArqPad: \(error.localizedDescription)")
            return
        }
        let options = await ClaudeOptions.supported(by: claude, environment: Self.environment)
        var args = baseArgs(options: options, prompt: prompt, system: TutorPrompt.system + (context.map { "\n\n" + $0() } ?? ""))
        args += ["--output-format", "stream-json", "--verbose", "--include-partial-messages"]
        if let sessionID { args += ["--resume", sessionID] }

        let process = Process()
        process.executableURL = URL(filePath: claude)
        process.arguments = args
        process.currentDirectoryURL = Self.workFolder
        process.environment = Self.environment
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        lineBuffer = Data()
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            Task { @MainActor in
                // Un programma già finito non deve scrivere nella risposta dopo.
                guard let self, self.process === process else { return }
                self.consume(data)
            }
        }
        process.terminationHandler = { [weak self] p in
            let errText = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            let status = p.terminationStatus
            let reason = p.terminationReason
            Task { @MainActor in
                out.fileHandleForReading.readabilityHandler = nil
                // La chiusura della richiesta di prima non deve fermare quella nuova.
                guard let self, self.isRunning, self.process === p else { return }
                if reason == .uncaughtSignal { self.finish(error: nil); return }
                self.finish(error: status == 0 ? nil : Self.explain(errText))
            }
        }
        self.process = process
        do {
            try process.run()
        } catch {
            finish(error: "Non riesco ad avviare Claude Code: \(error.localizedDescription)")
        }
    }

    /// Argomenti comuni: connettore di Quaderno, solo i suoi strumenti, prompt di sistema, modello e ragionamento.
    private func baseArgs(options: Set<String>, prompt: String, system: String) -> [String] {
        let mcp: [String: Any] = ["mcpServers": ["quaderno": [
            "type": "http", "url": server.url, "headers": ["Authorization": "Bearer \(server.token)"],
        ]]]
        let mcpJSON = String(data: (try? JSONSerialization.data(withJSONObject: mcp)) ?? Data(), encoding: .utf8) ?? "{}"
        var args = ["-p", prompt,
                    "--mcp-config", mcpJSON, "--strict-mcp-config",
                    // Solo gli strumenti di Quaderno: niente terminale, niente file del Mac.
                    "--tools", "", "--allowedTools", "mcp__quaderno",
                    // Al posto delle istruzioni per programmare di Claude Code, solo quelle del tutor.
                    "--system-prompt", system]
        // Le istruzioni cambiano (metodo, stato degli argomenti): vanno rilette anche nelle chat già iniziate.
        if options.contains("--system-prompt-snapshot") { args += ["--system-prompt-snapshot", "off"] }
        // Niente impostazioni, estensioni o note personali di Claude Code: il tutor parte più in fretta e non le legge.
        if options.contains("--setting-sources") { args += ["--setting-sources", ""] }
        if options.contains("--disable-slash-commands") { args += ["--disable-slash-commands"] }
        let defaults = UserDefaults.standard
        if let model = defaults.string(forKey: "tutorModel"), !model.isEmpty { args += ["--model", model] }
        if let effort = defaults.string(forKey: "tutorEffort"), !effort.isEmpty { args += ["--effort", effort] }
        return args
    }

    /// Una cartella tutta sua: Claude Code non vede i progetti o i file dell'utente.
    private static var workFolder: URL {
        let folder = URL.applicationSupportDirectory.appending(path: "Quaderno Tutor")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    fileprivate static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["PATH"] = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", env["PATH"] ?? ""].joined(separator: ":")
        // Le letture lunghe non vanno tagliate, e una scansione può richiedere un po'.
        env["MAX_MCP_OUTPUT_TOKENS"] = "60000"
        env["MCP_TOOL_TIMEOUT"] = "120000"
        return env
    }

    nonisolated struct GenerationError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Richiesta singola fuori dalla chat (es. creare flashcard): restituisce il testo finale della risposta.
    func generate(_ prompt: String) async throws -> String {
        guard let claude = Self.claudePath() else { throw GenerationError(message: "Claude Code non è installato su questo Mac.") }
        do { try await server.start() } catch {
            throw GenerationError(message: "Non riesco ad avviare il connettore di ArqPad: \(error.localizedDescription)")
        }
        let system = TutorPrompt.system + (context.map { "\n\n" + $0() } ?? "")
            + "\n\nStai preparando materiale di studio da salvare in ArqPad: rispondi solo nel formato richiesto, senza domande."
        let options = await ClaudeOptions.supported(by: claude, environment: Self.environment)
        let args = baseArgs(options: options, prompt: prompt, system: system) + ["--output-format", "json"]
        let (data, _) = try await Self.runOnce(path: claude, args: args, folder: Self.workFolder, environment: Self.environment, name: "Claude Code")
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let raw = String(data: data, encoding: .utf8) ?? ""
            throw GenerationError(message: Self.explain(raw))
        }
        let result = json["result"] as? String ?? ""
        if json["is_error"] as? Bool == true { throw GenerationError(message: Self.explain(result)) }
        return result
    }

    nonisolated private static func runOnce(path: String, args: [String], folder: URL, environment: [String: String], name: String) async throws -> (Data, Int32) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(filePath: path)
                process.arguments = args
                process.currentDirectoryURL = folder
                process.environment = environment
                let out = Pipe()
                process.standardOutput = out
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                do { try process.run() } catch {
                    continuation.resume(throwing: GenerationError(message: "Non riesco ad avviare \(name): \(error.localizedDescription)"))
                    return
                }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: (data, process.terminationStatus))
            }
        }
    }

    private func consume(_ data: Data) {
        lineBuffer.append(data)
        while let newline = lineBuffer.firstIndex(of: 0x0A) {
            let line = lineBuffer[lineBuffer.startIndex..<newline]
            lineBuffer.removeSubrange(lineBuffer.startIndex...newline)
            guard let json = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            handle(json)
        }
    }

    private func handle(_ json: [String: Any]) {
        switch json["type"] as? String {
        case "system":
            if let id = json["session_id"] as? String { sessionID = id }
        case "stream_event":
            guard let event = json["event"] as? [String: Any] else { return }
            switch event["type"] as? String {
            case "content_block_start":
                let block = event["content_block"] as? [String: Any] ?? [:]
                if block["type"] as? String == "tool_use" {
                    appendPart(.tool(id: UUID(), TutorTools.label(block["name"] as? String ?? "")))
                } else if block["type"] as? String == "text" {
                    appendPart(.text(id: UUID(), ""))
                }
            case "content_block_delta":
                let delta = event["delta"] as? [String: Any] ?? [:]
                if delta["type"] as? String == "text_delta", let text = delta["text"] as? String { queueText(text) }
            default:
                break
            }
        case "result":
            flushText()
            if let id = json["session_id"] as? String { sessionID = id }
            let isError = json["is_error"] as? Bool ?? false
            // Se non sono arrivati pezzi in streaming, si usa il testo finale.
            if !isError, let text = json["result"] as? String, lastAssistantText.isEmpty, !text.isEmpty {
                appendPart(.text(id: UUID(), text))
            }
            finish(error: isError ? Self.explain(json["result"] as? String ?? "") : nil)
        default:
            break
        }
    }

    /// Al posto di "Leggo un documento" mostra quale, appena si sa.
    private func describe(_ text: String?, tool: String) {
        guard isRunning, let text, let last = messages.indices.last,
              let index = messages[last].parts.firstIndex(where: { if case .tool(_, let t) = $0 { t == TutorTools.label(tool) } else { false } }) else { return }
        messages[last].parts[index] = .tool(id: messages[last].parts[index].id, text)
    }

    private var lastAssistantText: String {
        guard let last = messages.last, last.role == .assistant else { return "" }
        return last.parts.compactMap { if case .text(_, let t) = $0 { t } else { nil } }.joined(separator: "\n\n")
    }

    private func queueText(_ text: String) {
        pendingText += text
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            self?.flushText()
        }
    }

    private func flushText() {
        flushTask?.cancel()
        flushTask = nil
        guard !pendingText.isEmpty else { return }
        let text = pendingText
        pendingText = ""
        appendText(text)
    }

    private func appendPart(_ part: TutorMessage.Part) {
        flushText()
        guard let index = messages.indices.last, messages[index].role == .assistant else { return }
        messages[index].parts.append(part)
    }

    private func appendText(_ text: String) {
        guard let index = messages.indices.last, messages[index].role == .assistant else { return }
        if case .text(let id, let old)? = messages[index].parts.last {
            messages[index].parts[messages[index].parts.count - 1] = .text(id: id, old + text)
        } else {
            messages[index].parts.append(.text(id: UUID(), text))
        }
    }

    private func finish(error: String?) {
        guard isRunning else { return }
        flushText()
        isRunning = false
        process = nil
        if let error, let index = messages.indices.last { messages[index].error = error }
        // Toglie i pezzi di testo vuoti.
        if let index = messages.indices.last {
            messages[index].parts.removeAll { if case .text(_, let t) = $0 { t.isEmpty } else { false } }
        }
        onSave?(messages, sessionID)
    }

    /// Messaggi di errore di Claude Code in parole semplici.
    private static func explain(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.contains("login") || lower.contains("api key") || lower.contains("authenticat") {
            return "Claude Code non ha fatto l'accesso. Apri il Terminale, scrivi claude e accedi con il tuo account Claude."
        }
        if lower.contains("limit") { return "Hai raggiunto il limite di utilizzo del tuo abbonamento. Riprova più tardi." }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Claude Code si è chiuso senza rispondere." : String(trimmed.prefix(400))
    }
}

/// Quali opzioni conosce la versione di Claude Code installata: una sconosciuta lo farebbe chiudere con un errore.
nonisolated private enum ClaudeOptions {
    @MainActor private static var known: [String: Set<String>] = [:]

    @MainActor static func supported(by path: String, environment: [String: String]) async -> Set<String> {
        let resolved = URL(filePath: path).resolvingSymlinksInPath()
        let modified = (try? resolved.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        let key = "\(resolved.path)|\(modified)"
        if let hit = known[key] { return hit }
        let help = await Task.detached(priority: .userInitiated) { () -> String in
            let process = Process()
            process.executableURL = URL(filePath: path)
            process.arguments = ["--help"]
            process.environment = environment
            let out = Pipe()
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return "" }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(decoding: data, as: UTF8.self)
        }.value
        let found = Set(["--system-prompt-snapshot", "--setting-sources", "--disable-slash-commands"].filter { help.contains($0) })
        if !help.isEmpty { known[key] = found }
        return found
    }
}
#endif
