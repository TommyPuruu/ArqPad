#if os(macOS) && DEBUG
import Foundation
import SwiftData

/// Materie, materiali e chat inventati per le schermate del README, solo con `-archivio-prova <cartella>`:
/// `-mostra dashboard|materia|tela|"<titolo di una pagina>"` sceglie che cosa aprire.
enum DemoStudy {
    static func showIfAsked(_ workspace: Workspace) {
        let args = CommandLine.arguments
        guard SyncConfig.testFolder != nil, let i = args.firstIndex(of: "-mostra"), i + 1 < args.count else { return }
        if workspace.subjects().isEmpty { build(workspace) }
        switch args[i + 1] {
        case "dashboard": workspace.open(.dashboard)
        case "tela": openBoard(workspace)
        case "materia": if let first = workspace.subjects().first { workspace.open(.subject(first.id)) }
        default: if let page = page(args[i + 1], workspace) { workspace.open(page) }
        }
        if args.contains("-con-tutor") { workspace.tutorVisible = true }
        // "-prova-strumenti": il tutor crea una pagina, la rilegge e salva delle flashcard; il risultato va nel terminale.
        if args.contains("-prova-strumenti") { Task { await tryTools(workspace) } }
        // "-grafico": pagina "Grafici di prova"; "-grafico-apri <n>" apre l'editor dell'ennesimo grafico, "-tratti <json>" con una scrittura da leggere.
        if args.contains("-grafico") {
            let test = page("Grafici di prova", workspace) ?? workspace.createPage(title: "Grafici di prova")
            if (test.blocks ?? []).count < 4 { TutorTools.fill(test, markdown: GraphDemo.markdown, workspace: workspace) }
            // Il comando "/" su una riga con del testo: aggiunge il grafico sotto e apre l'editor. Poi equazione → grafico.
            if args.contains("-inserisci"), let first = test.sortedBlocks.first(where: { $0.kind == .text }) {
                Task {
                try? await Task.sleep(for: .seconds(2))
                let editor = EditorController(page: test, workspace: workspace)
                print("voci /grafico: \(editor.slashItems(for: "grafico").map(\.title))")
                editor.convert(first, to: .graph)
                print("inserito: \(test.sortedBlocks.map(\.kind.rawValue)) editor aperto: \(editor.editingGraphBlockID != nil)")
                if let equation = test.sortedBlocks.first(where: { $0.kind == .equation }) { editor.turn(equation, into: .graph); print("equazione → \(equation.kind.rawValue): \(equation.text)") }
                print(EditorController.parseMarkdown("```grafico\ny = x^2\na = 1\n```").map { "\($0.kind.rawValue) \($0.text)" })
                print("FINE GRAFICI")
                fflush(stdout)
                }
            }
            workspace.open(test)
        }
        // "-formula-mano <simboli>": una formula scritta a mano in una pagina, o con "-in-tela" sulla tela infinita.
        if args.contains("-formula-mano") {
            let test = workspace.createPage(title: "Formula di prova"), board = args.contains("-in-tela")
            if board { test.becomeBoard(in: workspace.context) }
            test.inkData = GraphDemo.handwriting(at: board ? CGPoint(x: -120, y: -40) : CGPoint(x: 60, y: 260))?.dataRepresentation()
            workspace.save()
            workspace.open(test)
        }
        // "-forme <quale>": tela con forme e linee in tutti gli stili.
        if args.contains("-forme") {
            let test = workspace.createPage(title: "Forme di prova")
            test.becomeBoard(in: workspace.context)
            workspace.open(test)
        }
        // "-audio-prova <file>": registrazione di prova collegata agli appunti, in ascolto.
        if let a = args.firstIndex(of: "-audio-prova"), a + 1 < args.count, let audio = try? Data(contentsOf: URL(filePath: args[a + 1])) {
            let test = workspace.createPage(title: "Lezione di prova")
            AudioNotes.demo(test, audio: audio, from: 4) { workspace.context.insert($0); $0.page = test }
            workspace.open(test)
        }
        // "-scritta-prova <parole>" e "-cerca <parola>": inchiostro di prova e ricerca aperta; "-apri-trovata" apre la pagina.
        if let a = args.firstIndex(of: "-scritta-prova"), a + 1 < args.count {
            let test = workspace.createPage(title: "Appunti a penna")
            test.inkData = InkText.demo(args[a + 1], at: CGPoint(x: 80, y: 1100)).dataRepresentation()
            workspace.save()
            if let c = args.firstIndex(of: "-cerca"), c + 1 < args.count {
                workspace.open(.dashboard)
                workspace.searchSeed = args[c + 1]
                Task {
                    try? await Task.sleep(for: .seconds(2)); workspace.isSearchPresented = true
                    try? await Task.sleep(for: .seconds(6))
                    print("trovata: \(InkText.shared.line(in: test.id, matching: args[c + 1])?.text ?? "no")"); fflush(stdout)
                    if args.contains("-apri-trovata") { workspace.isSearchPresented = false; workspace.open(test); InkText.shared.reveal(args[c + 1], in: test.id) }
                }
            }
        }
        // "-pdf-scritto <file>": PDF con scritte della penna, a sé o dentro una pagina ("-dentro"); "-pdf-esporta" lo salva con le scritte.
        if let a = args.firstIndex(of: "-pdf-scritto"), a + 1 < args.count, let data = try? Data(contentsOf: URL(filePath: args[a + 1])) {
            let test = workspace.createPage(title: "Dispensa di prova")
            let block = Block(kind: .pdf, sortIndex: -1)
            block.fileData = data; block.fileName = "Dispensa.pdf"
            let ink = InkText.demo("Da ripassare bene", at: CGPoint(x: 90, y: 300)).dataRepresentation()
            block.pdfInk = [0: ink, 1: ink, 2: ink, 3: ink]
            workspace.context.insert(block); block.page = test
            if args.contains("-dentro") { test.sortedBlocks.last?.text = "Appunti sulla dispensa" }
            if let test = SyncConfig.testFolder { try? PDFInk.merged(data, ink: block.pdfInk).write(to: test.appending(path: "esportato.pdf")) }
            workspace.open(test)
        }
        // "-con-file <cartella>": pagina "Materiale di prova" nella prima materia, con un allegato per ogni file.
        if let f = args.firstIndex(of: "-con-file"), f + 1 < args.count, page("Materiale di prova", workspace) == nil { addFiles(URL(filePath: args[f + 1]), workspace) }
        // "-strumento <nome> <json>" (anche più volte): usa uno strumento del tutor e scrive il risultato e il tempo nel terminale.
        let calls = args.indices.filter { args[$0] == "-strumento" && $0 + 2 < args.count }.map { (args[$0 + 1], args[$0 + 2]) }
        if !calls.isEmpty {
            Task {
                for (name, json) in calls {
                    var input = (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]) ?? [:]
                    // "id": "@titolo" sta per l'id della pagina, "@titolo/nome" per quello di un allegato.
                    if let raw = input["id"] as? String, raw.hasPrefix("@") {
                        let parts = raw.dropFirst().split(separator: "/", maxSplits: 1).map(String.init)
                        let sources = page(parts[0], workspace).map { StudyLibrary.shared.sources(of: $0) } ?? []
                        input["id"] = parts.count == 1 ? sources.first?.id : sources.first { $0.title.contains(parts[1]) }?.id
                    }
                    let start = Date()
                    let out = await TutorTools.run(name, input, workspace: workspace)
                    print("== \(name) \(json) · \(String(format: "%.2f", Date().timeIntervalSince(start))) s · errore \(out.isError) · immagine \(out.image?.count ?? 0)\n\(out.text)")
                    if let image = out.image, let test = SyncConfig.testFolder { try? image.write(to: test.appending(path: "guarda.jpg")) }
                }
                print("FINE STRUMENTI")
                fflush(stdout)
            }
        }
        // "-chiedi <testo>" (anche più volte): manda davvero le domande al tutor e scrive le risposte nel terminale.
        let questions = args.indices.filter { args[$0] == "-chiedi" && $0 + 1 < args.count }.map { args[$0 + 1] }
        if !questions.isEmpty {
            let tutor = workspace.currentTutor
            Task {
                for question in questions {
                    tutor.send(question)
                    while tutor.isRunning { try? await Task.sleep(for: .milliseconds(200)) }
                    for case .tool(_, let step) in tutor.messages.last?.parts ?? [] { print("PASSO \(step)") }
                    print("RISPOSTA<<<\(tutor.lastAnswer)>>>\(tutor.messages.last?.error ?? "")")
                    fflush(stdout)
                }
                print("FINE")
                fflush(stdout)
            }
        }
        // "-prova-quiz <cartella>": prepara davvero un quiz, lo scrive nel terminale e lo esporta in PDF.
        if let q = args.firstIndex(of: "-prova-quiz"), q + 1 < args.count, let subject = workspace.subjects().first {
            let folder = URL(filePath: args[q + 1])
            var options = MaterialOptions()
            options.kind = .quiz
            options.count = 3
            let item = workspace.createMaterial(options, for: subject)
            Task {
                while workspace.generatingMaterials.contains(item.id) { try? await Task.sleep(for: .milliseconds(200)) }
                print(item.failure ?? MaterialExport.markdown(for: item))
                print("PDF \(await MaterialExport.write(item, to: folder.appending(path: "quiz.pdf")))\nFINE")
                fflush(stdout)
            }
        }
    }

    private static func addFiles(_ folder: URL, _ ws: Workspace) {
        guard let subject = ws.subjects().first, let parent = subject.pageIDs.compactMap({ ws.page(with: $0) }).first else { return }
        let made = ws.createPage(in: parent, title: "Materiale di prova", open: false, addLink: false)
        for b in made.blocks ?? [] { ws.context.delete(b) }
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent }
        for (i, url) in files.enumerated() {
            let kind = StudyReader.kind(ofFile: url.lastPathComponent)
            let b = Block(kind: kind == .pdf ? .pdf : kind == .image ? .image : .file, sortIndex: Double(i))
            b.fileName = url.lastPathComponent
            b.fileData = try? Data(contentsOf: url)
            ws.context.insert(b)
            b.page = made
        }
        made.touch()
        ws.save()
    }

    private static func tryTools(_ ws: Workspace) async {
        let text = #"""
        # Prova formule
        La **derivata** di $\sin x$ è \(\cos x\).
        \[\int_0^1 x^2\,dx = \frac{1}{3}\]
        - se $x_1 > 0$ allora *cresce*

        | $f$ | $f'$ |
        |---|---|
        | $|x|$ | non esiste in $0$ |
        """#
        func show(_ name: String, _ args: [String: Any]) async {
            let out = await TutorTools.run(name, args, workspace: ws)
            print("== \(name) errore=\(out.isError)\n\(out.text)")
        }
        await show("crea_pagina", ["titolo": "Prova formule", "contenuto": text])
        if let made = page("Prova formule", ws) {
            for b in made.sortedBlocks {
                print("blocco \(b.kind.rawValue): \(b.text.replacingOccurrences(of: "\u{FFFC}", with: "#")) \(b.runs.compactMap(\.format.equation))")
            }
            await show("leggi_pagina", ["id": made.id.uuidString])
            await show("segna_argomento", ["id": made.id.uuidString, "stato": "Studiato"])
        }
        await show("cerca_appunti", ["testo": "continuita"])
        let cards = [["fronte": "Derivata di $x^2$?", "retro": "$2x$"], ["fronte": "Limite notevole?", "retro": "$1$"]]
        await show("salva_flashcard", ["materia": "Analisi", "titolo": "Dalla chat", "carte": cards])
        await show("salva_flashcard", ["materia": "Analisi matematica", "titolo": "Dalla chat", "carte": cards])
        await show("salva_flashcard", ["materia": "Chimica", "titolo": "X", "carte": cards])
        await show("situazione_studio", ["materia": "Analisi matematica"])
        fflush(stdout)
    }

    private static func openBoard(_ ws: Workspace) {
        let title = "Fine dell'Impero romano"
        if let page = page(title, ws) { return ws.open(page) }
        let page = ws.createPage(title: title, open: false)
        page.becomeBoard(in: ws.context)
        BoardModel(page: page, context: ws.context) { ws.save() }.seedDemo()
        ws.open(page)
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
        item(.simulation, "Simulazione di Analisi", analysis) {
            $0.encode(ExamSimulation(minutes: 90, exam: "## Esercizio 1\nStudia la funzione $f(x) = x e^{-x}$.\n## Esercizio 2\nCalcola $\\int_0^1 x^2 dx$.", solutions: "La funzione ha un massimo in $x = 1$.\n\nL'integrale vale $1/3$."))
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
            (.assistant, "Prendiamo $f(x) = x^2$ tra $0$ e $1$. Una primitiva è $\\frac{x^3}{3}$, quindi:\n\n$$\\int_0^1 x^2\\,dx = \\frac{1}{3}$$\n\nVuoi provare tu con $f(x) = 2x$?")])
        if let limits = page("Limiti e continuità", ws) {
            let saved = TutorChat(key: "page:\(limits.id.uuidString)")
            saved.chatData = chat([
                (.user, "Perché la continuità non implica la derivabilità?"),
                (.assistant, "L'esempio classico è $f(x) = |x|$ in $x = 0$: il grafico non si interrompe, ma ha uno spigolo.\n\nLe due pendenze sono diverse, $-1$ a sinistra e $+1$ a destra, quindi la derivata non esiste. Vale però il contrario: **se è derivabile, è continua**.")])
            ws.context.insert(saved)
        }
        ws.save()
    }
}
#endif
