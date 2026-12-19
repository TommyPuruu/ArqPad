#if os(macOS)
import AppKit
import SwiftUI

/// Elementi comuni dei pannelli del database, nello stile di Impostazioni di Sistema:
/// gruppi arrotondati, icone colorate in un quadratino, separatori rientrati.
struct SettingsIcon: View {
    let symbol: String
    let color: NSColor

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color(nsColor: color).gradient))
    }
}

struct PanelGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
    }
}

/// Separatore tra le righe di un gruppo, rientrato dopo l'icona.
struct PanelDivider: View {
    var inset: CGFloat = 40
    var body: some View { Divider().opacity(0.7).padding(.leading, inset) }
}

/// Riga di un gruppo: icona, titolo, valore a destra e, se si apre una sottopagina, la freccia.
struct PanelRowLabel: View {
    let symbol: String
    let color: NSColor
    let title: String
    var value: String = ""
    var chevron = false
    var destructive = false

    var body: some View {
        HStack(spacing: 10) {
            SettingsIcon(symbol: symbol, color: destructive ? .systemRed : color)
            Text(title).foregroundStyle(destructive ? Color.red : Theme.text)
            Spacer(minLength: 8)
            if !value.isEmpty { Text(value).foregroundStyle(Theme.secondaryText).lineLimit(1) }
            if chevron {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.tertiaryText)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 36)
        .contentShape(Rectangle())
    }
}

/// Intestazione di una sottopagina: "‹ Indietro" con la tinta dell'app e il titolo in grassetto.
struct PanelBackHeader: View {
    let back: String
    let title: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: action) {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                    Text(back)
                }
                .foregroundStyle(Theme.accent)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text(title).font(.system(size: 15, weight: .bold))
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)
    }
}
#endif
