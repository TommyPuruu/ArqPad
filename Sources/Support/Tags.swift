#if os(macOS)
import AppKit
import SwiftData
import SwiftUI

// MARK: - Tag a colori (come nel Finder)

nonisolated enum ColorTag: String, CaseIterable, Identifiable {
    case red, orange, yellow, green, blue, purple, gray

    var id: String { rawValue }

    /// Nome predefinito del Finder; si può rinominare (resta salvato sul Mac).
    var defaultName: String {
        switch self {
        case .red: "Rosso"
        case .orange: "Arancione"
        case .yellow: "Giallo"
        case .green: "Verde"
        case .blue: "Blu"
        case .purple: "Viola"
        case .gray: "Grigio"
        }
    }

    var name: String {
        let custom = UserDefaults.standard.string(forKey: "colorTagName." + rawValue) ?? ""
        return custom.isEmpty ? defaultName : custom
    }

    func rename(_ newName: String) {
        UserDefaults.standard.set(newName.trimmingCharacters(in: .whitespaces), forKey: "colorTagName." + rawValue)
    }

    var color: Color {
        switch self {
        case .red: Color(red: 1.0, green: 0.27, blue: 0.23)
        case .orange: Color(red: 1.0, green: 0.62, blue: 0.04)
        case .yellow: Color(red: 1.0, green: 0.84, blue: 0.04)
        case .green: Color(red: 0.2, green: 0.78, blue: 0.35)
        case .blue: Color(red: 0.04, green: 0.52, blue: 1.0)
        case .purple: Color(red: 0.75, green: 0.35, blue: 0.95)
        case .gray: Color(red: 0.6, green: 0.6, blue: 0.62)
        }
    }

    /// Pallino colorato per i menu, disegnato a ogni risoluzione (nitido anche su Retina).
    var dot: NSImage {
        let fill = NSColor(color)
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            fill.setFill()
            circle.fill()
            NSColor.black.withAlphaComponent(0.18).setStroke()
            circle.lineWidth = 0.5
            circle.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }
}

extension Page {
    var colorTags: [ColorTag] {
        get { colorTagsRaw.split(separator: ",").compactMap { ColorTag(rawValue: String($0)) } }
        set {
            // Ordine del Finder, senza doppioni.
            colorTagsRaw = ColorTag.allCases.filter { newValue.contains($0) }.map(\.rawValue).joined(separator: ",")
        }
    }

    func toggle(_ tag: ColorTag) {
        if colorTags.contains(tag) { colorTags.removeAll { $0 == tag } } else { colorTags.append(tag) }
        touch()
    }

    /// #tag scritti nel titolo o nel testo, come in Note.
    var hashtags: [String] {
        let stamp = updatedAt.timeIntervalSinceReferenceDate + Double(title.count)
        if let hit = PageTextCache.tags[id], hit.stamp == stamp { return hit.tags }
        let tags = Hashtags.find(in: title + "\n" + plainText)
        PageTextCache.tags[id] = (stamp, tags)
        return tags
    }
}


// MARK: - #tag (come in Note)

nonisolated enum Hashtags {
    nonisolated(unsafe) static let regex = try! NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_#&/])#([\\p{L}][\\p{L}\\p{N}_\\-]*)")

    /// Una riga fatta solo di #tag.
    static func isTagLine(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        return !words.isEmpty && words.allSatisfy { $0.hasPrefix("#") }
    }

    /// Tag in minuscolo, senza "#", nell'ordine in cui compaiono.
    static func find(in text: String) -> [String] {
        let ns = text as NSString
        var seen = Set<String>()
        var result: [String] = []
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range(at: 1)).lowercased()
            if seen.insert(tag).inserted { result.append(tag) }
        }
        return result
    }

    /// Colora i #tag mentre si scrive; non cambia la formattazione salvata.
    static func style(_ storage: NSTextStorage) {
        let text = storage.string
        let ns = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            storage.addAttribute(.foregroundColor, value: Palette.hashtag, range: match.range)
        }
    }
}

