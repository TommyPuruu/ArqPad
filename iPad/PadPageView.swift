import SwiftData
import SwiftUI
import UIKit

/// Apre una pagina dal suo id (dalla barra laterale o da un link).
struct PadPageScreen: View {
    @Environment(PadStore.self) private var store
    let id: UUID

    var body: some View {
        if let page = store.page(with: id), !page.isEffectivelyTrashed {
            if page.isBoard {
                PadBoardView(page: page, store: store).id(page.id)
            } else {
                PadPageView(page: page).id(page.id)
            }
        } else {
            ContentUnavailableView("Pagina non trovata", systemImage: "doc.questionmark",
                                   description: Text("Forse è stata spostata nel Cestino."))
        }
    }
}

/// Un blocco da mostrare, con il numero se è in un elenco numerato.
struct PadBlockItem: Identifiable {
    let block: Block
    let number: Int?
    /// Blocchi affiancati in colonne (vuoto per un blocco normale).
    var columns: [PadBlockItem] = []
    var id: UUID { block.id }
}

struct PadPageView: View {
    @Environment(PadStore.self) private var store
    @Bindable var page: Page
    @FocusState private var titleFocused: Bool
    @State private var confirmTrash = false
    @State private var viewportHeight: CGFloat = 0
    @State private var viewportWidth: CGFloat = 0
    /// Zoom a schermo intero (1 = normale) e pizzico in corso, con il punto tra le dita.
    @State private var zoom: CGFloat = 1
    @State private var pinch: CGFloat = 1
    @State private var pinchPoint: CGPoint = .zero
    @State private var pageOrigin: CGPoint = .zero
    /// La barra laterale si è chiusa per la penna: alla fine si riapre.
    @State private var reopenSidebar = false
    private static let zoomRange: ClosedRange<CGFloat> = 1...4
    /// Larghezza del foglio con l'inchiostro: quella dell'iPad (A16) in verticale a schermo intero.
    nonisolated static let sheetWidth: CGFloat = 820
    /// Foglio fisso: testo, inchiostro e griglia restano uniti come su un foglio di carta; se la finestra è più
    /// stretta il foglio si rimpicciolisce tutto insieme, se è più larga resta della sua misura, al centro.
    private var sheetMode: Bool { !page.isDatabase && !page.isFolder && (page.inkData != nil || store.inkMode) }
    /// Rimpicciolimento del foglio per stare nella finestra (1 se ci sta).
    private var fit: CGFloat { sheetMode && viewportWidth > 0 ? min(1, viewportWidth / Self.sheetWidth) : 1 }
    /// Spazio a sinistra del foglio quando è più stretto della finestra (al centro).
    private func centerOffset(_ scale: CGFloat) -> CGFloat {
        sheetMode ? max(0, (viewportWidth - Self.sheetWidth * scale) / 2) : 0
    }
    /// iPad (A16), 11": stretto in Split View e Slide Over, normale a tutto schermo.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Misure per lo sfondo: lette solo dallo sfondo, così cambiarle non ricalcola tutta la pagina.
    @State private var paperMetrics = PadPaperMetrics()
    private var paper: PaperStyle { PaperStyle(raw: page.paperRaw) }
    /// L'ultimo sfondo scelto: il tocco sul pulsante lo riaccende così com'era.
    @AppStorage("padLastPaper") private var lastPaper = "grid"
    @Environment(\.colorScheme) private var colorScheme

