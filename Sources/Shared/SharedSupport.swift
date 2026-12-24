import Foundation

/// Risultati già calcolati per pagina, validi finché la pagina non cambia.
nonisolated enum PageTextCache {
    nonisolated(unsafe) static var tags: [UUID: (stamp: Double, tags: [String])] = [:]
    nonisolated(unsafe) static var text: [UUID: (stamp: Double, text: String)] = [:]
    nonisolated(unsafe) static var allTags: (stamp: Double, tags: [(tag: String, count: Int)])?
}

/// Una parola trascritta con il momento in cui viene detta.
nonisolated struct TranscriptWord: Codable, Hashable, Sendable {
    var text: String
    var start: Double
    var duration: Double
}

extension Block {
    /// Scritte fatte con la penna sopra un PDF: pagina → tratti, nelle misure della pagina (72 punti per pollice, origine in alto).
    var pdfInk: [Int: Data] {
        get { kind == .pdf ? transcriptData.flatMap { try? JSONDecoder().decode([Int: Data].self, from: $0) } ?? [:] : [:] }
        set { transcriptData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var transcript: [TranscriptWord] {
        get { transcriptData.flatMap { try? JSONDecoder().decode([TranscriptWord].self, from: $0) } ?? [] }
        set { transcriptData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    var transcriptText: String { transcript.map(\.text).joined(separator: " ") }
}

nonisolated enum ViewLayout: String, Codable, CaseIterable, Identifiable {
    case table, board, list, gallery, calendar, timeline, chart, form

    var id: String { rawValue }

    var name: String {
        switch self {
        case .table: "Tabella"
        case .board: "Bacheca"
        case .list: "Elenco"
        case .gallery: "Galleria"
        case .calendar: "Calendario"
        case .timeline: "Timeline"
        case .chart: "Grafico"
        case .form: "Modulo"
        }
    }

    var symbol: String {
        switch self {
        case .table: "tablecells"
        case .board: "rectangle.split.3x1"
        case .list: "list.bullet"
        case .gallery: "square.grid.2x2"
        case .calendar: "calendar"
        case .timeline: "chart.bar.doc.horizontal"
        case .chart: "chart.bar"
        case .form: "list.bullet.rectangle"
        }
    }
}
