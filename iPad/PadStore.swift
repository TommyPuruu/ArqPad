import Foundation
import Observation
import PencilKit
import UIKit
import SwiftData
import SwiftUI

/// Cosa mostra la colonna principale.
enum PadRoute: Hashable {
    case home
    case trash
    case page(UUID)
    case study
    case subject(UUID)
}

/// Stato e operazioni dell'app per iPad, con le stesse regole del Mac.
@Observable
final class PadStore {
    let context: ModelContext
    var route: PadRoute? = .home
    /// Sottopagine aperte sopra la pagina scelta nella barra laterale.
    var path: [UUID] = []
    /// Blocco in cui si sta scrivendo e dove mettere il cursore quando ci si arriva.
    var focusedBlock: UUID?
    var focusCursor: Int?
    /// Menu "/" aperto in un blocco, come sul Mac.
    var slash: PadSlashState?
    /// Blocco media in attesa del file (scelto con "/" o col pulsante del blocco).
    var mediaRequest: PadMediaRequest?
    /// Equazione in modifica.
    var editingEquation: UUID?
    /// Riga di database aperta in un foglio sopra la pagina (l'anteprima di lato del Mac).
    var peek: PadPeek?
    /// Blocco segnalibro, incorporamento o mappa con il riquadro "carica o incolla un link" aperto.
    var mediaInput: UUID?
    /// Blocco "Link a pagina" o vista collegata che aspetta la scelta della pagina.
    var pagePicker: UUID?
    /// Pulsante appena creato: si apre subito la sua configurazione.
    var buttonSetup: UUID?
    /// Blocco da portare in vista (indice, "Apri l'originale").
    var scrollTarget: UUID?
    /// Blocco copiato con "Copia come blocco sincronizzato".
    var syncedClipboard: UUID?
    /// Menu delle menzioni ("@" o "[[") aperto in un blocco, come sul Mac.
    var mention: MentionState?
    /// Formula o menzione dentro il testo aperta per la modifica.
    var atomicEdit: PadAtomicEdit?
    /// Pagina a schermo intero: barra laterale nascosta, come Note.
    var sidebarHidden = false
    /// Blocco Disegno aperto sulla tela a tutto schermo.
    var drawingEdit: UUID?
    /// Modalità penna: Apple Pencil scrive sopra tutta la pagina aperta.
    var inkMode = false
    /// Cresce dopo ogni sincronizzazione: la pagina aperta si ridisegna con il contenuto arrivato dal Mac.
    var syncGeneration = 0
    var showSync = false
    var showPenSettings = false
    var showBarSettings = false
    var showSettings = false
    /// Trova nella pagina: testo cercato (nil = barra chiusa) e risultato attuale.
    var findQuery: String?
    var findIndex = 0
    /// Pagina di cui si sceglie l'icona, la copertina, il nuovo posto o il nuovo nome.
    var iconPickerFor: UUID?
    var coverPickerFor: UUID?
    var movePickerFor: UUID?
    var renameFor: UUID?

    var currentSpaceID: UUID? {
        didSet { UserDefaults.standard.set(currentSpaceID?.uuidString, forKey: "padSpaceID") }
    }

    @ObservationIgnored private var lastTouch: [UUID: Date] = [:]