extension Workspace {
    /// Tutte le pagine attive (non nel cestino, non righe nascoste).
    func allActivePages() -> [Page] {
        let descriptor = FetchDescriptor<Page>()
        return ((try? context.fetch(descriptor)) ?? []).filter { !$0.isEffectivelyTrashed && isInCurrentSpace($0) }
    }

    /// #tag presenti in almeno una pagina attiva, con quante pagine li usano.
    func allHashtags() -> [(tag: String, count: Int)] {
        let pages = allActivePages()
        // Firma dell'archivio: cambia solo se una pagina è stata modificata, aggiunta o tolta.
        let stamp = pages.reduce(Double(pages.count)) { $0 + $1.updatedAt.timeIntervalSinceReferenceDate }
        if let hit = PageTextCache.allTags, hit.stamp == stamp { return hit.tags }
        var counts: [String: Int] = [:]
        for page in pages {
            for tag in page.hashtags { counts[tag, default: 0] += 1 }
        }
        let result: [(tag: String, count: Int)] = counts.map { (tag: $0.key, count: $0.value) }.sorted { $0.tag < $1.tag }
        PageTextCache.allTags = (stamp, result)
        return result
    }

    /// Colori usati da almeno una pagina attiva.
    func usedColorTags() -> [ColorTag] {
        let used = Set(allActivePages().flatMap(\.colorTags))
        return ColorTag.allCases.filter { used.contains($0) }
    }
}

// MARK: - Viste

/// I tag a colori non si usano più: resta vuoto per compatibilità.
struct TagDots: View {
    let page: Page
    var size: CGFloat = 8
    var body: some View { EmptyView() }
}

/// Menu "Tag": solo i #tag creati da te, con la spunta su quelli della pagina.
struct TagMenu: View {
    let pages: [Page]

    var body: some View {
        Menu("Tag", systemImage: "number") { TagMenuItems(pages: pages) }
    }
}

/// Voci dei #tag, da mettere dentro un menu già esistente. Vale anche per più pagine insieme.
struct TagMenuItems: View {
    @Environment(Workspace.self) private var workspace
    let pages: [Page]

    var body: some View {
        let tags = workspace.allHashtags()
        Group {
            if tags.isEmpty {
                Text("Nessun tag: scrivi #parola in una pagina")
            }
            ForEach(tags, id: \.tag) { item in
                let all = !pages.isEmpty && pages.allSatisfy { $0.hashtags.contains(item.tag) }
                Toggle("#" + item.tag, isOn: Binding(get: { all }, set: { _ in
                    for page in pages {
                        if all { workspace.removeHashtag(item.tag, from: page) }
                        else if !page.hashtags.contains(item.tag) { workspace.addHashtag(item.tag, to: page) }
                    }
                }))
            }
        }
    }
}

extension Workspace {
    /// Aggiunge "#tag" in fondo alla pagina, nella riga dei tag se c'è già.
    func addHashtag(_ tag: String, to page: Page) {
        let blocks = page.sortedBlocks
        if let last = blocks.last, last.kind == .text, Hashtags.isTagLine(last.text) {
            last.text += " #" + tag
        } else {
            let block = Block(kind: .text, text: "#" + tag, sortIndex: (blocks.last?.sortIndex ?? 0) + 1)
            context.insert(block)
            block.page = page
        }
        page.touch()
        save()
    }

