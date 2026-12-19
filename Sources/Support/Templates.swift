import Foundation
import SwiftData

/// Descrizione compatta di un blocco, usata per contenuti predefiniti e modelli.
struct BlockSpec {
    var kind: BlockKind
    var text: String = ""
    var indent: Int = 0
    var checked = false
    var language = ""
    var icon = ""

    static func t(_ text: String, _ indent: Int = 0) -> BlockSpec { BlockSpec(kind: .text, text: text, indent: indent) }
    static func h1(_ text: String) -> BlockSpec { BlockSpec(kind: .heading1, text: text) }
    static func h2(_ text: String) -> BlockSpec { BlockSpec(kind: .heading2, text: text) }
    static func h3(_ text: String) -> BlockSpec { BlockSpec(kind: .heading3, text: text) }
    static func todo(_ text: String, _ checked: Bool = false, _ indent: Int = 0) -> BlockSpec { BlockSpec(kind: .todo, text: text, indent: indent, checked: checked) }
    static func bullet(_ text: String, _ indent: Int = 0) -> BlockSpec { BlockSpec(kind: .bullet, text: text, indent: indent) }
    static func number(_ text: String, _ indent: Int = 0) -> BlockSpec { BlockSpec(kind: .numbered, text: text, indent: indent) }
    static func toggle(_ text: String) -> BlockSpec { BlockSpec(kind: .toggle, text: text) }
    static func quote(_ text: String) -> BlockSpec { BlockSpec(kind: .quote, text: text) }
    static func callout(_ text: String, _ icon: String = "sf:lightbulb:yellow") -> BlockSpec { BlockSpec(kind: .callout, text: text, icon: icon) }
    static func code(_ text: String, _ language: String) -> BlockSpec { BlockSpec(kind: .code, text: text, language: language) }
    static var divider: BlockSpec { BlockSpec(kind: .divider) }
}

extension Workspace {
    func fill(_ page: Page, with specs: [BlockSpec]) {
        for block in page.blocks ?? [] where block.kind != .page { context.delete(block) }
        let offset = Double((page.blocks ?? []).count)
        for (i, spec) in specs.enumerated() {
            let block = Block(kind: spec.kind, text: spec.text, indent: spec.indent, sortIndex: offset + Double(i))
            block.isChecked = spec.checked
            block.language = spec.language
            if !spec.icon.isEmpty { block.calloutIcon = spec.icon }
            context.insert(block)
            block.page = page
        }
    }
}

// MARK: - Modelli come in Notion: database pronti da usare

/// Costruisce un database (proprietà, viste, righe d'esempio, modello di riga) dentro una pagina.
@MainActor
final class DatabaseBuilder {
    let ws: Workspace
    let db: Page
    var schema: DatabaseSchema

    init(_ ws: Workspace, into page: Page, title: String, icon: String) {
        self.ws = ws
        self.db = page
        page.title = title
        page.icon = icon
        page.fullWidth = false
        for block in page.blocks ?? [] where block.kind != .page { ws.context.delete(block) }
        schema = DatabaseSchema(properties: [PropertyDef(id: "title", name: "Nome", type: .title)], views: [])
    }

    @discardableResult
    func prop(_ name: String, _ type: PropertyType, _ options: [(String, String)] = [], groups: [String]? = nil, format: String? = nil) -> PropertyDef {
        var p = PropertyDef(name: name, type: type)
        p.options = options.enumerated().map { i, o in SelectOption(name: o.0, color: o.1, group: groups?[i]) }
        if let format { p.numberFormat = format }
        schema.properties.append(p)
        return p
    }

    func status(_ names: [String] = ["Non iniziato", "In corso", "Fatto"]) -> PropertyDef {
        prop("Stato", .status, zip(names, ["default", "blue", "green"]).map { ($0, $1) },
             groups: [StatusGroup.todo.rawValue, StatusGroup.inProgress.rawValue, StatusGroup.complete.rawValue])
    }

    func option(_ p: PropertyDef, _ name: String) -> PropertyValue {
        PropertyValue(options: p.options.filter { $0.name == name }.map(\.id))
    }

    func view(_ name: String, _ layout: ViewLayout, group: PropertyDef? = nil, date: PropertyDef? = nil,
              sort: PropertyDef? = nil, ascending: Bool = true, hidden: [PropertyDef] = [], open: String? = nil) {
        var v = DBView(name: name, layout: layout)
        v.groupBy = group?.id
        v.dateProperty = date?.id
        if let sort { v.sorts = [ViewSort(propertyID: sort.id, ascending: ascending)] }
        v.hiddenProperties = hidden.map(\.id)
        if let open { v.openIn = open }
        schema.views.append(v)
    }

