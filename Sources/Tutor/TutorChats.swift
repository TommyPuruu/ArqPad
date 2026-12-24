#if os(macOS)
import Foundation
import PDFKit
import SwiftData
import SwiftUI


/// Dove vive la chat che si sta guardando: cambia i suggerimenti e il messaggio di benvenuto.
enum TutorScope: Equatable {
    case general
    case page(String)
    case subject(String)
}

extension Workspace {
    /// Chat generale della Dashboard: conosce tutte le materie e può leggere tutti gli appunti.
    var tutor: TutorController {
        savedTutor(key: "general") { [weak self] in self?.generalContext() ?? "" }
    }

    /// Chat di una pagina: ogni pagina ha la sua.
    func tutor(forPage page: Page) -> TutorController {
        let pageID = page.id
        return savedTutor(key: "page:\(pageID.uuidString)") { [weak self] in
            guard let self, let page = self.page(with: pageID) else { return "" }
            return self.pageContext(page)
        }
    }

    /// La chat di dove ci si trova: pagina aperta, materia aperta, altrimenti quella generale.
    var currentTutor: TutorController {
        switch route {
        case .page(let id):
            if let page = page(with: id) { return tutor(forPage: page) }
        case .subject(let id):
            if let subject = subjectWith(id) { return tutor(for: subject) }
        default:
            break
        }
        return tutor
    }

    var currentTutorScope: TutorScope {
        switch route {
        case .page(let id):
            if let page = page(with: id) { return .page(page.displayTitle) }
        case .subject(let id):
            if let subject = subjectWith(id) { return .subject(subject.name) }
        default:
            break
        }
        return .general
    }

    private func savedTutor(key: String, context: @escaping () -> String) -> TutorController {
        if let existing = chatTutors[key] { return existing }
        let tutor = TutorController(workspace: self)
        if let chat = savedChat(key), let data = chat.chatData,
           let saved = try? JSONDecoder().decode([TutorMessage].self, from: data) {
            tutor.restore(messages: saved, sessionID: chat.sessionID)
        }
        tutor.context = context
        tutor.onSave = { [weak self] messages, session in
            guard let self else { return }
            if messages.isEmpty {
                if let chat = self.savedChat(key) { self.context.delete(chat) }
            } else {
                let chat = self.savedChat(key) ?? {
                    let made = TutorChat(key: key)
                    self.context.insert(made)
                    return made
                }()
                chat.chatData = try? JSONEncoder().encode(messages)
                chat.sessionID = session
                chat.updatedAt = Date()
            }
            self.save()
        }
        chatTutors[key] = tutor
        return tutor
    }

