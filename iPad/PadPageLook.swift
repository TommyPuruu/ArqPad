import PhotosUI
import SwiftUI
import UIKit

// MARK: - Copertina della pagina

/// Copertina in cima alla pagina, come sul Mac: sfumatura, immagine caricata o immagine da link.
struct PadCoverView: View {
    @Bindable var page: Page
    var canEdit = true
    @Environment(PadStore.self) private var store
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if let preset = CoverPreset(rawValue: page.cover) {
                    Rectangle().fill(preset.gradient)
                } else if let image {
                    GeometryReader { geo in
                        let w = max(image.size.width, 1), h = max(image.size.height, 1)
                        let scale = max(geo.size.width / w, geo.size.height / h)
                        Image(uiImage: image).resizable()
                            .frame(width: w * scale, height: h * scale)
                            .offset(x: -(w * scale - geo.size.width) / 2, y: -(h * scale - geo.size.height) * page.coverPosition)
                    }
                } else {
                    Rectangle().fill(Color(.quaternarySystemFill))
                }
            }
            .frame(height: 190)
            .frame(maxWidth: .infinity)
            .clipShape(.rect(cornerRadius: 18))
            if canEdit {
                Button { store.coverPickerFor = page.id } label: {
                    Label("Cambia copertina", systemImage: "photo")
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.glass)
                .padding(10)
            }
        }
        .task(id: "\(page.cover)\(page.coverData?.count ?? 0)") { await load() }
    }

    private func load() async {
        if page.cover == "image", let data = page.coverData {
            let key = ("pagecover-" + page.id.uuidString + "-\(data.count)") as NSString
            if let cached = PadImageCache.shared.object(forKey: key) { image = cached; return }
            let small = await Task.detached(priority: .utility) { PadImageCache.downsample(data, maxPixel: 1600) }.value
            if let small { PadImageCache.shared.setObject(small, forKey: key) }
            image = small
        } else if page.cover.hasPrefix("url:"), let url = URL(string: String(page.cover.dropFirst(4))),
                  ["https", "http"].contains(url.scheme?.lowercased() ?? "") {
            guard let data = await SafeNet.data(from: url) else { return }
            image = await Task.detached(priority: .utility) { PadImageCache.downsample(data, maxPixel: 1600) }.value
        } else {
            image = nil
        }
    }
}

/// Scelta della copertina: sfumature, foto dalla libreria o rimozione.
struct PadCoverPicker: View {
    @Bindable var page: Page
    @Environment(PadStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var photo: PhotosPickerItem?

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("Scegli da Foto", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.glass)
                    Text("Colori e sfumature").font(.headline)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(CoverPreset.allCases) { preset in
                            Button {
                                page.cover = preset.rawValue
                                page.coverData = nil
                                store.touch(page)
                                store.save()
                                dismiss()
                            } label: {
                                RoundedRectangle(cornerRadius: 12).fill(preset.gradient).frame(height: 76)
                                    .overlay {
                                        if page.cover == preset.rawValue {
                                            Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Copertina")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi", systemImage: "xmark") { dismiss() }
                }
                if !page.cover.isEmpty {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Rimuovi", role: .destructive) {
                            page.cover = ""
                            page.coverData = nil
                            store.save()
                            dismiss()
                        }
                    }
                }
            }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task {
                    guard let data = try? await item.loadTransferable(type: Data.self) else { return }
                    // La copertina si salva già ridotta: meno spazio e sincronizzazione più veloce.
                    let jpeg = await Task.detached(priority: .userInitiated) {
                        PadImageCache.downsample(data, maxPixel: 2000)?.jpegData(compressionQuality: 0.85)
                    }.value
                    page.coverData = jpeg ?? data
                    page.cover = "image"
                    page.coverPosition = 0.5
                    store.touch(page)
                    store.save()
                    dismiss()
                }
            }
        }
    }
}

// MARK: - Icona della pagina

