import MapKit
import SwiftUI
import UIKit
import WebKit

// MARK: - Inserire un media: carica o incorpora un link (come il riquadro del Mac)

struct PadMediaPlaceholder: View {
    @Environment(PadStore.self) private var store
    @Bindable var block: Block
    let locked: Bool

    private var isMap: Bool { block.kind == .embed && block.language == "map" }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isMap ? "map" : block.kind.symbol).font(.title3).foregroundStyle(.secondary).frame(width: 30)
            Text(isMap ? "Cerca un luogo" : MediaKindInfo.emptyLabel(block.kind)).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 56)
        .background(.background.secondary, in: .rect(cornerRadius: 12))
        .contentShape(Rectangle())
        .onTapGesture { if !locked { store.mediaInput = block.id } }
        .padding(.vertical, 4)
        .popover(isPresented: Binding(
            get: { store.mediaInput == block.id },
            set: { if !$0, store.mediaInput == block.id { store.mediaInput = nil } }
        )) {
            if isMap {
                PadMapSearch { link in store.setLink(link, for: block); store.mediaInput = nil }
            } else {
                PadMediaInputPanel(block: block)
            }
        }
    }
}

struct PadMediaInputPanel: View {
    @Environment(PadStore.self) private var store
    let block: Block
    @State private var tab = 0
    @State private var link = ""
    @FocusState private var linkFocused: Bool