    /// Fine del pizzico: si fissa lo zoom e si sposta la vista perché il punto tra le dita resti dov'era.
    private func finishZoom(scale: CGFloat, at point: CGPoint, in scroll: UIScrollView) {
        let old = zoom
        let new = min(max(old * scale, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        let onScreen = CGPoint(x: point.x - scroll.contentOffset.x, y: point.y - scroll.contentOffset.y)
        let oldScale = old * fit
        // Punto tra le dita nel foglio (senza zoom e senza lo spazio al centro).
        let local = CGPoint(x: (point.x - centerOffset(oldScale)) / oldScale, y: point.y / oldScale)
        let oldHeight = scroll.contentSize.height
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            zoom = abs(new - 1) < 0.04 ? 1 : new
            pinch = 1
        }
        let newScale = zoom * fit
        let width = sheetMode ? max(viewportWidth, Self.sheetWidth * newScale) : viewportWidth * newScale
        let height = oldHeight * newScale / oldScale
        // Il punto tra le dita resta dov'era. SwiftUI ridispone la pagina solo al prossimo passaggio: intanto si dà
        // alla vista la misura nuova, altrimenti lo spostamento verrebbe tagliato alla misura vecchia (si finiva a sinistra).
        func place(size: CGSize) {
            let bounds = scroll.bounds.size, inset = scroll.adjustedContentInset
            let x = min(max(centerOffset(newScale) + local.x * newScale - onScreen.x, -inset.left), max(size.width - bounds.width + inset.right, -inset.left))
            let y = min(max(local.y * newScale - onScreen.y, -inset.top), max(size.height - bounds.height + inset.bottom, -inset.top))
            scroll.setContentOffset(CGPoint(x: x, y: y), animated: false)
        }
        scroll.contentSize = CGSize(width: width, height: height)
        place(size: scroll.contentSize)
        DispatchQueue.main.async { place(size: scroll.contentSize) }
        #if DEBUG
        // Di quanto si è spostato, sullo schermo, il punto tra le dita (0 = fermo).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let now = CGPoint(x: centerOffset(newScale) + local.x * newScale - scroll.contentOffset.x, y: local.y * newScale - scroll.contentOffset.y)
            PadInkLog.write("PIZZICO scala=\(oldScale)->\(newScale) dita=\(onScreen) scarto=(\(now.x - onScreen.x), \(now.y - onScreen.y)) contenuto=\(scroll.contentSize) offset=\(scroll.contentOffset)")
        }
        #endif
    }

    private func setPaper(_ style: PaperStyle) {
        if !style.isNone { lastPaper = style.raw }
        page.paperRaw = style.raw
        store.touch(page)
        store.saveSoon()
    }

    /// Blocchi che contengono il testo cercato, in ordine (nil = ricerca chiusa o vuota).
    private var findMatches: [UUID]? {
        guard let query = store.findQuery?.trimmingCharacters(in: .whitespaces), !query.isEmpty else { return nil }
        return page.sortedBlocks.filter { $0.text.localizedCaseInsensitiveContains(query) }.map(\.id)
    }

    private var findCurrent: UUID? {
        guard let matches = findMatches, !matches.isEmpty else { return nil }
        return matches[min(store.findIndex, matches.count - 1)]
    }