    func row(_ title: String, icon: String = "", _ values: [PropertyDef: PropertyValue] = [:], blocks: [BlockSpec] = [.t("")]) {
        let row = Page(title: title, sortIndex: Double(schema.nextRowNumber))
        ws.context.insert(row)
        row.parent = db
        row.icon = icon
        row.rowNumber = schema.nextRowNumber
        schema.nextRowNumber += 1
        var dict: [String: PropertyValue] = [:]
        for (p, v) in values { dict[p.id] = v }
        row.propertyValues = dict
        ws.fill(row, with: blocks)
    }

    /// Modello predefinito per le righe nuove (come "Nuova riunione" in Notion).
    func rowTemplate(_ title: String, icon: String = "", blocks: [BlockSpec]) {
        let template = Page(title: title, sortIndex: 0)
        template.isDatabaseTemplate = true
        template.icon = icon
        ws.context.insert(template)
        template.parent = db
        ws.fill(template, with: blocks)
        schema.defaultTemplateID = template.id
    }

    func finish() {
        db.schema = schema
        db.touch()
        ws.save()
    }
}


enum Templates {
    typealias Apply = @MainActor (Page, Workspace) -> Void

    /// Modelli disponibili dalla Home e dal chip "Modelli" di una pagina vuota.
    static let all: [(title: String, symbol: String, apply: Apply)] = [
        ("Elenco attività", "checklist", tasks),
        ("Note riunioni", "person.2", meetings),
        ("Diario", "book.closed", journal),
        ("Progetti", "chart.bar.doc.horizontal", projects),
        ("Abitudini", "repeat", habits),
        ("Elenco di lettura", "books.vertical", reading),
        ("Tela infinita", "scribble.variable", { page, ws in page.becomeBoard(in: ws.context); ws.save() }),
    ]

    /// Crea una pagina nuova e applica il modello.
    static func create(_ apply: Apply, in workspace: Workspace) {
        let page = workspace.createPage()
        apply(page, workspace)
    }

    private static func day(_ offset: Int, hour: Int? = nil) -> Date {
        let start = Calendar.current.startOfDay(for: Date())
        let d = Calendar.current.date(byAdding: .day, value: offset, to: start)!
        return hour.map { Calendar.current.date(bySettingHour: $0, minute: 0, second: 0, of: d)! } ?? d
    }

    static let tasks: Apply = { page, ws in
        let b = DatabaseBuilder(ws, into: page, title: "Elenco attività", icon: "sf:checklist:green")
        let stato = b.status(["Da fare", "In corso", "Fatto"])
        let assegnatario = b.prop("Assegnatario", .person)
        let scadenza = b.prop("Scadenza", .date)
        let priorita = b.prop("Priorità", .select, [("Alta", "red"), ("Media", "yellow"), ("Bassa", "green")])
        let tipo = b.prop("Tipo", .multiSelect, [("Lavoro", "blue"), ("Personale", "purple"), ("Studio", "orange"), ("Casa", "brown")])
        b.view("Per stato", .board, group: stato, sort: scadenza)
        b.view("Tutte le attività", .table, sort: scadenza)
        b.view("Calendario", .calendar, date: scadenza)
        let me = CommentAuthor.name
        b.row("Preparare la presentazione", icon: "sf:chart.bar:blue", [stato: b.option(stato, "In corso"), assegnatario: PropertyValue(text: me), scadenza: PropertyValue(date: day(2)), priorita: b.option(priorita, "Alta"), tipo: b.option(tipo, "Lavoro")],
              blocks: [.callout("Slide per la riunione di venerdì.", "sf:target:red"), .h3("Passi"), .todo("Raccogliere i dati", true), .todo("Scrivere la scaletta"), .todo("Provare l'esposizione")])
        b.row("Rispondere alle email", icon: "sf:envelope:blue", [stato: b.option(stato, "Da fare"), assegnatario: PropertyValue(text: me), scadenza: PropertyValue(date: day(0)), priorita: b.option(priorita, "Media"), tipo: b.option(tipo, "Lavoro")])
        b.row("Ripassare il capitolo 3", icon: "sf:books.vertical:brown", [stato: b.option(stato, "Da fare"), scadenza: PropertyValue(date: day(4)), priorita: b.option(priorita, "Media"), tipo: b.option(tipo, "Studio")])
        b.row("Fare la spesa", icon: "sf:cart:green", [stato: b.option(stato, "Da fare"), scadenza: PropertyValue(date: day(1)), priorita: b.option(priorita, "Bassa"), tipo: b.option(tipo, "Casa")],
              blocks: [.todo("Latte"), .todo("Pane"), .todo("Frutta")])
        b.row("Prenotare il dentista", icon: "sf:cross.case:red", [stato: b.option(stato, "Fatto"), scadenza: PropertyValue(date: day(-2)), priorita: b.option(priorita, "Bassa"), tipo: b.option(tipo, "Personale")])
        b.rowTemplate("Nuova attività", icon: "sf:checklist:green", blocks: [.h3("Descrizione"), .t(""), .h3("Passi"), .todo(""), .h3("Note"), .t("")])
        b.finish()
    }