/// Icone Apple con un colore, come nel selettore di Promemoria. Niente emoji.
struct PadIconPicker: View {
    @Bindable var page: Page
    @Environment(PadStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var color = "gray"

    private let columns = [GridItem(.adaptive(minimum: 52), spacing: 6)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        ForEach(PageIcon.colors, id: \.self) { id in
                            Button { color = id } label: {
                                Circle().fill(TextColorOption.color(id)).frame(width: 28, height: 28)
                                    .padding(4)
                                    .overlay(Circle().strokeBorder(color == id ? TextColorOption.color(id) : .clear, lineWidth: 2.5))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(TextColorOption.all.first { $0.id == id }?.label ?? id)
                        }
                    }
                    ForEach(PageIcon.symbols, id: \.0) { name, symbols in
                        let shown = query.isEmpty ? symbols : symbols.filter { $0.localizedCaseInsensitiveContains(query) }
                        if !shown.isEmpty {
                            Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
                                ForEach(shown, id: \.self) { symbol in
                                    Button {
                                        page.icon = PageIcon.make(symbol, color: color)
                                        store.touch(page)
                                        store.save()
                                        dismiss()
                                    } label: {
                                        Image(systemName: symbol).font(.title2)
                                            .foregroundStyle(TextColorOption.color(color))
                                            .frame(width: 52, height: 52)
                                            .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 12))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(symbol)
                                }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .searchable(text: $query, prompt: "Filtra")
            .navigationTitle("Icona")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Chiudi", systemImage: "xmark") { dismiss() }
                }
                if !page.icon.isEmpty {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("Rimuovi", role: .destructive) {
                            page.icon = ""
                            store.save()
                            dismiss()
                        }
                    }
                }
            }
            .onAppear {
                if let current = PageIcon.symbol(page.icon) { color = current.color }
            }
        }
    }
}

// MARK: - Sposta in…

