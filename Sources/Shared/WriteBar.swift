import SwiftUI

// La barra di scrittura di Mac e iPad: una capsula di vetro in basso, con il pannello del formato che si apre sopra.
// Qui c'è solo l'aspetto; ogni piattaforma le passa i comandi del suo editor.

/// Lo stile del testo dove sta il cursore: accende i pulsanti giusti del pannello.
struct FormatState: Equatable {
    var kind: BlockKind?
    /// nil quando nessun testo è attivo: grassetto, corsivo e colori non hanno dove andare.
    var inline: InlineFormat?
}

struct FormatActions {
    let kind: (BlockKind) -> Void
    let toggle: (WritableKeyPath<InlineFormat, Bool>) -> Void
    /// nil toglie il colore.
    let color: (String?) -> Void
}

enum WriteBarSize {
    #if os(macOS)
    static let hit: CGFloat = 36
    static let icon: CGFloat = 15
    static let bottom: CGFloat = 16
    #else
    static let hit: CGFloat = 50
    static let icon: CGFloat = 20
    static let bottom: CGFloat = 14
    #endif
    /// Spazio che la barra occupa in fondo alla pagina: il testo può scorrere sopra di lei.
    static let reserved: CGFloat = hit + bottom + 12
}

/// Un simbolo della barra, con un bersaglio comodo; acceso ha il fondo dell'accento chiaro.
struct WriteBarIcon: View {
    let symbol: String
    var isOn = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: WriteBarSize.icon, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: WriteBarSize.hit, height: WriteBarSize.hit)
            .background { if isOn { Capsule().fill(Look.selection).padding(.vertical, 4) } }
            .contentShape(.rect)
    }
}

struct WriteBarButton: View {
    let title: String
    let symbol: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) { WriteBarIcon(symbol: symbol, isOn: isOn) }
            .buttonStyle(.plain)
            .help(title)
            .accessibilityLabel(title)
            .accessibilityIdentifier("barra-" + title)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Una scelta scritta a parole nei pannelli sopra la barra: quella attiva ha il fondo dell'accento chiaro.
struct WriteBarWord: View {
    let title: String
    var font: Font = Look.body
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(font)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 12)
                .frame(minWidth: WriteBarSize.hit - 4).frame(height: WriteBarSize.hit - 4)
                .background(isOn ? Look.selection : .clear, in: .capsule)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct WriteBarRule: View {
    var body: some View {
        Capsule().fill(.primary.opacity(0.14)).frame(width: 1, height: WriteBarSize.hit * 0.44).padding(.horizontal, 5)
    }
}

/// Il pannello di vetro che si apre dalla barra: formato del testo, stile degli elementi della tela.
struct WriteBarPanel<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        FittingScroll { content }
            .padding(10)
            .glassEffect(.regular, in: .rect(cornerRadius: 24, style: .continuous))
    }
}

/// Una riga dei pannelli: il nome e le sue scelte.
struct BarPanelRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @Environment(\.barIsNarrow) private var narrow

    var body: some View {
        // Senza spazio il nome della riga va sopra le scelte, che così restano tutte in vista.
        let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 2))
        layout {
            Text(title).font(Look.detail).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                .frame(minWidth: 92, alignment: .leading)
                .padding(.leading, narrow ? 4 : 0).padding(.top, narrow ? 4 : 0)
                .accessibilityHidden(true)
            HStack(spacing: 2) { content }
        }
        .padding(.leading, narrow ? 0 : 8)
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// La capsula di vetro, con il pannello sopra e un eventuale comando staccato accanto (la penna dell'iPad).
struct WriteBarShell<Panel: View, Tools: View, Side: View>: View {
    let showPanel: Bool
    /// Falso se gli strumenti pensano da soli a scorrere.
    var scrolls = true
    @ViewBuilder let panel: Panel
    @ViewBuilder let tools: Tools
    @ViewBuilder let side: Side