    /// Toglie "#tag" dal testo della pagina; una riga che conteneva solo tag e resta vuota sparisce.
    func removeHashtag(_ tag: String, from page: Page) {
        for block in page.sortedBlocks {
            let ns = block.text as NSString
            let matches = Hashtags.regex.matches(in: block.text, range: NSRange(location: 0, length: ns.length))
                .filter { ns.substring(with: $0.range(at: 1)).lowercased() == tag }
            guard !matches.isEmpty else { continue }
            var text = block.text
            var runs = block.runs
            for match in matches.reversed() {
                var range = match.range
                if range.location > 0, (text as NSString).substring(with: NSRange(location: range.location - 1, length: 1)) == " " {
                    range = NSRange(location: range.location - 1, length: range.length + 1)
                }
                text = (text as NSString).replacingCharacters(in: range, with: "")
                runs = runs.removing(range)
            }
            if text.trimmingCharacters(in: .whitespaces).isEmpty, block.kind == .text, Hashtags.isTagLine(block.text) {
                context.delete(block)
            } else {
                block.text = text
                block.runs = runs
            }
        }
        page.touch()
        save()
    }
}

/// Fila di cerchi colorati cliccabili, come nel menu del Finder.
struct ColorTagRow: View {
    let page: Page
    @State private var hovered: ColorTag?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                ForEach(ColorTag.allCases) { tag in
                    let on = page.colorTags.contains(tag)
                    Button { page.toggle(tag) } label: {
                        Circle().fill(tag.color)
                            .frame(width: 16, height: 16)
                            .overlay {
                                if on {
                                    Image(systemName: hovered == tag ? "xmark" : "checkmark")
                                        .font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                                } else if hovered == tag {
                                    Image(systemName: "plus").font(.system(size: 8, weight: .heavy)).foregroundStyle(.white)
                                }
                            }
                            .overlay(Circle().strokeBorder(.white.opacity(hovered == tag ? 0.55 : 0), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .onHover { hovered = $0 ? tag : (hovered == tag ? nil : hovered) }
                    .help(tag.name)
                }
            }
            Text(hovered.map { (page.colorTags.contains($0) ? "Rimuovi tag “" : "Aggiungi tag “") + $0.name + "”" } ?? "Tag…")
                .font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
        }
    }
}

/// Sezione "Tag" in fondo alla barra laterale, come in Note.
struct SidebarTagsSection: View {
    @Environment(Workspace.self) private var workspace

    var body: some View {
        let hashtags = workspace.allHashtags()
        if !hashtags.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "Tag")
                SidebarChipFlow(spacing: 6) {
                    chip { Text("Tutti i tag") } action: { workspace.isSearchPresented = true }
                    ForEach(hashtags, id: \.tag) { item in
                        chip { Text("#" + item.tag) } action: { workspace.searchTagSeed = item.tag; workspace.isSearchPresented = true }
                    }
                }
                .padding(.horizontal, 6)
            }
        }
    }

    private func chip<Label: View>(@ViewBuilder _ label: () -> Label, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label()
                .font(.system(size: 13))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 9).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.chip))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Disposizione a capo automatico per le pillole dei tag.
struct SidebarChipFlow: Layout {
    var spacing: CGFloat = 6
    /// Spazio tra una riga e l'altra; senza, lo stesso che c'è tra gli elementi.
    var lineSpacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 240
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += row + (lineSpacing ?? spacing); row = 0 }
            x += size.width + spacing
            row = max(row, size.height)
        }
        return CGSize(width: width, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += row + (lineSpacing ?? spacing); row = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            row = max(row, size.height)
        }
    }
}

/// Pillola di un #tag (ricerca, pagina).
struct HashtagChip: View {
    let tag: String
    var selected = false

    var body: some View {
        let tint = Color(Palette.hashtag)
        Text("#" + tag)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(selected ? Color.black.opacity(0.85) : tint)
            .padding(.horizontal, 6).frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(selected ? tint : tint.opacity(0.16)))
    }
}

/// Tag di un colore come pillola: pallino e nome.
struct ColorTagChip: View {
    let tag: ColorTag

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(tag.color).frame(width: 8, height: 8)
            Text(tag.name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 7).frame(height: 20)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(tag.color.opacity(0.14)))
    }
}