    static let meetings: Apply = { page, ws in
        let b = DatabaseBuilder(ws, into: page, title: "Note riunioni", icon: "sf:calendar:red")
        let tipo = b.prop("Tipo", .select, [("Standup", "blue"), ("Pianificazione", "purple"), ("Revisione", "green"), ("One-to-one", "orange"), ("Brainstorming", "pink")])
        let data = b.prop("Data", .date)
        let partecipanti = b.prop("Partecipanti", .person)
        let creato = b.prop("Creato", .createdTime)
        b.view("Tutte le riunioni", .table, sort: data, ascending: false, hidden: [creato])
        b.view("Per tipo", .board, group: tipo, sort: data, ascending: false)
        b.view("Calendario", .calendar, date: data)
        let agenda: [BlockSpec] = [.h3("Ordine del giorno"), .number(""), .h3("Note"), .bullet(""), .h3("Decisioni"), .bullet(""), .h3("Azioni"), .todo("")]
        b.row("Standup settimanale", icon: "sf:cup.and.saucer:brown", [tipo: b.option(tipo, "Standup"), data: PropertyValue(date: day(0, hour: 9), includeTime: true), partecipanti: PropertyValue(text: CommentAuthor.name)],
              blocks: [.h3("Ordine del giorno"), .number("Cosa è stato fatto"), .number("Cosa si fa oggi"), .number("Blocchi"), .h3("Note"), .bullet(""), .h3("Azioni"), .todo("Aggiornare l'elenco attività")])
        b.row("Pianificazione del trimestre", icon: "sf:map:blue", [tipo: b.option(tipo, "Pianificazione"), data: PropertyValue(date: day(3, hour: 15), includeTime: true)], blocks: agenda)
        b.rowTemplate("Nuova riunione", icon: "sf:calendar:red", blocks: agenda)
        b.finish()
    }

    static let journal: Apply = { page, ws in
        let b = DatabaseBuilder(ws, into: page, title: "Diario", icon: "sf:book.closed:purple")
        let data = b.prop("Data", .date)
        let umore = b.prop("Umore", .select, [("Ottimo", "green"), ("Bene", "blue"), ("Così così", "yellow"), ("Giù", "gray")])
        let tag = b.prop("Tag", .multiSelect, [("Riflessioni", "purple"), ("Lavoro", "blue"), ("Famiglia", "orange"), ("Salute", "green"), ("Viaggi", "pink")])
        b.view("Voci", .table, sort: data, ascending: false)
        b.view("Calendario", .calendar, date: data)
        b.view("Galleria", .gallery, sort: data, ascending: false)
        let entry: [BlockSpec] = [.callout("Come mi sento oggi?", "sf:sun.max:yellow"), .t(""), .h3("Tre cose per cui sono grato"), .number(""), .number(""), .number(""), .h3("Cosa è successo"), .t(""), .h3("Domani voglio…"), .todo("")]
        let title = { (d: Date) -> String in
            let t = d.formatted(.dateTime.weekday(.wide).day().month(.wide))
            return t.prefix(1).uppercased() + t.dropFirst()
        }
        b.row(title(day(0)), icon: "sf:note.text:yellow", [data: PropertyValue(date: day(0)), umore: b.option(umore, "Bene"), tag: b.option(tag, "Riflessioni")], blocks: entry)
        b.rowTemplate("Nuova voce", icon: "sf:note.text:yellow", blocks: entry)
        b.finish()
    }

