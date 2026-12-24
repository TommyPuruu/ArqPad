import Foundation
import SwiftData
import SwiftUI

// Modelli condivisi tra Mac e iPad: lo stesso database, così la sincronizzazione li porta ovunque.

/// Una materia d'esame: nome, data, CFU e le pagine o cartelle con i suoi appunti.
@Model
final class Subject {
    var id: UUID = UUID()
    var name: String = ""
    var examDate: Date?
    var cfu: Int = 0
    var colorID: String = "blue"
    /// Pagine o cartelle collegate, come UUID separati da virgola.
    var pageIDsRaw: String = ""
    /// Spazio a cui appartiene (nil = spazio personale).
    var spaceID: UUID?
    var sortIndex: Double = 0
    var createdAt: Date = Date()
    /// Chat con il tutor della materia (messaggi JSON) e sessione di Claude Code da riprendere.
    @Attribute(.externalStorage) var chatData: Data?
    var chatSessionID: String?

    init(name: String, spaceID: UUID?) {
        self.name = name
        self.spaceID = spaceID
    }

    var pageIDs: [UUID] {
        get { pageIDsRaw.split(separator: ",").compactMap { UUID(uuidString: String($0)) } }
        set { pageIDsRaw = newValue.map(\.uuidString).joined(separator: ",") }
    }

    /// Giorni all'esame (nil se non c'è la data, negativo se è passato).
    var daysToExam: Int? {
        guard let examDate else { return nil }
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: examDate)).day
    }

    var examLabel: String? {
        guard let days = daysToExam else { return nil }
        switch days {
        case ..<0: return "Esame passato"
        case 0: return "Esame oggi"
        case 1: return "Esame domani"
        default: return "Esame tra \(days) giorni"
        }
    }
}

/// Un elemento di studio salvato dalla dashboard: per ora i pezzi di testo "non capiti".
@Model
final class StudyItem {
    var id: UUID = UUID()
    /// "nonCapito"; in futuro anche flashcard e risultati dei quiz.
    var kind: String = "nonCapito"
    var text: String = ""
    var pageID: UUID?
    var blockID: UUID?
    var createdAt: Date = Date()
    /// Quando l'argomento è stato chiarito (nil = ancora da capire).
    var resolvedAt: Date?
    /// Materiali della dashboard (flashcard, quiz…): materia, titolo, contenuto JSON e stato della preparazione.
    var subjectID: UUID?
    var title: String = ""
    @Attribute(.externalStorage) var payload: Data?
    var updatedAt: Date = Date()
    /// Errore della preparazione con Claude (nil = tutto bene).
    var failure: String?
    /// Richiesta usata per prepararlo, per poterlo rifare.
    var request: String = ""

    init(kind: String, text: String, pageID: UUID?, blockID: UUID?) {
        self.kind = kind
        self.text = text
        self.pageID = pageID
        self.blockID = blockID
    }
}

/// Una chat del tutor salvata: una per pagina ("page:<id>") e una generale della Dashboard ("general").
/// Le chat delle materie stanno nella materia.
@Model
final class TutorChat {
    var key: String = ""
    @Attribute(.externalStorage) var chatData: Data?
    var sessionID: String?
    var updatedAt: Date = Date()

    init(key: String) {
        self.key = key
    }
}

// MARK: - Materiali e argomenti (comuni a Mac e iPad)

/// Materiali di studio che il tutor prepara per una materia. Restano nella dashboard, non diventano pagine.
enum MaterialKind: String, CaseIterable, Identifiable {
    case flashcards, quiz, exercises, simulation, plan, summary, formulas, custom
    var id: String { rawValue }

    var title: String {
        switch self {
        case .flashcards: "Flashcard"
        case .quiz: "Quiz"
        case .exercises: "Esercizi"
        case .simulation: "Simulazione d'esame"
        case .plan: "Piano di studio"
        case .summary: "Riassunto"
        case .formulas: "Formulario"
        case .custom: "Personalizzato"
        }
    }

    /// Nome corto per i menu: niente puntini, niente parole tagliate.
    var shortTitle: String { self == .simulation ? "Simulazione" : title }

    var symbol: String {
        switch self {
        case .flashcards: "rectangle.on.rectangle.angled"
        case .quiz: "checklist"
        case .exercises: "pencil.and.list.clipboard"
        case .simulation: "timer"
        case .plan: "calendar"
        case .summary: "doc.text"
        case .formulas: "function"
        case .custom: "wand.and.stars"
        }
    }

