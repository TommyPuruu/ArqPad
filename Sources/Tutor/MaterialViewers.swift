#if os(macOS)
import AppKit
import SwiftUI

/// Apre un materiale con la vista giusta per il suo tipo.
struct MaterialViewer: View {
    @Bindable var item: StudyItem
    let close: () -> Void
    @Environment(Workspace.self) private var workspace
    @State private var confirmDelete = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: item.materialKind?.symbol ?? "doc").foregroundStyle(Theme.accent).font(.system(size: 16))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    Text(item.materialKind?.title ?? "").font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                if item.materialKind?.isDocument == true {
                    Button { copy() } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).help("Copia il testo")
                }
                Button { exportPDF() } label: { Image(systemName: "arrow.down.document") }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).help("Esporta in PDF")
                Button { workspace.prepare(item); close() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).help("Rifallo da capo")
                Button { confirmDelete = true } label: { Image(systemName: "trash") }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).help("Elimina il materiale")
                Button("Fine", action: close)
                    .buttonStyle(.glassProminent).tint(Theme.accent)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20).frame(height: 60)
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 720, idealWidth: 780, minHeight: 600, idealHeight: 680)
        .background(Theme.background)
        .confirmationDialog("Eliminare «\(item.title)»?", isPresented: $confirmDelete) {
            Button("Elimina", role: .destructive) {
                close()
                workspace.deleteMaterial(item)
            }
        } message: {
            Text("Si perdono anche i progressi di ripasso. Non si può annullare.")
        }
    }

    @ViewBuilder
    private var content: some View {
        switch item.materialKind {
        case .flashcards: FlashcardSession(item: item)
        case .quiz: QuizSession(item: item, close: close)
        case .exercises: ExerciseList(item: item, close: close)
        case .simulation: SimulationView(item: item)
        default:
            ScrollView {
                StudyMarkdown(text: item.text, size: 15)
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(28)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func exportPDF() {
        Task {
            guard let url = await MaterialExport.exportPDF(item) else { return }
            workspace.showToast("PDF salvato: \(url.lastPathComponent)")
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.text, forType: .string)
        workspace.showToast("Testo copiato")
    }
}

/// Manda una domanda alla chat del tutor della materia.
@MainActor
private func askTutor(_ workspace: Workspace, _ item: StudyItem, _ prompt: String, display: String) {
    // Nella materia risponde la sua chat; altrove quella accanto, senza cambiare pagina.
    if workspace.route.isSubject, let id = item.subjectID, let subject = workspace.subjectWith(id) {
        workspace.subjectTutorVisible = true
        workspace.tutor(for: subject).send(prompt, display: display)
    } else {
        workspace.tutorVisible = true
        workspace.currentTutor.send(prompt, display: display)
    }
}

// MARK: - Flashcard

private struct FlashcardSession: View {
    @Bindable var item: StudyItem
    @State private var queue: [UUID] = []
    @State private var showBack = false
    @State private var started = false
    @State private var reviewed = 0
    @State private var known = 0

    private var cards: [Flashcard] { item.decode([Flashcard].self) ?? [] }

    var body: some View {
        VStack(spacing: 18) {
            if !started {
                startView
            } else if let id = queue.first, let card = cards.first(where: { $0.id == id }) {
                Text("\(reviewed + 1) di \(reviewed + queue.count)").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondaryText)
                cardView(card)
                if showBack {
                    HStack(spacing: 12) {
                        grade("Non la sapevo", "xmark", .red, "1") { answer(card, .again) }
                        grade("Difficile", "minus", .orange, "2") { answer(card, .hard) }
                        grade("La sapevo", "checkmark", .green, "3") { answer(card, .good) }
                    }
                } else {
                    Button { withAnimation(.easeOut(duration: 0.2)) { showBack = true } } label: {
                        Label("Mostra la risposta", systemImage: "eye").frame(width: 220)
                    }
                    .buttonStyle(.glassProminent).controlSize(.large)
                    .keyboardShortcut(.space, modifiers: [])
                }
            } else {
                doneView
            }
        }
        .padding(28)
    }

    private var startView: some View {
        let due = cards.filter(\.isDue)
        return VStack(spacing: 14) {
            Image(systemName: "rectangle.on.rectangle.angled").font(.system(size: 40)).foregroundStyle(Theme.accent)
            Text("\(cards.count) carte").font(.system(size: 22, weight: .semibold))
            Text(due.isEmpty ? "Le hai ripassate tutte: le prossime tornano nei giorni giusti." : "\(due.count) da ripassare oggi")
                .foregroundStyle(Theme.secondaryText)
            HStack(spacing: 10) {
                if !due.isEmpty {
                    Button { begin(due) } label: { Label("Ripassa", systemImage: "play.fill").frame(width: 150) }
                        .buttonStyle(.glassProminent).controlSize(.large)
                }
                Button { begin(cards.shuffled()) } label: { Label("Tutte le carte", systemImage: "shuffle").frame(width: 150) }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.large)
            }
            levels
        }
        .frame(maxHeight: .infinity)
    }

    private var levels: some View {
        HStack(spacing: 6) {
            ForEach(0..<6) { box in
                let n = cards.filter { $0.box == box }.count
                VStack(spacing: 3) {
                    Text("\(n)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    Text("Livello \(box)").font(.system(size: 10)).foregroundStyle(Theme.tertiaryText)
                }
                .frame(width: 62, height: 44)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.chip.opacity(0.5)))
            }
        }
        .padding(.top, 10)
        .help("Più il livello è alto, più a lungo la carta aspetta prima di tornare")
    }

    private func cardView(_ card: Flashcard) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    StudyMarkdown(text: card.front, size: 18)
                    if showBack {
                        Divider()
                        StudyMarkdown(text: card.back, size: 16)
                    }
                }
                .padding(26)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: 620, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.chip.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.divider.opacity(0.6)))
    }

    private func grade(_ title: String, _ symbol: String, _ color: Color, _ key: Character, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).frame(width: 150)
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.large).tint(color)
        .keyboardShortcut(KeyEquivalent(key), modifiers: [])
        .help("Tasto \(key)")
    }

    private var doneView: some View {
        VStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill").font(.system(size: 40)).foregroundStyle(.green)
            Text("Ripasso finito").font(.system(size: 22, weight: .semibold))
            Text("\(known) su \(reviewed) le sapevi al primo colpo").foregroundStyle(Theme.secondaryText)
            Button { started = false } label: { Label("Torna all'inizio", systemImage: "arrow.uturn.backward") }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
        }
        .frame(maxHeight: .infinity)
    }

    private func begin(_ list: [Flashcard]) {
        queue = list.map(\.id)
        reviewed = 0
        known = 0
        showBack = false
        started = true
    }

    private enum Grade { case again, hard, good }

    private func answer(_ card: Flashcard, _ grade: Grade) {
        var all = cards
        guard let index = all.firstIndex(where: { $0.id == card.id }) else { return }
        let today = Calendar.current.startOfDay(for: Date())
        switch grade {
        case .again:
            all[index].box = 0
            all[index].due = Date()
        case .hard:
            all[index].box = max(all[index].box - 1, 0)
            all[index].due = Calendar.current.date(byAdding: .day, value: 1, to: today)
        case .good:
            all[index].box = min(all[index].box + 1, Flashcard.intervals.count - 1)
            all[index].due = Calendar.current.date(byAdding: .day, value: Flashcard.intervals[all[index].box], to: today)
        }
        item.encode(all)
        queue.removeFirst()
        if grade == .again {
            queue.append(card.id)
        } else {
            reviewed += 1
            if grade == .good { known += 1 }
        }
        showBack = false
    }
}

