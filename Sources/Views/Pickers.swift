import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum EmojiCatalog {
    static let categories: [(String, [String])] = [
        ("Frequenti", ["📝", "📄", "📚", "✅", "💡", "🚀", "⭐️", "📌", "🎯", "🗂️", "📅", "💼", "🏠", "❤️", "🔥", "✨"]),
        ("Faccine e persone", ["😀", "😃", "😄", "😁", "😆", "😅", "😂", "🙂", "😉", "😊", "😇", "🥰", "😍", "🤩", "😘", "😋", "😎", "🤓", "🧐", "🤔", "🤗", "🤫", "😴", "🥳", "😤", "😭", "😱", "🤯", "🙃", "👋", "👍", "👎", "👏", "🙌", "🤝", "🙏", "💪", "🧠", "👀", "👶", "🧑‍💻", "🧑‍🎓", "🧑‍🍳", "🧑‍🎨"]),
        ("Animali e natura", ["🐶", "🐱", "🐭", "🐰", "🦊", "🐻", "🐼", "🐨", "🐯", "🦁", "🐮", "🐷", "🐸", "🐵", "🐔", "🐧", "🐦", "🦉", "🦋", "🐝", "🐢", "🐙", "🐬", "🐳", "🌵", "🌲", "🌴", "🌱", "🍀", "🍁", "🌸", "🌻", "🌹", "🌈", "☀️", "🌙", "⭐️", "⚡️", "❄️", "🌊"]),
        ("Cibo e bevande", ["🍎", "🍊", "🍋", "🍌", "🍉", "🍇", "🍓", "🍒", "🍑", "🥑", "🥕", "🌽", "🍅", "🥐", "🍞", "🧀", "🍳", "🍔", "🍟", "🍕", "🌮", "🍝", "🍣", "🍜", "🍰", "🧁", "🍪", "🍫", "🍿", "☕️", "🍵", "🧃", "🍷", "🍺"]),
        ("Attività", ["⚽️", "🏀", "🏈", "⚾️", "🎾", "🏐", "🏓", "🏸", "🥊", "🚴", "🏊", "🧘", "🏃", "🎨", "🎬", "🎤", "🎧", "🎼", "🎹", "🎸", "🎮", "🎲", "🧩", "🎯", "🏆", "🥇", "🎟️", "🎭"]),
        ("Viaggi e luoghi", ["🚗", "🚕", "🚌", "🚲", "🛵", "🚂", "✈️", "🚀", "🛳️", "⛵️", "🗺️", "🧭", "🏔️", "🏕️", "🏖️", "🏝️", "🏙️", "🌆", "🏛️", "🏰", "🗼", "🗽", "⛩️", "🎡", "🏡", "🏢", "🏫", "🏥"]),
        ("Oggetti", ["⌚️", "📱", "💻", "⌨️", "🖥️", "🖨️", "🖱️", "💾", "📷", "🎥", "📺", "📻", "⏰", "🔋", "🔌", "💡", "🔦", "🕯️", "💰", "💳", "💎", "🔧", "🔨", "⚙️", "🧲", "🔬", "🔭", "💊", "🧪", "🛒", "🎁", "📦", "✉️", "📮", "📝", "✏️", "🖊️", "📎", "📏", "✂️", "🗃️", "🗄️", "🔒", "🔑"]),
        ("Simboli", ["❤️", "🧡", "💛", "💚", "💙", "💜", "🖤", "🤍", "💔", "❣️", "💯", "✅", "☑️", "✔️", "❌", "⭕️", "❗️", "❓", "⚠️", "🚫", "♻️", "🔴", "🟠", "🟡", "🟢", "🔵", "🟣", "⚫️", "⚪️", "🔶", "🔷", "➡️", "⬅️", "⬆️", "⬇️", "🔁", "➕", "➖", "💬", "💭"]),
    ]

    static var all: [String] { categories.flatMap(\.1) }
    static func random() -> String { all.randomElement() ?? "📄" }
}