    private func savedChat(_ key: String) -> TutorChat? {
        try? context.fetch(FetchDescriptor<TutorChat>(predicate: #Predicate { $0.key == key })).first
    }

    private func pageContext(_ page: Page) -> String {
        var lines = ["Questa chat è dedicata alla pagina «\(page.displayTitle)» (id: \(page.id.uuidString)).",
                     "Quando l'utente dice \"questa pagina\", \"qui\" o \"questo\" intende questa pagina: leggila con leggi_pagina prima di rispondere, allegati compresi. Puoi leggere anche altre pagine se servono."]
        if let subject = subject(containing: page) {
            lines.append("La pagina fa parte della materia «\(subject.name)»\(subject.examLabel.map { " (esame: \($0))" } ?? "").")
            lines.append("Stato di studio di questa pagina: \(page.topicStatus.title).")
        }
        return lines.joined(separator: "\n")
    }

    private func generalContext() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.dateStyle = .long
        var lines = ["Questa è la chat generale della Dashboard: riguarda tutti gli appunti e tutte le materie, non una pagina sola.",
                     "Oggi è il \(formatter.string(from: Date())).",
                     "Usa cerca_appunti ed elenca_pagine per trovare gli appunti che servono."]
        let list = subjects()
        if !list.isEmpty {
            lines.append("Materie dell'utente (con avanzamento e argomenti; usa leggi_pagina con gli id):")
            for subject in list {
                let topics = topics(of: subject)
                var line = "- \(subject.name)"
                if let date = subject.examDate { line += ", esame il \(formatter.string(from: date))" }
                if subject.cfu > 0 { line += ", \(subject.cfu) CFU" }
                line += ", avanzamento \(Int((progress(of: subject) * 100).rounded()))%"
                lines.append(line)
                for page in topics.prefix(60) {
                    lines.append("    - \(page.displayTitle) [\(page.topicStatus.title)] (id: \(page.id.uuidString))")
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: Allegati

/// Qualcosa allegato a un messaggio: una pagina, un pezzo di testo (righe o blocchi) o un file del Mac.
nonisolated struct TutorAttachment: Identifiable, Codable, Hashable {
    enum Kind: String, Codable { case page, text, file, folder }
    var id = UUID()
    var kind: Kind
    var title: String
    /// Pagina: il suo id. Testo: il contenuto. Cartella: l'elenco dei file (questi due non vengono salvati nella chat).
    var content: String
    /// Da quale pagina viene il testo.
    var sourcePageID: UUID?
    /// File: il suo id tra i documenti leggibili (vale fino alla chiusura dell'app).
    var documentID: UUID?

    var symbol: String {
        switch kind {
        case .page: "doc.text"
        case .text: "text.quote"
        case .file: "paperclip"
        case .folder: "folder"
        }
    }

    /// Come lo legge il tutor nel messaggio.
    var prompt: String {
        switch kind {
        case .page:
            return "Allegato: la pagina «\(title)» (id: \(content)). Leggila con leggi_pagina prima di rispondere."
        case .text:
            let quoted = content.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n")
            let source = sourcePageID.map { " (id della pagina: \($0.uuidString))" } ?? ""
            return "Allegato: un pezzo dei miei appunti da «\(title)»\(source):\n\n\(quoted)"
        case .file:
            return "Allegato: il file «\(title)» (id documento: \(documentID?.uuidString ?? "")). Leggilo con leggi_documento prima di rispondere; se è un'immagine o contiene figure usa anche guarda."
        case .folder:
            return "Allegato: la cartella «\(title)» del mio Mac. Questi sono i suoi file: leggi quelli che servono con leggi_documento, o cerca al loro interno con cerca_appunti.\n\(content)"
        }
    }

    /// Copia da salvare nella chat: solo il titolo, senza il contenuto lungo.
    var forDisplay: TutorAttachment {
        var copy = self
        if kind != .page { copy.content = "" }
        return copy
    }

    /// I file di una cartella (anche nelle sottocartelle), al massimo 300: il tutor legge quelli che gli servono.
    /// Restituisce l'allegato e quanti file contiene.
    @MainActor static func folder(at url: URL) -> (TutorAttachment, Int)? {
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        var lines: [String] = []
        for case let file as URL in walker {
            guard lines.count < 300 else { break }
            guard (try? file.resourceValues(forKeys: Set(keys)).isRegularFile) == true,
                  StudyReader.extensions.contains(file.pathExtension.lowercased()) else { continue }
            let relative = file.path.replacingOccurrences(of: url.path + "/", with: "")
            lines.append("- \(relative) (id documento: \(StudyLibrary.shared.add(file, title: relative).uuidString))")
        }
        guard !lines.isEmpty else { return nil }
        return (TutorAttachment(kind: .folder, title: url.lastPathComponent, content: lines.joined(separator: "\n")), lines.count)
    }

    /// Un file del Mac: PDF (anche scansioni), Word, PowerPoint, Excel, testo, immagini. nil se non si sa leggere.
    @MainActor static func file(at url: URL) -> TutorAttachment? {
        guard StudyReader.extensions.contains(url.pathExtension.lowercased()), FileManager.default.isReadableFile(atPath: url.path) else { return nil }
        return TutorAttachment(kind: .file, title: url.lastPathComponent, content: "", documentID: StudyLibrary.shared.add(url, title: url.lastPathComponent))
    }
}
#endif
