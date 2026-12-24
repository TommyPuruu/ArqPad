import Foundation
import SwiftData

// Modello pronto per CloudKit (vedi CloudSync): tutti i campi con valore di default o opzionali,
// relazioni opzionali con l'inversa, nessun vincolo .unique; i dati che possono crescere
// (file, cronologia, chat) stanno fuori dal record, perché CloudKit accetta al massimo 1 MB per record.

@Model
final class Page {
    var id: UUID = UUID()
    var title: String = ""
    var icon: String = ""
    var cover: String = ""
    /// Copertina caricata dall'utente (cover == "image"), salvata fuori dal database.
    @Attribute(.externalStorage) var coverData: Data?
    /// Inchiostro scritto con Apple Pencil sopra tutta la pagina (PKDrawing), anche sopra il testo.
    @Attribute(.externalStorage) var inkData: Data?
    /// Sfondo della pagina: "" niente, "grid" quadretti, "gridLarge" quadretti grandi, "lines" righe.
    var paperRaw: String = ""
    /// Posizione verticale della copertina (0 = in alto, 1 = in basso), come "Riposiziona" in Notion.
    var coverPosition: Double = 0.5
    /// Commenti della pagina e dei suoi blocchi (JSON di [PageComment]).
    var commentsData: Data?
    /// Cartella: contiene altre pagine, database e cartelle. "simple" = solo nome, come nel Finder.
    var isFolder: Bool = false
    var folderStyle: String = "simple"
    /// Tag a colori come nel Finder (rosso, arancione…), separati da virgola.
    var colorTagsRaw: String = ""
    /// Descrizione breve mostrata accanto all'icona, sotto il titolo e i tag.
    var summary: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var lastOpenedAt: Date?
    var isFavorite: Bool = false
    var isTrashed: Bool = false
    var trashedAt: Date?
    var sortIndex: Double = 0
    var isExpanded: Bool = false
    var fontStyleRaw: String = PageFontStyle.default.rawValue
    var smallText: Bool = false
    var fullWidth: Bool = false
    /// Schema JSON se la pagina è un database.
    var databaseData: Data?
    /// Valori JSON delle proprietà se la pagina è una riga di database.
    var propertiesData: Data?
    var isDatabaseTemplate: Bool = false
    /// Un teamspace è una pagina radice che raccoglie altre pagine (sezione "Teamspace" della barra laterale).
    var isTeamspace: Bool = false
    /// Pagina bloccata: non si può modificare finché non la si sblocca.
    var isLocked: Bool = false
    /// Stato di studio se la pagina è un argomento di una materia ("" = da studiare).
    var studyStatus: String = ""
    @Attribute(.externalStorage) var versionsData: Data?
    var lastVersionAt: Date?
    /// Numero progressivo della riga (proprietà ID).
    var rowNumber: Int = 0

    var parent: Page?
    @Relationship(deleteRule: .cascade, inverse: \Page.parent)
    var children: [Page]? = []
    @Relationship(deleteRule: .cascade, inverse: \Block.page)
    var blocks: [Block]? = []

    init(title: String = "", icon: String = "", parent: Page? = nil, sortIndex: Double = 0) {
        self.id = UUID()
        self.title = title
        self.icon = icon
        self.parent = parent
        self.sortIndex = sortIndex
    }

    var displayTitle: String { title.isEmpty ? (isFolder ? "Nuova cartella" : "Nuova pagina") : title }

    var fontStyle: PageFontStyle {
        get { PageFontStyle(rawValue: fontStyleRaw) ?? .default }
        set { fontStyleRaw = newValue.rawValue }
    }