struct EmojiPicker: View {
    var onPick: (String) -> Void
    var onRemove: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    private let columns = Array(repeating: GridItem(.fixed(32), spacing: 2), count: 12)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text("Emoji")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(alignment: .bottom) { Rectangle().fill(Theme.text).frame(height: 2) }
                Spacer()
                Button("Casuale") {
                    onPick(EmojiCatalog.random())
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Theme.secondaryText)
                .padding(.horizontal, 6).padding(.vertical, 3)
                .hoverBackground()
                if let onRemove {
                    Button("Rimuovi") {
                        onRemove()
                        dismiss()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .hoverBackground()
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 6)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(EmojiCatalog.categories, id: \.0) { name, emojis in
                        Text(name)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.secondaryText)
                            .padding(.top, 6)
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 2) {
                            ForEach(Array(emojis.enumerated()), id: \.offset) { _, emoji in
                                Button {
                                    onPick(emoji)
                                    dismiss()
                                } label: {
                                    Text(emoji)
                                        .font(.system(size: 22))
                                        .frame(width: 32, height: 32)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .hoverBackground()
                            }
                        }
                    }
                }
                .padding(10)
            }
        }
        .frame(width: 420, height: 360)
    }
}

/// Icona cliccabile che apre il selettore delle icone di Apple.
struct EmojiButton: View {
    let emoji: String
    var size: CGFloat = 20
    var onChange: (String) -> Void
    @State private var showPicker = false