/// Tag in cima alla pagina, sotto il titolo: si aggiungono con "+" o scrivendo "#nome" nella descrizione,
/// si tolgono con la "x" che compare passando sopra al tag.
struct PageDetailsView<Lead: View>: View {
    let page: Page
    let workspace: Workspace
    var showAdd = true
    /// Materia e stato di studio: vanno a capo insieme ai tag quando la pagina è stretta.
    @ViewBuilder let lead: Lead

    @State private var adding = false
    @State private var draft = ""
    @State private var hovered: String?
    @FocusState private var focused: Bool

    var body: some View {
        let hashtags = page.hashtags
        if !hashtags.isEmpty || showAdd || adding || Lead.self != EmptyView.self {
            SidebarChipFlow(spacing: 12, lineSpacing: 2) {
                lead
                ForEach(hashtags.prefix(30), id: \.self) { tag in
                    HStack(spacing: 2) {
                        Text("#" + tag).font(Look.detail).foregroundStyle(.secondary).frame(height: 22)
                        if hovered == tag {
                            Button { workspace.removeHashtag(tag, from: page) } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                            }
                            .buttonStyle(.plain).help("Togli il tag")
                        }
                    }
                    .onHover { hovered = $0 ? tag : (hovered == tag ? nil : hovered) }
                    .contextMenu {
                        Button("Togli #\(tag)", systemImage: "xmark") { workspace.removeHashtag(tag, from: page) }
                    }
                }
                if adding {
                    HStack(spacing: 2) {
                        Text("#").font(.system(size: 12, weight: .medium)).foregroundStyle(Color(Palette.hashtag))
                        TextField("tag", text: $draft)
                            .textFieldStyle(.plain).font(.system(size: 12, weight: .medium))
                            .frame(width: 110).focused($focused)
                            .onSubmit { commit(keepOpen: true) }
                            .onExitCommand { adding = false; draft = "" }
                    }
                    .padding(.horizontal, 6).frame(height: 20)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(Palette.hashtag).opacity(0.16)))
                    .popover(isPresented: Binding(get: { adding && !suggestions.isEmpty }, set: { _ in }), arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(suggestions, id: \.self) { tag in
                                Button { draft = tag; commit(keepOpen: false) } label: {
                                    HStack { HashtagChip(tag: tag); Spacer() }
                                        .padding(.horizontal, 8).frame(height: 28).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).hoverBackground(cornerRadius: 6)
                            }
                        }
                        .padding(6).frame(width: 200)
                    }
                } else if showAdd {
                    Button { adding = true; DispatchQueue.main.async { focused = true } } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus").font(.system(size: 10, weight: .semibold))
                            Text(hashtags.isEmpty ? "Aggiungi tag" : "Tag").font(Look.detail)
                        }
                        .foregroundStyle(Theme.tertiaryText)
                        .frame(height: 22).contentShape(.rect)
                    }
                    .buttonStyle(.plain).help("Aggiungi un tag alla pagina")
                }
            }
            .onChange(of: focused) { _, now in if !now, adding { commit(keepOpen: false) } }
        }
    }

    /// Tag già usati in altre pagine che iniziano con quanto scritto.
    private var suggestions: [String] {
        let q = Self.clean(draft)
        let mine = Set(page.hashtags)
        return workspace.allHashtags().map(\.tag)
            .filter { !mine.contains($0) && (q.isEmpty || $0.hasPrefix(q)) && $0 != q }
            .prefix(6).map { $0 }
    }

    static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: " ", with: "-")
            .lowercased()
    }

    private func commit(keepOpen: Bool) {
        let tag = Self.clean(draft)
        draft = ""
        if !tag.isEmpty, tag.first?.isLetter == true, !page.hashtags.contains(tag) {
            workspace.addHashtag(tag, to: page)
        }
        if !keepOpen { adding = false } else { DispatchQueue.main.async { focused = true } }
    }
}
#endif