    init(context: ModelContext) {
        self.context = context
        reloadPages()
        // L'elenco delle pagine si rilegge solo dopo un salvataggio, non a ogni lettera scritta.
        saveObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadPages() }
        }
        currentSpaceID = UserDefaults.standard.string(forKey: "padSpaceID").flatMap(UUID.init(uuidString:))
        if let id = currentSpaceID, page(with: id)?.isTeamspace != true { currentSpaceID = nil }
        MentionResolver.pageInfo = { [weak self] id in
            guard let page = self?.page(with: id), !page.isEffectivelyTrashed else { return nil }
            return (page.icon, page.displayTitle)
        }
        PadPenSettings.shared.requestSheet = { [weak self] in self?.showPenSettings = true }
        // Avviata dal Mac con "-nuova-pagina-comandi": aggiunge una pagina nuova con tutti i comandi.
        if ProcessInfo.processInfo.arguments.contains("-nuova-pagina-comandi") { createCommandsPage() }
        #if DEBUG
        // "-studio-prova": una materia di prova con flashcard, quiz ed esercizi (solo nel simulatore), poi la Dashboard di studio.
        if ProcessInfo.processInfo.arguments.contains("-studio-prova") { seedStudyDemo() }
        // Solo per le prove nel simulatore: "-apri <titolo>" apre quella pagina all'avvio.
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-apri"), index + 1 < arguments.count {
            let title = arguments[index + 1]
            // "-crea-prova": la pagina da aprire si crea vuota (e si svuota, se c'è già).
            if arguments.contains("-crea-prova") {
                for old in (try? context.fetch(FetchDescriptor<Page>(predicate: #Predicate { $0.title == title }))) ?? [] { context.delete(old) }
                let page = createPage(in: nil, rootPages: [])
                page.title = title
                if arguments.contains("-tela-prova") { page.becomeBoard(in: context) }
                save()
            }
            let descriptor = FetchDescriptor<Page>(predicate: #Predicate { $0.title == title && !$0.isTrashed })
            if let page = try? context.fetch(descriptor).first {
                route = .page(page.id)
                // "-menu-slash": mostra il menu "/" sull'ultimo blocco, senza toccare il testo.
                // "-vai <tipo>": porta in vista il primo blocco di quel tipo (es. table, columns).
                if let vai = arguments.firstIndex(of: "-vai"), vai + 1 < arguments.count {
                    let kind = arguments[vai + 1]
                    scrollTarget = page.sortedBlocks.first { kind == "columns" ? $0.columnGroup != nil : kind == "atomic" ? PadRuns.hasAtomic($0.runs) : $0.kindRaw == kind }?.id
                }
                // "-modifica-formula": apre la prima formula nel testo, come se la si toccasse.
                if arguments.contains("-modifica-formula"),
                   let block = page.sortedBlocks.first(where: { $0.runs.contains { $0.format.equation != nil } }),
                   let run = block.runs.first(where: { $0.format.equation != nil }) {
                    atomicEdit = PadAtomicEdit(blockID: block.id, location: run.location)
                }
                // "-menu-menzioni": mostra il menu "@" sull'ultimo blocco, senza toccare il testo.
                if arguments.contains("-menu-menzioni"), let last = page.sortedBlocks.last {
                    mention = MentionState(blockID: last.id, location: 0, trigger: .at)
                }
                if arguments.contains("-schermo-intero") { sidebarHidden = true }
                if arguments.contains("-penna") { inkMode = true }
                if arguments.contains("-quadretti") { page.paperRaw = "grid" }
                // "-pdf-prova": esporta la pagina in PDF dopo 3 secondi, per controllare che ci sia anche l'inchiostro.
                if arguments.contains("-pdf-prova") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { PadPDFExport.share(page, store: self) }
                }
                // "-quadretti-dopo": accende la griglia dopo 3 secondi, con la pagina già aperta.
                if arguments.contains("-quadretti-dopo") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { page.paperRaw = "dots:25"; self.save() }
                }
                // "-scrittura-prova": aggiunge 25 lettere all'ultimo blocco, come chi scrive, e misura gli scatti.
                if arguments.contains("-scrittura-prova"), let block = page.sortedBlocks.last(where: { $0.kind == .text }) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { PadHitchMeter.shared.start(label: "scrittura", seconds: 4) }
                    for i in 0..<25 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(i) * 0.12) {
                            self.update(block, text: block.text + "a", runs: block.runs)
                        }
                    }
                }
                // "-griglia-ripetuta": accende e spegne la griglia 6 volte e scrive lo scatto più lungo di ogni cambio.
                if arguments.contains("-griglia-ripetuta") {
                    for i in 0..<6 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(i) * 1.5) {
                            PadHitchMeter.shared.start(label: i % 2 == 0 ? "accendi" : "spegni")
                            page.paperRaw = i % 2 == 0 ? "grid" : ""
                            self.touch(page)
                            self.saveSoon()
                        }
                    }
                }
                // "-vista-prova bacheca|colore|calendario": prepara la prima vista del database di prova.
                if let index = arguments.firstIndex(of: "-vista-prova"), index + 1 < arguments.count, var schema = page.schema, !schema.views.isEmpty {
                    let status = schema.properties.first { $0.type == .status || $0.type == .select }
                    let date = schema.properties.first { $0.type == .date }
                    switch arguments[index + 1] {
                    case "bacheca":
                        schema.views[0].layout = .board
                        schema.views[0].groupBy = status?.id
                        schema.views[0].subGroupBy = schema.properties.first { $0.type == .person || $0.type == .checkbox }?.id
                    case "colore":
                        schema.views[0].layout = .table
                        if let title = schema.properties.first(where: { $0.type == .title }) {
                            schema.views[0].colorRules = [ColorRule(propertyID: title.id, op: .contains, value: "Nuova", color: "blue")]
                        }
                    case "calendario":
                        schema.views[0].layout = .calendar
                        schema.views[0].dateProperty = date?.id
                        UserDefaults.standard.set(true, forKey: "calendarShowApple." + page.id.uuidString)
                    default: break
                    }
                    page.schema = schema
                }
                if arguments.contains("-strumenti-penna") { showPenSettings = true }
                // Fogli della pagina: "-icona", "-copertina", "-sposta", "-impostazioni"; "-copertina-prova" mette una sfumatura.
                if arguments.contains("-icona") { iconPickerFor = page.id }
                if arguments.contains("-copertina") { coverPickerFor = page.id }
                if arguments.contains("-sposta") { movePickerFor = page.id }
                if arguments.contains("-impostazioni") { showSettings = true }
                if let i = arguments.firstIndex(of: "-trova"), i + 1 < arguments.count { findQuery = arguments[i + 1]; findIndex = 1 }
                if arguments.contains("-copertina-prova") { page.cover = CoverPreset.sunset.rawValue }
                if arguments.contains("-barra-strumenti") { showBarSettings = true }
                // "-titolo-vuoto": un Titolo 1 vuoto in fondo con il cursore dentro (solo pagine di prova).
                if arguments.contains("-titolo-vuoto") {
                    let block = insertBlock(after: page.sortedBlocks.last, in: page, kind: .heading1)
                    focusedBlock = block.id
                }
                if arguments.contains("-inchiostro-prova") {
                    // Inchiostro d'esempio sopra la pagina, per vederlo senza penna: formula cerchiata, frase sottolineata, grafico.
                    func stroke(_ points: [CGPoint], _ color: UIColor) -> PKStroke {
                        let path = points.enumerated().map { i, p in
                            PKStrokePoint(location: p, timeOffset: Double(i) * 0.01, size: CGSize(width: 4, height: 4),
                                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                        }
                        return PKStroke(ink: PKInk(.pen, color: color), path: PKStrokePath(controlPoints: path, creationDate: Date()))
                    }
                    let ring = (0...84).map { i in
                        let t = Double(i) / 80 * 2 * .pi
                        return CGPoint(x: 340 + cos(t) * (100 + t), y: 262 + sin(t) * (40 + t))
                    }
                    let curve = (0...90).map { i in
                        let x = Double(i) / 90 * 4 * .pi - 2 * .pi
                        return CGPoint(x: 340 + x * 30, y: 560 - (abs(x) < 0.01 ? 1 : sin(x) / x) * 110)
                    }
                    let axisX = (0...20).map { CGPoint(x: 130 + Double($0) * 21, y: 560) }
                    let axisY = (0...20).map { CGPoint(x: 340, y: 610 - Double($0) * 10) }
                    page.inkData = PKDrawing(strokes: [stroke(ring, .systemRed), stroke(axisX, .black), stroke(axisY, .black),
                                                       stroke(curve, .systemBlue)]).dataRepresentation()
                }
                // "-nuovo-disegno": aggiunge in fondo un blocco Disegno e apre la tela (solo dati di prova).
                if arguments.contains("-nuovo-disegno") {
                    let block = insertBlock(after: page.sortedBlocks.last, in: page, kind: .drawing)
                    if arguments.contains("-con-tratto") {
                        // Un'onda disegnata dal codice, per vedere l'anteprima senza penna.
                        let points = (0..<60).map { i in
                            PKStrokePoint(location: CGPoint(x: 40 + Double(i) * 8, y: 80 + sin(Double(i) / 5) * 40),
                                          timeOffset: Double(i) * 0.01, size: CGSize(width: 4, height: 4),
                                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                        }
                        let stroke = PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: Date()))
                        block.fileData = PKDrawing(strokes: [stroke]).dataRepresentation()
                    } else {
                        drawingEdit = block.id
                    }
                }
                if arguments.contains("-menu-slash"), let last = page.sortedBlocks.last {
                    slash = PadSlashState(blockID: last.id, location: 0)
                }
            }
        }
        #endif
    }

    // MARK: Lettura

    func page(with id: UUID) -> Page? {
        var descriptor = FetchDescriptor<Page>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    var currentSpace: Page? { currentSpaceID.flatMap { page(with: $0) } }

    func teamspaces() -> [Page] {
        livePages.filter(\.isTeamspace)
    }

    /// Da una pagina si apre sopra (si torna indietro con <); da Home o Cestino diventa la pagina principale.
    func open(_ page: Page) {
        if case .page = route {
            path.append(page.id)
        } else {
            route = .page(page.id)
            path = []
        }
    }

    func switchSpace(to space: Page?) {
        currentSpaceID = space?.id
        route = .home
        path = []
    }

    // MARK: Pagine

    @discardableResult
    func createPage(in parent: Page?, rootPages: [Page], addLink: Bool = true) -> Page {
        let parent = parent ?? currentSpace
        let siblings = parent?.children ?? rootPages
        let page = Page(title: "", sortIndex: (siblings.map(\.sortIndex).max() ?? -1) + 1)
        context.insert(page)
        page.parent = parent
        if let parent {
            parent.isExpanded = true
            if addLink && !parent.isFolder && !parent.isTeamspace && !parent.isDatabase {
                let link = Block(kind: .page, sortIndex: (parent.blocks?.map(\.sortIndex).max() ?? -1) + 1)
                link.linkedPageID = page.id
                context.insert(link)
                link.page = parent
            }
            parent.touch()
        }
        let first = Block(kind: .text, sortIndex: 0)
        context.insert(first)
        first.page = page
        save()
        return page
    }

    func trash(_ page: Page) {
        page.isTrashed = true
        page.isFavorite = false
        page.trashedAt = Date()
        if let parent = page.parent {
            for block in parent.blocks ?? [] where block.linkedPageID == page.id { context.delete(block) }
        }
        if case .page(let id)? = route, id == page.id || (self.page(with: id)?.isDescendant(of: page) ?? false) {
            route = .home
            path = []
        }
        path.removeAll { $0 == page.id }
        save()
    }

    // MARK: Pagine: duplica, sposta, link (come sul Mac)

    @discardableResult
    func duplicatePage(_ page: Page) -> Page {
        let copy = Page(title: page.title.isEmpty ? "" : page.title + " (copia)", icon: page.icon, sortIndex: page.sortIndex + 0.5)
        context.insert(copy)
        copy.parent = page.parent
        page.copyContent(to: copy, in: context)
        if let parent = page.parent { appendLink(for: copy, in: parent) }
        let siblings = (page.parent?.visibleChildren ?? []).sorted { $0.sortIndex < $1.sortIndex }
        for (i, p) in siblings.enumerated() { p.sortIndex = Double(i) }
        save()
        return copy
    }

    /// Sposta una pagina sotto un'altra (nil = in cima, nello spazio aperto).
    func movePage(_ page: Page, to newParent: Page?) {
        if let newParent {
            guard newParent.id != page.id, !newParent.isDescendant(of: page) else { return }
        }
        let newParent = newParent ?? currentSpace
        guard page.parent?.id != newParent?.id else { return }
        if let old = page.parent {
            for block in old.blocks ?? [] where block.linkedPageID == page.id { context.delete(block) }
        }
        page.parent = newParent
        let siblings = newParent?.visibleChildren ?? []
        page.sortIndex = (siblings.filter { $0.id != page.id }.map(\.sortIndex).max() ?? -1) + 1
        if let newParent {
            newParent.isExpanded = true
            if !newParent.isTeamspace { appendLink(for: page, in: newParent) }
        }
        save()
    }

    private func appendLink(for page: Page, in parent: Page) {
        // In una cartella o in un database le pagine non hanno un blocco di collegamento.
        guard !parent.isFolder, !parent.isDatabase, !parent.isTeamspace,
              !(parent.blocks ?? []).contains(where: { $0.linkedPageID == page.id }) else { return }
        let link = Block(kind: .page, sortIndex: (parent.blocks?.map(\.sortIndex).max() ?? -1) + 1)
        link.linkedPageID = page.id
        context.insert(link)
        link.page = parent
    }

    func copyLink(_ page: Page) {
        UIPasteboard.general.string = "quaderno://page/\(page.id.uuidString)"
    }

    func restore(_ page: Page) {
        page.isTrashed = false
        page.trashedAt = nil
        if let parent = page.parent, parent.isEffectivelyTrashed { page.parent = nil }
        save()
    }

    func deleteForever(_ page: Page) {
        context.delete(page)
        save()
    }

    /// La data di modifica cambia al massimo ogni 3 secondi mentre si scrive:
    /// così elenchi e anteprime non si ridisegnano a ogni lettera.
    func touch(_ page: Page) {
        let now = Date()
        if let last = lastTouch[page.id], now.timeIntervalSince(last) < 3 { return }
        lastTouch[page.id] = now
        page.touch()
    }

    func save() { try? context.save() }

    /// Salva poco dopo, a schermo fermo: per i cambi che non devono fermare l'animazione in corso
    /// (salvare subito fa rileggere alla barra laterale tutte le pagine nello stesso fotogramma).
    func saveSoon() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    /// Pagine non nel Cestino, in ordine: le usa la barra laterale. Le righe seguono da sole titolo, icona e figli;
    /// l'elenco cambia solo quando si aggiunge, toglie o riordina una pagina.
    private(set) var livePages: [Page] = []
    @ObservationIgnored private var saveObserver: NSObjectProtocol?

    func reloadPages() {
        let descriptor = FetchDescriptor<Page>(predicate: #Predicate { !$0.isTrashed }, sortBy: [SortDescriptor(\.sortIndex)])
        let fetched = (try? context.fetch(descriptor)) ?? []
        if fetched.map(\.id) != livePages.map(\.id) { livePages = fetched }
    }

    func didSync() {
        reloadPages()
        lastTouch = [:]
        syncGeneration += 1
        if case .page(let id)? = route, page(with: id) == nil { route = .home }
        path.removeAll { page(with: $0) == nil }
        if let id = currentSpaceID, page(with: id)?.isTeamspace != true { currentSpaceID = nil }
    }

    // MARK: Blocchi

    func focus(_ block: Block?, cursor: Int? = nil) {
        if slash?.blockID != block?.id { slash = nil }
        focusCursor = cursor
        focusedBlock = block?.id
    }

    /// Testo e stili scritti nel blocco.
    func update(_ block: Block, text: String, runs: [InlineRun], caret: Int? = nil) {
        guard let page = block.page, !page.isLocked else { return }
        if block.text != text { block.text = text }
        if block.runs != runs { block.runs = runs }
        block.updatedAt = Date()
        touch(page)
        if let caret {
            updateSlash(for: block, text: text, caret: caret)
            if slash == nil { updateMention(for: block, text: text, caret: caret) }
        }
    }

    /// Invio: la parte dopo il cursore va in un blocco nuovo, come sul Mac.
    func split(_ block: Block, at location: Int) {
        guard let page = block.page, !page.isLocked else { return }
        if let state = mention, state.blockID == block.id {
            let items = mentionItems(for: state)
            if items.indices.contains(state.selection) { applyMention(items[state.selection]); return }
            mention = nil
        }
        if let state = slash, state.blockID == block.id {
            let items = slashItems(for: state.query)
            if items.indices.contains(state.selection) { applySlash(items[state.selection]); return }
            slash = nil
        }
        let ns = block.text as NSString
        let location = min(max(0, location), ns.length)
        let before = ns.substring(to: location)
        let after = ns.substring(from: location)
        let runs = block.runs
        let continues: Set<BlockKind> = [.bullet, .numbered, .todo, .toggle]
        // Invio su una voce di elenco vuota: diventa testo semplice, come nelle note.
        if before.isEmpty, after.isEmpty, continues.contains(block.kind) {
            block.kind = .text
            save()
            return
        }
        block.text = before
        block.runs = runs.clipped(to: NSRange(location: 0, length: location))
        let nextKind: BlockKind = continues.contains(block.kind) ? (block.kind == .toggle ? .text : block.kind) : .text
        let next = insertBlock(after: block, kind: nextKind, text: after)
        next.runs = runs.clipped(to: NSRange(location: location, length: ns.length - location))
        next.indent = block.kind == .toggle ? block.indent + 1 : block.indent
        save()
        focus(next, cursor: 0)
    }

    /// Cancella all'inizio di un blocco: prima toglie il tipo o il rientro, poi lo unisce a quello sopra.
    func deleteAtStart(_ block: Block) {
        guard let page = block.page, !page.isLocked else { return }
        if block.kind != .text, block.kind.isTextual {
            block.kind = .text
            save()
            return
        }
        if block.indent > 0 {
            block.indent -= 1
            save()
            return
        }
        let sorted = page.sortedBlocks
        guard let index = sorted.firstIndex(where: { $0.id == block.id }), index > 0 else { return }
        let previous = sorted[index - 1]
        // In una colonna si unisce solo con il blocco sopra nella stessa colonna.
        if previous.columnGroup != block.columnGroup || previous.columnIndex != block.columnIndex {
            if block.text.isEmpty, block.columnGroup != nil {
                context.delete(block)
                normalizeColumns(in: page)
                page.touch()
                save()
                focus(nil)
            }
            return
        }
        if previous.kind.isTextual {
            let joinAt = (previous.text as NSString).length
            previous.runs = previous.runs + block.runs.shifted(by: joinAt)
            previous.text += block.text
            previous.updatedAt = Date()
            context.delete(block)
            page.touch()
            save()
            focus(previous, cursor: joinAt)
        } else if block.text.isEmpty {
            context.delete(block)
            page.touch()
            save()
            focus(nil)
        }
    }

    @discardableResult
    func insertBlock(after block: Block?, in page: Page? = nil, kind: BlockKind = .text, text: String = "") -> Block {
        let page = block?.page ?? page!
        let sorted = page.sortedBlocks
        let index: Double
        if let block, let position = sorted.firstIndex(where: { $0.id == block.id }) {
            let nextIndex = position + 1 < sorted.count ? sorted[position + 1].sortIndex : block.sortIndex + 2
            index = (block.sortIndex + nextIndex) / 2
        } else {
            index = (sorted.last?.sortIndex ?? -1) + 1
        }
        let new = Block(kind: kind, text: text, sortIndex: index)
        context.insert(new)
        new.page = page
        // Come sul Mac: un blocco nuovo resta nella colonna di quello sopra.
        new.columnGroup = block?.columnGroup
        new.columnIndex = block?.columnIndex ?? 0
        page.touch()
        return new
    }

    /// Tocco sotto l'ultimo blocco: si continua a scrivere, come sul Mac.
    func continueWriting(in page: Page) {
        if let last = page.sortedBlocks.last, last.kind.isTextual, last.text.isEmpty {
            focus(last, cursor: 0)
        } else {
            let new = insertBlock(after: page.sortedBlocks.last, in: page)
            new.columnGroup = nil
            new.columnIndex = 0
            focus(new, cursor: 0)
            save()
        }
    }

    func delete(_ block: Block) {
        guard let page = block.page else { return }
        context.delete(block)
        normalizeColumns(in: page)
        page.touch()
        if (page.blocks ?? []).isEmpty {
            let empty = Block(kind: .text, sortIndex: 0)
            context.insert(empty)
            empty.page = page
        }
        save()
    }

    func duplicate(_ block: Block) {
        let copy = insertBlock(after: block, kind: block.kind, text: block.text)
        copy.formatting = block.formatting
        copy.indent = block.indent
        copy.color = block.color
        copy.isChecked = block.isChecked
        copy.calloutIcon = block.calloutIcon
        copy.language = block.language
        copy.tableData = block.tableData
        copy.urlString = block.urlString
        copy.bookmarkData = block.bookmarkData
        copy.linkedPageID = block.kind == .database || block.kind == .linkToPage ? block.linkedPageID : nil
        save()
    }

    func move(_ block: Block, by offset: Int) {
        guard let page = block.page else { return }
        var sorted = page.sortedBlocks
        guard let index = sorted.firstIndex(where: { $0.id == block.id }) else { return }
        let target = index + offset
        guard sorted.indices.contains(target) else { return }
        // Dentro le colonne ci si sposta solo nella propria colonna.
        guard sorted[target].columnGroup == block.columnGroup, sorted[target].columnIndex == block.columnIndex else { return }
        sorted.swapAt(index, target)
        for (position, item) in sorted.enumerated() { item.sortIndex = Double(position) }
        page.touch()
        save()
    }

    func indent(_ block: Block, by delta: Int) {
        block.indent = max(0, min(6, block.indent + delta))
        block.page?.touch()
        save()
    }
}

// MARK: - Menu "/"

struct PadSlashState: Equatable {
    var blockID: UUID
    var location: Int
    var query = ""
    var selection = 0
}

struct PadMediaRequest: Equatable {
    var blockID: UUID
    var kind: BlockKind
}

extension PadStore {
    /// Voci del Mac che sull'iPad funzionano già; le altre si aggiungono man mano.
    static let slashSupported: Set<BlockKind> = [
        .text, .page, .todo, .heading1, .heading2, .heading3, .bullet, .numbered, .toggle, .quote, .divider,
        .callout, .image, .video, .audio, .code, .file, .pdf, .equation,
        .database, .databaseFull, .boardView, .galleryView, .listView, .calendarView, .timelineView, .chartView,
        .table, .bookmark, .embed, .map, .columns2, .columns3, .recording, .inlineEquation, .drawing, .linkToPage, .linkedView, .toc, .breadcrumb, .button, .synced,
    ]

    /// Stesse sezioni e stesso ordine del Mac.
    func slashSections(for query: String) -> [(title: String, kinds: [BlockKind])] {
        let supported = { (kind: BlockKind) in Self.slashSupported.contains(kind) || kind.colorID != nil }
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            let recent = recentSlashKinds.filter(supported)
            let sections = BlockKind.slashSections
                .map { (title: $0.title, kinds: $0.kinds.filter(supported)) }
                .filter { !$0.kinds.isEmpty }
            return (recent.isEmpty ? [] : [("Suggerimenti", recent)]) + sections + [("Colori", BlockKind.colorKinds)]
        }
        if "trasforma".hasPrefix(q) && q.count >= 3 || "turn".hasPrefix(q) && q.count >= 3 {
            return [("Trasforma in", BlockKind.turnIntoOptions.filter(supported))]
        }
        let all = BlockKind.slashSections.flatMap(\.kinds).filter(supported) + BlockKind.colorKinds
        let matches = all.filter { kind in
            kind.title.lowercased().contains(q) || kind.keywords.contains { $0.hasPrefix(q) }
        }
        let sorted = matches.filter { $0.title.lowercased().hasPrefix(q) } + matches.filter { !$0.title.lowercased().hasPrefix(q) }
        return sorted.isEmpty ? [] : [("", sorted)]
    }

    func slashItems(for query: String) -> [BlockKind] {
        slashSections(for: query).flatMap(\.kinds)
    }

    private var recentSlashKinds: [BlockKind] {
        (UserDefaults.standard.stringArray(forKey: "recentSlashKinds") ?? []).compactMap(BlockKind.init(rawValue:))
    }

    private func rememberSlash(_ kind: BlockKind) {
        guard kind.colorID == nil else { return }
        var list = UserDefaults.standard.stringArray(forKey: "recentSlashKinds") ?? []
        list.removeAll { $0 == kind.rawValue }
        list.insert(kind.rawValue, at: 0)
        UserDefaults.standard.set(Array(list.prefix(4)), forKey: "recentSlashKinds")
    }

    /// Apre, aggiorna o chiude il menu mentre si scrive (stesse regole del Mac).
    func updateSlash(for block: Block, text: String, caret: Int) {
        let ns = text as NSString
        if var state = slash, state.blockID == block.id {
            guard caret > state.location, state.location < ns.length,
                  ns.character(at: state.location) == UInt16(UInt8(ascii: "/")) else {
                slash = nil
                return
            }
            let query = ns.substring(with: NSRange(location: state.location + 1, length: caret - state.location - 1))
            if query.contains("\n") || query.hasPrefix(" ") || (slashItems(for: query).isEmpty && query.count > 6) {
                slash = nil
                return
            }
            if query != state.query {
                state.query = query
                state.selection = 0
            }
            slash = state
            return
        }
        // "/" a inizio blocco o dopo uno spazio.
        guard caret > 0, caret <= ns.length, ns.character(at: caret - 1) == UInt16(UInt8(ascii: "/")) else { return }
        if caret >= 2 {
            let before = ns.substring(with: NSRange(location: caret - 2, length: 1))
            guard before == " " || before == "\n" else { return }
        }
        guard block.kind != .code else { return }
        slash = PadSlashState(blockID: block.id, location: caret - 1)
    }

    func moveSlashSelection(by delta: Int) {
        guard var state = slash else { return }
        let count = slashItems(for: state.query).count
        guard count > 0 else { return }
        state.selection = (state.selection + delta + count) % count
        slash = state
    }

    func applySlash(_ kind: BlockKind) {
        guard let state = slash, let block = block(with: state.blockID) else { slash = nil; return }
        slash = nil
        rememberSlash(kind)
        let ns = block.text as NSString
        let length = min(1 + (state.query as NSString).length, ns.length - state.location)
        if length > 0, state.location < ns.length {
            let removed = NSRange(location: state.location, length: length)
            let runs = block.runs
            block.text = ns.replacingCharacters(in: removed, with: "")
            block.runs = runs.removing(removed)
        }
        if let color = kind.colorID {
            block.color = color
            block.page?.touch()
            save()
            focus(block, cursor: min(state.location, (block.text as NSString).length))
            return
        }
        if kind == .inlineEquation {
            insertInlineEquation(in: block, at: min(state.location, (block.text as NSString).length))
            return
        }
        convert(block, to: kind, cursorAt: state.location)
    }

    func block(with id: UUID) -> Block? {
        var descriptor = FetchDescriptor<Block>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Trasforma il blocco (o ne inserisce uno sotto, se ha già del testo), come sul Mac.
    func convert(_ block: Block, to kind: BlockKind, cursorAt location: Int? = nil) {
        guard let page = block.page else { return }
        let isEmpty = block.text.isEmpty
        switch kind {
        case .divider:
            let divider: Block
            if isEmpty { block.kind = .divider; divider = block } else { divider = insertBlock(after: block, kind: .divider) }
            focus(insertBlock(after: divider), cursor: 0)
        case .image, .video, .audio, .file, .pdf:
            let target = isEmpty ? block : insertBlock(after: block)
            target.kind = kind
            target.text = ""
            target.runs = []
            if page.sortedBlocks.last?.id == target.id { _ = insertBlock(after: target) }
            focus(nil)
            mediaRequest = PadMediaRequest(blockID: target.id, kind: kind)
        case .equation:
            let target = isEmpty ? block : insertBlock(after: block)
            target.kind = .equation
            target.text = isEmpty ? "" : target.text
            target.runs = []
            focus(nil)
            editingEquation = target.id
        case .database, .databaseFull, .boardView, .galleryView, .listView, .calendarView, .timelineView, .chartView:
            // Come sul Mac: database in linea, o "pagina intera" con solo il link nel testo.
            let target = isEmpty ? block : insertBlock(after: block)
            let database = Page(title: "", sortIndex: ((page.children ?? []).map(\.sortIndex).max() ?? -1) + 1)
            context.insert(database)
            database.parent = page
            fillDatabase(database, layout: kind.databaseLayout, sampleRows: true)
            target.text = ""
            target.runs = []
            target.linkedPageID = database.id
            target.kind = kind == .databaseFull ? .page : .database
            focus(insertBlock(after: target), cursor: 0)
        case .bookmark, .embed, .map:
            let target = isEmpty ? block : insertBlock(after: block)
            target.kind = kind == .map ? .embed : kind
            target.language = kind == .map ? "map" : ""
            target.text = ""
            target.runs = []
            if page.sortedBlocks.last?.id == target.id { _ = insertBlock(after: target) }
            focus(nil)
            mediaInput = target.id
        case .table:
            let target = isEmpty ? block : insertBlock(after: block)
            target.kind = .table
            target.text = ""
            target.runs = []
            target.table = SimpleTable()
            if page.sortedBlocks.last?.id == target.id { _ = insertBlock(after: target) }
            focus(nil)
        case .linkToPage, .linkedView:
            let target = isEmpty ? block : insertBlock(after: block)
            target.kind = kind == .linkedView ? .database : .linkToPage
            target.text = ""
            target.runs = []
            target.linkedPageID = nil
            if page.sortedBlocks.last?.id == target.id { _ = insertBlock(after: target) }
            focus(nil)
            pagePicker = target.id
        case .toc, .breadcrumb, .button, .synced, .recording:
            let target = isEmpty ? block : insertBlock(after: block)
            target.kind = kind
            target.text = ""
            target.runs = []
            if kind == .synced, let source = syncedClipboard { target.urlString = "block:" + source.uuidString }
            if kind == .button { buttonSetup = target.id }
            focus(insertBlock(after: target), cursor: 0)
            if kind == .button || kind == .synced || kind == .recording { focus(nil) }
        case .columns2, .columns3:
            insertColumns(kind == .columns2 ? 2 : 3, replacing: block)
            return
        case .drawing:
            let target = isEmpty ? block : insertBlock(after: block)
            target.kind = .drawing
            target.text = ""
            target.runs = []
            target.fileData = nil
            if page.sortedBlocks.last?.id == target.id { _ = insertBlock(after: target) }
            focus(nil)
            drawingEdit = target.id
        case .page:
            let child = createPage(in: page, rootPages: [], addLink: false)
            let link = isEmpty ? block : insertBlock(after: block)
            link.kind = .page
            link.text = ""
            link.runs = []
            link.linkedPageID = child.id
            save()
            open(child)
        default:
            block.kind = kind
            block.isToggleHeading = false
            if kind == .code { block.runs = [] }
            focus(block, cursor: location)
        }
        page.touch()
        save()
    }

    /// Colonne con un solo blocco rimasto si sciolgono, gli indici restano consecutivi (come sul Mac).
    func normalizeColumns(in page: Page) {
        var groups: [UUID: [Block]] = [:]
        for b in page.sortedBlocks where !b.isDeleted { if let g = b.columnGroup { groups[g, default: []].append(b) } }
        for (_, members) in groups {
            let indices = Array(Set(members.map(\.columnIndex))).sorted()
            if indices.count < 2 {
                for b in members { b.columnGroup = nil; b.columnIndex = 0 }
            } else {
                for b in members { b.columnIndex = indices.firstIndex(of: b.columnIndex) ?? 0 }
            }
        }
    }

    /// Crea due o tre colonne vuote al posto del blocco, come sul Mac.
    func insertColumns(_ count: Int, replacing block: Block) {
        guard let page = block.page else { return }
        let first = block.kind.isTextual && block.text.isEmpty ? block : insertBlock(after: block)
        first.kind = .text
        first.indent = 0
        var created = [first]
        for _ in 1..<count { created.append(insertBlock(after: created.last!)) }
        let after = insertBlock(after: created.last!)
        let group = UUID()
        for (index, b) in created.enumerated() {
            b.indent = 0
            b.columnGroup = group
            b.columnIndex = index
        }
        after.columnGroup = nil
        after.columnIndex = 0
        page.touch()
        save()
        focus(first, cursor: 0)
    }

    /// Comandi della barra in alto (Aa, attività, tabella, allega, inserisci): agiscono sul blocco
    /// in cui si scrive, oppure su una riga nuova in fondo alla pagina.
    func insertFromToolbar(_ kind: BlockKind, in page: Page) {
        guard !page.isLocked else { return }
        let target: Block
        if let id = focusedBlock, let block = block(with: id), block.page?.id == page.id {
            target = block
        } else if let last = page.sortedBlocks.last, last.kind.isTextual, last.text.isEmpty {
            target = last
        } else {
            target = insertBlock(after: page.sortedBlocks.last, in: page)
            target.columnGroup = nil
            target.columnIndex = 0
        }
        let textKinds: Set<BlockKind> = [.text, .heading1, .heading2, .heading3, .bullet, .numbered, .quote, .code, .toggle, .callout, .todo]
        if textKinds.contains(kind), target.kind.isTextual {
            // Come in Note: lo stesso pulsante accende e spegne l'elenco di attività.
            target.kind = kind == .todo && target.kind == .todo ? .text : kind
            target.isToggleHeading = false
            if kind == .code { target.runs = [] }
            target.updatedAt = Date()
            touch(page)
            save()
            focus(target, cursor: focusedBlock == target.id ? focusCursor : (target.text as NSString).length)
        } else if kind == .inlineEquation {
            insertInlineEquation(in: target, at: (target.text as NSString).length)
        } else {
            convert(target, to: kind)
        }
    }

    /// Link incollato in un blocco segnalibro, incorporamento, mappa o media.
    func setLink(_ string: String, for block: Block) {
        block.setLink(string)
        block.bookmarkData = nil
        block.page?.touch()
        save()
    }

    /// Blocchi scritti in Markdown inseriti sotto un blocco (azione "Inserisci blocchi" dei pulsanti).
    func insertMarkdown(_ markdown: String, below anchorBlock: Block) {
        guard let page = anchorBlock.page else { return }
        // Sotto il pulsante e sotto quanto già inserito prima, come sul Mac.
        let sorted = page.sortedBlocks
        var anchor = anchorBlock
        if let index = sorted.firstIndex(where: { $0.id == anchorBlock.id }) {
            for next in sorted[(index + 1)...] {
                if (next.kind == .text && next.text.isEmpty) || next.kind == .button { break }
                anchor = next
            }
        }
        for line in MarkdownLines.parse(markdown) {
            let next = insertBlock(after: anchor, in: page, kind: line.kind, text: line.text)
            next.indent = anchorBlock.indent + line.indent
            next.isChecked = line.checked
            next.language = line.language
            anchor = next
        }
        page.touch()
        save()
    }

    /// File scelto per un blocco media: letto fuori dal thread principale.
    func attach(_ data: Data, name: String, to blockID: UUID) {
        guard let block = block(with: blockID) else { return }
        block.fileData = data
        block.fileName = name
        block.page?.touch()
        save()
    }
}

struct PadPeek: Identifiable, Equatable {
    var id: UUID
}

extension PadStore: DatabaseHost {
    func allPages() -> [Page] {
        (try? context.fetch(FetchDescriptor<Page>())) ?? []
    }

    func openRow(_ row: Page, mode: String) {
        if mode == "full" { open(row) } else { peek = PadPeek(id: row.id) }
    }
}

/// Formula o menzione dentro il testo in modifica: blocco, posizione e dove si trova sullo schermo.
struct PadAtomicEdit: Equatable {
    var blockID: UUID
    var location: Int
    var rect: CGRect?
}

// MARK: - Formule e menzioni nel testo

extension PadStore {
    /// Lo stile del carattere segnaposto (formula o menzione) in quella posizione.
    func atomicFormat(in block: Block, at location: Int) -> InlineFormat? {
        block.runs.first { $0.location == location && $0.length == 1 && $0.format.isAtomic }?.format
    }

    func setAtomic(in block: Block, at location: Int, _ change: (inout InlineFormat) -> Void) {
        var runs = block.runs
        guard let index = runs.firstIndex(where: { $0.location == location && $0.length == 1 && $0.format.isAtomic }) else { return }
        change(&runs[index].format)
        block.runs = runs
        block.updatedAt = Date()
        block.page.map(touch)
    }

    /// Toglie il carattere segnaposto (per esempio una formula lasciata vuota).
    func removeAtomic(in block: Block, at location: Int) {
        let ns = block.text as NSString
        guard location < ns.length, ns.character(at: location) == 0xFFFC else { return }
        let range = NSRange(location: location, length: 1)
        let runs = block.runs
        block.text = ns.replacingCharacters(in: range, with: "")
        block.runs = runs.removing(range)
        block.page.map(touch)
        save()
    }

    /// Equazione nel testo dal menu "/": segnaposto vuoto e subito il riquadro per scriverla.
    func insertInlineEquation(in block: Block, at location: Int) {
        if !block.kind.isTextual || block.kind == .code { block.kind = .text }
        var format = InlineFormat()
        format.equation = ""
        let runs = block.runs
        block.text = (block.text as NSString).replacingCharacters(in: NSRange(location: location, length: 0), with: "\u{FFFC}")
        block.runs = runs.inserting([InlineRun(location: 0, length: 1, format: format)], at: location, length: 1)
        block.page.map(touch)
        save()
        focus(nil)
        atomicEdit = PadAtomicEdit(blockID: block.id, location: location)
    }

    /// Fine della modifica: una formula rimasta vuota sparisce, come sul Mac.
    func finishAtomicEdit() {
        guard let edit = atomicEdit else { return }
        atomicEdit = nil
        guard let block = block(with: edit.blockID) else { return }
        if atomicFormat(in: block, at: edit.location)?.equation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
            removeAtomic(in: block, at: edit.location)
        }
        save()
    }

    /// Tocco su una formula o una menzione.
    func tapAtomic(in block: Block, at location: Int, rect: CGRect, locked: Bool) {
        guard let format = atomicFormat(in: block, at: location) else { return }
        if let raw = format.mention, case .page(let id) = Mention(raw: raw) {
            if let page = page(with: id), !page.isEffectivelyTrashed { open(page) }
            return
        }
        guard !locked else { return }
        focus(nil)
        atomicEdit = PadAtomicEdit(blockID: block.id, location: location, rect: rect)
    }

    // MARK: Menu "@"

    func updateMention(for block: Block, text: String, caret: Int) {
        let ns = text as NSString
        if var state = mention, state.blockID == block.id {
            let triggerLength = (state.trigger.rawValue as NSString).length
            guard caret >= state.location + triggerLength, state.location + triggerLength <= ns.length,
                  ns.substring(with: NSRange(location: state.location, length: triggerLength)) == state.trigger.rawValue else {
                mention = nil
                return
            }
            let query = ns.substring(with: NSRange(location: state.location + triggerLength, length: caret - state.location - triggerLength))
            if query.contains("\n") || query.count > 40 {
                mention = nil
                return
            }
            if query != state.query {
                state.query = query
                state.selection = 0
            }
            mention = state
            if mentionItems(for: state).isEmpty && query.count > 2 { mention = nil }
            return
        }
        guard caret > 0, caret <= ns.length, block.kind.isTextual, block.kind != .code else { return }
        let last = ns.substring(with: NSRange(location: caret - 1, length: 1))
        let before = caret >= 2 ? ns.substring(with: NSRange(location: caret - 2, length: 1)) : " "
        if last == "@", before == " " || before == "\n" || before == "(" || caret == 1 {
            mention = MentionState(blockID: block.id, location: caret - 1, trigger: .at)
        } else if last == "[", before == "[" {
            mention = MentionState(blockID: block.id, location: caret - 2, trigger: .brackets)
        }
    }

    /// Stesse voci del Mac: pagine, date, promemoria e nuova sottopagina.
    func mentionItems(for state: MentionState) -> [MentionItem] {
        let q = state.query.lowercased().trimmingCharacters(in: .whitespaces)
        let current = block(with: state.blockID)?.page?.id
        var items: [MentionItem] = []
        let pages = allPages()
            .filter { !$0.isEffectivelyTrashed && $0.id != current }
            .filter { q.isEmpty || $0.displayTitle.lowercased().contains(q) }
            .sorted { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }
            .prefix(q.isEmpty ? 4 : 6)
        var dateItems: [MentionItem] = []
        if state.trigger == .at {
            dateItems += MentionDates.parse(q).map { .date($0.0, $0.1) }
            if q.hasPrefix("remind") || q.hasPrefix("promemoria") || q.hasPrefix("ricorda") || q.isEmpty {
                let tomorrow9 = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date().addingTimeInterval(86_400)) ?? Date()
                dateItems.append(.reminder(tomorrow9, "Domani alle 9:00"))
            }
        }
        if !q.isEmpty, !dateItems.isEmpty { items = dateItems }
        items += pages.map { .page($0.id, $0.icon, $0.displayTitle) }
        if q.isEmpty || dateItems.isEmpty { items += dateItems.filter { !items.contains($0) } }
        if state.trigger == .brackets || !q.isEmpty {
            items.append(.newSubpage(state.query.trimmingCharacters(in: .whitespaces)))
        }
        return items
    }

    func moveMentionSelection(by delta: Int) {
        guard var state = mention else { return }
        let count = mentionItems(for: state).count
        guard count > 0 else { return }
        state.selection = (state.selection + delta + count) % count
        mention = state
    }

    func applyMention(_ item: MentionItem) {
        guard let state = mention, let block = block(with: state.blockID), let page = block.page else { mention = nil; return }
        mention = nil
        let ns = block.text as NSString
        let length = min((state.trigger.rawValue as NSString).length + (state.query as NSString).length, ns.length - state.location)
        let removed = NSRange(location: state.location, length: max(0, length))
        var runs = block.runs.removing(removed)
        var text = ns.replacingCharacters(in: removed, with: "")
        let at = state.location
        let value: Mention
        switch item {
        case .page(let id, _, _):
            value = .page(id)
        case .newSubpage(let title):
            let child = createPage(in: page, rootPages: [], addLink: false)
            child.title = title
            value = .page(child.id)
        case .date(let date, _):
            value = .date(date)
        case .reminder(let date, _):
            value = .reminder(date)
            Reminders.schedule(date, pageTitle: page.displayTitle, pageID: page.id)
        case .emoji:
            return
        }
        var format = InlineFormat()
        format.mention = value.raw
        text = (text as NSString).replacingCharacters(in: NSRange(location: at, length: 0), with: "\u{FFFC} ")
        runs = runs.inserting([InlineRun(location: 0, length: 1, format: format)], at: at, length: 2)
        block.text = text
        block.runs = runs
        block.updatedAt = Date()
        touch(page)
        save()
        focus(block, cursor: at + 2)
    }
}

