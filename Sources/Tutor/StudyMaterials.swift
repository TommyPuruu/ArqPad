#if os(macOS)
import Foundation
import SwiftData
import SwiftUI

/// Su cosa preparare il materiale.
enum MaterialScope: String, CaseIterable, Identifiable {
    case all, weak, chosen
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "Tutta la materia"
        case .weak: "Solo i punti deboli"
        case .chosen: "Argomenti scelti"
        }
    }
}

struct MaterialOptions {
    var kind: MaterialKind = .flashcards
    var scope: MaterialScope = .all
    var chosen: Set<UUID> = []
    var count = 15
    var difficulty = "Media"
    var hoursPerDay = 3
    /// Per la simulazione: la pagina con la simulazione del professore.
    var sourcePageID: UUID?
    var custom = ""
    var notes = ""
    var language = "Italiano"
    // Flashcard
    var cardStyle = "Domanda e risposta"
    var cardsWithExamples = false
    // Quiz
    var questionType = "Scelta multipla"
    var optionCount = 4
    // Esercizi
    var exerciseType = "Misti"
    var stepByStep = true
    // Simulazione
    var minutesOverride = 0
    var withScores = true
    // Piano di studio
    var startDate = Date()
    var studyDays: Set<Int> = [2, 3, 4, 5, 6]
    var reviewDays = 3
    var sessionStyle = "Blocchi da 50 minuti + 10 di pausa"
    var includeSimulations = true
    // Riassunto, formulario, personalizzato
    var length = "Medio"
    var summaryStyle = "Elenchi puntati"
    var formulaExtras: Set<String> = ["Significato dei simboli", "Quando si usa"]
}

// MARK: - Richiesta a Claude e lettura della risposta

