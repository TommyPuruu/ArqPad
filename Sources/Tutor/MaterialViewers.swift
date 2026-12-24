#if os(macOS)
import AppKit
import SwiftUI

/// Apre un materiale con la vista giusta per il suo tipo.
struct MaterialViewer: View {
    @Bindable var item: StudyItem
    var startNow = false
    let close: () -> Void
    @Environment(Workspace.self) private var workspace
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(Look.row).lineLimit(1)
                    Text(item.materialKind?.title ?? "").font(Look.detail).foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                if item.materialKind?.isDocument == true { icon("doc.on.doc", "Copia il testo") { copy() } }
                icon("arrow.down.document", "Esporta in PDF") { exportPDF() }
                icon("arrow.clockwise", "Rifallo da capo") { workspace.prepare(item); close() }
                icon("trash", "Elimina il materiale") { confirmDelete = true }
                Button("Fine", action: close)
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.large)
                    .keyboardShortcut(.cancelAction)
                    .padding(.leading, 10)
            }
            .padding(.leading, 32).padding(.trailing, 16).frame(height: 60)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 720, idealWidth: 780, minHeight: 600, idealHeight: 680)
        .background(Theme.background)
        .confirmationDialog("Eliminare «\(item.title)»?", isPresented: $confirmDelete) {
            Button("Elimina", role: .destructive) {
                close()
                workspace.deleteMaterial(item)
            }
        } message: {
            Text("Si perdono anche i progressi di ripasso. Non si può annullare.")
        }
    }

    private func icon(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { QuietIcon(symbol: symbol) }
            .buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    @ViewBuilder
    private var content: some View {
        switch item.materialKind {
        case .flashcards: FlashcardSession(item: item, startNow: startNow)
        case .quiz:
            QuizSession(item: item) { wrong, given in
                let list = wrong.map { q in
                    let right = q.options.indices.contains(q.answer) ? q.options[q.answer] : "?"
                    return "Domanda: \(q.question)\nHo risposto: \(given[q.id] ?? "?")\nRisposta giusta: \(right)"
                }.joined(separator: "\n\n")
                askTutor("Nel quiz «\(item.title)» ho sbagliato queste domande. Per ognuna fammi capire quale ragionamento mi ha portato all'errore e rispiegami il concetto. Parti dalla prima e aspetta che abbia capito prima di passare alla successiva:\n\n\(list)",
                         display: "Rispiegami le domande sbagliate del quiz «\(item.title)»")
            }
        case .exercises:
            ExerciseList(item: item) { n, exercise in
                askTutor("Sto facendo questo esercizio e mi serve un aiuto: dammi un suggerimento per andare avanti, senza darmi subito tutta la soluzione.\n\n\(exercise.text)",
                         display: "Aiutami con l'esercizio \(n) di «\(item.title)»")
            }
        case .simulation: ExamSimulationView(item: item)
        default:
            ScrollView {
                StudyMarkdown(text: item.text, size: 15)
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(28)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func exportPDF() {
        Task {
            guard let url = await MaterialExport.exportPDF(item) else { return }
            workspace.showToast("PDF salvato: \(url.lastPathComponent)")
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.text, forType: .string)
        workspace.showToast("Testo copiato")
    }

    /// Manda una domanda alla chat del tutor della materia e chiude il foglio.
    private func askTutor(_ prompt: String, display: String) {
        // Nella materia risponde la sua chat; altrove quella accanto, senza cambiare pagina.
        if workspace.route.isSubject, let id = item.subjectID, let subject = workspace.subjectWith(id) {
            workspace.subjectTutorVisible = true
            workspace.tutor(for: subject).send(prompt, display: display)
        } else {
            workspace.tutorVisible = true
            workspace.currentTutor.send(prompt, display: display)
        }
        close()
    }
}
#endif
