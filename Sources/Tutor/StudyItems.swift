#if os(macOS)
import AppKit
import Foundation
import SwiftData
import SwiftUI


/// Azioni di studio su un pezzo di testo selezionato in una pagina.
enum StudyAction: CaseIterable {
    case explain, example, simplify, attach, notUnderstood

    var title: String {
        switch self {
        case .explain: "Spiegamelo"
        case .example: "Fammi un esempio"
        case .simplify: "Semplifica"
        case .attach: "Allega alla chat"
        case .notUnderstood: "Segna come non capito"
        }
    }

    var symbol: String {
        switch self {
        case .explain: "text.bubble"
        case .example: "lightbulb"
        case .simplify: "wand.and.stars"
        case .attach: "paperclip"
        case .notUnderstood: "questionmark.circle"
        }
    }
}

/// Collega il testo selezionato nell'editor al tutor e alla dashboard.
@MainActor
enum StudyMenu {
    static weak var workspace: Workspace?

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: "tutorEnabled") || UserDefaults.standard.bool(forKey: "studentMode") }

    /// Voci per il menu del tasto destro (sottomenu "Tutor").
    static func menuItem(for text: String) -> NSMenuItem? {
        guard isEnabled, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let item = NSMenuItem(title: "Tutor", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        item.submenu = menu(for: text)
        return item
    }

    static func menu(for text: String) -> NSMenu {
        let menu = NSMenu()
        for action in StudyAction.allCases {
            if action == .notUnderstood || action == .attach { menu.addItem(.separator()) }
            let item = ClosureMenuItem(action.title) { perform(action, text: text) }
            item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        return menu
    }

    /// `pageID`: pagina da cui viene il testo (se manca, quella aperta).
    static func perform(_ action: StudyAction, text: String, pageID: UUID? = nil) {
        guard let workspace else { return }
        let passage = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let editor = workspace.currentEditor
        let page = pageID.flatMap { workspace.page(with: $0) } ?? editor?.page
        let title = page?.displayTitle ?? "pagina"
        switch action {
        case .notUnderstood:
            let item = StudyItem(kind: "nonCapito", text: passage, pageID: page?.id, blockID: pageID == nil ? editor?.focusedBlockID : nil)
            workspace.context.insert(item)
            workspace.save()
            workspace.showToast("Segnato come non capito: lo ritrovi nella dashboard")
        case .attach:
            showPanel(workspace)
            workspace.currentTutor.attach(TutorAttachment(kind: .text, title: title, content: passage, sourcePageID: page?.id))
            workspace.showToast("Allegato alla chat del tutor")
        case .explain, .example, .simplify:
            let request = switch action {
            case .explain: "Spiegami questo passaggio dei miei appunti in modo chiaro, collegandolo al resto della pagina se serve."
            case .example: "Fammi uno o due esempi concreti per capire questo passaggio dei miei appunti."
            default: "Riscrivi questo passaggio dei miei appunti con parole più semplici, senza perdere i concetti importanti."
            }
            let quoted = passage.split(separator: "\n", omittingEmptySubsequences: false).map { "> " + $0 }.joined(separator: "\n")
            let prompt = "\(request)\n\nDalla pagina «\(title)»\(page.map { " (id: \($0.id.uuidString))" } ?? ""):\n\n\(quoted)"
            let display = "\(action.title): «\(passage.count > 140 ? String(passage.prefix(140)) + "…" : passage)»"
            // Si resta dove si è: risponde la chat di questa pagina (o della materia, o quella generale).
            showPanel(workspace)
            let tutor = workspace.currentTutor
            if tutor.isRunning {
                workspace.showToast("Il tutor sta ancora rispondendo: riprova tra poco")
            } else {
                tutor.send(prompt, display: display)
            }
        }
    }

    /// Mostra il pannello del tutor (nella pagina della materia, la sua chat).
    private static func showPanel(_ workspace: Workspace) {
        workspace.setTutorShown(true)
    }

    /// Allega dei blocchi alla chat del tutor (dal menu del blocco).
    static func attach(blocks: [Block], from page: Page?) {
        guard let workspace, !blocks.isEmpty else { return }
        let text = EditorController.markdown(for: blocks, workspace: workspace)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        showPanel(workspace)
        workspace.currentTutor.attach(TutorAttachment(kind: .text, title: page?.displayTitle ?? "pagina", content: text, sourcePageID: page?.id))
        workspace.showToast(blocks.count == 1 ? "Blocco allegato alla chat del tutor" : "\(blocks.count) blocchi allegati alla chat del tutor")
    }
}
#endif