    var body: some View {
        ScrollViewReader { proxy in
        // Sempre le due direzioni (in orizzontale si scorre solo con lo zoom): cambiandole al volo, tornando dallo
        // schermo intero SwiftUI contava due volte la barra laterale e la pagina restava spostata a destra.
        ScrollView([.vertical, .horizontal]) {
          VStack(alignment: .leading, spacing: 0) {
            LazyVStack(alignment: .leading, spacing: 2) {
                header
                if page.isDatabase {
                    PadDatabaseView(database: page, store: store)
                        .padding(.bottom, 16)
                } else if page.isFolder {
                    PadFolderGrid(page: page)
                }
                // Calcolati una volta per passata, non per ogni blocco (erano n ordinamenti per n blocchi).
                let list = items
                let firstID = list.first?.id
                let matches = findMatches.map(Set.init)
                let current = findCurrent
                ForEach(list) { item in
                    Group {
                        if item.columns.isEmpty {
                            PadBlockRow(block: item.block, number: item.number, locked: page.isLocked)
                        } else {
                            PadColumns(items: item.columns, locked: page.isLocked)
                        }
                    }
                    .background { ListenHighlight(block: item.id, color: PadAccent.color) }
                    // Trova nella pagina: i blocchi trovati in giallo chiaro, quello attuale più acceso.
                    .background {
                        let ids = [item.id] + item.columns.map(\.id)
                        if let matches, ids.contains(where: matches.contains) {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(PadAccent.color.opacity(current.map(ids.contains) == true ? 0.35 : 0.12))
                                .padding(.horizontal, -6)
                        }
                    }
                    // La griglia parte dal primo blocco; il testo resta dov'è, con o senza griglia.
                    .modifier(PaperSnap(step: paper.spacing, isFirst: item.id == firstID) { [paperMetrics] in paperMetrics.phase = $0 })
                    .zIndex(item.columns.isEmpty
                            ? (store.slash?.blockID == item.id || store.mention?.blockID == item.id ? 1 : 0)
                            : (item.columns.contains { store.slash?.blockID == $0.id || store.mention?.blockID == $0.id } ? 1 : 0))
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { store.textHeight = $0 }
            // I menu "/" e "@" dell'ultima riga scendono sopra lo spazio per scrivere: il tocco è loro, non della pagina.
            .zIndex(1)
            if !page.isLocked && !page.isDatabase && !page.isFolder {
                writingArea
            }
          }
          .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [paperMetrics] in paperMetrics.contentHeight = $0 }
          .frame(minHeight: max(0, viewportHeight / fit - 40), alignment: .top)
          .tint(PadAccent.color)
            .padding(.horizontal, sideMargin)
            .padding(.vertical, 20)
            // Dove comincia la pagina nel foglio: l'inchiostro si salva rispetto al testo.
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .named(PaperSnap.space)).origin } action: { pageOrigin = $0 }
            .frame(maxWidth: sheetMode || page.fullWidth || page.isDatabase || store.sidebarHidden ? .infinity : 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: sheetMode || store.sidebarHidden ? .leading : .center)
            // Con i quadretti la pagina è fatta di fogli interi, come un quaderno.
            .modifier(PadPaperFrame(style: paper, metrics: paperMetrics))
            .coordinateSpace(.named(PaperSnap.space))
            // Zoom a schermo intero: la pagina resta impaginata com'è e si ingrandisce, anche l'inchiostro.
            .scaleEffect(zoom * fit, anchor: .topLeading)
            // Pizzico in corso: si ingrandisce attorno al punto tra le dita (solo il contenuto; l'inchiostro lo segue con PencilKit).
            .scaleEffect(pinch, anchor: .topLeading)
            .offset(x: pinchPoint.x * (1 - pinch), y: pinchPoint.y * (1 - pinch))
            .modifier(PadZoomLayout(zoom: zoom * fit, width: sheetMode ? Self.sheetWidth : viewportWidth))
            // Riascoltando una registrazione, i tratti scritti in quel momento si accendono (sotto la tela, che lascia passare il dito).
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    InkHitLayer(page: page, color: PadAccent.color)
                    InkListenLayer(page: page, color: PadAccent.color)
                    if !page.isLocked, !page.isDatabase, !page.isFolder { InkEqualsLayer(data: page.inkData) { store.offer(in: page) } }
                }
                    .offset(x: pageOrigin.x + sideMargin, y: pageOrigin.y + 20)
                    .scaleEffect(zoom * fit, anchor: .topLeading)
                    .opacity(pinch == 1 ? 1 : 0)
            }
            // Inchiostro della penna sopra tutto, anche sopra il testo, nei margini e nei fogli vuoti. Nessun effetto di
            // SwiftUI sopra la tela (né zoom né pizzico): con la Apple Pencil il tratto in corso compariva spostato.
            .overlay(alignment: .topLeading) {
                if !page.isDatabase && !page.isFolder {
                    PadPageInk(page: page, active: store.inkMode && !page.isLocked, store: store,
                               origin: CGPoint(x: pageOrigin.x + sideMargin, y: pageOrigin.y + 20), scale: zoom * fit, pinch: pinch,
                               pinchPoint: pinchPoint)
                }
            }
            // Foglio più stretto della finestra: al centro.
            .padding(.leading, centerOffset(zoom * fit))
            .frame(minWidth: viewportWidth, alignment: .leading)
            .background { PadScrollProbe() }
            .background {
                PadPinchProbe(enabled: store.sidebarHidden, onChange: { scale, point in
                    pinchPoint = CGPoint(x: point.x - centerOffset(zoom * fit), y: point.y)
                    pinch = min(max(scale, Self.zoomRange.lowerBound / zoom), Self.zoomRange.upperBound / zoom)
                }, onEnd: { scale, point, scroll in
                    finishZoom(scale: scale, at: point, in: scroll)
                })
            }
        }
        .overlay(alignment: .top) {
            // Una formula selezionata con il lazo diventa un grafico.
            if store.inkMode, !store.selectedInk.isEmpty {
                Button { store.makeGraph(from: store.selectedInk, in: page) } label: {
                    Label("Crea grafico", systemImage: BlockKind.graph.symbol).fontWeight(.semibold).foregroundStyle(Look.onAccent)
                }
                    .buttonStyle(.glassProminent).tint(Look.accent).controlSize(.large)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: store.selectedInk.isEmpty)
        .overlay(alignment: .bottom) {
            // Sopra la barra di scrittura, uno accanto all'altro se servono tutti e due.
            HStack(spacing: 10) {
                if !store.inkMode {
                    ListenPill(page: page, blockID: store.focusedBlock) { AudioNotes.shared.caret }
                }
                if store.sidebarHidden && zoom > 1.01 && pinch == 1 {
                    Button {
                        withAnimation(.snappy) { zoom = 1 }
                    } label: {
                        Label("\(Int((zoom * 100).rounded()))%", systemImage: "arrow.down.right.and.arrow.up.left")
                            .font(.subheadline.weight(.semibold)).monospacedDigit()
                    }
                    .buttonStyle(.glass)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .accessibilityHint("Torna alla dimensione normale")
                }
            }
            // Lo spazio della barra è già nel margine sicuro qui sotto.
            .padding(.bottom, canWrite ? 2 : 16)
        }
        .onChange(of: store.sidebarHidden) { _, hidden in
            guard !hidden else { return }
            reopenSidebar = false
            zoom = 1
            pinch = 1
            if let scroll = PadPDFExport.scrollView { PadScrollReset.backToNormal(scroll) }
        }
        .safeAreaInset(edge: .top) {
            if store.findQuery != nil { PadFindBar(matches: findMatches ?? []) }
        }
        .onDisappear { store.findQuery = nil }
        .onChange(of: InkText.shared.target?.page, initial: true) { _, target in
            guard target == page.id else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                withAnimation(.snappy) { proxy.scrollTo(InkHitLayer.anchor, anchor: .center) }
            }
        }
        .onChange(of: store.scrollTarget, initial: true) { _, target in
            guard let target, let block = store.block(with: target), block.page?.id == page.id else { return }
            // Il blocco dentro una colonna si raggiunge scorrendo al gruppo che lo contiene.
            let anchor = items.first { $0.id == target || $0.columns.contains { $0.id == target } }?.id ?? target
            store.scrollTarget = nil
            // Appena aperta la pagina l'elenco non è ancora disposto: si aspetta un attimo.
            Task {
                try? await Task.sleep(for: .milliseconds(200))
                withAnimation(.snappy) { proxy.scrollTo(anchor, anchor: .top) }
            }
        }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        // Il testo e l'inchiostro non finiscono mai sotto la barra, e passando alla penna la pagina non si muove.
        .safeAreaPadding(.bottom, canWrite ? WriteBarSize.reserved : 0)
        .onGeometryChange(for: CGSize.self) { $0.size } action: {
            viewportHeight = $0.height; viewportWidth = $0.width
            #if DEBUG
            PadInkLog.write("FINESTRA \($0) barra=\(!store.sidebarHidden)")
            #endif
        }
        .overlay(alignment: .bottom) {
            if showWriteBar {
                // Il menu dei blocchi e quello delle menzioni si aprono sotto il cursore: la barra non deve coprirli.
                let covered = store.slash != nil || store.mention != nil
                PadWriteBar(page: page, startPen: startPen)
                    .opacity(covered ? 0 : 1).allowsHitTesting(!covered).accessibilityHidden(covered)
                    .animation(.smooth(duration: 0.15), value: covered)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            } else if canWrite {
                PadPenBar { withAnimation(.snappy) { store.inkMode = false } }
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
            }
        }
        .scrollDismissesKeyboard(.interactively)
        // Mentre si scrive a mano niente barra di scorrimento: sul bordo destro si può afferrare e
        // catturava la penna (una striscia dove non si riusciva a scrivere).
        .scrollIndicators(store.inkMode ? .hidden : .automatic)
        // A schermo intero la barra non mostra il titolo, come Note.
        .navigationTitle(page.displayTitle)
        // Il titolo è già grande in cima alla pagina.
        .toolbar(removing: .title)
        .toolbarRole(.editor)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .onChange(of: titleFocused) { _, focused in if focused { store.focus(nil) } }
        .onDisappear { store.inkMode = false; penEnded(); store.selectedInk = [] }
        .onChange(of: store.inkMode) { _, on in if !on { penEnded() } }
        #if DEBUG
        .task {
            // Prova: "-esporta-pdf" esporta la pagina aperta poco dopo averla aperta.
            guard ProcessInfo.processInfo.arguments.contains("-esporta-pdf") else { return }
            try? await Task.sleep(for: .seconds(2))
            PadPDFExport.share(page, store: store)
        }
        #endif
        .onAppear {
            #if DEBUG
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-zoom"), i + 1 < args.count, let value = Double(args[i + 1]) { zoom = value }
            #endif
            if page.title.isEmpty, (page.blocks ?? []).allSatisfy({ $0.text.isEmpty }) { titleFocused = true }
        }
        .padMediaPickers()
        .confirmationDialog("Spostare \"\(page.displayTitle)\" nel Cestino?", isPresented: $confirmTrash, titleVisibility: .visible) {
            Button("Sposta nel Cestino", role: .destructive) { store.trash(page) }
        } message: {
            Text("Potrai ripristinarla da Eliminati di recente.")
        }
    }

    // MARK: Intestazione

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !page.cover.isEmpty {
                PadCoverView(page: page, canEdit: !page.isLocked).padding(.bottom, 6)
            }
            if !page.pathAncestors.isEmpty {
                Text(page.pathAncestors.map(\.displayTitle).joined(separator: " / "))
                    .font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
            if !page.icon.isEmpty {
                // Tocco sull'icona: la si cambia, come sul Mac.
                Button { if !page.isLocked { store.iconPickerFor = page.id } } label: {
                    PadIcon(icon: page.icon).font(.system(size: 44))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cambia icona")
            }
            TextField(page.isFolder ? "Nuova cartella" : "Nuova pagina", text: Binding(
                get: { page.title },
                set: { page.title = $0; store.touch(page) }
            ), axis: .vertical)
            .font(.system(size: 36, weight: .bold, design: page.fontStyle.design))
            .focused($titleFocused)
            .disabled(page.isLocked)
            .onSubmit { focusFirstBlock() }
            if let database = page.parent, database.isDatabase {
                PadRowProperties(row: page, database: database, store: store)
            }
            if !page.summary.isEmpty {
                Text(page.summary).foregroundStyle(.secondary)
            }
            if page.isLocked {
                Label("Pagina bloccata", systemImage: "lock.fill")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.bottom, 16)
    }

    // MARK: Blocchi visibili

    /// Blocchi in ordine, senza il contenuto degli elenchi espandibili chiusi, con i numeri degli elenchi.
    private var items: [PadBlockItem] {
        var result: [PadBlockItem] = []
        var hiddenBelowIndent: Int?
        var counters: [Int: Int] = [:]
        for block in page.sortedBlocks {
            if let limit = hiddenBelowIndent {
                if block.indent > limit { continue }
                hiddenBelowIndent = nil
            }
            var number: Int?
            if block.kind == .numbered {
                let value = (counters[block.indent] ?? 0) + 1
                counters[block.indent] = value
                number = value
            } else {
                counters[block.indent] = nil
            }
            counters = counters.filter { $0.key <= block.indent }
            let item = PadBlockItem(block: block, number: number)
            if let group = block.columnGroup {
                if let last = result.last, last.block.columnGroup == group, !last.columns.isEmpty {
                    result[result.count - 1].columns.append(item)
                } else {
                    result.append(PadBlockItem(block: block, number: nil, columns: [item]))
                }
            } else {
                result.append(item)
            }
            let isToggle = block.kind == .toggle || (block.isToggleHeading && [.heading1, .heading2, .heading3].contains(block.kind))
            if isToggle, block.isCollapsed { hiddenBelowIndent = block.indent }
        }
        return result
    }

    private func focusFirstBlock() {
        titleFocused = false
        if let first = page.sortedBlocks.first(where: { $0.kind.isTextual }) {
            store.focus(first, cursor: 0)
        } else {
            store.continueWriting(in: page)
        }
    }

    // MARK: Scrivere

    /// Spazio sotto l'ultimo blocco: toccandolo si continua a scrivere, come sul Mac.
    private var writingArea: some View {
        Color.clear
            .frame(maxWidth: .infinity, minHeight: 160, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { store.continueWriting(in: page) }
    }

    // MARK: Barra in alto (come Note a schermo intero)

    private var sideMargin: CGFloat { sheetMode ? 64 : horizontalSizeClass == .compact ? 20 : store.sidebarHidden ? 64 : 36 }

    private var canWrite: Bool { !page.isLocked && !page.isDatabase && !page.isFolder }
    /// Con la penna in mano c'è la barra della penna al suo posto.
    private var showWriteBar: Bool { canWrite && !store.inkMode }

    /// Penna dal pulsante: la barra laterale si chiude per lasciare spazio e torna alla fine.
    /// Se invece si comincia toccando la pagina con la penna, la pagina non si muove sotto la mano.
    private func startPen() {
        titleFocused = false
        store.focus(nil)
        guard !store.sidebarHidden else {
            withAnimation(.snappy) { store.inkMode = true }
            return
        }
        // Prima si chiude la barra laterale, poi si apre la barra della penna: insieme, la pagina si muoveva due volte.
        reopenSidebar = true
        withAnimation(.snappy) { store.sidebarHidden = true } completion: {
            // Nel frattempo la barra può essere stata riaperta, o la pagina chiusa.
            guard reopenSidebar else { return }
            withAnimation(.snappy) { store.inkMode = true }
        }
    }

    private func penEnded() {
        guard reopenSidebar else { return }
        reopenSidebar = false
        withAnimation(.snappy) { store.sidebarHidden = false }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // Sinistra: schermo intero e nuova pagina
        ToolbarItem(placement: .topBarLeading) {
            Button {
                withAnimation(.snappy) { store.sidebarHidden.toggle() }
            } label: {
                Label(store.sidebarHidden ? "Esci da schermo intero" : "Schermo intero",
                      systemImage: store.sidebarHidden ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
            }
        }
        if store.sidebarHidden {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    // Pagina nuova accanto a questa (in un database diventerebbe una riga: lì si crea nello spazio).
                    let parent = page.parent?.isDatabase == true ? nil : page.parent
                    let new = store.createPage(in: parent, rootPages: parent == nil ? store.allPages().filter { $0.parent == nil } : [])
                    store.open(new)
                } label: {
                    Label("Nuova pagina", systemImage: "square.and.pencil")
                }
                .contextMenu { PadNewBoardButton(parent: page.parent?.isDatabase == true ? nil : page.parent) }
            }
            }
        // Destra: griglia, condividi, altro e, mentre si scrive a mano, Fine
        if canWrite {
            ToolbarItem(placement: .primaryAction) {
                // Sfondo: un tocco accende e spegne; tenendo premuto si sceglie tipo e dimensione.
                Menu {
                    Picker("Tipo", selection: Binding(get: { paper.kind }, set: { kind in
                        setPaper(PaperStyle(kind: kind, spacing: kind.map { _ in paper.isNone ? PaperStyle(raw: lastPaper).spacing : paper.spacing } ?? 0))
                    })) {
                        Label("Pagina bianca", systemImage: "rectangle").tag(PaperStyle.Kind?.none)
                        ForEach(PaperStyle.Kind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(Optional(kind))
                        }
                    }
                    .pickerStyle(.inline)
                    if let kind = paper.kind {
                        Picker("Dimensione", selection: Binding(get: { paper.spacing }, set: { setPaper(PaperStyle(kind: kind, spacing: $0)) })) {
                            ForEach(PaperStyle.sizes, id: \.self) { size in
                                Text(PaperStyle.sizeTitle(size)).tag(size)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                } label: {
                    let shown = paper.isNone ? PaperStyle(raw: lastPaper) : paper
                    // Acceso: il simbolo del tipo scelto su un quadratino oro; spento: solo il simbolo.
                    Label {
                        Text(paper.isNone ? "Mostra lo sfondo" : "Nascondi lo sfondo")
                    } icon: {
                        if paper.isNone {
                            Image(systemName: (shown.kind ?? .grid).symbol)
                        } else {
                            Image(uiImage: PadToggleIcon.on((shown.kind ?? .grid).symbol, dark: colorScheme == .dark))
                        }
                    }
                } primaryAction: {
                    setPaper(paper.isNone ? PaperStyle(raw: lastPaper) : .none)
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                // Il testo da condividere si prepara solo al tocco, non a ogni lettera scritta.
                Button { PadExport.share(page) } label: { Label("Condividi il testo", systemImage: "doc.plaintext") }
                Button { PadPDFExport.share(page, store: store) } label: { Label("Esporta in PDF", systemImage: "doc.richtext") }
            } label: {
                Label("Condividi", systemImage: "square.and.arrow.up")
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                    Button {
                        page.isFavorite.toggle()
                        store.save()
                    } label: {
                        Label(page.isFavorite ? "Togli dai Preferiti" : "Aggiungi ai Preferiti", systemImage: page.isFavorite ? "star.slash" : "star")
                    }
                    Button {
                        let child = store.createPage(in: page, rootPages: [])
                        store.open(child)
                    } label: {
                        Label("Nuova sottopagina", systemImage: "doc.badge.plus")
                    }
                    .disabled(page.isLocked || page.isDatabase)
                    Button {
                        page.isLocked.toggle()
                        if page.isLocked { titleFocused = false; store.focus(nil) }
                        store.save()
                    } label: {
                        Label(page.isLocked ? "Sblocca la pagina" : "Blocca la pagina", systemImage: page.isLocked ? "lock.open" : "lock")
                    }
                    Button {
                        store.findIndex = 0
                        store.findQuery = store.findQuery == nil ? "" : nil
                    } label: { Label("Trova nella pagina", systemImage: "magnifyingglass") }
                        .keyboardShortcut("f", modifiers: .command)
                    Section {
                        PadPageActions(page: page)
                    }
                    Section {
                        PadPageTextOptions(page: page)
                        Toggle(isOn: Binding(get: { page.fullWidth }, set: { page.fullWidth = $0; store.save() })) {
                            Label("Larghezza piena", systemImage: "arrow.left.and.right")
                        }
                    }
                    Button { store.showPenSettings = true } label: {
                        Label("Personalizza strumenti penna…", systemImage: "paintpalette")
                    }
                    Button { store.showBarSettings = true } label: {
                        Label("Personalizza barra strumenti…", systemImage: "slider.horizontal.below.rectangle")
                    }
                    Divider()
                    Button(role: .destructive) { confirmTrash = true } label: {
                        Label("Sposta nel Cestino", systemImage: "trash")
                    }
            } label: {
                Label("Altro", systemImage: "ellipsis")
            }
        }
        if store.sidebarHidden {
            // Cerca in una pillola a sé, staccata dagli altri pulsanti.
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                PadToolbarSearch()
            }
        }
    }

    static let attachKinds: [BlockKind] = [.image, .video, .audio, .recording, .pdf, .file, .bookmark, .embed, .map, .equation, .graph]
}

/// Cerca nelle pagine dalla barra, come il campo Cerca di Note a schermo intero.
struct PadToolbarSearch: View {
    @Environment(PadStore.self) private var store
    @State private var query = ""
    @FocusState private var focused: Bool
    @State private var results: [Page] = []

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Cerca", text: $query)
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { if let first = store.find(query, limit: 12).first { open(first) } }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancella")
            }
        }
        .padding(.horizontal, 12)
        .frame(width: 240, height: 36)
        .onChange(of: focused) { _, on in if on { InkText.shared.refresh(store.context.container) } }
        .task(id: "\(query)|\(InkText.shared.remaining)") {
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { results = store.find(query, limit: 12) }
        }
        .popover(isPresented: Binding(get: { focused && !results.isEmpty }, set: { if !$0 { focused = false } })) {
            List(results, id: \.id) { page in
                Button { open(page) } label: { PadPageLabel(page: page, showPath: true, query: query) }
                    .foregroundStyle(.primary)
            }
            .listStyle(.plain)
            .frame(width: 340, height: min(CGFloat(results.count) * 56 + 16, 460))
        }
    }

    private func open(_ page: Page) {
        store.reveal(query, in: page)
        query = ""
        focused = false
        store.open(page)
    }
}

