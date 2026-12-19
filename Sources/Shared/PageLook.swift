import SwiftUI

// Parti dell'aspetto di una pagina comuni a Mac e iPad: icona e copertina.

extension PlatformColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

}

/// Un'icona salvata come emoji ("📄") oppure come "sf:nome:colore".
enum PageIcon {
    static func symbol(_ icon: String) -> (name: String, color: String)? {
        guard icon.hasPrefix("sf:") else { return nil }
        let parts = icon.dropFirst(3).split(separator: ":", maxSplits: 1).map(String.init)
        return (parts.first ?? "doc", parts.count > 1 ? parts[1] : "gray")
    }

    static func make(_ name: String, color: String) -> String { "sf:\(name):\(color)" }

    /// Testo semplice da usare dove serve una stringa (menzioni, titoli delle schede).
    static func plain(_ icon: String) -> String { "" }

    static let colors = ["gray", "brown", "orange", "yellow", "green", "blue", "purple", "pink", "red"]

    static let symbols: [(String, [String])] = [
        ("Documenti", ["doc", "doc.text", "doc.richtext", "note.text", "book", "book.closed", "books.vertical", "bookmark", "newspaper", "magazine", "list.bullet", "list.number", "checklist", "checkmark.square", "text.alignleft", "pencil", "highlighter", "paperclip", "folder", "archivebox", "tray", "doc.on.clipboard", "calendar", "clock", "alarm", "timer"]),
        ("Persone e casa", ["person", "person.2", "person.3", "figure.walk", "figure.run", "brain.head.profile", "heart", "hand.thumbsup", "house", "building.2", "bed.double", "sofa", "fork.knife", "cup.and.saucer", "cart", "bag", "gift", "creditcard", "banknote", "wallet.pass"]),
        ("Lavoro e studio", ["briefcase", "graduationcap", "studentdesk", "lightbulb", "target", "flag", "chart.bar", "chart.pie", "chart.line.uptrend.xyaxis", "tablecells", "square.grid.2x2", "rectangle.3.group", "hammer", "wrench.and.screwdriver", "gearshape", "terminal", "chevron.left.forwardslash.chevron.right", "cpu", "server.rack", "network"]),
        ("Natura e viaggi", ["leaf", "tree", "flame", "drop", "bolt", "sun.max", "moon", "cloud", "snowflake", "globe.europe.africa", "map", "mappin", "airplane", "car", "bicycle", "tram", "ferry", "mountain.2", "beach.umbrella", "pawprint"]),
        ("Media e simboli", ["music.note", "headphones", "mic", "camera", "photo", "film", "tv", "gamecontroller", "paintpalette", "paintbrush", "star", "sparkles", "bell", "envelope", "bubble.left", "phone", "link", "lock", "key", "shield", "exclamationmark.triangle", "questionmark.circle", "info.circle", "checkmark.seal", "crown", "trophy", "puzzlepiece", "dice", "atom", "function"]),
    ]
}

/// Copertine predefinite (gradienti), identificate da una stringa salvata nella pagina.
enum CoverPreset: String, CaseIterable, Identifiable {
    case sunset, ocean, forest, lavender, peach, slate, sand, rose, mint, night

    var id: String { rawValue }

    var colors: [Color] {
        switch self {
        case .sunset: [Color(PlatformColor(hex: 0xF6D365)), Color(PlatformColor(hex: 0xFDA085))]
        case .ocean: [Color(PlatformColor(hex: 0x89F7FE)), Color(PlatformColor(hex: 0x66A6FF))]
        case .forest: [Color(PlatformColor(hex: 0x96E6A1)), Color(PlatformColor(hex: 0x3E8E6B))]
        case .lavender: [Color(PlatformColor(hex: 0xE0C3FC)), Color(PlatformColor(hex: 0x8EC5FC))]
        case .peach: [Color(PlatformColor(hex: 0xFFECD2)), Color(PlatformColor(hex: 0xFCB69F))]
        case .slate: [Color(PlatformColor(hex: 0x485563)), Color(PlatformColor(hex: 0x29323C))]
        case .sand: [Color(PlatformColor(hex: 0xE6DADA)), Color(PlatformColor(hex: 0x274046))]
        case .rose: [Color(PlatformColor(hex: 0xFF9A9E)), Color(PlatformColor(hex: 0xFECFEF))]
        case .mint: [Color(PlatformColor(hex: 0xD4FC79)), Color(PlatformColor(hex: 0x96E6A1))]
        case .night: [Color(PlatformColor(hex: 0x0F2027)), Color(PlatformColor(hex: 0x2C5364))]
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
