#if os(macOS)
import Foundation
import SwiftUI

/// Una regola della pipeline per gli appunti: un requisito (come scriverli) o un controllo (cosa verificare alla fine).
nonisolated struct PipelineRule: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case requirement, check }
    var id = UUID()
    var kind: Kind
    var text: String
    var enabled = true
}

/// Pipeline predefinita per studenti universitari: stesura secondo i requisiti, poi verifica e correzione con i controlli.
@MainActor
@Observable
final class NotesPipeline {
    static let shared = NotesPipeline()
    private static let key = "notesPipelineRules"

    var rules: [PipelineRule] {
        didSet { save() }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([PipelineRule].self, from: data) {
            rules = saved
        } else {
            rules = Self.defaults
        }
    }

    var requirements: [PipelineRule] { rules.filter { $0.kind == .requirement } }
    var checks: [PipelineRule] { rules.filter { $0.kind == .check } }

    func reset() { rules = Self.defaults }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: Self.key)
    }

    static let defaults: [PipelineRule] = [
        .init(kind: .requirement, text: "Struttura chiara: titolo, breve indice degli argomenti e sezioni con titoli che seguono l'ordine del corso."),
        .init(kind: .requirement, text: "Ogni definizione ben in evidenza, con il termine in grassetto e la definizione completa e precisa."),
        .init(kind: .requirement, text: "Teoremi, proprietà e leggi con enunciato, ipotesi e tesi; la dimostrazione o derivazione se c'è nelle fonti."),
        .init(kind: .requirement, text: "Formule in LaTeX su un blocco a sé, con la spiegazione di ogni simbolo e dell'unità di misura quando serve."),
        .init(kind: .requirement, text: "Almeno un esempio svolto o un caso concreto per ogni concetto importante."),
        .init(kind: .requirement, text: "Collegamenti tra gli argomenti e prerequisiti da sapere prima."),
        .init(kind: .requirement, text: "Alla fine un riassunto in punti e 5 domande di autoverifica con la risposta."),
        .init(kind: .requirement, text: "Linguaggio chiaro e frasi brevi, usando la terminologia del corso e del professore."),
        .init(kind: .check, text: "Niente di inventato: tutto deve venire dalle fonti; quello che aggiungi tu va segnato con «(integrazione)»."),
        .init(kind: .check, text: "Nessun argomento delle fonti dimenticato o trattato in modo troppo sbrigativo."),
        .init(kind: .check, text: "Formule ed esempi giusti: simboli coerenti in tutto il testo e nessun errore di calcolo."),
        .init(kind: .check, text: "Definizioni e enunciati corretti e completi, senza ipotesi mancanti."),
        .init(kind: .check, text: "Formattazione coerente e leggibile, senza ripetizioni inutili."),
    ]
}

/// Impostazioni → Pipeline per gli appunti: requisiti e controlli, da modificare, aggiungere o spegnere.
struct NotesPipelineSettings: View {
    @State private var pipeline = NotesPipeline.shared

