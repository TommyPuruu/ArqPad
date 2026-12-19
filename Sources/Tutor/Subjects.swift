#if os(macOS)
import Foundation
import SwiftData
import SwiftUI

extension Subject {
    @MainActor var color: Color { PageIcon.color(colorID) }

}

extension Workspace {
    /// Materie dello spazio aperto.
    func subjects() -> [Subject] {
        let all = (try? context.fetch(FetchDescriptor<Subject>(sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]))) ?? []
        return all.filter { $0.spaceID == currentSpaceID }
    }

    /// Argomenti della materia: le pagine collegate e tutte le loro sottopagine (non cartelle, database o righe).
    func topics(of subject: Subject) -> [Page] {
        var result: [Page] = []
        var seen = Set<UUID>()
        func walk(_ page: Page) {
            guard !page.isEffectivelyTrashed, seen.insert(page.id).inserted else { return }
            if !page.isFolder && !page.isDatabase && !page.isDatabaseRow && !page.isDatabaseTemplate && !page.isTeamspace {
                result.append(page)
            }
            for child in page.visibleChildren where !child.isDatabaseRow { walk(child) }
        }
        for id in subject.pageIDs { if let page = page(with: id) { walk(page) } }
        return result
    }

    /// Il tutor della materia: uno per materia, con la sua chat salvata.
    func tutor(for subject: Subject) -> TutorController {
        if let existing = subjectTutors[subject.id] { return existing }
        let tutor = TutorController(workspace: self)
        if let data = subject.chatData, let saved = try? JSONDecoder().decode([TutorMessage].self, from: data) {
            tutor.restore(messages: saved, sessionID: subject.chatSessionID)
        }
        let subjectID = subject.id
        tutor.context = { [weak self] in
            guard let self, let subject = self.subjectWith(subjectID) else { return "" }
            return self.tutorContext(for: subject)
        }
        tutor.onSave = { [weak self] messages, session in
            guard let self, let subject = self.subjectWith(subjectID) else { return }
            subject.chatData = messages.isEmpty ? nil : try? JSONEncoder().encode(messages)
            subject.chatSessionID = session
            self.save()
        }
        subjectTutors[subject.id] = tutor
        return tutor
    }

    func subjectWith(_ id: UUID) -> Subject? {
        try? context.fetch(FetchDescriptor<Subject>(predicate: #Predicate { $0.id == id })).first
    }

    private func tutorContext(for subject: Subject) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.dateStyle = .long
        var lines = ["Questa chat è dedicata alla materia «\(subject.name)»."]
        if let date = subject.examDate { lines.append("L'esame è il \(formatter.string(from: date)) (\(subject.examLabel ?? "")).") }
        if subject.cfu > 0 { lines.append("Vale \(subject.cfu) CFU.") }
        lines.append("Oggi è il \(formatter.string(from: Date())).")
        lines.append("Argomenti della materia (pagine degli appunti) con il loro stato di studio; usa leggi_pagina con l'id per leggerli:")
        for page in topics(of: subject).prefix(200) {
            lines.append("- \(page.displayTitle) [\(page.topicStatus.title)] (id: \(page.id.uuidString))")
        }
        lines.append("Concentrati su questa materia: quando l'utente dice \"la materia\" o \"l'esame\" intende questa. Per i piani di studio tieni conto della data dell'esame e dai la precedenza agli argomenti Da studiare e Non capito.")
        return lines.joined(separator: "\n")
    }

    func progress(of subject: Subject) -> Double {
        let list = topics(of: subject)
        guard !list.isEmpty else { return 0 }
        return list.reduce(0) { $0 + $1.topicStatus.weight } / Double(list.count)
    }

    /// Materia a cui appartiene una pagina (lei stessa o un antenato è collegato).
    func subject(containing page: Page) -> Subject? {
        let chain = Set(([page] + page.ancestors).map(\.id))
        return subjects().first { !chain.isDisjoint(with: $0.pageIDs) }
    }
}
#endif
