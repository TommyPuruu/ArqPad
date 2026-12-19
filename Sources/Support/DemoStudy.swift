#if os(macOS) && DEBUG
import Foundation
import SwiftData

/// Materie, materiali e chat inventati per le schermate del README, solo con `-archivio-prova <cartella>`:
/// `-mostra dashboard|materia|"<titolo di una pagina>"` sceglie che cosa aprire.
enum DemoStudy {
    static func showIfAsked(_ workspace: Workspace) {
        let args = CommandLine.arguments
        guard SyncConfig.testFolder != nil, let i = args.firstIndex(of: "-mostra"), i + 1 < args.count else { return }
        if workspace.subjects().isEmpty { build(workspace) }
        switch args[i + 1] {
        case "dashboard": workspace.open(.dashboard)
        case "materia": if let first = workspace.subjects().first { workspace.open(.subject(first.id)) }
        default: if let page = page(args[i + 1], workspace) { workspace.open(page) }
        }
        if args.contains("-con-tutor") { workspace.tutorVisible = true }
    }

    private static func page(_ title: String, _ ws: Workspace) -> Page? {
        ((try? ws.context.fetch(FetchDescriptor<Page>())) ?? []).first { $0.title == title && !$0.isEffectivelyTrashed }
    }

    private static func build(_ ws: Workspace) {
        // Barra laterale ordinata: via le pagine che servono solo a provare i comandi.
        for p in (try? ws.context.fetch(FetchDescriptor<Page>())) ?? [] where p.parent == nil {
            if p.title.hasPrefix("Solo ") || ["Tutti i comandi", "Pagina vuota", "Pagina bloccata", "Larghezza piena e testo piccolo"].contains(p.title) { p.isTrashed = true }
        }
        let tasks = ws.createPage(title: "Elenco attività", open: false)
        Templates.all.first { $0.title == "Elenco attività" }?.apply(tasks, ws)
        for title in ["Limiti e continuità", "Elenco attività"] { page(title, ws)?.isFavorite = true }

        func subject(_ name: String, _ color: String, exam days: Int, cfu: Int, index: Double,
                     topics: [(String, String, TopicStatus, String)]) -> Subject {
            let s = Subject(name: name, spaceID: ws.currentSpaceID)
            s.colorID = color; s.cfu = cfu; s.sortIndex = index
            s.examDate = Calendar.current.date(byAdding: .day, value: days, to: Date())
            ws.context.insert(s)
            s.pageIDs = topics.compactMap { title, icon, status, text in
                let p = page(title, ws) ?? {
                    let made = ws.createPage(title: title, open: false)
                    made.icon = icon
                    made.sortedBlocks.first?.text = text
                    return made
                }()
                p.topicStatus = status
                return p.id
            }
            return s
        }
        func item(_ kind: MaterialKind, _ title: String, _ s: Subject, _ fill: (StudyItem) -> Void) {
            let i = StudyItem(kind: kind.rawValue, text: "", pageID: nil, blockID: nil)
            i.subjectID = s.id; i.title = title
            fill(i)
            ws.context.insert(i)
        }

        let analysis = subject("Analisi matematica", "blue", exam: 24, cfu: 9, index: 0, topics: [
            ("Limiti e continuità", "", .mastered, ""),
            ("Derivate", "", .studied, ""),
            ("Integrali", "sf:sum:purple", .notUnderstood, "Integrale definito, primitive e teorema fondamentale del calcolo."),
            ("Serie numeriche", "sf:number:orange", .toStudy, "Criteri di convergenza."),
            ("Studio di funzione", "sf:chart.xyaxis.line:blue", .mastered, "Dominio, segno, limiti, derivata prima e seconda.")])
        let history = subject("Storia", "orange", exam: 45, cfu: 6, index: 1, topics: [
            ("Lezione di storia", "", .studied, ""),
            ("Il Medioevo", "sf:building.columns:brown", .mastered, "Feudalesimo, comuni, signorie."),
            ("Il Rinascimento", "sf:paintpalette:red", .toStudy, "Arte e politica nelle corti italiane.")])
        _ = subject("Informatica", "green", exam: 60, cfu: 6, index: 2, topics: [
            ("Algoritmi di ordinamento", "sf:arrow.up.arrow.down:green", .mastered, "Quicksort, mergesort e complessità."),
            ("Strutture dati", "sf:square.stack.3d.up:blue", .studied, "Pile, code, alberi e grafi.")])

        item(.flashcards, "Limiti e derivate", analysis) {
            $0.encode([Flashcard(front: "Che cos'è la derivata di $f$ in $x_0$?", back: "Il limite del rapporto incrementale."),
                       Flashcard(front: "Derivata di $\\sin x$", back: "$\\cos x$"),
                       Flashcard(front: "Limite notevole del seno", back: "$\\lim_{x\\to 0}\\frac{\\sin x}{x}=1$")])
        }
        item(.quiz, "Quiz sui limiti", analysis) {
            $0.encode(QuizSet(questions: [QuizQuestion(question: "Quanto vale $\\lim_{x\\to 0} \\frac{\\sin x}{x}$?", options: ["0", "1", "Infinito", "Non esiste"], answer: 1, explanation: "È il limite notevole del seno."),
                                                  QuizQuestion(question: "Una funzione derivabile è sempre continua?", options: ["Sì", "No"], answer: 0, explanation: "La derivabilità implica la continuità.")], lastScore: 2, bestScore: 2))
        }
        item(.exercises, "Esercizi sulle derivate", analysis) {
            $0.encode([Exercise(text: "Deriva $f(x) = x^2 \\sin x$.", solution: "$2x \\sin x + x^2 \\cos x$"),
                       Exercise(text: "Deriva $g(x) = \\ln(x^2 + 1)$.", solution: "$\\frac{2x}{x^2 + 1}$")])
        }
        item(.flashcards, "La caduta dell'Impero romano", history) {
            $0.encode([Flashcard(front: "In che anno cade l'Impero romano d'Occidente?", back: "Nel 476 d.C.")])
        }

        func chat(_ lines: [(TutorMessage.Role, String)]) -> Data? {
            try? JSONEncoder().encode(lines.map { TutorMessage(role: $0.0, parts: [.text(id: UUID(), $0.1)]) })
        }
        analysis.chatData = chat([
            (.user, "Mi rispieghi gli integrali partendo da quello che ho già studiato?"),
            (.assistant, "Partiamo dalle derivate, che hai già studiato.\n\nL'integrale definito misura l'area sotto il grafico. Il **teorema fondamentale del calcolo** lo collega alle primitive:\n\n$$\\int_a^b f(x)\\,dx = F(b) - F(a)$$\n\nQuindi integrare significa cercare una funzione di cui conosci la derivata."),
            (.user, "Fammi un esempio veloce"),
            (.assistant, "Prendiamo f(x) = x² tra 0 e 1. Una primitiva è x³/3, quindi:\n\n$$\\int_0^1 x^2\\,dx = \\frac{1}{3}$$\n\nVuoi provare tu con f(x) = 2x?")])
        if let limits = page("Limiti e continuità", ws) {
            let saved = TutorChat(key: "page:\(limits.id.uuidString)")
            saved.chatData = chat([
                (.user, "Perché la continuità non implica la derivabilità?"),
                (.assistant, "L'esempio classico è f(x) = |x| in x = 0: il grafico non si interrompe, ma ha uno spigolo.\n\nLe due pendenze sono diverse, −1 a sinistra e +1 a destra, quindi la derivata non esiste. Vale però il contrario: **se è derivabile, è continua**.")])
            ws.context.insert(saved)
        }
        ws.save()
    }
}
#endif