    var body: some View {
        Section {
            rules(.requirement)
            Button("Aggiungi un requisito", systemImage: "plus") {
                pipeline.rules.append(PipelineRule(kind: .requirement, text: ""))
            }
        } header: {
            Text("Appunti del tutor: requisiti")
        } footer: {
            Text("Come il tutor scrive gli appunti (in ArqPad o in PDF) quando glieli chiedi dalla pagina di una materia.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        Section {
            rules(.check)
            Button("Aggiungi un controllo", systemImage: "plus") {
                pipeline.rules.append(PipelineRule(kind: .check, text: ""))
            }
        } header: {
            Text("Appunti del tutor: controlli")
        } footer: {
            HStack(alignment: .top) {
                Text("Dopo la prima stesura il tutor rilegge le fonti, verifica gli appunti con questi controlli e corregge quello che non va.")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("Ripristina predefiniti") { pipeline.reset() }
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private func rules(_ kind: PipelineRule.Kind) -> some View {
        ForEach($pipeline.rules) { $rule in
            if rule.kind == kind {
                HStack(alignment: .top, spacing: 8) {
                    Toggle("", isOn: $rule.enabled).labelsHidden().toggleStyle(.checkbox)
                    TextField("", text: $rule.text, prompt: Text(kind == .requirement ? "Nuovo requisito" : "Nuovo controllo"), axis: .vertical)
                        .labelsHidden()
                        .lineLimit(1...4)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .foregroundStyle(rule.enabled ? .primary : .secondary)
                    Button {
                        pipeline.rules.removeAll { $0.id == rule.id }
                    } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                        .help("Elimina")
                }
            }
        }
    }
}

// MARK: - Creare appunti

struct NotesRequest {
    var title = ""
    var sources: Set<UUID> = []
    var destinationID: UUID?
    var inQuaderno = true
    var asPDF = false
    var depth = "Completi"
    var notes = ""
    /// Regole spente solo per questa volta.
    var skipped: Set<UUID> = []
}

/// Finestra "Nuovi appunti": fonti (pagine e PDF della materia), dove salvarli, formato e regole della pipeline.
struct NotesCreator: View {
    let subject: Subject
    let close: () -> Void
    @Environment(Workspace.self) private var workspace
    @State private var request = NotesRequest()
    @State private var pipeline = NotesPipeline.shared

    private var topics: [Page] { workspace.topics(of: subject) }
    private var folders: [Page] { subject.pageIDs.compactMap { workspace.page(with: $0) } }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Titolo", text: $request.title, prompt: Text("es. Lezione 5 – Integrali impropri"))
                    Picker("Livello", selection: $request.depth) {
                        ForEach(["Essenziali", "Completi", "Molto dettagliati"], id: \.self) { Text($0) }
                    }
                } header: { Text("Nuovi appunti di \(subject.name)") }

                Section("Fonti") {
                    if topics.isEmpty {
                        Text("La materia non ha ancora pagine o PDF.").foregroundStyle(.secondary)
                    }
                    ForEach(topics) { page in
                        Toggle(isOn: Binding(
                            get: { request.sources.contains(page.id) },
                            set: { if $0 { request.sources.insert(page.id) } else { request.sources.remove(page.id) } }
                        )) {
                            Label { Text(page.displayTitle) } icon: { PageGlyph(page: page, size: 13) }
                        }
                        .toggleStyle(.checkbox)
                    }
                }

                Section("Dove") {
                    Toggle("Pagina in ArqPad", isOn: $request.inQuaderno)
                    if request.inQuaderno {
                        Picker("Cartella", selection: $request.destinationID) {
                            Text("Spazio aperto").tag(UUID?.none)
                            ForEach(folders) { Text($0.displayTitle).tag(UUID?.some($0.id)) }
                        }
                    }
                    Toggle("Anche in PDF", isOn: $request.asPDF)
                }

                Section {
                    ForEach(pipeline.rules.filter(\.enabled)) { rule in
                        Toggle(isOn: Binding(
                            get: { !request.skipped.contains(rule.id) },
                            set: { if $0 { request.skipped.remove(rule.id) } else { request.skipped.insert(rule.id) } }
                        )) {
                            Label(rule.text, systemImage: rule.kind == .requirement ? "list.bullet" : "checkmark.shield")
                                .font(.system(size: 12))
                        }
                        .toggleStyle(.checkbox)
                    }
                    TextField("Indicazioni in più", text: $request.notes, prompt: Text("Facoltativo"), axis: .vertical)
                        .lineLimit(1...3)
                } header: {
                    Text("Requisiti e controlli")
                } footer: {
                    Text("Si modificano in Impostazioni → Studio. Qui puoi spegnerne qualcuno solo per questa volta.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            HStack {
                Text("Prima stesura, poi verifica sulle fonti: può volerci qualche minuto.")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("Annulla", action: close).keyboardShortcut(.cancelAction)
                Button("Crea appunti") {
                    workspace.createNotes(request, for: subject)
                    close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(request.sources.isEmpty || (!request.inQuaderno && !request.asPDF))
            }
            .padding(16)
        }
        .frame(width: 560, height: 640)
        .onAppear { request.destinationID = folders.first(where: \.isFolder)?.id }
    }
}

extension Workspace {
    /// Appunti con la pipeline: stesura con i requisiti, verifica con i controlli, poi pagina e/o PDF.
    func createNotes(_ request: NotesRequest, for subject: Subject) {
        let pipeline = NotesPipeline.shared
        let requirements = pipeline.requirements.filter { $0.enabled && !request.skipped.contains($0.id) && !$0.text.isEmpty }
        let checks = pipeline.checks.filter { $0.enabled && !request.skipped.contains($0.id) && !$0.text.isEmpty }
        let sources = request.sources.compactMap { page(with: $0) }
        let title = request.title.trimmingCharacters(in: .whitespaces).isEmpty ? "Appunti di \(subject.name)" : request.title
        let tutor = tutor(for: subject)
        let destination = request.destinationID.flatMap { page(with: $0) }
        let jobID = UUID()
        notesJobs[jobID] = "Prima stesura di «\(title)»…"

        let sourceList = sources.map { "- \($0.displayTitle) (id: \($0.id.uuidString))" }.joined(separator: "\n")
        let draftPrompt = """
        Scrivi appunti universitari \(request.depth.lowercased()) dal titolo «\(title)» per la materia «\(subject.name)».
        Fonti da leggere tutte con leggi_pagina prima di scrivere (contengono anche il testo dei PDF):
        \(sourceList)

        Requisiti:
        \(requirements.enumerated().map { "\($0.offset + 1). \($0.element.text)" }.joined(separator: "\n"))
        \(request.notes.isEmpty ? "" : "\nIndicazioni dell'utente: \(request.notes)")

        Formato: Markdown (# titolo, ## sezioni, - elenchi, **grassetto**, > per le definizioni). Ogni formula va in un blocco: una riga con solo $$, la formula LaTeX, una riga con solo $$. Niente emoji. Rispondi solo con gli appunti, a partire dalla riga «# \(title)».
        """
        Task {
            do {
                var draft = try await tutor.generate(draftPrompt)
                var report = ""
                if !checks.isEmpty {
                    notesJobs[jobID] = "Verifica di «\(title)» sulle fonti…"
                    let checkPrompt = """
                    Questa è la bozza degli appunti «\(title)» della materia «\(subject.name)». Rileggi le fonti con leggi_pagina e verificala con questi controlli, correggendo tutto quello che non va:
                    \(checks.enumerated().map { "\($0.offset + 1). \($0.element.text)" }.joined(separator: "\n"))

                    Fonti:
                    \(sourceList)

                    Requisiti che gli appunti devono continuare a rispettare:
                    \(requirements.map { "- " + $0.text }.joined(separator: "\n"))

                    Rispondi SOLO in questo formato:
                    @@appunti
                    (la versione corretta e completa degli appunti, stesso formato Markdown)
                    @@verifica
                    (un elenco puntato: per ogni controllo «OK» oppure cosa hai corretto)

                    BOZZA:
                    \(draft)
                    """
                    let checked = try await tutor.generate(checkPrompt)
                    let fields = MaterialBuilder.fields(checked)
                    if let fixed = fields.first(where: { $0.0 == "appunti" })?.1, fixed.count > draft.count / 3 {
                        draft = fixed
                    }
                    report = fields.first(where: { $0.0 == "verifica" })?.1 ?? ""
                }
                let page = notesPage(title: title, markdown: draft, report: report, in: destination)
                notesJobs[jobID] = nil
                showToast("Appunti pronti: \(page.displayTitle)")
                if request.asPDF { export(page, as: .pdf) }
                if !request.inQuaderno {
                    page.isTrashed = true
                    save()
                } else {
                    open(page)
                }
            } catch {
                notesJobs[jobID] = nil
                alert("Appunti non creati", error.localizedDescription)
            }
        }
    }

    private func notesPage(title: String, markdown: String, report: String, in parent: Page?) -> Page {
        var lines = EditorController.parseMarkdown(markdown)
        if let first = lines.first, first.kind == .heading1 { lines.removeFirst() }
        let page = createPage(in: parent, title: title, open: false, addLink: false)
        for block in page.blocks ?? [] { context.delete(block) }
        var all = lines
        if !report.isEmpty {
            all.append(EditorController.ParsedLine(kind: .divider, text: ""))
            all.append(EditorController.ParsedLine(kind: .heading3, text: "Controlli del tutor"))
            all += EditorController.parseMarkdown(report)
        }
        for (i, line) in all.enumerated() {
            let b = Block(kind: line.kind, text: line.text, indent: line.indent, sortIndex: Double(i))
            b.isChecked = line.checked
            b.language = line.language
            context.insert(b)
            b.page = page
        }
        page.touch()
        save()
        return page
    }
}
#endif