#if DEBUG
extension PadStore {
    func seedStudyDemo() {
        let name = "Analisi 1 (prova)"
        let subject = subjects().first { $0.name == name } ?? subjects().first ?? {
            let s = createSubject()
            s.name = name
            s.examDate = Calendar.current.date(byAdding: .day, value: 12, to: Date())
            s.cfu = 9
            s.colorID = "blue"
            let pages = allPages().filter { ["Solo testo", "Solo equazioni", "Solo tabella"].contains($0.title) && !$0.isEffectivelyTrashed }
            s.pageIDs = pages.map(\.id)
            pages.first?.topicStatus = .studied
            let cards = StudyItem(kind: "flashcards", text: "", pageID: nil, blockID: nil)
            cards.subjectID = s.id
            cards.title = "Limiti e derivate"
            cards.encode([Flashcard(front: "Che cos'è la derivata di $f$ in $x_0$?", back: "Il limite del rapporto incrementale:\n$$f'(x_0) = \\lim_{h \\to 0} \\frac{f(x_0+h)-f(x_0)}{h}$$"),
                          Flashcard(front: "Derivata di $\\sin x$", back: "$\\cos x$")])
            let quiz = StudyItem(kind: "quiz", text: "", pageID: nil, blockID: nil)
            quiz.subjectID = s.id
            quiz.title = "Quiz sui limiti"
            quiz.encode(QuizSet(questions: [QuizQuestion(question: "Quanto vale $\\lim_{x\\to 0} \\frac{\\sin x}{x}$?", options: ["0", "1", "Infinito", "Non esiste"], answer: 1, explanation: "È il limite notevole del seno.")]))
            let exercises = StudyItem(kind: "exercises", text: "", pageID: nil, blockID: nil)
            exercises.subjectID = s.id
            exercises.title = "Esercizi sulle derivate"
            exercises.encode([Exercise(text: "Deriva $f(x) = x^2 \\sin x$.", solution: "Regola del prodotto:\n$$f'(x) = 2x \\sin x + x^2 \\cos x$$")])
            for item in [cards, quiz, exercises] { context.insert(item) }
            save()
            return s
        }()
        route = ProcessInfo.processInfo.arguments.contains("-materia") ? .subject(subject.id) : .study
    }
}
#endif

#if DEBUG
/// Misura lo scatto: l'intervallo più lungo tra due fotogrammi nel secondo dopo un cambio.
@MainActor
final class PadHitchMeter: NSObject {
    static let shared = PadHitchMeter()
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var worst: CFTimeInterval = 0
    private var label = ""
    private var began: CFTimeInterval = 0
    private var gaps: [String] = []

    private var seconds: CFTimeInterval = 1

    func start(label: String, seconds: CFTimeInterval = 1) {
        self.label = label
        self.seconds = seconds
        worst = 0
        began = CACurrentMediaTime()
        last = began
        link?.invalidate()
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        if now - last > 0.025 { gaps.append("\(Int((last - began) * 1000))→\(Int((now - last) * 1000))") }
        worst = max(worst, now - last)
        last = now
        if now - began > seconds {
            print("SCATTO \(label): \(Int(worst * 1000)) ms  [\(gaps.joined(separator: ", "))]")
            gaps = []
            link.invalidate()
            self.link = nil
        }
    }
}
#endif
