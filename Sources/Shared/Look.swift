import SwiftUI

// Lo stile comune di Mac e iPad, sul modello di Note: fondo pulito, righe con una linea sottile, un solo accento.
// - Il giallo (o il colore del tema sul Mac) indica selezione e comando principale.
// - Il colore della materia sta solo sulla sua icona; il rosso solo su "Non capito".
// - Sull'iPad caratteri di sistema, che seguono la dimensione del testo, e bersagli da 44 punti.

enum Look {
    // MARK: Colori

    /// Riempimento del comando principale: sopra va `onAccent`.
    static var accent: Color {
        #if os(macOS)
        Theme.accent
        #else
        ShareLook.accent
        #endif
    }

    static var onAccent: Color {
        #if os(macOS)
        Theme.onAccent
        #else
        ShareLook.onAccent
        #endif
    }

    /// Riga selezionata: l'accento chiaro, con il testo che resta del suo colore.
    static var selection: Color { accent.opacity(0.30) }

    static var paper: Color {
        #if os(macOS)
        Theme.background
        #else
        Color(uiColor: .systemBackground)
        #endif
    }

    // MARK: Caratteri

    #if os(macOS)
    static let screenTitle = Font.system(size: 30, weight: .bold)
    static let section = Font.system(size: 19, weight: .bold)
    static let lead = Font.system(size: 18)
    static let row = Font.system(size: 16, weight: .semibold)
    static let body = Font.system(size: 14.5)
    static let detail = Font.system(size: 13)
    static let sideRow = Font.system(size: 13.5)
    static let sideHeader = Font.system(size: 12, weight: .semibold)
    #else
    static let screenTitle = Font.largeTitle.bold()
    static let section = Font.title2.bold()
    static let lead = Font.title3
    static let row = Font.headline
    static let body = Font.body
    static let detail = Font.subheadline
    static let sideRow = Font.body
    static let sideHeader = Font.subheadline.weight(.semibold)
    #endif

    // MARK: Spazi

    #if os(macOS)
    /// Lato minimo di ciò che si tocca o si clicca.
    static let target: CGFloat = 28
    static let rowHeight: CGFloat = 60
    static let margin: CGFloat = 48
    static let sideRowHeight: CGFloat = 31
    static let sideRadius: CGFloat = 9
    #else
    static let target: CGFloat = 44
    static let rowHeight: CGFloat = 68
    static let margin: CGFloat = 28
    static let sideRowHeight: CGFloat = 46
    static let sideRadius: CGFloat = 14
    #endif
    /// Larghezza delle schermate a elenco: le righe restano leggibili anche a tutto schermo.
    static let column: CGFloat = 700
}

/// Il comando principale di una schermata: uno solo, a capsula, pieno.
struct MainActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Look.body.weight(.semibold))
            .foregroundStyle(Look.onAccent)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 17)
            .frame(height: Look.target)
            .background(Look.accent, in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.capsule)
    }
}

/// Icona secondaria senza bordo, con un bersaglio comodo.
struct QuietIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(Look.lead.weight(.medium)).imageScale(.small)
            .foregroundStyle(.secondary)
            .frame(width: Look.target, height: Look.target)
            .contentShape(.rect)
    }
}

extension View {
    /// L'icona (non il suo bersaglio, che è più largo) finisce sul bordo destro della colonna, come il testo e i pulsanti.
    func flushTrailing() -> some View {
        #if os(macOS)
        padding(.trailing, -6)
        #else
        padding(.trailing, -13)
        #endif
    }

    /// Sul Mac la riga sotto il puntatore si accende appena; sull'iPad non cambia niente.
    func rowHover() -> some View {
        #if os(macOS)
        modifier(RowHover())
        #else
        self
        #endif
    }
}

#if os(macOS)
private struct RowHover: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: Look.sideRadius, style: .continuous)
                    .fill(hovering ? Theme.hover : .clear)
                    .padding(.horizontal, -10)
            }
            .onHover { hovering = $0 }
    }
}
#endif

extension TopicStatus {
    /// Un segno diverso per ogni stato: si capisce anche senza colore.
    var symbol: String {
        switch self {
        case .toStudy: "circle"
        case .studied: "circle.lefthalf.filled"
        case .notUnderstood: "questionmark.circle"
        case .mastered: "checkmark.circle.fill"
        }
    }

    /// Ordine in cui si mostrano nei menu.
    static let ordered: [TopicStatus] = [.toStudy, .notUnderstood, .studied, .mastered]
}

/// Il segno dello stato, che apre il menu per cambiarlo.
struct TopicMark: View {
    let page: Page
    let set: (TopicStatus) -> Void

    var body: some View {
        Menu {
            Picker("Stato", selection: Binding(get: { page.topicStatus }, set: set)) {
                ForEach(TopicStatus.ordered) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            Image(systemName: page.topicStatus.symbol)
                .font(Look.body)
                .foregroundStyle(page.topicStatus == .notUnderstood ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .frame(width: 26, height: Look.target)
                .contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Stato dell'argomento: \(page.topicStatus.title)")
        .accessibilityLabel("Stato di \(page.displayTitle): \(page.topicStatus.title)")
    }
}