    var body: some View {
        let kind = block.kind
        let upload = MediaKindInfo.allowsUpload(kind)
        VStack(alignment: .leading, spacing: 14) {
            if upload {
                Picker("Origine", selection: $tab) {
                    Text("Carica").tag(0)
                    Text("Incorpora link").tag(1)
                }
                .pickerStyle(.segmented)
            }
            if upload && tab == 0 {
                Button {
                    store.mediaInput = nil
                    store.mediaRequest = PadMediaRequest(blockID: block.id, kind: kind)
                } label: {
                    Label(kind == .image ? "Scegli dalle foto" : "Scegli un file", systemImage: kind == .image ? "photo.on.rectangle" : "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                if kind == .image {
                    Button {
                        store.mediaInput = nil
                        store.mediaRequest = PadMediaRequest(blockID: block.id, kind: .file)
                    } label: {
                        Label("Scegli da File", systemImage: "folder").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                }
                Text("Il file viene salvato dentro ArqPad.").font(.footnote).foregroundStyle(.secondary)
            } else {
                TextField("Incolla il link…", text: $link)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($linkFocused)
                    .onSubmit(submit)
                    .padding(12)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))
                Button(action: submit) {
                    Text(MediaKindInfo.linkButton(kind)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
                Text(kind == .embed ? "Funziona con YouTube, Google Maps, Figma, Spotify e molti altri." : "Funziona con qualsiasi link.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(18)
        .frame(width: 420)
        .onAppear {
            if !upload { tab = 1; linkFocused = true }
        }
        .onChange(of: tab) { _, value in if value == 1 { linkFocused = true } }
    }

    private func submit() {
        guard !link.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        store.setLink(link, for: block)
        store.mediaInput = nil
    }
}

// MARK: - Pagina web incorporata, segnalibro, mappa

struct PadWebEmbed: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.load(URLRequest(url: url))
        context.coordinator.loaded = url
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        if context.coordinator.loaded != url {
            context.coordinator.loaded = url
            view.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var loaded: URL?
    }
}

/// Pagina web o mappa incorporata; la pagina si carica solo quando il blocco compare.
struct PadEmbedBlock: View {
    let block: Block

    var body: some View {
        Group {
            if let url = block.url, let place = MapPlace(url: url) {
                MapEmbedView(place: place)
                    .frame(height: 380)
            } else if let url = block.url {
                PadWebEmbed(url: MediaKindInfo.embedURL(for: url))
                    .frame(height: 440)
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(.separator)))
            }
        }
        .clipShape(.rect(cornerRadius: 10))
        .padding(.vertical, 4)
    }
}

struct PadBookmarkCard: View {
    let block: Block
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            if let url = block.url { openURL(url) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(block.bookmark?.title ?? block.urlString ?? "")
                    .foregroundStyle(.primary).lineLimit(1)
                if let summary = block.bookmark?.summary, !summary.isEmpty {
                    Text(summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                HStack(spacing: 6) {
                    if let data = block.fileData, let icon = UIImage(data: data) {
                        Image(uiImage: icon).resizable().frame(width: 16, height: 16)
                    }
                    Text(block.urlString ?? "").font(.footnote).foregroundStyle(.primary).lineLimit(1)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
        .task(id: block.urlString) {
            if block.bookmark == nil { BookmarkFetcher.fetch(for: block) }
        }
    }
}

/// Ricerca di un luogo con i suggerimenti di Apple Mappe, come il pannello Mappa del Mac.
struct PadMapSearch: View {
    let onPick: (String) -> Void
    @StateObject private var search = PlaceSearch()
    @State private var query = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Mappa").font(.headline)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Cerca un luogo o un indirizzo", text: $query)
                    .focused($focused)
                    .onChange(of: query) { _, value in search.update(value) }
                    .onSubmit {
                        if let first = search.results.first { pick(first) }
                        else if query.contains("://") { onPick(query) }
                    }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(Color(.tertiarySystemFill), in: .capsule)
            if search.results.isEmpty {
                Text("Puoi anche incollare un link di Apple Mappe, Google Maps o OpenStreetMap.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                ForEach(Array(search.results.enumerated()), id: \.offset) { _, result in
                    Button { pick(result) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "mappin.circle.fill").font(.title2).foregroundStyle(.red)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(result.title).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(1)
                                if !result.subtitle.isEmpty {
                                    Text(result.subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(18)
        .frame(width: 420)
        .onAppear { focused = true }
    }

    private func pick(_ result: MKLocalSearchCompletion) {
        Task { if let link = await search.link(for: result) { onPick(link) } }
    }
}

// MARK: - Indice e percorso

struct PadTableOfContents: View {
    @Environment(PadStore.self) private var store
    let block: Block

    var body: some View {
        let headings = (block.page?.sortedBlocks ?? []).filter { [.heading1, .heading2, .heading3].contains($0.kind) }
        let color = TextColorOption.parts(block.color).text.map { Color($0.text) }
        VStack(alignment: .leading, spacing: 0) {
            if headings.isEmpty {
                Text("Aggiungi dei titoli per creare un indice.").foregroundStyle(.tertiary).frame(minHeight: 36)
            }
            ForEach(headings, id: \.id) { heading in
                let level = heading.kind == .heading2 ? 1 : heading.kind == .heading3 ? 2 : 0
                let title = heading.text.replacingOccurrences(of: "\u{FFFC}", with: "")
                Button { store.scrollTarget = heading.id } label: {
                    Text(title.isEmpty ? "Senza titolo" : title)
                        .foregroundStyle(color ?? .secondary)
                        .underline(true, color: Color(.separator))
                        .lineLimit(1)
                        .padding(.leading, CGFloat(level) * 24 + 2)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct PadBreadcrumb: View {
    @Environment(PadStore.self) private var store
    let page: Page

    var body: some View {
        let path = page.pathAncestors + [page]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(path.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Text("/").foregroundStyle(.tertiary) }
                    Button { store.open(item) } label: {
                        HStack(spacing: 4) {
                            if !item.icon.isEmpty { PadIcon(icon: item.icon) }
                            Text(item.displayTitle).lineLimit(1)
                        }
                        .padding(.horizontal, 6)
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .foregroundStyle(.secondary)
    }
}

// MARK: - Link a una pagina

struct PadLinkToPage: View {
    @Environment(PadStore.self) private var store
    @Bindable var block: Block
    let locked: Bool

    var body: some View {
        Button {
            guard !locked else { return }
            store.pagePicker = block.id
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.right.square")
                Text("Scegli una pagina da collegare")
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
        .popover(isPresented: Binding(
            get: { store.pagePicker == block.id },
            set: { if !$0, store.pagePicker == block.id { store.pagePicker = nil } }
        )) {
            PadPagePicker(excluding: block.page?.id) { page in
                block.linkedPageID = page.id
                store.pagePicker = nil
                block.page.map(store.touch)
                store.save()
            }
        }
    }
}

struct PadPagePicker: View {
    @Environment(PadStore.self) private var store
    let excluding: UUID?
    var databasesOnly = false
    let onPick: (Page) -> Void
    @State private var query = ""

    private var results: [Page] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        return store.allPages()
            .filter { !$0.isEffectivelyTrashed && $0.id != excluding && (!databasesOnly || $0.isDatabase) }
            .filter { q.isEmpty || $0.displayTitle.lowercased().contains(q) }
            .sorted { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }
            .prefix(20)
            .map { $0 }
    }

    var body: some View {
        NavigationStack {
            List(results, id: \.id) { page in
                Button { onPick(page) } label: {
                    HStack(spacing: 10) {
                        PadIcon(icon: page.icon, fallback: page.isDatabase ? "tablecells" : "doc.text").frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(page.displayTitle).foregroundStyle(.primary).lineLimit(1)
                            if let parent = page.parent {
                                Text(parent.displayTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        if databasesOnly {
                            Text("\(page.databaseRows.count) pagine").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: databasesOnly ? "Cerca un database" : "Cerca una pagina…")
            .navigationTitle(databasesOnly ? "Vista collegata" : "Collega una pagina")
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(width: 400, height: 520)
    }
}

/// Vista collegata ancora vuota: si sceglie il database da mostrare.
struct PadLinkedDatabasePicker: View {
    @Environment(PadStore.self) private var store
    @Bindable var block: Block
    let locked: Bool
    @State private var picking = false

    var body: some View {
        Button { if !locked { picking = true } } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.right.square")
                Text("Vista collegata: scegli un database")
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
        .onAppear { if store.pagePicker == block.id { store.pagePicker = nil; picking = true } }
        .popover(isPresented: $picking) {
            PadPagePicker(excluding: block.page?.id, databasesOnly: true) { database in
                block.linkedPageID = database.id
                picking = false
                block.page.map(store.touch)
                store.save()
            }
        }
    }
}

// MARK: - Pulsante

struct PadButtonBlock: View {
    @Environment(PadStore.self) private var store
    @Environment(\.openURL) private var openURL
    @Bindable var block: Block
    let locked: Bool
    @State private var editing = false

    var body: some View {
        let config = block.buttonConfig
        HStack(spacing: 8) {
            Button { run(config) } label: {
                Label(block.text.isEmpty ? "Pulsante" : block.text, systemImage: config.action.symbol)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            if !locked {
                Button { editing = true } label: {
                    Image(systemName: "gearshape").foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .popover(isPresented: $editing) { PadButtonSetup(block: block) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .onAppear {
            if store.buttonSetup == block.id {
                store.buttonSetup = nil
                editing = true
            }
        }
    }

    private func run(_ config: ButtonConfig) {
        switch config.action {
        case .insert:
            guard !config.value.isEmpty else { editing = true; return }
            store.insertMarkdown(config.value, below: block)
        case .addToDatabase:
            guard let id = config.target, let database = store.page(with: id), database.isDatabase else { editing = true; return }
            DatabaseController(database: database, workspace: store).addRow(open: true)
        case .openPage:
            guard let id = config.target, let page = store.page(with: id), !page.isEffectivelyTrashed else { editing = true; return }
            store.open(page)
        case .openURL:
            var link = config.value.trimmingCharacters(in: .whitespaces)
            guard !link.isEmpty else { editing = true; return }
            if !link.contains("://") { link = "https://" + link }
            if let url = URL(string: link) { openURL(url) }
        }
    }
}

struct PadButtonSetup: View {
    @Environment(PadStore.self) private var store
    @Bindable var block: Block

    var body: some View {
        let binding = Binding(get: { block.buttonConfig }, set: { block.buttonConfig = $0; block.page.map(store.touch) })
        NavigationStack {
            Form {
                TextField("Nome del pulsante", text: $block.text)
                Picker("Quando lo tocchi", selection: binding.action) {
                    ForEach(ButtonConfig.Action.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) }
                }
                switch binding.wrappedValue.action {
                case .insert:
                    Section {
                        TextEditor(text: binding.value)
                            .font(.system(.body, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .frame(minHeight: 120)
                    } footer: {
                        Text("Blocchi da inserire (Markdown: \"- [ ]\" attività, \"#\" titolo, \"-\" elenco)")
                    }
                case .openURL:
                    TextField("https://…", text: binding.value)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                case .addToDatabase, .openPage:
                    let databases = binding.wrappedValue.action == .addToDatabase
                    let pages = store.allPages()
                        .filter { !$0.isEffectivelyTrashed && !$0.isDatabaseRow && (databases ? $0.isDatabase : true) }
                        .sorted { $0.displayTitle.localizedCompare($1.displayTitle) == .orderedAscending }
                    Picker(databases ? "Database" : "Pagina", selection: binding.target) {
                        Text("Scegli…").tag(UUID?.none)
                        ForEach(pages, id: \.id) { Text($0.displayTitle).tag(UUID?.some($0.id)) }
                    }
                }
            }
            .navigationTitle("Pulsante")
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(width: 400, height: 460)
    }
}

// MARK: - Blocco sincronizzato

struct PadSyncedBlock: View {
    @Environment(PadStore.self) private var store
    @Bindable var block: Block
    let locked: Bool

    private var source: Block? {
        guard let raw = block.urlString, raw.hasPrefix("block:"), let id = UUID(uuidString: String(raw.dropFirst(6))) else { return nil }
        return store.block(with: id)
    }

    var body: some View {
        Group {
            if let source, let page = source.page, !page.isEffectivelyTrashed {
                VStack(alignment: .leading, spacing: 6) {
                    if source.kind.isTextual, !locked, !page.isLocked {
                        // Si scrive qui: cambia l'originale e tutte le copie, come sul Mac.
                        PadTextEditor(
                            text: source.text, runs: source.runs,
                            style: PadTextStyle(font: .preferredFont(forTextStyle: .body), color: .label, strike: false),
                            editable: true, allowsNewlines: false, focused: false, cursor: nil,
                            onChange: { text, runs, _ in
                                guard source.text != text || source.runs != runs else { return }
                                source.text = text
                                source.runs = runs
                                source.updatedAt = Date()
                                store.touch(page)
                                block.page.map(store.touch)
                            },
                            onReturn: { _ in false }, onDeleteAtStart: {}, onIndent: { _ in }, onFocusChange: { _ in }
                        )
                    } else {
                        Text(PadRuns.attributed(source.text, runs: source.runs) { store.page(with: $0)?.displayTitle })
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath").font(.caption)
                        Text("Sincronizzato con \(page.displayTitle)").font(.caption)
                        Spacer()
                        Button("Apri l'originale") { store.open(page); store.scrollTarget = source.id }
                            .font(.caption.weight(.medium))
                    }
                    .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.orange.opacity(0.5), lineWidth: 1.5))
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(block.urlString == nil ? "Blocco sincronizzato vuoto" : "Il blocco originale non c'è più").font(.subheadline.weight(.medium))
                        Text("Tieni premuto un blocco e scegli \"Copia come blocco sincronizzato\", poi torna qui.").font(.caption)
                    }
                    Spacer()
                    if let id = store.syncedClipboard, !locked {
                        Button("Incolla il blocco copiato") {
                            block.urlString = "block:" + id.uuidString
                            block.page.map(store.touch)
                            store.save()
                        }
                        .buttonStyle(.glass)
                    }
                }
                .foregroundStyle(.secondary)
                .padding(14)
                .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 12))
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Tabella semplice modificabile

struct PadEditableTable: View {
    @Environment(PadStore.self) private var store
    @Bindable var block: Block
    let locked: Bool

    var body: some View {
        let table = block.table
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                        ForEach(table.rows.indices, id: \.self) { r in
                            GridRow {
                                ForEach(table.rows[r].indices, id: \.self) { c in
                                    let span = table.span(row: r, column: c)
                                    if span > 0 {
                                        cell(table, r, c).gridCellColumns(span)
                                    }
                                }
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(.separator), lineWidth: 0.5))
                }
                if !locked {
                    addButton("Aggiungi una colonna") { change { $0.insertColumn(at: $0.columnCount) } }
                        .frame(maxHeight: .infinity)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !locked {
                addButton("Aggiungi una riga") { change { $0.insertRow(at: $0.rows.count) } }
            }
        }
        .padding(.vertical, 6)
    }

    private func cell(_ table: SimpleTable, _ r: Int, _ c: Int) -> some View {
        let header = (table.headerRow && r == 0) || (table.headerColumn && c == 0)
        return TextField("", text: Binding(
            get: { block.table[r, c] },
            set: { value in change { $0[r, c] = value } }
        ), axis: .vertical)
        .font(header ? .body.weight(.semibold) : .body)
        .disabled(locked)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minWidth: 140, maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        .background(background(table, r, c, header: header))
        .overlay(Rectangle().stroke(Color(.separator), lineWidth: 0.5))
        .contextMenu { if !locked { menu(table, r, c) } }
    }

    private func background(_ table: SimpleTable, _ r: Int, _ c: Int, header: Bool) -> Color {
        if let id = table.color(row: r, column: c), let option = TextColorOption.all.first(where: { $0.id == id }) { return option.highlight }
        return header ? Color.secondary.opacity(0.08) : .clear
    }

    @ViewBuilder
    private func menu(_ table: SimpleTable, _ r: Int, _ c: Int) -> some View {
        colorMenu("Colore cella", "paintpalette") { $0.setColor($1, row: r, column: c) }
        colorMenu("Colore riga", "paintbrush") { $0.setRowColor($1, row: r) }
        colorMenu("Colore colonna", "paintbrush.pointed") { $0.setColumnColor($1, column: c) }
        if table.canMergeRight(row: r, column: c) {
            Button { change { $0.mergeRight(row: r, column: c) } } label: { Label("Unisci con la cella a destra", systemImage: "arrow.right.to.line.compact") }
        }
        if table.span(row: r, column: c) > 1 {
            Button { change { $0.split(row: r, column: c) } } label: { Label("Dividi cella", systemImage: "rectangle.split.2x1") }
        }
        Divider()
        Toggle(isOn: Binding(get: { table.headerRow }, set: { value in change { $0.headerRow = value } })) {
            Label("Riga di intestazione", systemImage: "tablecells")
        }
        Toggle(isOn: Binding(get: { table.headerColumn }, set: { value in change { $0.headerColumn = value } })) {
            Label("Colonna di intestazione", systemImage: "tablecells")
        }
        Divider()
        Button { change { $0.insertRow(at: r) } } label: { Label("Inserisci riga sopra", systemImage: "arrow.up") }
        Button { change { $0.insertRow(at: r + 1) } } label: { Label("Inserisci riga sotto", systemImage: "arrow.down") }
        Button { change { $0.insertColumn(at: c) } } label: { Label("Inserisci colonna a sinistra", systemImage: "arrow.left") }
        Button { change { $0.insertColumn(at: c + 1) } } label: { Label("Inserisci colonna a destra", systemImage: "arrow.right") }
        Divider()
        Button(role: .destructive) { change { $0.removeRow(at: r) } } label: { Label("Elimina riga", systemImage: "trash") }
        Button(role: .destructive) { change { $0.removeColumn(at: c) } } label: { Label("Elimina colonna", systemImage: "trash") }
        Button { change { $0[r, c] = "" } } label: { Label("Svuota cella", systemImage: "eraser") }
    }

    private func colorMenu(_ title: String, _ symbol: String, apply: @escaping (inout SimpleTable, String?) -> Void) -> some View {
        Menu {
            Button("Nessun colore") { change { apply(&$0, nil) } }
            ForEach(TextColorOption.all) { option in
                Button(option.label) { change { apply(&$0, option.id) } }
            }
        } label: {
            Label(title, systemImage: symbol)
        }
    }

    private func addButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus")
                .foregroundStyle(.secondary)
                .frame(minWidth: 36, maxWidth: title.contains("riga") ? .infinity : 36, minHeight: 32, maxHeight: .infinity)
                .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func change(_ body: (inout SimpleTable) -> Void) {
        var table = block.table
        body(&table)
        block.table = table
        block.page.map(store.touch)
    }
}