    var detail: String {
        switch self {
        case .flashcards: "Domanda e risposta, con ripasso a intervalli"
        case .quiz: "Domande a scelta multipla con correzione"
        case .exercises: "Esercizi con soluzione passo per passo"
        case .simulation: "Un nuovo compito sul modello di quello del professore, con il tempo"
        case .plan: "Giorno per giorno fino all'esame"
        case .summary: "I concetti chiave in poche pagine"
        case .formulas: "Tutte le formule, ordinate per argomento"
        case .custom: "Descrivi tu cosa preparare"
        }
    }

    /// Quanti elementi chiedere (nil = non si sceglie).
    var countRange: ClosedRange<Int>? {
        switch self {
        case .flashcards: 5...60
        case .quiz: 3...30
        case .exercises: 1...15
        default: nil
        }
    }

    var defaultCount: Int {
        switch self {
        case .flashcards: 15
        case .quiz: 10
        case .exercises: 5
        default: 0
        }
    }

    var countLabel: String {
        switch self {
        case .flashcards: "carte"
        case .quiz: "domande"
        default: "esercizi"
        }
    }

    var hasDifficulty: Bool { self == .quiz || self == .exercises }
    var isDocument: Bool { [.plan, .summary, .formulas, .custom].contains(self) }
}


// MARK: - Contenuti salvati

nonisolated struct Flashcard: Codable, Identifiable {
    var id = UUID()
    var front: String
    var back: String
    /// Scatola di Leitner: più è alta, più a lungo si aspetta prima di rivederla.
    var box = 0
    var due: Date?

    var isDue: Bool { due.map { $0 <= Date() } ?? true }

    static let intervals = [1, 2, 4, 8, 16, 32]
}

nonisolated struct QuizQuestion: Codable, Identifiable {
    var id = UUID()
    var question: String
    var options: [String]
    var answer: Int
    var explanation: String
}

nonisolated struct QuizSet: Codable {
    var questions: [QuizQuestion]
    var lastScore: Int?
    var bestScore: Int?
    /// Domande sbagliate l'ultima volta: il tutor sa da dove ripartire.
    var lastWrong: [UUID]?
}

nonisolated struct Exercise: Codable, Identifiable {
    var id = UUID()
    var text: String
    var solution: String
}

nonisolated struct ExamSimulation: Codable {
    var minutes: Int
    var exam: String
    var solutions: String
}

extension StudyItem {
    var materialKind: MaterialKind? { MaterialKind(rawValue: kind) }

    func decode<T: Decodable>(_ type: T.Type) -> T? {
        payload.flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    func encode<T: Encodable>(_ value: T) {
        payload = try? JSONEncoder().encode(value)
        updatedAt = Date()
    }

    /// Breve descrizione sotto il titolo.
    var materialSummary: String {
        switch materialKind {
        case .flashcards:
            let cards = decode([Flashcard].self) ?? []
            let due = cards.filter(\.isDue).count
            return StudyText.count(cards.count, "carta", "carte") + (due > 0 ? " · \(due) da ripassare" : " · tutte ripassate")
        case .quiz:
            let set = decode(QuizSet.self)
            let n = set?.questions.count ?? 0
            return StudyText.count(n, "domanda", "domande") + (set?.lastScore.map { " · ultimo risultato \($0)/\(n)" } ?? "")
        case .exercises:
            return StudyText.count(decode([Exercise].self)?.count ?? 0, "esercizio", "esercizi")
        case .simulation:
            return "\(decode(ExamSimulation.self)?.minutes ?? 0) minuti"
        default:
            return updatedAt.formatted(date: .abbreviated, time: .shortened)
        }
    }

    var dueCards: Int {
        guard materialKind == .flashcards else { return 0 }
        return (decode([Flashcard].self) ?? []).filter(\.isDue).count
    }
}


/// Stato di studio di un argomento (una pagina della materia).
enum TopicStatus: String, CaseIterable, Identifiable {
    case toStudy = "", studied = "studiato", notUnderstood = "nonCapito", mastered = "padroneggiato"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .toStudy: "Da studiare"
        case .studied: "Studiato"
        case .notUnderstood: "Non capito"
        case .mastered: "Padroneggiato"
        }
    }

    var color: Color {
        switch self {
        case .toStudy:
            #if os(macOS)
            Color(nsColor: .tertiaryLabelColor)
            #else
            Color(uiColor: .tertiaryLabel)
            #endif
        case .studied: .yellow
        case .notUnderstood: .red
        case .mastered: .green
        }
    }

    /// Quanto conta per la percentuale della materia.
    var weight: Double {
        switch self {
        case .toStudy, .notUnderstood: 0
        case .studied: 0.5
        case .mastered: 1
        }
    }
}

extension Page {
    var topicStatus: TopicStatus {
        get { TopicStatus(rawValue: studyStatus) ?? .toStudy }
        set { studyStatus = newValue.rawValue }
    }
}