    var body: some View {
        GlassEffectContainer(spacing: 8) {
            VStack(spacing: 10) {
                if showPanel {
                    WriteBarPanel { panel }
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                }
                HStack(spacing: 10) {
                    Group { if scrolls { FittingScroll { HStack(spacing: 0) { tools } } } else { tools } }
                        .clipShape(.capsule)
                        .padding(.horizontal, 6)
                        .glassEffect(.regular.interactive(), in: .capsule)
                    side
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, WriteBarSize.bottom)
    }
}

/// Largo quanto il contenuto; se lo spazio non basta (due app affiancate, tanti strumenti) scorre di lato.
/// Non usa ViewThatFits: dentro il vetro, sull'iPad, il contenuto finiva fuori posto.
struct FittingScroll<Content: View>: View {
    var vertical = false
    @ViewBuilder let content: Content
    @State private var size: CGSize?

    var body: some View {
        ScrollView(vertical ? .vertical : .horizontal) {
            content.fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: vertical ? .vertical : .horizontal)
        .frame(maxWidth: vertical ? nil : size?.width ?? .infinity, maxHeight: vertical ? size?.height ?? .infinity : nil)
        .frame(width: vertical ? size?.width : nil, height: vertical ? nil : size?.height)
    }
}

/// Il pannello "Aa": stile del paragrafo, stile dei caratteri ed elenchi, colore.
struct WriteFormatPanel: View {
    let state: FormatState
    let actions: FormatActions

    private static let paragraphs: [(kind: BlockKind, title: String, size: CGFloat, weight: Font.Weight)] = [
        (.heading1, "Titolo", 19, .bold), (.heading2, "Intestazione", 16, .semibold),
        (.heading3, "Sottotitolo", 14, .semibold), (.text, "Corpo", 14, .regular),
    ]
    private static let marks: [(symbol: String, title: String, path: WritableKeyPath<InlineFormat, Bool>)] = [
        ("bold", "Grassetto", \.bold), ("italic", "Corsivo", \.italic),
        ("underline", "Sottolineato", \.underline), ("strikethrough", "Barrato", \.strike),
    ]
    private static let blocks: [(symbol: String, title: String, kind: BlockKind)] = [
        ("list.bullet", "Elenco puntato", .bullet), ("list.number", "Elenco numerato", .numbered),
        ("text.quote", "Citazione", .quote), ("chevron.left.forwardslash.chevron.right", "Monospaziato", .code),
    ]

    #if os(macOS)
    private let scale: CGFloat = 0.95
    #else
    private let scale: CGFloat = 1.15
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) {
                ForEach(Self.paragraphs, id: \.kind) { item in
                    WriteBarWord(title: item.title, font: .system(size: item.size * scale, weight: item.weight), isOn: state.kind == item.kind) {
                        actions.kind(item.kind)
                    }
                }
            }
            HStack(spacing: 0) {
                ForEach(Self.marks, id: \.title) { mark in
                    WriteBarButton(title: mark.title, symbol: mark.symbol, isOn: state.inline?[keyPath: mark.path] == true) {
                        actions.toggle(mark.path)
                    }
                }
                .disabled(state.inline == nil).opacity(state.inline == nil ? 0.35 : 1)
                WriteBarRule()
                ForEach(Self.blocks, id: \.kind) { item in
                    WriteBarButton(title: item.title, symbol: item.symbol, isOn: state.kind == item.kind) {
                        // Lo stesso pulsante accende e spegne l'elenco.
                        actions.kind(state.kind == item.kind ? .text : item.kind)
                    }
                }
            }
            colors
        }
    }

    private var colors: some View {
        let current = TextColorOption.parts(state.inline?.color)
        let active = current.text?.id ?? current.background?.id
        return HStack(spacing: 0) {
            swatch(title: "Nessun colore", isOn: state.inline != nil && active == nil) {
                Image(systemName: "circle.slash").font(.system(size: WriteBarSize.icon + 3)).foregroundStyle(.secondary)
            } action: { actions.color(nil) }
            ForEach(TextColorOption.all) { option in
                swatch(title: option.label, isOn: active == option.id) {
                    Circle().fill(Color(option.text)).frame(width: WriteBarSize.icon + 3, height: WriteBarSize.icon + 3)
                } action: { actions.color(active == option.id ? nil : option.id) }
            }
        }
        .disabled(state.inline == nil).opacity(state.inline == nil ? 0.35 : 1)
    }

    private func swatch(title: String, isOn: Bool, @ViewBuilder label: () -> some View, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label()
                .padding(4)
                .overlay { Circle().strokeBorder(isOn ? Color.primary.opacity(0.7) : .clear, lineWidth: 2) }
                .frame(width: WriteBarSize.hit * 0.88, height: WriteBarSize.hit - 4)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityIdentifier("barra-" + title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