    var sortedBlocks: [Block] {
        // L'ordine si legge una volta per blocco (leggerlo da SwiftData a ogni confronto costa molto).
        (blocks ?? []).map { ($0.sortIndex, $0) }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    var visibleChildren: [Page] {
        // Le righe di un database non sono sottopagine "normali".
        if databaseData != nil { return [] }
        return (children ?? []).filter { !$0.isTrashed }.sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Antenati dalla radice fino al genitore diretto.
    var ancestors: [Page] {
        var result: [Page] = []
        var current = parent
        while let p = current {
            result.insert(p, at: 0)
            current = p.parent
        }
        return result
    }

    /// Percorso da mostrare: gli antenati senza lo spazio (che è un elenco a parte, non una cartella).
    var pathAncestors: [Page] { ancestors.filter { !$0.isTeamspace } }

    /// Teamspace a cui appartiene la pagina (nil = Privato).
    var teamspace: Page? {
        if isTeamspace { return self }
        return ancestors.first { $0.isTeamspace }
    }

    /// Vero se la pagina o uno dei suoi antenati è nel cestino.
    var isEffectivelyTrashed: Bool {
        if isTrashed { return true }
        return ancestors.contains { $0.isTrashed }
    }

    func isDescendant(of other: Page) -> Bool {
        ancestors.contains { $0.id == other.id }
    }

    func touch() { updatedAt = Date() }

    /// Testo semplice della pagina (ricerca, anteprime, tag): ricalcolato solo quando la pagina cambia.
    var plainText: String {
        let stamp = updatedAt.timeIntervalSinceReferenceDate + Double((blocks ?? []).count)
        if let hit = PageTextCache.text[id], hit.stamp == stamp { return hit.text }
        let text = sortedBlocks.map { $0.kind == .recording ? $0.text + " " + $0.transcriptText : $0.text }.joined(separator: "\n")
        PageTextCache.text[id] = (stamp, text)
        return text
    }
}

@Model
final class Block {
    var id: UUID = UUID()
    var kindRaw: String = BlockKind.text.rawValue
    var text: String = ""
    var isChecked: Bool = false
    var isCollapsed: Bool = false
    var indent: Int = 0
    var sortIndex: Double = 0
    var calloutIcon: String = "sf:lightbulb:yellow"
    var language: String = ""
    var linkedPageID: UUID?
    /// Formattazione in linea (grassetto, colori, link…) codificata in JSON.
    var formatting: Data?
    /// Colore dell'intero blocco: "red" per il testo, "bg_red" per lo sfondo.
    var color: String?
    /// Titolo a comparsa (Toggle heading): nasconde i blocchi rientrati sotto.
    var isToggleHeading: Bool = false
    /// Contenuto della tabella semplice (JSON di `SimpleTable`).
    var tableData: Data?
    /// File caricato (immagine, video, audio, PDF, file): salvato fuori dal database, sincronizzabile con iCloud.
    @Attribute(.externalStorage) var fileData: Data?
    var fileName: String?
    /// Link di immagini/video incorporati, segnalibri e incorporamenti.
    var urlString: String?
    /// Larghezza dell'immagine o del video in frazione della colonna (0 = automatica).
    var mediaWidth: Double = 0
    var hasCaption: Bool = false
    /// Anteprima del segnalibro web (titolo, descrizione, sito) in JSON.
    var bookmarkData: Data?
    /// Blocchi affiancati in colonne: stesso gruppo, colonna numero `columnIndex`.
    var columnGroup: UUID?
    var columnIndex: Int = 0
    /// Trascrizione della registrazione (JSON di [TranscriptWord]).
    @Attribute(.externalStorage) var transcriptData: Data?
    /// Trascrizione attiva per la registrazione (si può accendere o spegnere anche dopo).
    var transcriptEnabled: Bool = true
    /// Lingua usata per la trascrizione (rilevata in automatico se `language` è vuota).
    var transcriptLanguage: String = ""
    /// Pagine del PDF da mostrare, es. "1,3,4" (vuoto = tutte).
    var pdfPagesRaw: String = ""
    /// Ultima modifica del blocco (mostrata in fondo al menu del blocco, come in Notion).
    var updatedAt: Date = Date()
    var page: Page?

    init(kind: BlockKind = .text, text: String = "", indent: Int = 0, sortIndex: Double = 0) {
        self.id = UUID()
        self.kindRaw = kind.rawValue
        self.text = text
        self.indent = indent
        self.sortIndex = sortIndex
    }

    var url: URL? { urlString.flatMap { URL(string: $0) } }

    var bookmark: BookmarkInfo? {
        get { bookmarkData.flatMap { try? JSONDecoder().decode(BookmarkInfo.self, from: $0) } }
        set { bookmarkData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var hasMedia: Bool { fileData != nil || urlString != nil }

    var table: SimpleTable {
        get { tableData.flatMap { try? JSONDecoder().decode(SimpleTable.self, from: $0) } ?? SimpleTable() }
        set { tableData = try? JSONEncoder().encode(newValue) }
    }

    var kind: BlockKind {
        get { BlockKind(rawValue: kindRaw) ?? .text }
        set { kindRaw = newValue.rawValue }
    }

    var runs: [InlineRun] {
        get {
            guard let formatting else { return [] }
            return (try? JSONDecoder().decode([InlineRun].self, from: formatting)) ?? []
        }
        set {
            let normalized = newValue.normalized(maxLength: (text as NSString).length)
            let data = normalized.isEmpty ? nil : try? JSONEncoder().encode(normalized)
            if data != formatting { formatting = data }
        }
    }
}

/// Stile di un tratto di testo.
nonisolated struct InlineFormat: Codable, Equatable, Hashable {
    var bold = false
    var italic = false
    var underline = false
    var strike = false
    var code = false
    /// Nome del colore: "red" per il testo, "bg_red" per lo sfondo.
    var color: String?
    var link: String?
    /// Formula LaTeX in linea: occupa un solo carattere segnaposto (U+FFFC) nel testo.
    var equation: String?
    /// Menzione in linea ("page:…", "date:…", "remind:…"), anch'essa un solo carattere segnaposto.
    var mention: String?

    var isAtomic: Bool { equation != nil || mention != nil }

    var isPlain: Bool { self == InlineFormat() }
}

/// Un intervallo di testo (in unità UTF-16, come NSString) con il suo stile.
nonisolated struct InlineRun: Codable, Equatable {
    var location: Int
    var length: Int
    var format: InlineFormat

    var end: Int { location + length }
}

nonisolated extension Array where Element == InlineRun {
    /// Unisce tratti adiacenti uguali e scarta quelli vuoti o fuori dal testo.
    func normalized(maxLength: Int) -> [InlineRun] {
        var result: [InlineRun] = []
        for var run in sorted(by: { $0.location < $1.location }) {
            run.location = Swift.max(0, run.location)
            let end = Swift.min(run.end, maxLength)
            run.length = end - run.location
            guard run.length > 0, !run.format.isPlain else { continue }
            if var last = result.last, last.end == run.location, last.format == run.format {
                last.length += run.length
                result[result.count - 1] = last
            } else {
                result.append(run)
            }
        }
        return result
    }

    /// Tratti che cadono in `range`, riportati a partire da 0.
    func clipped(to range: NSRange) -> [InlineRun] {
        compactMap { run in
            let start = Swift.max(run.location, range.location)
            let end = Swift.min(run.end, range.location + range.length)
            guard end > start else { return nil }
            return InlineRun(location: start - range.location, length: end - start, format: run.format)
        }
    }

    func shifted(by offset: Int) -> [InlineRun] {
        map { InlineRun(location: $0.location + offset, length: $0.length, format: $0.format) }
    }

    /// Inserisce `length` caratteri a `location` con i tratti `inserted` (relativi all'inserimento).
    func inserting(_ inserted: [InlineRun], at location: Int, length: Int) -> [InlineRun] {
        let before = clipped(to: NSRange(location: 0, length: location))
        let after = clipped(to: NSRange(location: location, length: Int.max / 2)).shifted(by: location + length)
        return before + inserted.shifted(by: location) + after
    }

    /// Toglie un intervallo di caratteri, spostando indietro ciò che segue.
    func removing(_ range: NSRange) -> [InlineRun] {
        let before = clipped(to: NSRange(location: 0, length: range.location))
        let after = clipped(to: NSRange(location: range.location + range.length, length: Int.max / 2)).shifted(by: range.location)
        return before + after
    }
}

nonisolated struct BookmarkInfo: Codable, Equatable {
    var title: String
    var summary: String
    var host: String
}

/// Tabella semplice (non un database): celle di testo, intestazioni facoltative,
/// colore di sfondo per cella e celle unite in orizzontale.
nonisolated struct SimpleTable: Codable, Equatable {
    var rows: [[String]] = Array(repeating: Array(repeating: "", count: 3), count: 3)
    var headerRow = false
    var headerColumn = false
    /// Sfondo di ogni cella (id di `TextColorOption`, "" = nessuno), parallelo a `rows`.
    var colors: [[String]]?
    /// Colonne occupate da ogni cella: 1 normale, più di 1 se unita, 0 se coperta da quella a sinistra.
    var spans: [[Int]]?

    var columnCount: Int { rows.map(\.count).max() ?? 0 }

    subscript(row: Int, column: Int) -> String {
        get { rows.indices.contains(row) && rows[row].indices.contains(column) ? rows[row][column] : "" }
        set {
            guard rows.indices.contains(row) else { return }
            while rows[row].count <= column { rows[row].append("") }
            rows[row][column] = newValue
        }
    }

    // MARK: Colori

    func color(row: Int, column: Int) -> String? {
        guard let colors, colors.indices.contains(row), colors[row].indices.contains(column) else { return nil }
        let id = colors[row][column]
        return id.isEmpty ? nil : id
    }

    mutating func setColor(_ id: String?, row: Int, column: Int) {
        normalize()
        guard colors!.indices.contains(row), colors![row].indices.contains(column) else { return }
        colors![row][column] = id ?? ""
        let span = self.span(row: row, column: column)
        for c in column..<min(column + max(span, 1), columnCount) { colors![row][c] = id ?? "" }
    }

    mutating func setRowColor(_ id: String?, row: Int) {
        for c in 0..<columnCount { setColor(id, row: row, column: c) }
    }

    mutating func setColumnColor(_ id: String?, column: Int) {
        for r in rows.indices { setColor(id, row: r, column: column) }
    }

    // MARK: Celle unite

    /// 1 per una cella normale, N per una cella unita su N colonne, 0 se è coperta.
    func span(row: Int, column: Int) -> Int {
        guard let spans, spans.indices.contains(row), spans[row].indices.contains(column) else { return 1 }
        return spans[row][column]
    }

    func canMergeRight(row: Int, column: Int) -> Bool {
        column + max(1, span(row: row, column: column)) < columnCount
    }

    /// Unisce la cella con quella alla sua destra: i testi vengono messi insieme.
    mutating func mergeRight(row: Int, column: Int) {
        guard canMergeRight(row: row, column: column) else { return }
        normalize()
        let current = max(1, spans![row][column])
        let next = column + current
        let nextSpan = max(1, spans![row][next])
        let other = self[row, next]
        if !other.isEmpty {
            self[row, column] = self[row, column].isEmpty ? other : self[row, column] + " " + other
        }
        for c in next..<next + nextSpan { spans![row][c] = 0; rows[row][c] = "" }
        spans![row][column] = current + nextSpan
    }

    /// Divide una cella unita nelle celle di partenza.
    mutating func split(row: Int, column: Int) {
        normalize()
        let current = spans![row][column]
        guard current > 1 else { return }
        for c in column..<min(column + current, columnCount) { spans![row][c] = 1 }
    }

    /// Divide le celle unite che attraversano la colonna `index` (prima di inserirla o toglierla).
    private mutating func splitMerges(crossing index: Int, includingStart: Bool) {
        normalize()
        for r in rows.indices {
            var c = 0
            while c < columnCount {
                let span = max(1, spans![r][c])
                let inside = includingStart ? (index >= c && index < c + span) : (index > c && index < c + span)
                if span > 1 && inside { split(row: r, column: c) }
                c += span
            }
        }
    }

    /// Porta colori e unioni alla stessa forma della tabella.
    private mutating func normalize() {
        let columns = columnCount
        var colors = self.colors ?? []
        var spans = self.spans ?? []
        while colors.count < rows.count { colors.append([]) }
        while spans.count < rows.count { spans.append([]) }
        colors = Array(colors.prefix(rows.count))
        spans = Array(spans.prefix(rows.count))
        for r in rows.indices {
            while rows[r].count < columns { rows[r].append("") }
            while colors[r].count < columns { colors[r].append("") }
            while spans[r].count < columns { spans[r].append(1) }
            colors[r] = Array(colors[r].prefix(columns))
            spans[r] = Array(spans[r].prefix(columns))
        }
        self.colors = colors
        self.spans = spans
    }

    // MARK: Righe e colonne

    mutating func insertRow(at index: Int) {
        normalize()
        let i = max(0, min(index, rows.count))
        let columns = max(1, columnCount)
        rows.insert(Array(repeating: "", count: columns), at: i)
        colors!.insert(Array(repeating: "", count: columns), at: i)
        spans!.insert(Array(repeating: 1, count: columns), at: i)
    }

    mutating func insertColumn(at index: Int) {
        splitMerges(crossing: index, includingStart: false)
        for r in rows.indices {
            let i = max(0, min(index, rows[r].count))
            rows[r].insert("", at: i)
            colors![r].insert("", at: i)
            spans![r].insert(1, at: i)
        }
    }

    mutating func removeRow(at index: Int) {
        guard rows.count > 1, rows.indices.contains(index) else { return }
        normalize()
        rows.remove(at: index)
        colors!.remove(at: index)
        spans!.remove(at: index)
    }

    mutating func removeColumn(at index: Int) {
        guard columnCount > 1 else { return }
        splitMerges(crossing: index, includingStart: true)
        for r in rows.indices where rows[r].indices.contains(index) {
            rows[r].remove(at: index)
            colors![r].remove(at: index)
            spans![r].remove(at: index)
        }
    }
}

enum BlockKind: String, CaseIterable, Identifiable, Codable {
    case text, heading1, heading2, heading3, todo, bullet, numbered, toggle, quote, callout, divider, code, page, equation, table
    case image, video, audio, file, pdf, bookmark, embed
    /// Registrazione dal microfono con trascrizione.
    case recording
    /// Disegno a mano (PencilKit): i tratti stanno in `fileData`. Si disegna sull'iPad con la penna.
    case drawing
    case linkToPage, toc, breadcrumb
    /// Pulsante: inserisce blocchi, aggiunge una pagina a un database, apre una pagina o un link.
    case button
    /// Solo per il menu "/": mostra qui un database che esiste già.
    case linkedView
    /// Blocco sincronizzato: mostra un blocco di un'altra pagina e si aggiorna con lui.
    case synced
    /// Database in linea (linkedPageID = la pagina del database).
    case database
    /// Solo per il menu "/".
    case databaseFull, boardView, galleryView, listView, calendarView, timelineView, chartView
    /// Solo per il menu "/": creano due o tre colonne.
    case columns2, columns3
    /// Solo per il menu "/": inserisce un'equazione dentro la riga, non è un tipo di blocco salvato.
    case inlineEquation
    /// Grafico di funzioni: le formule stanno nel testo (una per riga), aspetto e inquadratura in `tableData`.
    case graph
    /// Solo per i menu: un incorporamento con la ricerca di un luogo in Apple Mappe.
    case map
    /// Solo per la ricerca nel menu "/" (es. "/rosso"): colorano il blocco.
    case colorNone, colorGray, colorBrown, colorOrange, colorYellow, colorGreen, colorBlue, colorPurple, colorPink, colorRed

    var id: String { rawValue }

    static let colorKinds: [BlockKind] = [.colorNone, .colorGray, .colorBrown, .colorOrange, .colorYellow, .colorGreen, .colorBlue, .colorPurple, .colorPink, .colorRed]

    /// Id del colore per i tipi "color…", "none" per togliere il colore.
    var colorID: String? {
        guard rawValue.hasPrefix("color") else { return nil }
        let name = rawValue.dropFirst(5).lowercased()
        return name
    }

    var colorOption: TextColorOption? { colorID.flatMap { id in TextColorOption.all.first { $0.id == id } } }

    var title: String {
        switch self {
        case .text: "Testo"
        case .heading1: "Titolo 1"
        case .heading2: "Titolo 2"
        case .heading3: "Titolo 3"
        case .todo: "To-do list"
        case .bullet: "Elenco puntato"
        case .numbered: "Elenco numerato"
        case .toggle: "Lista espandibile"
        case .quote: "Citazione"
        case .callout: "In evidenza"
        case .divider: "Separatore"
        case .code: "Codice"
        case .page: "Pagina"
        case .graph: "Grafico di funzioni"
        case .equation: "Equazione in blocco"
        case .table: "Tabella"
        case .image: "Immagine"
        case .video: "Video"
        case .audio: "Audio"
        case .file: "File"
        case .pdf: "PDF"
        case .bookmark: "Segnalibro web"
        case .embed: "Incorpora"
        case .linkToPage: "Link alla pagina"
        case .database: "Database - In linea"
        case .databaseFull: "Database - Pagina intera"
        case .boardView: "Vista Bacheca"
        case .galleryView: "Vista Galleria"
        case .listView: "Vista Elenco"
        case .calendarView: "Vista Calendario"
        case .timelineView: "Vista Timeline"
        case .chartView: "Vista Grafico"
        case .toc: "Indice"
        case .breadcrumb: "Briciole di pane"
        case .columns2: "2 colonne"
        case .columns3: "3 colonne"
        case .inlineEquation: "Equazione in linea"
        case .map: "Mappa"
        case .button: "Pulsante"
        case .linkedView: "Vista collegata di un database"
        case .synced: "Blocco sincronizzato"
        case .colorNone: "Nessun colore"
        case .colorGray, .colorBrown, .colorOrange, .colorYellow, .colorGreen, .colorBlue, .colorPurple, .colorPink, .colorRed:
            "Colore " + (colorOption?.label.lowercased() ?? "")
        case .recording: "Registrazione audio"
        case .drawing: "Disegno"
        }
    }

    var subtitle: String {
        switch self {
        case .text: "Inizia a scrivere con testo semplice."
        case .heading1: "Titolo di sezione grande."
        case .heading2: "Titolo di sezione medio."
        case .heading3: "Titolo di sezione piccolo."
        case .todo: "Tieni traccia delle attività."
        case .bullet: "Crea un semplice elenco puntato."
        case .numbered: "Crea un elenco con numerazione."
        case .toggle: "Nascondi e mostra il contenuto."
        case .quote: "Cattura una citazione."
        case .callout: "Fai risaltare il testo."
        case .divider: "Separa visivamente i blocchi."
        case .code: "Inserisci un frammento di codice."
        case .page: "Incorpora una sottopagina."
        case .graph: "Scrivi una formula, anche a mano, e guarda il suo grafico."
        case .equation: "Una formula matematica, scritta come in Typst o in LaTeX."
        case .table: "Aggiungi una tabella semplice."
        case .image: "Carica o incorpora un'immagine con un link."
        case .video: "Carica un video o incorpora YouTube, Vimeo…"
        case .audio: "Carica un audio o incorpora Spotify, SoundCloud…"
        case .file: "Carica o incorpora un file."
        case .pdf: "Carica o incorpora un PDF."
        case .bookmark: "Salva un link come anteprima."
        case .embed: "Incorpora una pagina web, una mappa, un video…"
        case .linkToPage: "Collega una pagina esistente."
        case .database: "Una tabella di pagine con proprietà."
        case .databaseFull: "Un database in una nuova pagina."
        case .boardView: "Una bacheca kanban raggruppata per stato."
        case .galleryView: "Schede con anteprima delle pagine."
        case .listView: "Un elenco semplice di pagine."
        case .calendarView: "Pagine disposte per data."
        case .timelineView: "Pagine su una linea del tempo."
        case .chartView: "Un grafico dai dati del database."
        case .toc: "Mostra i titoli della pagina."
        case .breadcrumb: "Mostra dove si trova la pagina."
        case .columns2: "Affianca i blocchi in due colonne."
        case .columns3: "Affianca i blocchi in tre colonne."
        case .inlineEquation: "Inserisci una formula dentro il testo."
        case .map: "Cerca un luogo e mostralo con Apple Mappe."
        case .button: "Esegue un'azione con un clic."
        case .linkedView: "Mostra in questa pagina un database che esiste già."
        case .synced: "Mostra un blocco copiato da un'altra pagina."
        case .colorNone: "Togli il colore dal blocco."
        case .colorGray, .colorBrown, .colorOrange, .colorYellow, .colorGreen, .colorBlue, .colorPurple, .colorPink, .colorRed: "Colora testo e sfondo del blocco."
        case .recording: "Registra dal microfono e trascrivi ciò che si sente."
        case .drawing: "Disegna o scrivi a mano con Apple Pencil."
        }
    }

    var symbol: String {
        switch self {
        case .text: "textformat"
        case .heading1: "textformat.size.larger"
        case .heading2: "textformat.size"
        case .heading3: "textformat.size.smaller"
        case .todo: "checkmark.square"
        case .bullet: "list.bullet"
        case .numbered: "list.number"
        case .toggle: "arrowtriangle.right.fill"
        case .quote: "text.quote"
        case .callout: "lightbulb"
        case .divider: "minus"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .page: "doc.text"
        case .graph: "point.topleft.down.to.point.bottomright.curvepath"
        case .equation: "function"
        case .table: "tablecells"
        case .image: "photo"
        case .video: "play.rectangle"
        case .audio: "waveform"
        case .file: "paperclip"
        case .pdf: "doc.richtext"
        case .bookmark: "bookmark"
        case .embed: "globe"
        case .linkToPage: "arrow.up.right.square"
        case .database: "tablecells"
        case .databaseFull: "tablecells.badge.ellipsis"
        case .boardView: "rectangle.split.3x1"
        case .galleryView: "square.grid.2x2"
        case .listView: "list.bullet.rectangle"
        case .calendarView: "calendar"
        case .timelineView: "chart.bar.doc.horizontal"
        case .chartView: "chart.bar"
        case .toc: "list.bullet.indent"
        case .breadcrumb: "chevron.right.2"
        case .columns2: "rectangle.split.2x1"
        case .columns3: "rectangle.split.3x1"
        case .inlineEquation: "x.squareroot"
        case .map: "map"
        case .button: "button.horizontal.top.press"
        case .linkedView: "arrow.up.right.square"
        case .synced: "arrow.triangle.2.circlepath"
        case .colorNone: "circle.slash"
        case .colorGray, .colorBrown, .colorOrange, .colorYellow, .colorGreen, .colorBlue, .colorPurple, .colorPink, .colorRed: "paintpalette.fill"
        case .recording: "mic"
        case .drawing: "pencil.tip.crop.circle"
        }
    }

    /// Testo breve mostrato nella miniatura del menu "/".
    var badge: String? {
        switch self {
        case .heading1: "H1"
        case .heading2: "H2"
        case .heading3: "H3"
        default: nil
        }
    }

    var shortcutHint: String {
        switch self {
        case .heading1: "#"
        case .heading2: "##"
        case .heading3: "###"
        case .todo: "[]"
        case .bullet: "-"
        case .numbered: "1."
        case .toggle: ">"
        case .quote: "\""
        case .divider: "---"
        case .code: "```"
        case .equation: "$$"
        case .inlineEquation: "⌘⇧E"
        default: ""
        }
    }

    var keywords: [String] {
        switch self {
        case .text: ["text", "testo", "paragrafo", "plain"]
        case .heading1: ["h1", "heading", "titolo", "intestazione"]
        case .heading2: ["h2", "heading", "titolo", "intestazione"]
        case .heading3: ["h3", "heading", "titolo", "intestazione"]
        case .todo: ["todo", "to-do", "checkbox", "attività", "task", "check"]
        case .bullet: ["bullet", "puntato", "lista", "elenco", "ul"]
        case .numbered: ["numbered", "numerato", "lista", "elenco", "ol"]
        case .toggle: ["toggle", "comparsa", "accordion", "fisarmonica"]
        case .quote: ["quote", "citazione"]
        case .callout: ["callout", "nota", "evidenzia", "box"]
        case .divider: ["divider", "divisore", "separatore", "hr", "linea"]
        case .code: ["code", "codice", "snippet"]
        case .page: ["page", "pagina", "sottopagina"]
        case .graph: ["grafico", "funzione", "funzioni", "plot", "graph", "curva", "matematica", "integrale", "limite", "sommatoria", "math"]
        case .equation: ["math", "latex", "equazione", "equation", "tex", "formula", "blocco"]
        case .table: ["table", "tabella", "griglia", "grid", "simple"]
        case .image: ["image", "immagine", "foto", "picture", "img"]
        case .video: ["video", "youtube", "vimeo", "filmato"]
        case .audio: ["audio", "suono", "musica", "spotify", "soundcloud", "mp3"]
        case .file: ["file", "allegato", "upload", "carica"]
        case .pdf: ["pdf", "documento"]
        case .bookmark: ["bookmark", "book", "segnalibro", "link", "anteprima"]
        case .embed: ["embed", "incorpora", "iframe", "mappa", "maps", "web"]
        case .linkToPage: ["link", "collegamento", "pagina", "page"]
        case .database: ["database", "db", "tabella", "table", "inline", "linea"]
        case .databaseFull: ["database", "db", "pagina intera", "full page"]
        case .boardView: ["bacheca", "board", "kanban", "database"]
        case .galleryView: ["galleria", "gallery", "database"]
        case .listView: ["elenco", "list", "database"]
        case .calendarView: ["calendario", "calendar", "database"]
        case .timelineView: ["timeline", "gantt", "cronologia", "database"]
        case .chartView: ["grafico", "chart", "database"]
        case .toc: ["toc", "indice", "sommario", "table of contents", "contents"]
        case .breadcrumb: ["bread", "breadcrumb", "briciole", "percorso"]
        case .columns2: ["colonne", "columns", "2", "col"]
        case .columns3: ["colonne", "columns", "3", "col"]
        case .inlineEquation: ["equation", "equazione", "inline", "linea", "tex", "latex", "formula"]
        case .button: ["button", "pulsante", "bottone", "azione"]
        case .linkedView: ["linked", "collegata", "vista", "database", "view"]
        case .synced: ["synced", "sincronizzato", "sync", "copia"]
        case .map: ["map", "mappa", "mappe", "luogo", "posizione", "indirizzo", "maps"]
        case .colorNone: ["color", "colore", "default", "predefinito", "nessun"]
        case .colorGray: ["color", "colore", "gray", "grey", "grigio"]
        case .colorBrown: ["color", "colore", "brown", "marrone"]
        case .colorOrange: ["color", "colore", "orange", "arancione"]
        case .colorYellow: ["color", "colore", "yellow", "giallo"]
        case .colorGreen: ["color", "colore", "green", "verde"]
        case .colorBlue: ["color", "colore", "blue", "blu"]
        case .colorPurple: ["color", "colore", "purple", "viola"]
        case .colorPink: ["color", "colore", "pink", "rosa"]
        case .colorRed: ["color", "colore", "red", "rosso"]
        case .drawing: ["disegno", "disegna", "schizzo", "sketch", "penna", "pencil", "mano", "scrittura a mano", "drawing"]
        case .recording: ["registra", "registrazione", "record", "audio", "microfono", "trascrizione", "trascrivi", "voce", "dettatura"]
        }
    }

    var isTextual: Bool { ![.divider, .page, .equation, .graph, .inlineEquation, .table, .recording, .drawing, .linkToPage, .toc, .breadcrumb, .button, .synced, .linkedView, .columns2, .columns3].contains(self) && !isMedia && !isDatabase }

    var isDatabase: Bool {
        [.database, .databaseFull, .boardView, .galleryView, .listView, .calendarView, .timelineView, .chartView].contains(self)
    }

    /// Layout della vista iniziale per le voci "/" di database.
    var databaseLayout: ViewLayout {
        switch self {
        case .boardView: .board
        case .galleryView: .gallery
        case .listView: .list
        case .calendarView: .calendar
        case .timelineView: .timeline
        case .chartView: .chart
        default: .table
        }
    }

    var isMedia: Bool { [.image, .video, .audio, .file, .pdf, .bookmark, .embed].contains(self) }

    /// Premendo Invio il nuovo blocco mantiene lo stesso tipo.
    var continuesOnReturn: Bool { [.todo, .bullet, .numbered, .toggle].contains(self) }

    var placeholder: String {
        switch self {
        case .text: "Scrivi qualcosa o premi '/' per i comandi…"
        case .heading1: "Titolo 1"
        case .heading2: "Titolo 2"
        case .heading3: "Titolo 3"
        case .todo: "Da fare"
        case .bullet, .numbered: "Elenco"
        case .toggle: "Elenco a comparsa"
        case .quote: "Citazione vuota"
        case .callout: "Scrivi qualcosa…"
        case .code: "Codice"
        default: ""
        }
    }

    /// Ordine delle voci nel menu "/" e "Trasforma in".
    static var menuOrder: [BlockKind] {
        [.text, .heading1, .heading2, .heading3, .todo, .bullet, .numbered, .toggle, .page, .callout, .quote, .divider, .table, .code, .equation, .graph, .inlineEquation, .image, .video, .audio, .recording, .file, .pdf, .bookmark, .embed, .linkToPage, .toc, .breadcrumb, .columns2, .columns3, .database, .databaseFull, .boardView, .galleryView, .listView, .calendarView, .timelineView, .chartView]
    }

    /// Sezioni del menu "/" nell'ordine di Notion.
    static var slashSections: [(title: String, kinds: [BlockKind])] {
        [
            ("Blocchi di base", [.text, .page, .todo, .heading1, .heading2, .heading3, .table, .bullet, .numbered, .toggle, .quote, .divider, .linkToPage, .callout, .recording, .drawing]),
            ("Media", [.image, .video, .audio, .map, .code, .file, .pdf]),
            ("Database", [.boardView, .galleryView, .listView, .calendarView, .timelineView, .chartView, .database, .databaseFull, .linkedView]),
            ("Blocchi avanzati", [.toc, .equation, .graph, .breadcrumb, .button, .synced, .columns2, .columns3]),
            ("Inline", [.inlineEquation]),
            ("Incorporamenti", [.bookmark, .embed]),
        ]
    }

    static var turnIntoOptions: [BlockKind] {
        [.text, .heading1, .heading2, .heading3, .todo, .bullet, .numbered, .toggle, .callout, .quote, .code, .equation, .graph]
    }
}