enum MaterialBuilder {
    @MainActor
    static func prompt(_ options: MaterialOptions, subject: Subject, workspace: Workspace) -> String {
        let topics = workspace.topics(of: subject)
        let pages: [Page]
        switch options.scope {
        case .all: pages = topics
        case .weak: pages = topics.filter { $0.topicStatus == .notUnderstood || $0.topicStatus == .studied }
        case .chosen: pages = topics.filter { options.chosen.contains($0.id) }
        }
        var lines: [String] = []
        let kind = options.kind
        switch kind {
        case .flashcards:
            lines.append("Prepara \(options.count) flashcard per la materia «\(subject.name)»: davanti una sola domanda precisa, dietro la risposta breve. Ogni carta verifica una cosa sola e si capisce anche da sola; alterna definizioni, perché, confronti e applicazioni, non solo formule da ricordare.")
        case .quiz:
            lines.append("Prepara un quiz di \(options.count) domande a scelta multipla (4 opzioni, una sola giusta) per la materia «\(subject.name)», difficoltà \(options.difficulty.lowercased()). Le opzioni sbagliate nascono da errori tipici degli studenti e hanno lunghezza simile a quella giusta. Risolvi ogni domanda prima di scegliere la risposta giusta, varia la sua posizione, e nella spiegazione, in poche frasi, di' perché è giusta e quale errore porta alle altre.")
        case .exercises:
            lines.append("Prepara \(options.count) esercizi per la materia «\(subject.name)», difficoltà \(options.difficulty.lowercased()), dal più semplice al più difficile, ognuno con la soluzione completa passo per passo. Controlla i calcoli e che i dati bastino per risolverlo.")
        case .simulation:
            let source = options.sourcePageID.flatMap { workspace.page(with: $0) }
            lines.append("Prepara una NUOVA simulazione d'esame per la materia «\(subject.name)».")
            if let source {
                lines.append("Il modello è la simulazione del professore nella pagina «\(source.displayTitle)» (id: \(source.id.uuidString)): leggila per prima. Rispetta la sua struttura, il numero e il tipo di domande ed esercizi, il punteggio, la difficoltà e la durata, ma con esercizi diversi.")
            }
        case .plan:
            let exam = subject.examDate.map { $0.formatted(date: .complete, time: .omitted) } ?? "non ancora fissata (chiedi di fissarla nelle note del piano)"
            lines.append("Prepara un piano di studio giorno per giorno per la materia «\(subject.name)», da oggi (\(Date().formatted(date: .complete, time: .omitted))) all'esame (\(exam)), con circa \(options.hoursPerDay) ore al giorno.")
            lines.append("Dai la precedenza agli argomenti Da studiare e Non capito, lascia gli ultimi giorni al ripasso e alle simulazioni. Per ogni giorno indica gli argomenti (con il titolo della pagina) e cosa fare. Alterna studio nuovo, esercizi e richiami degli argomenti dei giorni prima (dopo circa 1, 3 e 7 giorni). Usa situazione_studio per vedere i punti deboli.")
        case .summary:
            lines.append("Prepara un riassunto chiaro della materia «\(subject.name)» con i concetti chiave, le definizioni e i collegamenti tra gli argomenti.")
        case .formulas:
            lines.append("Prepara un formulario completo della materia «\(subject.name)»: tutte le formule, raggruppate per argomento, ognuna con una riga che spiega i simboli e quando si usa.")
        case .custom:
            lines.append("Per la materia «\(subject.name)» prepara questo: \(options.custom)")
        }
        lines += extraLines(options)
        if !pages.isEmpty {
            lines.append("\nArgomenti da usare (prima di scrivere leggili con leggi_pagina, e gli allegati con leggi_documento):")
            for page in pages.prefix(80) {
                lines.append("- \(page.displayTitle) [\(page.topicStatus.title)] (id: \(page.id.uuidString))")
            }
        }
        lines.append("Basati su quello che c'è negli appunti; se manca qualcosa integra con le tue conoscenze, senza attribuirlo agli appunti.")
        if !options.notes.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.append("Indicazioni dell'utente: \(options.notes)")
        }
        lines.append(outputRules(kind))
        return lines.joined(separator: "\n")
    }

    /// Come scrivere e in che formato rispondere.
    static func outputRules(_ kind: MaterialKind) -> String {
        """

        Scrittura: Markdown semplice (titoli con #, elenchi con -, grassetto, tabelle). Niente emoji.
        \(TutorPrompt.mathRules)
        Rispondi SOLO in questo formato, senza testo prima o dopo: ogni campo inizia con una riga che contiene solo la sua etichetta (che comincia con @@) e il contenuto va nelle righe seguenti.
        \(format(kind))
        """
    }

    /// Le richieste salvate dalle versioni precedenti chiedevano formule in caratteri normali: rifacendo il materiale si usa la regola nuova.
    static func upgraded(_ request: String) -> String {
        request.replacingOccurrences(
            of: "Le formule vanno in LaTeX su una riga da sola, tra $$ e $$; nel testo normale non usare il simbolo $ (scrivi x², √, π…). Niente emoji.",
            with: "Niente emoji.\n" + TutorPrompt.mathRules)
    }

    /// Le opzioni scelte nella finestra, come istruzioni per Claude.
    private static func extraLines(_ o: MaterialOptions) -> [String] {
        var out: [String] = []
        switch o.kind {
        case .flashcards:
            out.append("Tipo di carte: \(o.cardStyle.lowercased()).")
            if o.cardsWithExamples { out.append("Sul retro aggiungi un breve esempio quando aiuta.") }
        case .quiz:
            switch o.questionType {
            case "Vero o falso": out.append("Tutte le domande sono vero o falso: due opzioni, «Vero» e «Falso».")
            case "Misto": out.append("Alterna domande a scelta multipla (\(o.optionCount) opzioni) e vero o falso (opzioni «Vero» e «Falso»).")
            default: out.append("Ogni domanda ha \(o.optionCount) opzioni.")
            }
        case .exercises:
            out.append("Tipo di esercizi: \(o.exerciseType.lowercased()).")
            out.append(o.stepByStep ? "Le soluzioni sono complete, passo per passo, con i ragionamenti." : "Le soluzioni danno solo i passaggi chiave e il risultato.")
        case .simulation:
            if o.minutesOverride > 0 { out.append("Durata della prova: \(o.minutesOverride) minuti.") }
            if o.withScores { out.append("Indica il punteggio di ogni domanda come nella simulazione del professore.") }
        case .plan:
            let names = [1: "domenica", 2: "lunedì", 3: "martedì", 4: "mercoledì", 5: "giovedì", 6: "venerdì", 7: "sabato"]
            let days = o.studyDays.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }.compactMap { names[$0] }
            out.append("Inizia il \(o.startDate.formatted(date: .complete, time: .omitted)). Si studia solo questi giorni: \(days.joined(separator: ", ")).")
            out.append("Organizzazione delle sessioni: \(o.sessionStyle.lowercased()).")
            if o.reviewDays > 0 { out.append("Gli ultimi \(o.reviewDays) giorni prima dell'esame sono solo di ripasso.") }
            if o.includeSimulations { out.append("Inserisci delle simulazioni d'esame a tempo nelle ultime settimane.") }
        case .summary:
            out.append("Lunghezza: \(o.length.lowercased()). Stile: \(o.summaryStyle.lowercased()).")
        case .formulas:
            if !o.formulaExtras.isEmpty { out.append("Per ogni formula aggiungi: \(o.formulaExtras.sorted().joined(separator: ", ").lowercased()).") }
        case .custom:
            out.append("Lunghezza: \(o.length.lowercased()).")
        }
        if o.language != "Italiano" { out.append("Scrivi tutto in \(o.language.lowercased()).") }
        return out
    }

    private static func format(_ kind: MaterialKind) -> String {
        switch kind {
        case .flashcards:
            return "@@titolo\nun titolo breve\n@@fronte\ndomanda\n@@retro\nrisposta\n(ripeti @@fronte e @@retro per ogni carta)"
        case .quiz:
            return "@@titolo\nun titolo breve\n@@domanda\ntesto della domanda\n@@opzione\nprima opzione\n@@opzione\nseconda opzione\n@@opzione\nterza opzione\n@@opzione\nquarta opzione\n@@giusta\nil numero dell'opzione giusta (da 1 a 4)\n@@spiegazione\nperché è giusta\n(ripeti per ogni domanda)"
        case .exercises:
            return "@@titolo\nun titolo breve\n@@esercizio\ntesto dell'esercizio\n@@soluzione\nsoluzione passo per passo\n(ripeti @@esercizio e @@soluzione per ogni esercizio)"
        case .simulation:
            return "@@titolo\nun titolo breve\n@@durata\nminuti a disposizione (solo il numero)\n@@testo\nil testo completo della simulazione\n@@soluzioni\nle soluzioni complete"
        default:
            return "@@titolo\nun titolo breve\n@@contenuto\nil testo completo"
        }
    }

    /// Divide la risposta nei campi @@etichetta.
    static func fields(_ text: String) -> [(String, String)] {
        var result: [(String, String)] = []
        var key: String?
        var buffer: [String] = []
        func flush() {
            if let key { result.append((key, buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))) }
            buffer = []
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("@@"), trimmed.count < 30 {
                flush()
                key = trimmed.dropFirst(2).trimmingCharacters(in: .whitespaces).lowercased()
            } else if key != nil {
                buffer.append(line)
            }
        }
        flush()
        return result
    }

    struct ParseError: LocalizedError {
        var errorDescription: String? { "La risposta di Claude non era nel formato giusto. Prova a rifarlo." }
    }

    /// Salva nel materiale il contenuto letto dalla risposta.
    @MainActor
    static func apply(_ text: String, to item: StudyItem) throws {
        let fields = fields(text)
        guard let kind = item.materialKind, !fields.isEmpty else { throw ParseError() }
        if let title = fields.first(where: { $0.0 == "titolo" })?.1, !title.isEmpty {
            item.title = String(title.prefix(120))
        } else {
            item.title = kind.title
        }
        switch kind {
        case .flashcards:
            var cards: [Flashcard] = []
            for (key, value) in fields {
                if key == "fronte" { cards.append(Flashcard(front: value, back: "")) }
                if key == "retro", !cards.isEmpty { cards[cards.count - 1].back = value }
            }
            cards.removeAll { $0.front.isEmpty || $0.back.isEmpty }
            guard !cards.isEmpty else { throw ParseError() }
            item.encode(cards)
        case .quiz:
            var questions: [QuizQuestion] = []
            for (key, value) in fields {
                switch key {
                case "domanda": questions.append(QuizQuestion(question: value, options: [], answer: 0, explanation: ""))
                case "opzione" where !questions.isEmpty: questions[questions.count - 1].options.append(value)
                case "giusta" where !questions.isEmpty:
                    let digits = value.filter(\.isNumber)
                    questions[questions.count - 1].answer = max(0, (Int(digits) ?? 1) - 1)
                case "spiegazione" where !questions.isEmpty: questions[questions.count - 1].explanation = value
                default: break
                }
            }
            questions.removeAll { $0.options.count < 2 || $0.answer >= $0.options.count }
            guard !questions.isEmpty else { throw ParseError() }
            item.encode(QuizSet(questions: questions))
        case .exercises:
            var list: [Exercise] = []
            for (key, value) in fields {
                if key == "esercizio" { list.append(Exercise(text: value, solution: "")) }
                if key == "soluzione", !list.isEmpty { list[list.count - 1].solution = value }
            }
            list.removeAll { $0.text.isEmpty }
            guard !list.isEmpty else { throw ParseError() }
            item.encode(list)
        case .simulation:
            let minutes = Int(fields.first { $0.0 == "durata" }?.1.filter(\.isNumber) ?? "") ?? 120
            let exam = fields.first { $0.0 == "testo" }?.1 ?? ""
            guard !exam.isEmpty else { throw ParseError() }
            item.encode(ExamSimulation(minutes: max(10, minutes), exam: exam, solutions: fields.first { $0.0 == "soluzioni" }?.1 ?? ""))
        case .plan, .summary, .formulas, .custom:
            let body = fields.first { $0.0 == "contenuto" }?.1 ?? ""
            guard !body.isEmpty else { throw ParseError() }
            item.text = body
            item.updatedAt = Date()
        }
    }
}