// MARK: - Quiz

private struct QuizSession: View {
    @Bindable var item: StudyItem
    let close: () -> Void
    @Environment(Workspace.self) private var workspace
    @State private var index = 0
    @State private var chosen: Int?
    @State private var wrong: [QuizQuestion] = []
    @State private var finished = false

    private var set: QuizSet { item.decode(QuizSet.self) ?? QuizSet(questions: []) }

    var body: some View {
        let questions = set.questions
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if finished || questions.isEmpty {
                    result(questions.count)
                } else {
                    let q = questions[index]
                    ProgressView(value: Double(index), total: Double(questions.count))
                    Text("Domanda \(index + 1) di \(questions.count)").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.secondaryText)
                    StudyMarkdown(text: q.question, size: 17)
                    ForEach(Array(q.options.enumerated()), id: \.offset) { i, option in
                        optionButton(q, i, option)
                    }
                    if chosen != nil {
                        if !q.explanation.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Spiegazione", systemImage: "lightbulb").font(.system(size: 13, weight: .semibold))
                                StudyMarkdown(text: q.explanation, size: 14)
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.accent.opacity(0.08)))
                        }
                        HStack {
                            Spacer()
                            Button { next(questions.count) } label: {
                                Label(index + 1 < questions.count ? "Avanti" : "Vedi il risultato", systemImage: "arrow.right")
                            }
                            .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                        }
                    }
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }

    private func optionButton(_ q: QuizQuestion, _ i: Int, _ option: String) -> some View {
        let letter = String(UnicodeScalar(65 + i).map(Character.init) ?? "?")
        let answered = chosen != nil
        let isRight = i == q.answer
        let isChosen = chosen == i
        let tint: Color = !answered ? Theme.chip : isRight ? .green.opacity(0.2) : isChosen ? .red.opacity(0.2) : Theme.chip.opacity(0.5)
        return Button {
            guard chosen == nil else { return }
            chosen = i
            if i != q.answer { wrong.append(q) }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Text(letter).font(.system(size: 13, weight: .bold)).frame(width: 22, height: 22)
                    .background(Circle().fill(Theme.background.opacity(0.6)))
                StudyMarkdown(text: option, size: 14)
                Spacer(minLength: 0)
                if answered && isRight { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                if answered && isChosen && !isRight { Image(systemName: "xmark.circle.fill").foregroundStyle(.red) }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character(String(i + 1))), modifiers: [])
    }

    private func next(_ count: Int) {
        if index + 1 < count {
            index += 1
            chosen = nil
        } else {
            var updated = set
            let score = count - wrong.count
            updated.lastScore = score
            updated.bestScore = max(updated.bestScore ?? 0, score)
            item.encode(updated)
            finished = true
        }
    }

    private func result(_ count: Int) -> some View {
        let score = count - wrong.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: score == count ? "checkmark.seal.fill" : "chart.bar.fill")
                    .font(.system(size: 34)).foregroundStyle(score == count ? .green : Theme.accent)
                VStack(alignment: .leading) {
                    Text("\(score) su \(count)").font(.system(size: 24, weight: .bold))
                    if let best = set.bestScore { Text("Il tuo migliore: \(best) su \(count)").foregroundStyle(Theme.secondaryText) }
                }
            }
            if !wrong.isEmpty {
                Text("Da rivedere").font(.system(size: 15, weight: .semibold))
                ForEach(wrong) { q in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "xmark.circle").foregroundStyle(.red)
                        VStack(alignment: .leading, spacing: 3) {
                            StudyMarkdown(text: q.question, size: 13)
                            if q.answer < q.options.count {
                                Text("Risposta giusta: \(q.options[q.answer])").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                            }
                        }
                    }
                }
            }
            HStack {
                Button { restart() } label: { Label("Rifai il quiz", systemImage: "arrow.counterclockwise") }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                if !wrong.isEmpty {
                    Button {
                        let list = wrong.map { "- " + $0.question.replacingOccurrences(of: "\n", with: " ") }.joined(separator: "\n")
                        askTutor(workspace, item, "Nel quiz «\(item.title)» ho sbagliato queste domande. Rispiegami gli argomenti che ci sono dietro, uno alla volta:\n\(list)",
                                 display: "Rispiegami le domande sbagliate del quiz «\(item.title)»")
                        close()
                    } label: { Label("Rispiegami gli errori", systemImage: "text.bubble") }
                        .buttonStyle(.glassProminent)
                }
            }
        }
    }

    private func restart() {
        index = 0
        chosen = nil
        wrong = []
        finished = false
    }
}