/// Sceglie la pagina sotto cui spostare: in cima allo spazio oppure dentro un'altra pagina.
struct PadMovePicker: View {
    let page: Page
    @Environment(PadStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let targets = store.allPages().filter { target in
            target.id != page.id && !target.isDescendant(of: page) && !target.isEffectivelyTrashed && !target.isTeamspace && !target.isDatabase
                && (target.parent == nil || !(target.parent?.isDatabase ?? false))
                && (query.isEmpty || target.displayTitle.localizedCaseInsensitiveContains(query))
        }
        NavigationStack {
            List {
                if query.isEmpty {
                    Button {
                        store.movePage(page, to: nil)
                        dismiss()
                    } label: {
                        Label(store.currentSpace?.displayTitle ?? "Privato", systemImage: "tray")
                    }
                    .foregroundStyle(.primary)
                }
                ForEach(targets.prefix(200)) { target in
                    Button {
                        store.movePage(page, to: target)
                        dismiss()
                    } label: {
                        PadPageLabel(page: target, showPath: true)
                    }
                    .foregroundStyle(.primary)
                    .disabled(target.id == page.parent?.id)
                }
            }
            .searchable(text: $query, prompt: "Cerca una pagina")
            .navigationTitle("Sposta \"\(page.displayTitle)\" in…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Menu di una pagina

/// Le stesse azioni nel menu "Altro" della pagina e nel menu della barra laterale.
struct PadPageActions: View {
    let page: Page
    var inSidebar = false
    @Environment(PadStore.self) private var store

    var body: some View {
        if inSidebar {
            Button { store.open(page) } label: { Label("Apri", systemImage: "doc.text") }
            Button {
                let child = store.createPage(in: page, rootPages: [])
                store.route = .page(child.id)
            } label: { Label("Nuova sottopagina", systemImage: "doc.badge.plus") }
            Button {
                page.isFavorite.toggle()
                store.save()
            } label: {
                Label(page.isFavorite ? "Togli dai Preferiti" : "Aggiungi ai Preferiti", systemImage: page.isFavorite ? "star.slash" : "star")
            }
            Button { store.renameFor = page.id } label: { Label("Rinomina", systemImage: "pencil") }
        }
        if !page.isLocked {
            Button { store.iconPickerFor = page.id } label: { Label(page.icon.isEmpty ? "Aggiungi icona" : "Cambia icona", systemImage: "face.smiling") }
            Button { store.coverPickerFor = page.id } label: { Label(page.cover.isEmpty ? "Aggiungi copertina" : "Cambia copertina", systemImage: "photo") }
        }
        Divider()
        Button {
            let copy = store.duplicatePage(page)
            if !inSidebar { store.route = .page(copy.id) }
        } label: { Label("Duplica", systemImage: "plus.square.on.square") }
            .keyboardShortcut(inSidebar ? nil : KeyboardShortcut("d", modifiers: .command))
        Button { store.movePickerFor = page.id } label: { Label("Sposta in…", systemImage: "arrow.turn.up.right") }
        Button { store.copyLink(page) } label: { Label("Copia link", systemImage: "link") }
            .keyboardShortcut(inSidebar ? nil : KeyboardShortcut("l", modifiers: .command))
        if inSidebar {
            Divider()
            Button(role: .destructive) { store.trash(page) } label: { Label("Sposta nel Cestino", systemImage: "trash") }
        }
    }
}

/// Carattere e dimensione del testo della pagina, come nel menu della pagina sul Mac.
struct PadPageTextOptions: View {
    @Bindable var page: Page
    @Environment(PadStore.self) private var store

    var body: some View {
        Picker(selection: Binding(get: { page.fontStyle }, set: { page.fontStyleRaw = $0.rawValue; store.save() })) {
            ForEach(PageFontStyle.allCases) { style in
                Text(style.label).tag(style)
            }
        } label: {
            Label("Carattere", systemImage: "textformat")
        }
        .pickerStyle(.menu)
        Toggle(isOn: Binding(get: { page.smallText }, set: { page.smallText = $0; store.save() })) {
            Label("Testo piccolo", systemImage: "textformat.size.smaller")
        }
    }
}

// MARK: - Impostazioni

enum PadTheme: String, CaseIterable, Identifiable {
    case auto, light, dark
    var id: String { rawValue }
    var title: String { switch self { case .auto: "Automatico"; case .light: "Chiaro"; case .dark: "Scuro" } }
    var symbol: String { switch self { case .auto: "circle.lefthalf.filled"; case .light: "sun.max"; case .dark: "moon" } }
    var scheme: ColorScheme? { switch self { case .auto: nil; case .light: .light; case .dark: .dark } }
}

struct PadSettingsView: View {
    @Environment(PadStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage("padTheme") private var theme = PadTheme.auto.rawValue
    private var sync = PadSync.shared

    var body: some View {
        // Le voci si aprono qui dentro e si torna indietro; prima ognuna chiudeva le Impostazioni.
        NavigationStack {
            Form {
                Section("Aspetto") {
                    Picker("Tema", selection: $theme) {
                        ForEach(PadTheme.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.extraLarge)
                    .labelsHidden()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section("Scrittura") {
                    NavigationLink { PadPenSettingsList() } label: { row("Strumenti penna", "pencil.tip") }
                    NavigationLink { PadBarSettingsList() } label: { row("Barra strumenti", "slider.horizontal.below.rectangle") }
                }
                Section("Sincronizzazione") {
                    NavigationLink { PadSyncList() } label: {
                        LabeledContent {
                            Text(sync.isPaired ? sync.lastSync.map { $0.formatted(.relative(presentation: .named)) } ?? "Mai" : "Non abbinato")
                        } label: {
                            row("Sincronizza con il Mac", "arrow.triangle.2.circlepath")
                        }
                    }
                }
                Section("ArqPad") {
                    LabeledContent("Pagine", value: "\(store.allPages().filter { !$0.isEffectivelyTrashed && !$0.isTeamspace }.count)")
                    LabeledContent("Versione", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                }
            }
            .navigationTitle("Impostazioni")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    PadDoneButton { dismiss() }
                }
            }
        }
    }

    private func row(_ title: String, _ symbol: String) -> some View {
        Label { Text(title).foregroundStyle(.primary) } icon: { Image(systemName: symbol) }
            .frame(minHeight: 32)
    }
}