    static let projects: Apply = { page, ws in
        let b = DatabaseBuilder(ws, into: page, title: "Progetti", icon: "sf:flag:orange")
        let stato = b.status(["Pianificato", "In corso", "Completato"])
        let responsabile = b.prop("Responsabile", .person)
        let periodo = b.prop("Periodo", .date)
        let priorita = b.prop("Priorità", .select, [("Alta", "red"), ("Media", "yellow"), ("Bassa", "green")])
        let avanzamento = b.prop("Avanzamento", .number, format: "bar")
        b.view("Per stato", .board, group: stato)
        b.view("Cronologia", .timeline, date: periodo)
        b.view("Tutti i progetti", .table, sort: periodo)
        let me = CommentAuthor.name
        b.row("Sito web personale", icon: "sf:globe.europe.africa:blue", [stato: b.option(stato, "In corso"), responsabile: PropertyValue(text: me), periodo: PropertyValue(date: day(-5), end: day(20)), priorita: b.option(priorita, "Alta"), avanzamento: PropertyValue(number: 40)],
              blocks: [.h2("Obiettivo"), .t("Un sito semplice con progetti e contatti."), .h2("Attività"), .todo("Scegliere il dominio", true), .todo("Disegnare la pagina iniziale"), .todo("Pubblicare"), .h2("Risorse"), .bullet("")])
        b.row("Organizzare il viaggio", icon: "sf:airplane:blue", [stato: b.option(stato, "Pianificato"), periodo: PropertyValue(date: day(10), end: day(30)), priorita: b.option(priorita, "Media"), avanzamento: PropertyValue(number: 10)])
        b.row("Riordinare l'archivio", icon: "sf:archivebox:brown", [stato: b.option(stato, "Completato"), periodo: PropertyValue(date: day(-30), end: day(-7)), priorita: b.option(priorita, "Bassa"), avanzamento: PropertyValue(number: 100)])
        b.rowTemplate("Nuovo progetto", icon: "sf:flag:orange", blocks: [.h2("Obiettivo"), .t(""), .h2("Attività"), .todo(""), .h2("Risorse"), .bullet(""), .h2("Note"), .t("")])
        b.finish()
    }

    static let habits: Apply = { page, ws in
        let b = DatabaseBuilder(ws, into: page, title: "Abitudini", icon: "sf:repeat:green")
        let data = b.prop("Data", .date)
        let checks = [b.prop("Esercizio", .checkbox), b.prop("Lettura", .checkbox), b.prop("Meditazione", .checkbox), b.prop("2 litri d'acqua", .checkbox)]
        let note = b.prop("Note", .text)
        b.view("Settimana", .table, sort: data, ascending: false)
        b.view("Calendario", .calendar, date: data)
        for offset in 0..<5 {
            var values: [PropertyDef: PropertyValue] = [data: PropertyValue(date: day(-offset))]
            for (i, c) in checks.enumerated() { values[c] = PropertyValue(bool: (offset + i) % 3 != 0) }
            if offset == 0 { values[note] = PropertyValue(text: "Oggi: allenamento leggero") }
            let t = day(-offset).formatted(.dateTime.weekday(.wide).day().month())
            b.row(t.prefix(1).uppercased() + t.dropFirst(), values)
        }
        b.finish()
    }

    static let reading: Apply = { page, ws in
        let b = DatabaseBuilder(ws, into: page, title: "Elenco di lettura", icon: "sf:books.vertical:brown")
        let autore = b.prop("Autore", .text)
        let tipo = b.prop("Tipo", .select, [("Libro", "brown"), ("Articolo", "blue"), ("Podcast", "purple"), ("Video", "red")])
        let stato = b.status(["Da leggere", "In lettura", "Letto"])
        let voto = b.prop("Valutazione", .select, [("1 su 5", "default"), ("2 su 5", "default"), ("3 su 5", "yellow"), ("4 su 5", "orange"), ("5 su 5", "red")])
        let link = b.prop("Link", .url)
        b.view("Per stato", .board, group: stato)
        b.view("Libreria", .gallery)
        b.view("Tutto", .table)
        _ = link
        b.row("Il nome della rosa", icon: "sf:book:red", [autore: PropertyValue(text: "Umberto Eco"), tipo: b.option(tipo, "Libro"), stato: b.option(stato, "In lettura")],
              blocks: [.h3("Citazioni"), .quote(""), .h3("Note"), .bullet("")])
        b.row("I promessi sposi", icon: "sf:book:green", [autore: PropertyValue(text: "Alessandro Manzoni"), tipo: b.option(tipo, "Libro"), stato: b.option(stato, "Letto"), voto: b.option(voto, "4 su 5")])
        b.row("Come prendere appunti efficaci", icon: "sf:newspaper:gray", [tipo: b.option(tipo, "Articolo"), stato: b.option(stato, "Da leggere")])
        b.rowTemplate("Nuova lettura", icon: "sf:book:blue", blocks: [.h3("Di cosa parla"), .t(""), .h3("Citazioni"), .quote(""), .h3("Note"), .bullet("")])
        b.finish()
    }
}

enum Seed {
    /// Al primo avvio crea l'archivio di esempio (vedi DemoSeed).
    static func populateIfNeeded(_ workspace: Workspace) {
        let count = (try? workspace.context.fetchCount(FetchDescriptor<Page>())) ?? 0
        // Con la sincronizzazione un dispositivo nuovo parte vuoto e riceve le pagine da iCloud:
        // le pagine di esempio creerebbero dei doppioni.
        guard count == 0, !CloudSync.isEnabled else { return }

        DemoSeed.build(workspace)
    }
}