/// Testo della pagina in Markdown, per condividerla.
enum PadExport {
    static func share(_ page: Page) {
        let controller = UIActivityViewController(activityItems: [markdown(page)], applicationActivities: nil)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        guard let root = scene?.keyWindow?.rootViewController else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        // Su iPad il foglio di condivisione parte dall'angolo in alto a destra, dove sta il pulsante.
        controller.popoverPresentationController?.sourceView = top.view
        controller.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.maxX - 330, y: 60, width: 1, height: 1)
        top.present(controller, animated: true)
    }

    static func markdown(_ page: Page) -> String {
        var lines = ["# " + page.displayTitle, ""]
        var number = 0
        for block in page.sortedBlocks {
            let indent = String(repeating: "  ", count: block.indent)
            let text = block.text.replacingOccurrences(of: "\u{FFFC}", with: "")
            if block.kind != .numbered { number = 0 }
            switch block.kind {
            case .heading1: lines.append("## " + text)
            case .heading2: lines.append("### " + text)
            case .heading3: lines.append("#### " + text)
            case .bullet, .toggle: lines.append(indent + "- " + text)
            case .numbered: number += 1; lines.append(indent + "\(number). " + text)
            case .todo: lines.append(indent + (block.isChecked ? "- [x] " : "- [ ] ") + text)
            case .quote, .callout: lines.append("> " + text)
            case .code: lines.append("```" + block.language + "\n" + block.text + "\n```")
            case .equation: lines.append("$$\n" + Typst.tex(block.text) + "\n$$")
            case .graph: lines.append("```grafico\n" + block.text + "\n```")
            case .divider: lines.append("---")
            case .table:
                let rows = block.table.rows
                for (i, row) in rows.enumerated() {
                    lines.append("| " + row.joined(separator: " | ") + " |")
                    if i == 0 { lines.append("|" + String(repeating: " --- |", count: row.count)) }
                }
            case .bookmark, .embed: if let url = block.urlString { lines.append(url) }
            default: if !text.isEmpty { lines.append(indent + text) }
            }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Database e cartelle

/// Contenuto di una cartella: le pagine come riquadri, come nel Finder.
struct PadFolderGrid: View {
    @Environment(PadStore.self) private var store
    let page: Page

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 16)], spacing: 16) {
            ForEach(page.visibleChildren) { child in
                Button { store.open(child) } label: {
                    VStack(spacing: 8) {
                        PadIcon(icon: child.icon, fallback: child.isFolder ? "folder.fill" : "doc.text")
                            .font(.system(size: 40))
                            .frame(height: 56)
                        Text(child.displayTitle).font(.callout).lineLimit(2).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.bottom, 16)
    }
}

/// Proprietà della riga sotto il titolo, come sul Mac.
struct PadRowProperties: View {
    let row: Page
    @State private var controller: DatabaseController

    init(row: Page, database: Page, store: PadStore) {
        self.row = row
        _controller = State(initialValue: DatabaseController(database: database, workspace: store))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(controller.schema.properties.filter { $0.type != .title }) { property in
                HStack(alignment: .top, spacing: 0) {
                    Label(property.name, systemImage: property.type.symbol)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(width: 180, alignment: .leading)
                        .frame(minHeight: 44)
                    PadEditableCell(row: row, property: property, controller: controller, wrap: true, placeholder: "Vuoto")
                }
            }
            Divider().padding(.vertical, 8)
        }
    }
}

