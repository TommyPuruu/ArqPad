#if os(macOS)
import Foundation
import SwiftData

/// Strumenti che il tutor può usare sugli appunti. Vedono solo lo spazio aperto, come il resto dell'app.
@MainActor
enum TutorTools {
    /// Risultato di uno strumento: testo e, quando serve, un'immagine da guardare.
    struct Output { var text: String; var isError = false; var image: Data? }

    static let definitions: [[String: Any]] = [
        tool("pagina_aperta",
             "La pagina che l'utente ha aperto in questo momento in ArqPad (id e titolo). Usala quando chiede di 'questa pagina' o 'questi appunti'.",
             [:], required: []),
        tool("cerca_appunti",
             "Cerca in tutto: testo delle pagine, PDF (anche scansioni), file Word, PowerPoint ed Excel, foto, scrittura a mano, trascrizioni delle lezioni e file allegati alla chat. Restituisce i brani più pertinenti con la fonte precisa (pagina del PDF, minuto…) e gli id per leggere il resto. Ignora accenti, singolari e plurali, ma non conosce i sinonimi: aggiungi tu termini equivalenti, anche in inglese se il materiale può esserlo. Se non trovi, riprova con parole diverse.",
             ["testo": ["type": "string", "description": "Parole da cercare, con eventuali sinonimi"],
              "materia": ["type": "string", "description": "Facoltativo: cerca solo in questa materia"],
              "dentro_id": ["type": "string", "description": "Facoltativo: cerca solo in questa pagina o cartella e nelle sue sottopagine"]],
             required: ["testo"]),
        tool("elenca_pagine",
             "Elenca tutte le pagine dello spazio aperto, con cartelle e sottopagine rientrate, e il loro id.",
             [:], required: []),
        tool("indice",
             "Mappa di una materia o di una cartella: per ogni pagina i titoli delle sezioni e gli allegati con il loro indice e il numero di pagine. Usala all'inizio di un lavoro ampio (riassunti, piani, simulazioni, appunti completi) per non dimenticare nulla.",
             ["materia": ["type": "string", "description": "Nome della materia"],
              "id": ["type": "string", "description": "In alternativa: id di una pagina o cartella"]], required: []),
        tool("leggi_pagina",
             "Legge il testo di una pagina in Markdown, con l'elenco dei suoi allegati (quelli brevi sono già inclusi). Se la pagina è lunga dice quante parti ha: leggile tutte se servono.",
             ["id": ["type": "string", "description": "id della pagina"],
              "parte": ["type": "integer", "description": "Facoltativo: quale parte leggere (da 1)"]], required: ["id"]),
        tool("leggi_documento",
             "Legge il testo di un allegato: PDF, file Word, PowerPoint, Excel, foto, scrittura a mano o registrazione. Senza «da» e «a» parte dall'inizio; se il documento è lungo dice da dove continuare.",
             ["id": ["type": "string", "description": "id del documento (da cerca_appunti, indice o leggi_pagina)"],
              "da": ["type": "integer", "description": "Facoltativo: prima pagina, diapositiva o parte (da 1)"],
              "a": ["type": "integer", "description": "Facoltativo: ultima"]], required: ["id"]),
        tool("guarda",
             "Mostra come immagine una pagina di un PDF, una foto o la scrittura a mano. Usala per figure, grafici, schemi e tabelle, e quando il testo letto ha formule rovinate o parole riconosciute male.",
             ["id": ["type": "string", "description": "id del documento"],
              "pagina": ["type": "integer", "description": "Pagina del PDF o parte della scrittura a mano (da 1)"]], required: ["id"]),
        tool("crea_pagina",
             "Crea una nuova pagina negli appunti (per esempio un riassunto, un quiz, delle flashcard o un piano di studio). Usala solo se l'utente lo chiede o lo approva.",
             ["titolo": ["type": "string"],
              "contenuto": ["type": "string", "description": "Contenuto in Markdown: titoli #, elenchi -, liste da fare - [ ], citazioni >, tabelle con |, codice ```, grafici di funzioni ```grafico con una formula per riga (y = x^2, f(x) = \\sin x, \\int_0^2 x^2 dx, x^2+y^2 = 9, a = 2 per un cursore). Formule in LaTeX: $…$ dentro le frasi, $$ su righe a sé per quelle importanti; nelle celle delle tabelle niente formule"],
              "dentro_id": ["type": "string", "description": "Facoltativo: id della pagina o cartella in cui crearla"]],
             required: ["titolo", "contenuto"]),
        tool("situazione_studio",
             "Come sta andando lo studio: stato degli argomenti, pezzi non capiti, domande sbagliate nei quiz e flashcard non ricordate. Usala per decidere cosa ripassare o su cosa interrogare.",
             ["materia": ["type": "string", "description": "Facoltativo: nome della materia. Se manca, tutte"]], required: []),
        tool("salva_flashcard",
             "Salva delle flashcard in una materia: l'utente le ripassa a intervalli. Se esiste già un mazzo con lo stesso titolo aggiunge le carte. Usala solo se l'utente lo chiede o lo approva.",
             ["materia": ["type": "string", "description": "Nome della materia"],
              "titolo": ["type": "string", "description": "Titolo breve del mazzo"],
              "carte": ["type": "array", "items": ["type": "object",
                                                  "properties": ["fronte": ["type": "string", "description": "Una sola domanda, con le formule in LaTeX tra $"],
                                                                 "retro": ["type": "string", "description": "Risposta breve, con le formule in LaTeX tra $"]],
                                                  "required": ["fronte", "retro"]]]],
             required: ["materia", "titolo", "carte"]),
        tool("segna_argomento",
             "Cambia lo stato di studio di una pagina. Usala solo se l'utente lo chiede o lo approva.",
             ["id": ["type": "string", "description": "id della pagina"],
              "stato": ["type": "string", "enum": TopicStatus.allCases.map(\.title)]],
             required: ["id", "stato"]),
    ]