extension Workspace {
    /// Materiali di una materia, i più recenti prima.
    func materials(of subject: Subject) -> [StudyItem] {
        let id = subject.id
        let descriptor = FetchDescriptor<StudyItem>(predicate: #Predicate { $0.subjectID == id }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Crea il materiale e lo fa preparare a Claude in sottofondo.
    @discardableResult
    func createMaterial(_ options: MaterialOptions, for subject: Subject) -> StudyItem {
        let item = StudyItem(kind: options.kind.rawValue, text: "", pageID: options.sourcePageID, blockID: nil)
        item.subjectID = subject.id
        item.title = options.kind.title
        item.request = MaterialBuilder.prompt(options, subject: subject, workspace: self)
        context.insert(item)
        save()
        prepare(item)
        return item
    }

    /// Prepara (o rifà) il materiale con Claude.
    func prepare(_ item: StudyItem) {
        guard let subjectID = item.subjectID, let subject = subjectWith(subjectID), !generatingMaterials.contains(item.id) else { return }
        item.failure = nil
        generatingMaterials.insert(item.id)
        let tutor = tutor(for: subject)
        Task {
            do {
                let text = try await tutor.generate(MaterialBuilder.upgraded(item.request))
                try MaterialBuilder.apply(text, to: item)
            } catch {
                item.failure = error.localizedDescription
            }
            generatingMaterials.remove(item.id)
            save()
            if item.failure == nil { showToast("\(item.title): pronto") }
        }
    }
}
#endif
