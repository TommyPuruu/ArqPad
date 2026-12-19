import AppKit
import SwiftData

/// Archivio di esempio: un caso per ogni comando e ogni tipo di contenuto,
/// da solo, dentro cartelle e dentro cartelle annidate, con #tag di prova.
@MainActor
enum DemoSeed {

    // MARK: - Strumenti

    /// Un tratto di testo con il suo stile.
    struct Seg {
        var text: String
        var format = InlineFormat()
    }

    static func p(_ t: String) -> Seg { Seg(text: t) }
    static func b(_ t: String) -> Seg { Seg(text: t, format: InlineFormat(bold: true)) }
    static func i(_ t: String) -> Seg { Seg(text: t, format: InlineFormat(italic: true)) }
    static func u(_ t: String) -> Seg { Seg(text: t, format: InlineFormat(underline: true)) }
    static func s(_ t: String) -> Seg { Seg(text: t, format: InlineFormat(strike: true)) }
    static func code(_ t: String) -> Seg { Seg(text: t, format: InlineFormat(code: true)) }
    static func color(_ t: String, _ c: String) -> Seg { Seg(text: t, format: InlineFormat(color: c)) }
    static func link(_ t: String, _ url: String) -> Seg { Seg(text: t, format: InlineFormat(link: url)) }
    static func eq(_ latex: String) -> Seg { Seg(text: "\u{FFFC}", format: InlineFormat(equation: latex)) }
    static func mention(_ m: Mention) -> Seg { Seg(text: "\u{FFFC}", format: InlineFormat(mention: m.raw)) }