/// Blocchi affiancati in colonne; con poco spazio (Split View) si impilano, come Notion sul telefono.
struct PadColumns: View {
    @Environment(PadStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let items: [PadBlockItem]
    let locked: Bool

    var body: some View {
        let columns = Dictionary(grouping: items, by: \.block.columnIndex).sorted { $0.key < $1.key }
        let layout = horizontalSizeClass == .compact
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 28))
        layout {
            ForEach(columns, id: \.key) { _, members in
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(members) { item in
                        PadBlockRow(block: item.block, number: item.number, locked: locked)
                            .id(item.id)
                            .zIndex(store.slash?.blockID == item.id || store.mention?.blockID == item.id ? 1 : 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .zIndex(members.contains { store.slash?.blockID == $0.id || store.mention?.blockID == $0.id } ? 1 : 0)
            }
        }
    }
}

/// Sui quadretti: il blocco si allunga fino al quadretto intero successivo; il primo blocco dice
/// alla griglia dove cominciare, così le linee cadono sotto il testo.
struct PaperSnap: ViewModifier {
    nonisolated static let space = "paper"
    let step: CGFloat
    let isFirst: Bool
    let onPhase: (CGFloat) -> Void
    func body(content: Content) -> some View {
        // Sempre la stessa struttura, con o senza griglia: se cambiasse, SwiftUI ricreerebbe ogni blocco
        // (con i suoi editor di testo) a ogni accensione dello sfondo, e la pagina si fermerebbe un attimo.
        content
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).minY } action: { y in
                if isFirst { onPhase(y) }
            }
    }
}