    var body: some View {
        Button { showPicker = true } label: {
            IconView(PageIcon.symbol(emoji) == nil ? "sf:lightbulb:yellow" : emoji)
                .font(.system(size: size - 3))
                .frame(width: size + 6, height: size + 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverBackground()
        .popover(isPresented: $showPicker, arrowEdge: .bottom) {
            IconPicker(onPick: onChange)
        }
    }
}

// MARK: - Icone di pagina: emoji oppure icone Apple (SF Symbols)

extension PageIcon {
    static func color(_ id: String) -> Color {
        if let option = TextColorOption.all.first(where: { $0.id == id }) { return Color(option.text) }
        return Theme.secondaryText
    }

}

/// Mostra l'icona di una pagina: emoji come testo, icona Apple come immagine colorata.
/// Il modificatore .font() esterno vale per entrambe.
struct IconView: View {
    let icon: String
    init(_ icon: String) { self.icon = icon }

    var body: some View {
        if let image = PageIcon.image(icon) {
            // Immagine scelta dall'utente: grande quanto un simbolo della stessa dimensione.
            Image(systemName: "square.fill").hidden()
                .overlay {
                    Image(nsImage: image).resizable().scaledToFill()
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
        } else if let sf = PageIcon.symbol(icon) {
            Image(systemName: sf.name).foregroundStyle(PageIcon.color(sf.color))
        } else {
            // Niente emoji: senza un'icona di Apple si mostra il foglio.
            Image(systemName: "doc.text").foregroundStyle(Theme.secondaryText)
        }
    }
}

/// Icona di una pagina senza icona scelta, come in Notion:
/// pagina vuota = foglio vuoto, pagina con contenuto = foglio scritto, database = tabella dati, cartella = cartella.
struct PageGlyph: View {
    let page: Page
    var size: CGFloat = 14

    var body: some View {
        if !page.icon.isEmpty {
            IconView(page.icon).font(.system(size: size + 1))
        } else {
            Image(systemName: Self.symbol(for: page))
                .font(.system(size: size))
                .foregroundStyle(page.isFolder ? Theme.accent : Theme.secondaryText)
        }
    }

    static func symbol(for page: Page) -> String {
        if page.isFolder { return "folder" }
        if page.isDatabase { return "cylinder.split.1x2" }
        let empty = page.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (page.children ?? []).isEmpty
        return empty ? "doc" : "doc.text"
    }
}

/// Selettore come in Notion: schede Emoji e Icone, ricerca, Casuale e Rimuovi.
struct IconPicker: View {
    var onPick: (String) -> Void
    var onRemove: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 1
    @State private var query = ""
    @State private var color = "gray"

    private let emojiColumns = [GridItem(.adaptive(minimum: 34, maximum: 40), spacing: 2)]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text("Icona").font(.system(size: 15, weight: .bold)).padding(.vertical, 6)
                Spacer()
                Button("Immagine…") {
                    if let icon = PageIcon.chooseImage() { onPick(icon); dismiss() }
                }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.small)
                .help("Usa una tua immagine come icona")
                if let onRemove {
                    Button("Rimuovi") { onRemove(); dismiss() }
                        .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.small)
                }
            }
            .padding(.horizontal, 14).padding(.top, 10)
            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                    TextField("Filtra…", text: $query).textFieldStyle(.plain).font(.system(size: 13))
                }
                .padding(.horizontal, 10).frame(height: 28)
                .background(Capsule().fill(Color(nsColor: .quaternarySystemFill)))
                Button { pickRandom() } label: {
                    Image(systemName: "shuffle").font(.system(size: 12)).frame(width: 28, height: 28)
                }
                .buttonStyle(.plain).foregroundStyle(Theme.secondaryText).hoverBackground().help("Casuale")
            }
            .padding(.horizontal, 12).padding(.top, 10)
            // Colori come nel selettore di icone di Promemoria: una fila di pallini.
            HStack(spacing: 8) {
                ForEach(PageIcon.colors, id: \.self) { c in
                    Button { color = c } label: {
                        Circle().fill(PageIcon.color(c)).frame(width: 20, height: 20)
                            .padding(3)
                            .overlay(Circle().strokeBorder(color == c ? PageIcon.color(c) : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .help(TextColorOption.all.first { $0.id == c }?.label ?? c)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            Divider().opacity(0.6)
            ScrollView {
                if tab == 0 { emojiGrid } else { symbolGrid }
            }
        }
        .frame(width: 460, height: 400)
    }

    private func tabButton(_ title: String, _ index: Int) -> some View {
        Button { tab = index } label: {
            Text(title).font(.system(size: 13, weight: .medium))
                .foregroundStyle(tab == index ? Theme.text : Theme.secondaryText)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .overlay(alignment: .bottom) { if tab == index { Rectangle().fill(Theme.text).frame(height: 2) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emojiGrid: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(EmojiCatalog.categories, id: \.0) { name, emojis in
                let shown = query.isEmpty ? emojis : emojis.filter { EmojiNames.matches($0, query) }
                if !shown.isEmpty {
                    Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondaryText).padding(.top, 4)
                    LazyVGrid(columns: emojiColumns, alignment: .leading, spacing: 2) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, emoji in
                            Button { onPick(emoji); dismiss() } label: {
                                Text(emoji).font(.system(size: 22)).frame(width: 32, height: 32).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).hoverBackground()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 10)
    }

    private var symbolGrid: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(PageIcon.symbols, id: \.0) { name, symbols in
                let shown = query.isEmpty ? symbols : symbols.filter { $0.localizedCaseInsensitiveContains(query) }
                if !shown.isEmpty {
                    Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondaryText).padding(.top, 4)
                    LazyVGrid(columns: emojiColumns, alignment: .leading, spacing: 2) {
                        ForEach(shown, id: \.self) { symbol in
                            Button { onPick(PageIcon.make(symbol, color: color)); dismiss() } label: {
                                Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(PageIcon.color(color))
                                    .frame(width: 32, height: 32).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).hoverBackground().help(symbol)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 10).padding(.bottom, 10)
    }

    private func pickRandom() {
        if tab == 0 { onPick(EmojiCatalog.random()) }
        else { onPick(PageIcon.make(PageIcon.symbols.flatMap(\.1).randomElement() ?? "doc", color: color)) }
        dismiss()
    }
}

extension PageIcon {
    nonisolated(unsafe) private static var imageCache: [Int: NSImage] = [:]

    /// Icona da immagine: "img:" seguito dal PNG in base64 (128 × 128 pixel).
    static func image(_ icon: String) -> NSImage? {
        guard icon.hasPrefix("img:") else { return nil }
        let key = icon.hashValue
        if let hit = imageCache[key] { return hit }
        guard let data = Data(base64Encoded: String(icon.dropFirst(4))), let image = NSImage(data: data) else { return nil }
        imageCache[key] = image
        return image
    }

    /// Chiede un'immagine, la ritaglia quadrata al centro e la rimpicciolisce per usarla come icona.
    static func chooseImage() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let source = NSImage(contentsOf: url) else { return nil }
        let side: CGFloat = 128
        let size = source.size
        let scale = side / max(1, min(size.width, size.height))
        let drawn = NSSize(width: size.width * scale, height: size.height * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side), pixelsHigh: Int(side), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        source.draw(in: NSRect(x: (side - drawn.width) / 2, y: (side - drawn.height) / 2, width: drawn.width, height: drawn.height))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return "img:" + png.base64EncodedString()
    }
}