    private static func tool(_ name: String, _ description: String, _ properties: [String: Any], required: [String]) -> [String: Any] {
        ["name": name, "description": description,
         "inputSchema": ["type": "object", "properties": properties, "required": required]]
    }

    /// Nome da mostrare nella chat mentre lo strumento lavora.
    static func label(_ name: String) -> String {
        switch name.replacingOccurrences(of: "mcp__quaderno__", with: "") {
        case "pagina_aperta": "Guardo la pagina aperta"
        case "cerca_appunti": "Cerco negli appunti"
        case "elenca_pagine": "Guardo l'elenco delle pagine"
        case "indice": "Guardo l'indice"
        case "leggi_pagina": "Leggo una pagina"
        case "leggi_documento": "Leggo un documento"
        case "guarda": "Guardo una figura"
        case "crea_pagina": "Creo una pagina"
        case "situazione_studio": "Guardo come sta andando lo studio"
        case "salva_flashcard": "Salvo le flashcard"
        case "segna_argomento": "Aggiorno lo stato dell'argomento"
        default: name
        }
    }

    static func run(_ name: String, _ args: [String: Any], workspace: Workspace) async -> Output {
        switch name {
        case "cerca_appunti": return await searchNotes(args, workspace)
        case "indice": return await outline(args, workspace)
        case "leggi_pagina": return await readPage(args, workspace)
        case "leggi_documento": return await readDocument(args, workspace)
        case "guarda": return await look(args, workspace)
        default:
            let (text, isError) = runNow(name, args, workspace: workspace)
            return Output(text: text, isError: isError)
        }
    }

    private static func runNow(_ name: String, _ args: [String: Any], workspace: Workspace) -> (text: String, isError: Bool) {
        switch name {
        case "pagina_aperta":
            guard let id = workspace.currentPageID, let page = workspace.page(with: id), workspace.isInCurrentSpace(page) else {
                return ("Nessuna pagina aperta: l'utente è nella Home.", false)
            }
            return ("id: \(page.id.uuidString)\ntitolo: \(page.displayTitle)\npercorso: \(path(page))", false)

        case "elenca_pagine":
            var out: [String] = []
            func walk(_ list: [Page], _ depth: Int) {
                for page in list where !page.isDatabaseRow && !page.isDatabaseTemplate {
                    guard out.count < 400 else { return }
                    let kind = page.isFolder ? " [cartella]" : page.isDatabase ? " [database]" : ""
                    out.append(String(repeating: "  ", count: depth) + "- \(page.displayTitle)\(kind) · id: \(page.id.uuidString)")
                    walk(page.visibleChildren, depth + 1)
                }
            }
            walk(workspace.rootPages(), 0)
            return (out.isEmpty ? "Lo spazio non ha pagine." : out.joined(separator: "\n"), false)

        case "crea_pagina":
            let title = args["titolo"] as? String ?? ""
            let content = args["contenuto"] as? String ?? ""
            let parent = lookup(args["dentro_id"], workspace)
            let page = workspace.createPage(in: parent, title: title, open: false, addLink: parent != nil)
            let repeatsTitle = content.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n").first?.trimmingCharacters(in: .whitespaces) == "# \(title)"
            fill(page, markdown: content, skipTitle: repeatsTitle, workspace: workspace)
            workspace.save()
            return ("Pagina creata: \(page.displayTitle) · id: \(page.id.uuidString)", false)

        case "situazione_studio":
            return studySituation(args, workspace)

        case "salva_flashcard":
            return saveFlashcards(args, workspace)

        case "segna_argomento":
            return markTopic(lookup(args["id"], workspace), args, workspace)

        default:
            return ("Strumento sconosciuto: \(name)", true)
        }
    }

    static func pages(_ workspace: Workspace) -> [Page] {
        workspace.allPages().filter { !$0.isEffectivelyTrashed && !$0.isDatabaseTemplate }
    }

    static func lookup(_ value: Any?, _ workspace: Workspace) -> Page? {
        guard let string = value as? String, let id = UUID(uuidString: string.trimmingCharacters(in: .whitespaces)),
              let page = workspace.page(with: id), workspace.isInCurrentSpace(page), !page.isEffectivelyTrashed else { return nil }
        return page
    }

    static func path(_ page: Page) -> String {
        let trail = page.pathAncestors.map(\.displayTitle)
        return ([page.teamspace?.displayTitle ?? "Personale"] + trail).joined(separator: " › ")
    }
}
#endif
