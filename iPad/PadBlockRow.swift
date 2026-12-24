import ImageIO
import SwiftData
import SwiftUI
import UIKit

/// Un blocco della pagina su iPad: testo modificabile per i blocchi di testo,
/// anteprima per gli altri (che per ora si modificano sul Mac).
struct PadBlockRow: View {
    @Environment(PadStore.self) private var store
    @Bindable var block: Block
    let number: Int?
    let locked: Bool

    @State private var menuAbove = false

    private static let mediaKinds: Set<BlockKind> = [.image, .video, .audio, .file, .pdf, .bookmark, .embed]

    var body: some View {
        Group {
            if Self.mediaKinds.contains(block.kind), !block.hasMedia {
                PadMediaPlaceholder(block: block, locked: locked)
            } else {
                content
            }
        }
        .padding(.leading, CGFloat(block.indent) * 26)
        .padding(.vertical, verticalPadding)
        .background(blockBackground, in: .rect(cornerRadius: 6))
        // Sui quadretti la griglia sta sotto: i riquadri (codice, tabelle, avvisi, sfondi colorati) la coprono.
        .background {
            if paperStep > 0, Self.cardKinds.contains(block.kind) || blockColors.background != nil {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.systemBackground))
            }
        }
        .contextMenu { if !locked { menu } }
        // Il menu "/" sta sotto il blocco, o sopra se in basso c'è la tastiera.
        .onGeometryChange(for: Bool.self) { proxy in
            // Spazio libero sotto il blocco nella parte visibile (la tastiera la riduce):
            // il menu va sopra solo se sotto non ci sta e sopra c'è più posto.
            guard let visible = proxy.bounds(of: .scrollView) else { return false }
            let below = visible.maxY - proxy.size.height
            let above = -visible.minY
            return below < 360 && above > below
        } action: { menuAbove = $0 }
        .overlay(alignment: menuAbove ? .topLeading : .bottomLeading) {
            if let state = store.mention, state.blockID == block.id {
                PadMentionMenu(state: state)
                    .padding(.leading, CGFloat(block.indent) * 26)
                    .frame(height: 0, alignment: menuAbove ? .bottomLeading : .topLeading)
                    .offset(y: menuAbove ? -6 : 6)
                    .transition(.opacity)
            } else if let state = store.slash, state.blockID == block.id {
                // Cornice alta zero sul bordo del blocco: il menu ne "pende" sotto (o sopra).
                PadSlashMenu(state: state)
                    .padding(.leading, CGFloat(block.indent) * 26)
                    .frame(height: 0, alignment: menuAbove ? .bottomLeading : .topLeading)
                    .offset(y: menuAbove ? -6 : 6)
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: menuAbove ? .bottomLeading : .topLeading)))
            }
        }
        .animation(.snappy(duration: 0.18), value: store.slash?.blockID == block.id)
        .overlay(alignment: .trailing) { if !locked { PadFormulaChip(block: block) } }
    }

    /// Passo della griglia della pagina (0 senza quadretti).
    private var paperStep: CGFloat { PaperStyle(raw: block.page?.paperRaw ?? "").spacing }

    private var verticalPadding: CGFloat {
        // Uguale con o senza griglia: accendere lo sfondo non sposta il testo.
        switch block.kind {
        case .heading1: 10
        case .heading2: 7
        case .heading3: 5
        default: 3
        }
    }

    /// Blocchi a riquadro che sui quadretti coprono la griglia.
    static let cardKinds: Set<BlockKind> = [.code, .callout, .table, .quote, .bookmark, .file, .pdf, .embed, .audio, .recording, .map, .drawing, .equation, .graph, .toc]


    private var blockColors: (text: TextColorOption?, background: TextColorOption?) {
        TextColorOption.parts(block.color)
    }

    private var blockBackground: Color {
        blockColors.background?.highlight ?? .clear
    }

    // MARK: Contenuto per tipo

    @ViewBuilder
    private var content: some View {
        switch block.kind {
        case .text, .heading1, .heading2, .heading3:
            text(placeholder: block.kind.placeholder.isEmpty ? block.kind.title : block.kind.placeholder)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").font(font).frame(width: 18)
                text(placeholder: block.kind.placeholder)
            }
        case .numbered:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(number ?? 1).").font(font).monospacedDigit().frame(minWidth: 18, alignment: .trailing)
                text(placeholder: block.kind.placeholder)
            }
        case .todo:
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Button {
                    block.isChecked.toggle()
                    block.page?.touch()
                } label: {
                    Image(systemName: block.isChecked ? "checkmark.square.fill" : "square")
                        .font(.title3)
                        .foregroundStyle(block.isChecked ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain)
                .disabled(locked)
                text(placeholder: block.kind.placeholder)
            }
        case .toggle:
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Button {
                    withAnimation(.snappy) { block.isCollapsed.toggle() }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .rotationEffect(.degrees(block.isCollapsed ? 0 : 90))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                text(placeholder: block.kind.placeholder)
            }
        case .quote:
            HStack(spacing: 12) {
                Capsule().fill(.primary).frame(width: 3)
                text(placeholder: block.kind.placeholder)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .callout:
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                PadIcon(icon: block.calloutIcon, fallback: "lightbulb")
                text(placeholder: block.kind.placeholder)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 10))
        case .code:
            VStack(alignment: .leading, spacing: 6) {
                if !block.language.isEmpty {
                    Text(block.language).font(.caption).foregroundStyle(.secondary)
                }
                text(placeholder: block.kind.placeholder)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: .rect(cornerRadius: 10))
        case .divider:
            Divider().padding(.vertical, 10)
        case .database where block.linkedPageID == nil:
            PadLinkedDatabasePicker(block: block, locked: locked)
        case .linkToPage where block.linkedPageID == nil:
            PadLinkToPage(block: block, locked: locked)
        case .database:
            if let id = block.linkedPageID, let database = store.page(with: id), database.isDatabase, !database.isEffectivelyTrashed {
                PadInlineDatabase(database: database)
            } else {
                Text("Database non disponibile").foregroundStyle(.tertiary).frame(minHeight: 44)
            }
        case .page, .linkToPage:
            pageLink
        case .equation:
            Group {
                if block.text.isEmpty {
                    Text("Equazione vuota").foregroundStyle(.secondary)
                } else {
                    PadMathView(tex: block.text)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .onTapGesture { if !locked { store.editingEquation = block.id } }
            .popover(isPresented: Binding(
                get: { store.editingEquation == block.id },
                set: { if !$0, store.editingEquation == block.id { store.editingEquation = nil } }
            )) {
                PadEquationEditor(block: block)
            }
        case .graph:
            PadGraphBlock(block: block, locked: locked)
        case .pdf:
            PadPDFBlock(block: block)
        case .video:
            PadVideoBlock(block: block)
        case .audio:
            PadAudioBlock(block: block)
        case .recording:
            PadRecordingBlock(block: block, locked: locked)
        case .drawing:
            PadDrawingBlock(block: block, locked: locked)
        case .file:
            PadFileBlock(block: block)
        case .image:
            PadBlockImage(block: block)
        case .table:
            PadEditableTable(block: block, locked: locked)
        case .bookmark:
            PadBookmarkCard(block: block)
        case .embed:
            PadEmbedBlock(block: block)
        case .toc:
            PadTableOfContents(block: block)
        case .breadcrumb:
            if let page = block.page { PadBreadcrumb(page: page) }
        case .button:
            PadButtonBlock(block: block, locked: locked)
        case .synced:
            PadSyncedBlock(block: block, locked: locked)
        default:
            unsupported
        }
    }

    private var font: Font {
        let design = block.page?.fontStyle.design ?? .default
        switch block.kind {
        case .heading1: return .system(size: 30, weight: .bold, design: design)
        case .heading2: return .system(size: 24, weight: .semibold, design: design)
        case .heading3: return .system(size: 20, weight: .semibold, design: design)
        case .code: return .system(size: 15, design: .monospaced)
        default: return .system(size: (block.page?.smallText ?? false) ? 15 : 17, design: design)
        }
    }

    // MARK: Testo

    /// Testo modificabile con gli stili di Quaderno; le formule e le menzioni dentro la riga
    /// per ora si modificano solo sul Mac, quindi quei blocchi restano in sola lettura.
    @ViewBuilder
    private func text(placeholder: String) -> some View {
        let runs = block.runs
        if !locked {
            let focused = store.focusedBlock == block.id
            PadTextEditor(
                text: block.text, runs: runs, style: textStyle, editable: true,
                allowsNewlines: block.kind == .code, focused: focused, cursor: focused ? store.focusCursor : nil,
                onChange: { store.update(block, text: $0, runs: $1, caret: $2) },
                onReturn: {
                    store.split(block, at: $0)
                    return store.focusedBlock != nil && store.focusedBlock != block.id
                },
                onDeleteAtStart: { store.deleteAtStart(block) },
                onIndent: { store.indent(block, by: $0) },
                onFocusChange: { isFocused in
                    if isFocused { if store.focusedBlock != block.id { store.focusCursor = nil; store.focusedBlock = block.id } }
                    else if store.focusedBlock == block.id {
                        store.focusedBlock = nil
                        if store.slash?.blockID == block.id { store.slash = nil }
                        if store.mention?.blockID == block.id { store.mention = nil }
                    }
                },
                slashActive: { store.slash?.blockID == block.id || store.mention?.blockID == block.id },
                onSlashKey: { key in
                    if store.mention?.blockID == block.id {
                        if key == 0 { store.mention = nil } else { store.moveMentionSelection(by: key) }
                    } else if key == 0 { store.slash = nil } else { store.moveSlashSelection(by: key) }
                },
                onAtomicTap: { location, rect in store.tapAtomic(in: block, at: location, rect: rect, locked: locked) }
            )
            .popover(isPresented: Binding(
                get: { store.atomicEdit?.blockID == block.id },
                set: { if !$0, store.atomicEdit?.blockID == block.id { store.finishAtomicEdit() } }
            ), attachmentAnchor: .rect(store.atomicEdit?.rect.map { .rect($0) } ?? .bounds)) {
                if let edit = store.atomicEdit {
                    atomicEditor(edit)
                }
            }
            .overlay(alignment: .topLeading) {
                if block.text.isEmpty && focused {
                    // Con i quadretti il testo sta in fondo alla riga: il suggerimento scende con lui.
                    let style = textStyle
                    Text(placeholder).font(font).foregroundStyle(.tertiary).allowsHitTesting(false)
                        .padding(.top, max(0, (style.lineHeight ?? style.font.lineHeight) - style.font.lineHeight))
                }
            }
        } else {
            formatted(runs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    /// Aspetto del testo per l'editor (stessa dimensione e carattere della pagina).
    private var textStyle: PadTextStyle {
        let design = block.page?.fontStyle ?? .default
        let small = block.page?.smallText ?? false
        let font: UIFont = switch block.kind {
        case .heading1: design.platformFont(size: 30, weight: .bold)
        case .heading2: design.platformFont(size: 24, weight: .semibold)
        case .heading3: design.platformFont(size: 20, weight: .semibold)
        case .code: .monospacedSystemFont(ofSize: 15, weight: .regular)
        default: design.platformFont(size: small ? 15 : 17, weight: .regular)
        }
        var color = blockColors.text?.text ?? .label
        if block.kind == .todo, block.isChecked { color = .secondaryLabel }
        return PadTextStyle(font: font, color: color, strike: block.kind == .todo && block.isChecked,
                            lineHeight: nil)
    }

    private var textColor: Color {
        blockColors.text.map { Color($0.text) } ?? .primary
    }

    private func formatted(_ runs: [InlineRun]) -> some View {
        Text(PadRuns.attributed(block.text, runs: runs) { id in store.page(with: id)?.displayTitle })
            .font(font)
            .foregroundStyle(textColor)
    }

    // MARK: Altri tipi

    private var pageLink: some View {
        let target = block.linkedPageID.flatMap { store.page(with: $0) }
        return Button {
            if let target { store.open(target) }
        } label: {
            HStack(spacing: 10) {
                PadIcon(icon: target?.icon ?? "", fallback: target?.isFolder == true ? "folder" : "doc.text")
                Text(target?.displayTitle ?? "Pagina non trovata")
                    .underline(color: .secondary.opacity(0.4))
                Spacer()
            }
            .font(font)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(target == nil || target?.isEffectivelyTrashed == true)
    }

    private var unsupported: some View {
        HStack(spacing: 10) {
            Image(systemName: unsupportedSymbol).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(block.fileName ?? block.kind.title)
                Text("Questo blocco per ora si apre sul Mac").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .background(.background.secondary, in: .rect(cornerRadius: 10))
    }

    private var unsupportedSymbol: String {
        switch block.kind {
        case .pdf: "doc.richtext"
        case .video: "film"
        case .audio, .recording: "waveform"
        case .file: "doc"
        case .database, .linkedView: "tablecells"
        default: "square.dashed"
        }
    }

    // MARK: Menu del blocco

    @ViewBuilder
    private var menu: some View {
        Menu {
            ForEach(BlockKind.turnIntoOptions, id: \.self) { kind in
                Button { store.convert(block, to: kind) } label: {
                    Label(kind.title, systemImage: kind.symbol)
                }
            }
        } label: {
            Label("Trasforma in", systemImage: "arrow.triangle.2.circlepath")
        }
        .disabled(!block.kind.isTextual)
        Menu {
            Button("Nessuno") { setColor(nil) }
            ForEach(TextColorOption.all) { option in
                Button(option.label) { setColor(option.id) }
            }
        } label: {
            Label("Colore", systemImage: "paintpalette")
        }
        Divider()
        Button { store.indent(block, by: 1) } label: { Label("Aumenta rientro", systemImage: "increase.indent") }
        Button { store.indent(block, by: -1) } label: { Label("Riduci rientro", systemImage: "decrease.indent") }
            .disabled(block.indent == 0)
        Button { store.move(block, by: -1) } label: { Label("Sposta su", systemImage: "arrow.up") }
        Button { store.move(block, by: 1) } label: { Label("Sposta giù", systemImage: "arrow.down") }
        Button { store.duplicate(block) } label: { Label("Duplica", systemImage: "plus.square.on.square") }
        if block.kind.isTextual {
            Button { store.syncedClipboard = block.id } label: {
                Label("Copia come blocco sincronizzato", systemImage: "arrow.triangle.2.circlepath")
            }
        }
        Divider()
        Button(role: .destructive) { store.delete(block) } label: { Label("Elimina blocco", systemImage: "trash") }
    }

    @ViewBuilder
    private func atomicEditor(_ edit: PadAtomicEdit) -> some View {
        let format = store.atomicFormat(in: block, at: edit.location)
        if let raw = format?.mention, let mention = Mention(raw: raw) {
            let reminder: Bool = if case .reminder = mention { true } else { false }
            PadMentionDateEditor(block: block, location: edit.location, reminder: reminder)
        } else {
            PadInlineEquationEditor(block: block, location: edit.location)
        }
    }

    private func setColor(_ id: String?) {
        block.color = id
        block.page?.touch()
        store.save()
    }
}

// MARK: - Immagini

/// Immagine ridotta alla dimensione dello schermo fuori dal thread principale e tenuta in memoria:
/// lo scorrimento resta fluido e le foto grandi non pesano sulla batteria.
struct PadBlockImage: View {
    let block: Block
    @State private var image: UIImage?
    /// I dati ci sono ma non sono un'immagine leggibile (file mancante o rovinato).
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: block.mediaWidth > 0 ? block.mediaWidth : .infinity)
                    .clipShape(.rect(cornerRadius: 8))
            } else if block.fileData == nil || failed {
                Label("Immagine non disponibile", systemImage: "photo").foregroundStyle(.secondary)
            } else {
                RoundedRectangle(cornerRadius: 8).fill(.background.secondary).frame(height: 180)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .task(id: block.fileData?.count) { await load() }
    }

    private func load() async {
        let key = block.id.uuidString as NSString
        if let cached = PadImageCache.shared.object(forKey: key) { image = cached; return }
        guard let data = block.fileData else { return }
        let thumbnail = await Task.detached(priority: .userInitiated) { PadImageCache.downsample(data, maxPixel: 2000) }.value
        if let thumbnail {
            PadImageCache.shared.setObject(thumbnail, forKey: key)
            image = thumbnail
        } else {
            failed = true
        }
    }
}

enum PadImageCache {
    static let shared: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 60
        return cache
    }()

    nonisolated static func downsample(_ data: Data, maxPixel: Int) -> UIImage? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        let thumbOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Tabelle

/// Tabella semplice in sola lettura, con intestazioni, colori e celle unite come sul Mac.
struct PadTable: View {
    let table: SimpleTable

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(table.rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(table.rows[r].indices, id: \.self) { c in
                            let span = table.span(row: r, column: c)
                            if span > 0 {
                                Text(table.rows[r][c])
                                    .font(isHeader(r, c) ? .body.weight(.semibold) : .body)
                                    .padding(8)
                                    .frame(minWidth: 120, maxWidth: .infinity, minHeight: 36, alignment: .leading)
                                    .background(cellBackground(r, c))
                                    .overlay(Rectangle().stroke(.separator, lineWidth: 0.5))
                                    .gridCellColumns(span)
                            }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func isHeader(_ r: Int, _ c: Int) -> Bool { (table.headerRow && r == 0) || (table.headerColumn && c == 0) }

    private func cellBackground(_ r: Int, _ c: Int) -> Color {
        if let id = table.color(row: r, column: c), let option = TextColorOption.all.first(where: { $0.id == id }) {
            return option.highlight
        }
        return isHeader(r, c) ? Color.secondary.opacity(0.08) : .clear
    }
}

/// Modifica di un'equazione: LaTeX sopra, anteprima disegnata sotto, come il riquadro del Mac.
struct PadEquationEditor: View {
    @Environment(PadStore.self) private var store
    @Bindable var block: Block
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Come in Typst, per esempio integral_0^1 x^2 dif x", text: Binding(
                get: { block.text },
                set: { block.text = $0; block.page.map(store.touch) }
            ), axis: .vertical)
            .font(.system(.body, design: .monospaced))
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .lineLimit(2...6)
            .focused($focused)
            .padding(12)
            .background(.background.secondary, in: .rect(cornerRadius: 12))
            if !block.text.isEmpty {
                PadMathView(tex: block.text)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            HStack {
                Spacer()
                Button("Fine") {
                    store.editingEquation = nil
                    store.save()
                }
                .buttonStyle(MainActionStyle())
            }
        }
        .padding(20)
        .frame(width: 420)
        .onAppear { focused = true }
    }
}