// MARK: - Esercizi

private struct ExerciseList: View {
    @Bindable var item: StudyItem
    let close: () -> Void
    @Environment(Workspace.self) private var workspace
    @State private var shown: Set<UUID> = []

    var body: some View {
        let list = item.decode([Exercise].self) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                ForEach(Array(list.enumerated()), id: \.element.id) { n, exercise in
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Esercizio \(n + 1)").font(.system(size: 15, weight: .semibold))
                        StudyMarkdown(text: exercise.text, size: 15)
                        HStack {
                            Button {
                                if shown.contains(exercise.id) { shown.remove(exercise.id) } else { shown.insert(exercise.id) }
                            } label: {
                                Label(shown.contains(exercise.id) ? "Nascondi la soluzione" : "Mostra la soluzione",
                                      systemImage: shown.contains(exercise.id) ? "eye.slash" : "eye")
                            }
                            .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                            Button {
                                askTutor(workspace, item, "Sto facendo questo esercizio e mi serve un aiuto: dammi un suggerimento per andare avanti, senza darmi subito tutta la soluzione.\n\n\(exercise.text)",
                                         display: "Aiutami con l'esercizio \(n + 1) di «\(item.title)»")
                                close()
                            } label: { Label("Chiedi un suggerimento", systemImage: "lightbulb") }
                                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                        }
                        if shown.contains(exercise.id) {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Soluzione", systemImage: "checkmark.circle").font(.system(size: 13, weight: .semibold)).foregroundStyle(.green)
                                StudyMarkdown(text: exercise.solution, size: 14)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.green.opacity(0.07)))
                        }
                    }
                    Divider()
                }
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Simulazione d'esame