/// Barra "Trova nella pagina": campo, risultato attuale, frecce e chiudi, come in Note.
struct PadFindBar: View {
    let matches: [UUID]
    @Environment(PadStore.self) private var store
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Trova nella pagina", text: Binding(get: { store.findQuery ?? "" }, set: { store.findQuery = $0; store.findIndex = 0; reveal() }))
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { step(1) }
                if !(store.findQuery ?? "").isEmpty {
                    Text(matches.isEmpty ? "Nessun risultato" : "\(min(store.findIndex, matches.count - 1) + 1) di \(matches.count)")
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            .padding(.horizontal, 12).frame(height: 40)
            .glassEffect(.regular, in: .capsule)
            ControlGroup {
                Button { step(-1) } label: { Label("Precedente", systemImage: "chevron.up") }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                Button { step(1) } label: { Label("Successivo", systemImage: "chevron.down") }
                    .keyboardShortcut("g", modifiers: .command)
            }
            .disabled(matches.isEmpty)
            .fixedSize()
            Button { store.findQuery = nil } label: { Label("Chiudi", systemImage: "xmark") }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .keyboardShortcut(.escape, modifiers: [])
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .onAppear { focused = true }
    }

    private func step(_ delta: Int) {
        guard !matches.isEmpty else { return }
        store.findIndex = (min(store.findIndex, matches.count - 1) + delta + matches.count) % matches.count
        reveal()
    }

    private func reveal() {
        guard !matches.isEmpty else { return }
        store.scrollTarget = matches[min(store.findIndex, matches.count - 1)]
    }
}

private struct PadZoomLayout: ViewModifier {
    let zoom: CGFloat
    let width: CGFloat

    func body(content: Content) -> some View {
        PadZoomFrame(zoom: zoom, width: width) { content }
    }
}

/// Altezza del contenuto e punto d'inizio della griglia, misurati dalla pagina.
@Observable
final class PadPaperMetrics {
    var contentHeight: CGFloat = 0
    var phase: CGFloat = 0
}

/// Con lo sfondo la pagina è fatta di fogli interi, come un quaderno; sotto c'è lo sfondo stesso.
private struct PadPaperFrame: ViewModifier {
    let style: PaperStyle
    let metrics: PadPaperMetrics

    func body(content: Content) -> some View {
        content
            .frame(minHeight: style.isNone ? nil : CGFloat(PaperStyle.sheets(for: metrics.contentHeight + 40)) * PaperStyle.sheetHeight,
                   alignment: .top)
            .background { PadPaperBackground(style: style, phase: metrics.phase) }
    }
}
