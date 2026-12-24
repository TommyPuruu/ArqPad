import SwiftUI

// Lo stile di ArqPad che serve anche fuori dall'app: "Condividi → ArqPad" e i widget. L'app per iPad usa lo stesso giallo.

enum ShareLook {
    static let accent = Color(red: 0.988, green: 0.722, blue: 0.153)
    static let onAccent = Color.black.opacity(0.85)

    /// L'icona di una materia, uguale alla Dashboard.
    static let subject = "book.closed"
}

extension ShareBox.Subject {
    var tint: Color {
        switch color {
        case "red": .red
        case "orange": .orange
        case "yellow": .yellow
        case "green": .green
        case "purple": .purple
        case "pink": .pink
        case "brown": .brown
        case "gray": .gray
        case "teal": .teal
        case "indigo": .indigo
        default: .blue
        }
    }
}
