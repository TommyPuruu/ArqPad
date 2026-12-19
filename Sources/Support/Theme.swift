import SwiftUI
#if os(macOS)
import AppKit
#endif

extension PlatformColor {
    /// Colore che cambia automaticamente fra tema chiaro e scuro.
    static func dynamic(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> PlatformColor {
        #if os(macOS)
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: dark, alpha: darkAlpha)
                : NSColor(hex: light, alpha: lightAlpha)
        }
        #else
        return UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: dark, alpha: darkAlpha)
                : UIColor(hex: light, alpha: lightAlpha)
        }
        #endif
    }
}

extension Color {
    init(_ platform: PlatformColor) {
        #if os(macOS)
        self.init(nsColor: platform)
        #else
        self.init(uiColor: platform)
        #endif
    }
}

/// Solo colori di sistema Apple (HIG): si adattano da soli a chiaro, scuro, contrasto elevato e trasparenza.
enum Palette {
    static let background = NSColor.textBackgroundColor
    static let sidebar = NSColor.windowBackgroundColor
    /// Colonna elenco delle pagine, come la colonna delle note.
    static let listColumn = NSColor.controlBackgroundColor
    static let text = NSColor.labelColor
    static let secondaryText = NSColor.secondaryLabelColor
    static let tertiaryText = NSColor.tertiaryLabelColor
    static let placeholder = NSColor.placeholderTextColor
    static let hover = NSColor.quaternarySystemFill
    static let selected = NSColor.tertiarySystemFill
    static let divider = NSColor.separatorColor
    static let codeBackground = NSColor.quinarySystemFill
    static let calloutBackground = NSColor.quaternarySystemFill
    /// Colore del tema: "Multicolore" è il giallo di Note, oppure un colore di sistema scelto in Impostazioni.
    nonisolated static var accent: NSColor { ThemeColor.current.nsColor }
    static let popover = NSColor.windowBackgroundColor
    static let chip = NSColor.tertiarySystemFill
    /// Colore dei #tag, come in Note.
    nonisolated static var hashtag: NSColor {
        NSColor(name: nil) { appearance in
            var c = ThemeColor.current.nsColor
            appearance.performAsCurrentDrawingAppearance { c = ThemeColor.current.nsColor.usingColorSpace(.sRGB) ?? c }
            return c
        }
    }
}

/// Colori del tema, come in Impostazioni di Sistema → Aspetto → Colore.
nonisolated enum ThemeColor: String, CaseIterable, Identifiable {
    case multicolor, blue, purple, pink, red, orange, yellow, green, graphite
    var id: String { rawValue }

    static let key = "themeColor"
    static var current: ThemeColor { ThemeColor(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .multicolor }

    /// Giallo di Note, letto dal suo catalogo di colori (Accent, sRGB 0.988 0.722 0.153).
    static let notesYellow = NSColor(srgbRed: 0.988, green: 0.722, blue: 0.153, alpha: 1)

    var nsColor: NSColor {
        switch self {
        case .multicolor: Self.notesYellow
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .pink: .systemPink
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .graphite: .systemGray
        }
    }

    var name: String {
        switch self {
        case .multicolor: "Multicolore"
        case .blue: "Blu"
        case .purple: "Viola"
        case .pink: "Rosa"
        case .red: "Rosso"
        case .orange: "Arancione"
        case .yellow: "Giallo"
        case .green: "Verde"
        case .graphite: "Grafite"
        }
    }

    /// Testo leggibile sopra il colore pieno (nero sui colori chiari, bianco sugli altri).
    var onColor: NSColor { [.multicolor, .yellow].contains(self) ? .black.withAlphaComponent(0.85) : .white }
}

enum Theme {
    static let background = Color(Palette.background)
    static let sidebar = Color(Palette.sidebar)
    static let listColumn = Color(Palette.listColumn)
    static let text = Color(Palette.text)
    static let secondaryText = Color(Palette.secondaryText)
    static let tertiaryText = Color(Palette.tertiaryText)
    static let placeholder = Color(Palette.placeholder)
    static let hover = Color(Palette.hover)
    static let selected = Color(Palette.selected)
    static let divider = Color(Palette.divider)
    static let codeBackground = Color(Palette.codeBackground)
    static let calloutBackground = Color(Palette.calloutBackground)
    static var accent: Color { Color(Palette.accent) }
    static let popover = Color(Palette.popover)
    static let chip = Color(Palette.chip)
    static var onAccent: Color { Color(ThemeColor.current.onColor) }
}


/// Sfondo leggero al passaggio del mouse, tipico dei pulsanti "fantasma".
struct HoverBackground: ViewModifier {
    var cornerRadius: CGFloat = 4
    var isActive: Bool = false
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(isActive ? Theme.selected : (hovering ? Theme.hover : .clear))
            )
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverBackground(cornerRadius: CGFloat = 6, isActive: Bool = false) -> some View {
        modifier(HoverBackground(cornerRadius: cornerRadius, isActive: isActive))
    }

    /// Pannello fluttuante di macOS 26: vetro con angoli continui e ombra morbida.
    func glassPanel(cornerRadius: CGFloat = 16) -> some View {
        self
            .glassEffect(.regular, in: .rect(cornerRadius: cornerRadius, style: .continuous))
            .shadow(color: .black.opacity(0.16), radius: 18, y: 8)
    }

    /// Riga di un menu o di un elenco: evidenziata con la tinta dell'app, come in Note.
    func menuRowBackground(_ selected: Bool) -> some View {
        background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Theme.accent.opacity(0.28) : .clear))
    }
}

/// Pulsante icona piccolo e senza bordo.
struct GhostIconButton: View {
    let systemName: String
    var size: CGFloat = 14
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(Theme.secondaryText)
                .frame(width: size + 12, height: size + 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverBackground()
        .help(help)
    }
}
