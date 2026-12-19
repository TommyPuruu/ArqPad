import SwiftUI
import UIKit

/// Gli stessi colori del Mac (nomi salvati nei blocchi: "red", "bg_red", "red+bg_blue").
struct TextColorOption: Identifiable {
    let id: String
    let label: String
    let text: UIColor

    var highlight: Color { Color(text).opacity(0.2) }

    static let all: [TextColorOption] = [
        .init(id: "gray", label: "Grigio", text: .systemGray),
        .init(id: "brown", label: "Marrone", text: .systemBrown),
        .init(id: "orange", label: "Arancione", text: .systemOrange),
        .init(id: "yellow", label: "Giallo", text: .systemYellow),
        .init(id: "green", label: "Verde", text: .systemGreen),
        .init(id: "blue", label: "Blu", text: .systemBlue),
        .init(id: "purple", label: "Viola", text: .systemPurple),
        .init(id: "pink", label: "Rosa", text: .systemPink),
        .init(id: "red", label: "Rosso", text: .systemRed),
    ]

    static func parts(_ name: String?) -> (text: TextColorOption?, background: TextColorOption?) {
        var text: TextColorOption?, background: TextColorOption?
        for piece in (name ?? "").split(separator: "+").map(String.init) {
            if piece.hasPrefix("bg_") { background = all.first { $0.id == piece.dropFirst(3) } }
            else { text = all.first { $0.id == piece } }
        }
        return (text, background)
    }

    static func color(_ id: String) -> Color {
        all.first { $0.id == id }.map { Color($0.text) } ?? .secondary
    }
}

/// Giallo di Note: solo nei contenuti (cursore, spunte, selezione), non nei pulsanti delle barre.
enum PadAccent {
    /// Il giallo dorato di Note, meno acceso del giallo di sistema; un po' più scuro nel tema chiaro.
    static let color = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.86, green: 0.67, blue: 0.16, alpha: 1)
            : UIColor(red: 0.84, green: 0.60, blue: 0.04, alpha: 1)
    })
}