private struct SimulationView: View {
    @Bindable var item: StudyItem
    @State private var remaining: Int?
    @State private var running = false
    @State private var showSolutions = false
    @State private var confirmSolutions = false

    var body: some View {
        let sim = item.decode(ExamSimulation.self) ?? ExamSimulation(minutes: 120, exam: "", solutions: "")
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "timer").foregroundStyle(running ? Theme.accent : Theme.secondaryText)
                Text(clock(remaining ?? sim.minutes * 60))
                    .font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(remaining == 0 ? .red : Theme.text)
                if remaining == 0 { Text("Tempo scaduto").foregroundStyle(.red).font(.system(size: 13, weight: .medium)) }
                Spacer()
                if remaining != 0 {
                    Button {
                        if remaining == nil { remaining = sim.minutes * 60 }
                        running.toggle()
                    } label: {
                        Label(running ? "Pausa" : remaining == nil ? "Inizia la prova" : "Riprendi", systemImage: running ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(.glassProminent)
                }
                if remaining != nil {
                    Button { running = false; remaining = nil } label: { Image(systemName: "arrow.counterclockwise") }
                        .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).help("Azzera il tempo")
                }
            }
            .padding(.horizontal, 24).frame(height: 54)
            .background(Theme.chip.opacity(0.35))
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    StudyMarkdown(text: sim.exam, size: 15)
                    Divider()
                    if showSolutions {
                        Label("Soluzioni", systemImage: "checkmark.circle").font(.system(size: 16, weight: .semibold)).foregroundStyle(.green)
                        StudyMarkdown(text: sim.solutions, size: 14)
                    } else {
                        Button {
                            if running { confirmSolutions = true } else { showSolutions = true }
                        } label: { Label("Mostra le soluzioni", systemImage: "eye") }
                            .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                    }
                }
                .frame(maxWidth: 680, alignment: .leading)
                .padding(28)
                .frame(maxWidth: .infinity)
            }
        }
        .task(id: running) {
            while running, let left = remaining, left > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard running else { break }
                remaining = left - 1
                if remaining == 0 {
                    running = false
                    NSSound.beep()
                }
            }
        }
        .confirmationDialog("La prova è ancora in corso. Vuoi vedere le soluzioni?", isPresented: $confirmSolutions) {
            Button("Ferma la prova e mostra") { running = false; showSolutions = true }
            Button("Continua la prova", role: .cancel) {}
        }
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }
}
#endif