    static func day(_ offset: Int, hour: Int = 10, minute: Int = 0) -> Date {
        let start = Calendar.current.startOfDay(for: Date())
        let d = Calendar.current.date(byAdding: .day, value: offset, to: start)!
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: d)!
    }

    final class Writer {
        let ws: Workspace
        let page: Page
        init(_ ws: Workspace, _ page: Page) { self.ws = ws; self.page = page }

        private var nextIndex: Double { ((page.blocks ?? []).map(\.sortIndex).max() ?? -1) + 1 }

        @discardableResult
        func add(_ kind: BlockKind, _ text: String = "", indent: Int = 0, _ configure: (Block) -> Void = { _ in }) -> Block {
            let block = Block(kind: kind, text: text, indent: indent, sortIndex: nextIndex)
            ws.context.insert(block)
            block.page = page
            configure(block)
            return block
        }

        @discardableResult
        func rich(_ segs: [Seg], kind: BlockKind = .text, indent: Int = 0, _ configure: (Block) -> Void = { _ in }) -> Block {
            var text = ""
            var runs: [InlineRun] = []
            for seg in segs {
                let location = (text as NSString).length
                text += seg.text
                if !seg.format.isPlain {
                    runs.append(InlineRun(location: location, length: (seg.text as NSString).length, format: seg.format))
                }
            }
            let block = add(kind, text, indent: indent, configure)
            block.runs = runs
            return block
        }

        func text(_ t: String, indent: Int = 0) { add(.text, t, indent: indent) }
        func h1(_ t: String) { add(.heading1, t) }
        func h2(_ t: String) { add(.heading2, t) }
        func h3(_ t: String) { add(.heading3, t) }
        func todo(_ t: String, _ done: Bool = false, indent: Int = 0) { add(.todo, t, indent: indent) { $0.isChecked = done } }
        func bullet(_ t: String, indent: Int = 0) { add(.bullet, t, indent: indent) }
        func number(_ t: String, indent: Int = 0) { add(.numbered, t, indent: indent) }
        func quote(_ t: String) { add(.quote, t) }
        func callout(_ t: String, _ icon: String = "sf:lightbulb:yellow", color: String? = nil) {
            add(.callout, t) { $0.calloutIcon = icon; $0.color = color }
        }
        func divider() { add(.divider) }
        func codeBlock(_ t: String, _ language: String) { add(.code, t) { $0.language = language } }
        func equation(_ latex: String) { add(.equation, latex) }
        func table(_ rows: [[String]], header: Bool = true, headerColumn: Bool = false) {
            add(.table) { block in
                var t = SimpleTable()
                t.rows = rows
                t.headerRow = header
                t.headerColumn = headerColumn
                block.table = t
            }
        }
        func file(_ kind: BlockKind, data: Data?, name: String, caption: String = "") {
            add(kind, caption) { b in
                b.fileData = data
                b.fileName = name
                b.hasCaption = !caption.isEmpty
            }
        }
        func url(_ kind: BlockKind, _ link: String) { add(kind) { $0.urlString = link } }
        func bookmark(_ link: String, title: String, summary: String, host: String) {
            add(.bookmark) { b in
                b.urlString = link
                b.bookmark = BookmarkInfo(title: title, summary: summary, host: host)
            }
        }
        func recording(_ resource: String, title: String, transcriptFile: String?, language: String = "") {
            add(.recording, title) { b in
                b.fileData = DemoSeed.resource(resource)
                b.transcriptLanguage = language
                if let transcriptFile, let data = DemoSeed.resource(transcriptFile),
                   let words = String(data: data, encoding: .utf8), let audio = b.fileData {
                    b.transcript = DemoSeed.timedWords(words, audio: audio)
                }
            }
        }
        func linkTo(_ other: Page) { add(.linkToPage) { $0.linkedPageID = other.id } }
        /// Blocchi affiancati: ogni elemento di `columns` è una colonna.
        func columns(_ columns: [[(BlockKind, String)]]) {
            let group = UUID()
            for (index, column) in columns.enumerated() {
                for (kind, text) in column {
                    add(kind, text) { $0.columnGroup = group; $0.columnIndex = index }
                }
            }
        }
    }

    static func resource(_ name: String) -> Data? {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        let url = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Demo")
            ?? Bundle.main.url(forResource: base, withExtension: ext)
        return url.flatMap { try? Data(contentsOf: $0) }
    }

    /// Tempi delle parole stimati in base alla lunghezza (la registrazione è una voce sintetica).
    static func timedWords(_ text: String, audio: Data) -> [TranscriptWord] {
        let duration = (try? AVAudioPlayerShim.duration(of: audio)) ?? 10
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let weights = words.map { Double($0.count) + 2 }
        let total = weights.reduce(0, +)
        let usable = duration * 0.95
        var t = 0.15
        return zip(words, weights).map { word, w in
            let d = usable * w / total
            defer { t += d }
            return TranscriptWord(text: word, start: t, duration: d * 0.9)
        }
    }

    // MARK: - File generati

    static func image(_ title: String, _ subtitle: String, from a: NSColor, to c: NSColor, symbol: String) -> Data? {
        let w = 1200, h = 700
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let rect = NSRect(x: 0, y: 0, width: w, height: h)
        NSGradient(starting: a, ending: c)?.draw(in: rect, angle: 35)
        if let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 180, weight: .regular).applying(.init(paletteColors: [.white.withAlphaComponent(0.9)]))) {
            sym.draw(in: NSRect(x: 80, y: 300, width: sym.size.width, height: sym.size.height))
        }
        (title as NSString).draw(at: NSPoint(x: 80, y: 170), withAttributes: [
            .font: NSFont.systemFont(ofSize: 72, weight: .bold), .foregroundColor: NSColor.white])
        (subtitle as NSString).draw(at: NSPoint(x: 84, y: 110), withAttributes: [
            .font: NSFont.systemFont(ofSize: 34, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.85)])
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    static func pdf(_ title: String, pages: [(String, String)]) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        for (index, page) in pages.enumerated() {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(box)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            (title as NSString).draw(at: NSPoint(x: 60, y: 780), withAttributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.gray])
            (page.0 as NSString).draw(in: NSRect(x: 60, y: 690, width: 475, height: 70), withAttributes: [
                .font: NSFont.systemFont(ofSize: 26, weight: .bold), .foregroundColor: NSColor.black])
            let style = NSMutableParagraphStyle()
            style.lineSpacing = 6
            (page.1 as NSString).draw(in: NSRect(x: 60, y: 100, width: 475, height: 580), withAttributes: [
                .font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.darkGray, .paragraphStyle: style])
            ("Pagina \(index + 1) di \(pages.count)" as NSString).draw(at: NSPoint(x: 255, y: 40), withAttributes: [
                .font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.gray])
            NSGraphicsContext.restoreGraphicsState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    static var exercisesPDF: Data {
        pdf("Dispensa di matematica", pages: [
            ("Esercizio 1 – Limiti", "Calcola il limite per x che tende a 0 di sin(x)/x.\n\nSuggerimento: usa il limite notevole oppure la regola di de l'Hôpital.\n\nRisultato atteso: 1."),
            ("Esercizio 2 – Derivate", "Deriva la funzione f(x) = x² · eˣ.\n\nUsa la regola del prodotto: (fg)' = f'g + fg'.\n\nRisultato: f'(x) = eˣ (x² + 2x)."),
            ("Esercizio 3 – Integrali", "Calcola l'integrale da 0 a 1 di x² dx.\n\nPrimitiva: x³/3.\n\nRisultato: 1/3."),
            ("Esercizio 4 – Continuità", "Stabilisci se la funzione f(x) = |x| è continua e derivabile in x = 0.\n\nÈ continua ma non derivabile: le derivate destra e sinistra valgono 1 e −1."),
        ])
    }

    static var manualPDF: Data {
        pdf("Manuale d'uso", pages: [
            ("Introduzione", "Questo è un PDF di prova a sé stante, creato come file separato e non allegato a una pagina.\n\nScorri per passare da una pagina all'altra."),
            ("Capitolo 1", "Il visualizzatore mostra una pagina intera alla volta, con l'indicatore della pagina in basso."),
            ("Capitolo 2", "Puoi scegliere quali pagine mostrare dal menu del blocco PDF."),
        ])
    }

    // MARK: - Costruzione

    static func build(_ ws: Workspace) {
        var dates: [(Page, Date)] = []
        func page(_ title: String, in parent: Page? = nil, icon: String = "", date: Date) -> Page {
            let pg = ws.createPage(in: parent, title: title, open: false)
            for block in pg.blocks ?? [] where block.kind == .text && block.text.isEmpty { ws.context.delete(block) }
            pg.icon = icon
            dates.append((pg, date))
            return pg
        }
        func folder(_ title: String, in parent: Page? = nil, date: Date) -> Page {
            let f = ws.createFolder(in: parent, open: false)
            f.title = title
            f.isExpanded = false
            dates.append((f, date))
            return f
        }
        func database(_ template: Templates.Apply, in parent: Page?, date: Date) -> Page {
            let db = ws.createPage(in: parent, open: false)
            template(db, ws)
            dates.append((db, date))
            return db
        }

        // 1. Pagina con tutti i comandi
        let all = page("Tutti i comandi", icon: "sf:square.grid.2x2:blue", date: day(0, hour: 9))
        all.isFavorite = true

        // Pagine semplici usate anche dalle menzioni
        let onlyText = page("Solo testo", icon: "sf:text.alignleft:gray", date: day(0, hour: 8, minute: 30))

        let w = Writer(ws, all)
        w.callout("Questa pagina contiene un esempio di ogni comando del menu + e della barra Aa. #esempi #guida", "sf:info.circle:blue", color: "bg_blue")
        w.add(.toc)
        w.h1("Titoli e testo")
        w.text("Testo normale: un paragrafo semplice senza nessuno stile.")
        w.h2("Titolo 2 – Intestazione")
        w.h3("Titolo 3 – Sottotitolo")
        w.add(.heading2, "Titolo a comparsa (fai clic sulla freccia)") { $0.isToggleHeading = true }
        w.text("Questo testo si nasconde quando chiudi il titolo a comparsa.", indent: 1)

        w.h1("Formattazione in linea")
        w.rich([p("Testo "), b("grassetto"), p(", "), i("corsivo"), p(", "), u("sottolineato"), p(", "), s("barrato"), p(" e "), code("codice in linea"), p(".")])
        w.rich([p("Colori: "), color("rosso", "red"), p(" "), color("blu", "blue"), p(" "), color("verde", "green"), p(" · Evidenziato: "), color("giallo", "bg_yellow"), p(" "), color("rosa", "bg_pink"), p(".")])
        w.rich([p("Un link: "), link("sito di Apple", "https://www.apple.com"), p(" e un'equazione in linea "), eq("E = mc^2"), p(".")])
        w.rich([p("Menzioni: la pagina "), mention(.page(onlyText.id)), p(", la data "), mention(.date(day(1))), p(" e un promemoria "), mention(.reminder(day(2, hour: 15))), p(".")])
        w.text("Tag nel testo: #esempi #guida")

        w.h1("Elenchi")
        w.todo("Attività da fare")
        w.todo("Attività completata", true)
        w.todo("Sotto-attività annidata", indent: 1)
        w.bullet("Elenco puntato")
        w.bullet("Secondo punto")
        w.bullet("Punto annidato", indent: 1)
        w.number("Elenco numerato")
        w.number("Secondo elemento")
        w.number("Elemento annidato", indent: 1)
        w.add(.toggle, "Lista espandibile: fai clic sulla freccia")
        w.text("Contenuto nascosto della lista espandibile.", indent: 1)

        w.h1("Blocchi speciali")
        w.quote("La semplicità è la sofisticazione suprema. – Leonardo da Vinci")
        w.callout("Blocco In evidenza con un'icona di Apple.")
        w.callout("In evidenza rosso per gli avvisi.", "sf:exclamationmark.triangle:red", color: "bg_red")
        w.divider()
        w.codeBlock("func saluta(_ nome: String) -> String {\n    \"Ciao, \\(nome)!\"\n}", "Swift")
        w.codeBlock("def media(valori):\n    return sum(valori) / len(valori)", "Python")
        w.equation("\\int_0^1 x^2\\,dx = \\frac{1}{3}")
        w.table([["Materia", "Voto", "Note"], ["Matematica", "8", "Ottimo"], ["Storia", "7", "Ripassare"], ["Inglese", "9", "Bene"]])
        w.columns([[(.heading3, "Colonna 1"), (.text, "Testo nella prima colonna.")],
                   [(.heading3, "Colonna 2"), (.text, "Testo nella seconda colonna.")]])
        w.add(.text, "Testo colorato su tutto il blocco.") { $0.color = "purple" }
        w.add(.text, "Sfondo colorato su tutto il blocco.") { $0.color = "bg_green" }

        w.h1("File e contenuti")
        w.file(.image, data: image("Lisbona", "Foto di esempio", from: .systemOrange, to: .systemPink, symbol: "sun.max.fill"), name: "lisbona.png", caption: "Didascalia dell'immagine")
        w.file(.pdf, data: exercisesPDF, name: "Dispensa esercizi.pdf")
        w.file(.audio, data: resource("Riunione.m4a"), name: "Riunione.m4a")
        w.file(.file, data: resource("storia.txt"), name: "Appunti storia.txt")
        w.url(.video, "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8")
        w.bookmark("https://developer.apple.com/design/human-interface-guidelines", title: "Human Interface Guidelines", summary: "Le linee guida di Apple per progettare app.", host: "developer.apple.com")
        w.url(.embed, "https://maps.apple.com/?ll=45.4642,9.1900&q=Duomo%20di%20Milano&z=14")
        w.recording("Lezione di storia.m4a", title: "Registrazione con trascrizione", transcriptFile: "storia.txt", language: "it-IT")

        w.h1("Pagine e database")
        w.add(.breadcrumb)
        w.linkTo(onlyText)
        let inlineDB = ws.createDatabase(in: all, title: "Database in linea", layout: .table, open: false, sampleRows: true)
        w.add(.database) { $0.linkedPageID = inlineDB.id }
        let sub = ws.createPage(in: all, title: "Sottopagina", open: false)
        Writer(ws, sub).text("Una pagina dentro un'altra pagina.")
        sub.icon = "sf:doc.text:gray"
        dates.append((sub, day(0, hour: 9)))
        all.addComment("Commento sulla pagina: prova a rispondere.", on: nil)

        // 2. Casi singoli
        let t = Writer(ws, onlyText)
        t.text("Una pagina con solo testo semplice, senza blocchi speciali.")
        t.text("Secondo paragrafo. Serve a provare la colonna elenco e l'anteprima nella galleria.")
        t.text("#esempi")

        let onlyDB = database(Templates.tasks, in: nil, date: day(-1, hour: 18))
        onlyDB.title = "Solo database"

        let onlyPDF = page("Solo PDF", icon: "sf:doc.richtext:red", date: day(-1, hour: 11))
        Writer(ws, onlyPDF).file(.pdf, data: manualPDF, name: "Manuale.pdf")

        let onlyAudio = page("Solo registrazione", icon: "sf:waveform:orange", date: day(-2, hour: 16))
        Writer(ws, onlyAudio).recording("Promemoria in inglese.m4a", title: "Promemoria in inglese", transcriptFile: "english.txt", language: "en-US")

        let onlyImage = page("Solo immagine", icon: "sf:photo:green", date: day(-3))
        Writer(ws, onlyImage).file(.image, data: image("Montagna", "Immagine da sola", from: .systemTeal, to: .systemBlue, symbol: "mountain.2.fill"), name: "montagna.png")

        let onlyTodo = page("Solo elenco di controllo", icon: "sf:checklist:yellow", date: day(-4))
        let lt = Writer(ws, onlyTodo)
        ["Latte", "Pane", "Frutta", "Caffè"].enumerated().forEach { lt.todo($1, $0 == 1) }
        lt.text("#spesa")

        let onlyTable = page("Solo tabella", icon: "sf:tablecells:blue", date: day(-6))
        Writer(ws, onlyTable).table([["Giorno", "Ora", "Attività"], ["Lunedì", "9:00", "Palestra"], ["Mercoledì", "18:30", "Inglese"], ["Venerdì", "20:00", "Cena"]])

        let onlyMath = page("Solo equazioni", icon: "sf:function:purple", date: day(-12))
        let m = Writer(ws, onlyMath)
        m.equation("\\lim_{x \\to 0} \\frac{\\sin x}{x} = 1")
        m.equation("e^{i\\pi} + 1 = 0")
        m.equation("\\sum_{n=1}^{\\infty} \\frac{1}{n^2} = \\frac{\\pi^2}{6}")

        let empty = page("Pagina vuota", date: day(-20))
        Writer(ws, empty).text("")

        // 3. Cartella con gli stessi tipi di file
        let school = folder("Scuola", date: day(0, hour: 11))
        let history = page("Lezione di storia", in: school, icon: "sf:building.columns:brown", date: day(0, hour: 11))
        let hw = Writer(ws, history)
        hw.h2("La caduta dell'Impero romano")
        hw.recording("Lezione di storia.m4a", title: "Lezione del 15 dicembre", transcriptFile: "storia.txt", language: "it-IT")
        hw.bullet("476 d.C.: Odoacre depone Romolo Augustolo")
        hw.bullet("Cause: crisi economica, invasioni, divisione dell'impero")
        hw.todo("Leggere il capitolo 5")
        hw.todo("Preparare la sintesi")
        hw.text("#scuola #storia")

        let limits = page("Limiti e continuità", in: school, icon: "sf:function:purple", date: day(-1, hour: 15))
        let lw = Writer(ws, limits)
        lw.h2("Definizione")
        lw.rich([p("Una funzione è continua in "), eq("x_0"), p(" se "), eq("\\lim_{x \\to x_0} f(x) = f(x_0)"), p(".")])
        lw.equation("\\lim_{x \\to 0} \\frac{\\sin x}{x} = 1")
        lw.callout("Ricorda: continuità non implica derivabilità.", "sf:exclamationmark.circle:orange", color: "bg_orange")
        lw.text("#scuola #matematica")

        let worksheet = page("Dispensa esercizi", in: school, icon: "sf:doc.richtext:red", date: day(-2, hour: 9))
        Writer(ws, worksheet).file(.pdf, data: exercisesPDF, name: "Dispensa esercizi.pdf")

        let homework = database(Templates.tasks, in: school, date: day(-5))
        homework.title = "Compiti"

        // 3a. Cartella dentro la cartella, e un'altra ancora dentro
        let math = folder("Matematica", in: school, date: day(-3))
        let derivatives = page("Derivate", in: math, icon: "sf:chart.line.uptrend.xyaxis:blue", date: day(-3))
        let dw = Writer(ws, derivatives)
        dw.equation("f'(x) = \\lim_{h \\to 0} \\frac{f(x+h) - f(x)}{h}")
        dw.table([["Funzione", "Derivata"], ["x^n", "n·x^(n−1)"], ["sin x", "cos x"], ["eˣ", "eˣ"]])
        dw.text("#matematica")
        let solved = folder("Esercizi svolti", in: math, date: day(-8))
        let ex1 = page("Esercizio 1", in: solved, icon: "sf:pencil:gray", date: day(-8))
        Writer(ws, ex1).text("Svolgimento dell'esercizio 1 della dispensa. #matematica")
        let ex2 = page("Esercizio 2", in: solved, icon: "sf:pencil:gray", date: day(-9))
        Writer(ws, ex2).file(.image, data: image("Esercizio 2", "Foto della lavagna", from: .systemGray, to: .darkGray, symbol: "function"), name: "lavagna.png")

        // 4. Cartella di lavoro con database e registrazione
        let work = folder("Lavoro", date: day(-1))
        let meetings = database(Templates.meetings, in: work, date: day(-1, hour: 9))
        _ = meetings
        _ = database(Templates.projects, in: work, date: day(-4))
        let meetingNote = page("Riunione di lunedì", in: work, icon: "sf:person.2:blue", date: day(-2, hour: 10))
        let mw = Writer(ws, meetingNote)
        mw.recording("Riunione.m4a", title: "Riunione di lunedì", transcriptFile: "riunione.txt", language: "it-IT")
        mw.h3("Azioni")
        mw.todo("Marco: immagini del sito")
        mw.todo("Giulia: testi", true)
        mw.text("#lavoro #urgente")
        let ideas = page("Idee", in: work, icon: "sf:lightbulb:yellow", date: day(-10))
        let iw = Writer(ws, ideas)
        iw.bullet("App per le ricette con lista della spesa automatica")
        iw.bullet("Newsletter mensile")
        iw.text("#idee #lavoro")

        // 5. Cartella personale con vari database e una cartella vuota
        let personal = folder("Personale", date: day(-2))
        _ = database(Templates.journal, in: personal, date: day(0, hour: 7))
        _ = database(Templates.habits, in: personal, date: day(-1, hour: 7))
        _ = database(Templates.reading, in: personal, date: day(-15))
        let trip = page("Viaggio a Lisbona", in: personal, icon: "sf:airplane:blue", date: day(-6))
        let tw = Writer(ws, trip)
        tw.file(.image, data: image("Lisbona", "Maggio", from: .systemOrange, to: .systemPink, symbol: "sun.max.fill"), name: "lisbona.png")
        tw.h3("Da vedere")
        tw.todo("Torre di Belém")
        tw.todo("Alfama")
        tw.text("#viaggi")
        _ = folder("Cartella vuota", in: personal, date: day(-30))

        // 6. Pagine annidate senza cartella (ricette)
        let recipes = page("Ricette", icon: "sf:fork.knife:orange", date: day(-7))
        Writer(ws, recipes).text("Le ricette sono sottopagine di questa pagina. #ricette")
        let pasta = ws.createPage(in: recipes, title: "Pasta al pomodoro", open: false)
        pasta.icon = "sf:frying.pan:red"
        dates.append((pasta, day(-7)))
        let pw = Writer(ws, pasta)
        pw.h3("Ingredienti")
        pw.bullet("Pasta 320 g"); pw.bullet("Passata 400 g"); pw.bullet("Basilico")
        pw.h3("Procedimento")
        pw.number("Scalda la passata"); pw.number("Cuoci la pasta"); pw.number("Unisci e servi")
        pw.text("#ricette")
        let quick = ws.createPage(in: pasta, title: "Variante veloce", open: false)
        Writer(ws, quick).text("In 10 minuti con i pomodorini freschi.")
        dates.append((quick, day(-7)))

        // 7. Proprietà della pagina: bloccata, larghezza piena, testo piccolo
        let locked = page("Pagina bloccata", icon: "sf:lock:gray", date: day(-25))
        Writer(ws, locked).text("Questa pagina è bloccata: sbloccala dal menu ⋯ per modificarla.")
        locked.isLocked = true
        let wide = page("Larghezza piena e testo piccolo", icon: "sf:arrow.left.and.right:gray", date: day(-40))
        Writer(ws, wide).text("Questa pagina usa tutta la larghezza della finestra e il testo piccolo.")
        wide.fullWidth = true
        wide.smallText = true

        // 8. Teamspace
        let team = ws.createPage(title: "Famiglia", open: false)
        team.isTeamspace = true
        team.icon = "sf:house:green"
        dates.append((team, day(-14)))
        let shared = ws.createPage(in: team, title: "Turni delle pulizie", open: false)
        Writer(ws, shared).table([["Settimana", "Chi"], ["1", "Anna"], ["2", "Luca"]])
        dates.append((shared, day(-14)))

        // 9. Nel cestino
        let trashed = page("Bozza eliminata", date: day(-3))
        Writer(ws, trashed).text("Una pagina nel cestino: si può ripristinare.")
        trashed.isTrashed = true
        trashed.trashedAt = day(-1)

        // Le date per "Oggi", "Ieri", "Ultimi 7 giorni" e "Precedenti"
        for (pg, date) in dates {
            pg.createdAt = date.addingTimeInterval(-3600)
            pg.updatedAt = date
        }
        all.lastOpenedAt = Date()
        ws.save()
        ws.open(all)
    }
}

import AVFoundation

/// Durata di un file audio senza aprire un lettore nell'interfaccia.
enum AVAudioPlayerShim {
    static func duration(of data: Data) throws -> Double {
        try AVAudioPlayer(data: data).duration
    }
}
