import SwiftUI

// Ripasso a carte, quiz, esercizi e simulazione d'esame: le stesse schermate su Mac e iPad.
// Il testo sta direttamente sul fondo; i riquadri non servono. Un solo comando giallo per volta, in basso.

/// Un materiale da aprire. `start`: si comincia subito dalla prima carta (il pulsante "Inizia").
struct OpenMaterial: Identifiable {
    let item: StudyItem
    var start = false
    var id: UUID { item.id }
}

/// Testo dei materiali, con il disegnatore di formule di ogni piattaforma.
struct MaterialText: View {
    enum Kind { case question, body, small }
    let text: String
    var kind: Kind = .body

    var body: some View {
        #if os(macOS)
        StudyMarkdown(text: text, size: kind == .question ? 20 : kind == .body ? 15 : 13.5)
        #else
        StudyMarkdown(text: text, size: kind == .question ? 24 : kind == .body ? 19 : 17)
        #endif
    }
}

private enum SessionSize {
    #if os(macOS)
    static let margin: CGFloat = 32
    static let column: CGFloat = 620
    static let mark: CGFloat = 24
    static let bar: CGFloat = 64
    #else
    static let margin: CGFloat = 28
    static let column: CGFloat = 700
    static let mark: CGFloat = 30
    static let bar: CGFloat = 84
    #endif
}

/// A che punto sei: una linea sottile e il numero.
private struct SessionProgress: View {
    let done: Int
    let total: Int

    var body: some View {
        HStack(spacing: 14) {
            ProgressView(value: Double(min(done, total)), total: Double(max(total, 1))).tint(Look.accent)
            Text("\(min(done + 1, total)) di \(total)")
                .font(Look.detail).monospacedDigit().foregroundStyle(.secondary)
        }
        .frame(maxWidth: SessionSize.column)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(min(done + 1, total)) di \(total)")
    }
}

/// Comando secondario: vetro neutro, alto quanto quello principale.
private struct SecondaryAction: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(Look.body.weight(.medium)).foregroundStyle(.primary)
            // Sul Mac una tinta riempie il vetro: con quella del testo il pulsante diventerebbe nero.
            #if os(macOS)
            .tint(nil)
            #else
            .tint(.primary)
            #endif
            .buttonStyle(.glass).buttonBorderShape(.capsule).controlSize(.large)
    }
}

private extension View {
    func secondaryAction() -> some View { modifier(SecondaryAction()) }

    /// Colonna di lettura al centro della finestra.
    func sessionColumn() -> some View {
        frame(maxWidth: SessionSize.column, alignment: .leading)
            .padding(SessionSize.margin)
            .frame(maxWidth: .infinity)
    }
}

// MARK: - Carte

/// Flashcard con ripasso a intervalli (scatole di Leitner).
struct FlashcardSession: View {
    @Bindable var item: StudyItem
    var startNow = false
    @State private var queue: [UUID] = []
    @State private var showBack = false
    @State private var started = false
    @State private var reviewed = 0
    @State private var known = 0

    private enum Grade { case again, hard, good }

    private var cards: [Flashcard] { item.decode([Flashcard].self) ?? [] }

    var body: some View {
        let cards = cards
        Group {
            if !started {
                start(cards)
            } else if let id = queue.first, let card = cards.first(where: { $0.id == id }) {
                review(card)
            } else {
                done
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            guard startNow, !started else { return }
            let due = cards.filter(\.isDue)
            if !due.isEmpty { begin(due) }
        }
    }

    private func start(_ cards: [Flashcard]) -> some View {
        let due = cards.filter(\.isDue)
        return VStack(spacing: 0) {
            Text(cards.isEmpty ? "Nessuna carta" : due.isEmpty ? "Tutte ripassate" : "\(StudyText.count(due.count, "carta", "carte")) da ripassare")
                .font(Look.screenTitle).multilineTextAlignment(.center)
            if due.count < cards.count {
                Text(due.isEmpty ? "Le prossime tornano nei giorni giusti." : "Su \(cards.count) in tutto")
                    .font(Look.body).foregroundStyle(.secondary).padding(.top, 6)
            }
            HStack(spacing: 10) {
                if !due.isEmpty {
                    Button("Ripassa") { begin(due) }.buttonStyle(MainActionStyle()).keyboardShortcut(.defaultAction)
                }
                Button("Tutte le carte") { begin(cards.shuffled()) }.secondaryAction().disabled(cards.isEmpty)
            }
            .padding(.top, 24)
            levels(cards).padding(.top, 44)
        }
        .padding(SessionSize.margin)
    }

    private func levels(_ cards: [Flashcard]) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(0..<6) { box in
                    let n = cards.filter { $0.box == box }.count
                    VStack(spacing: 2) {
                        Text("\(n)").font(Look.row).monospacedDigit().foregroundStyle(n == 0 ? .tertiary : .primary)
                        Text("Livello \(box)").font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
            Text("Più il livello è alto, più tardi torna la carta.").font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: 440)
    }

    private func review(_ card: Flashcard) -> some View {
        // Le carte brevi stanno al centro; quelle con un elenco si leggono meglio allineate a sinistra.
        let hasList = (card.front + "\n" + card.back).contains("\n- ") || (card.front + "\n" + card.back).contains("\n* ")
        return VStack(spacing: 0) {
            SessionProgress(done: reviewed, total: reviewed + queue.count)
                .padding(.horizontal, SessionSize.margin).padding(.top, 20)
            GeometryReader { space in
                ScrollView {
                    VStack(alignment: hasList ? .leading : .center, spacing: 22) {
                        MaterialText(text: card.front, kind: .question).fontWeight(.bold)
                        if showBack {
                            Divider().frame(width: 120)
                            MaterialText(text: card.back)
                        }
                    }
                    .multilineTextAlignment(hasList ? .leading : .center)
                    .frame(maxWidth: 560)
                    .padding(SessionSize.margin)
                    .frame(maxWidth: .infinity, minHeight: space.size.height)
                    .contentShape(.rect)
                    // Tocco sulla carta: la si gira.
                    .onTapGesture(perform: reveal)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            Group {
                if showBack {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { grades(card) }
                        VStack(spacing: 10) { grades(card) }
                    }
                } else {
                    Button("Mostra la risposta", action: reveal)
                        .buttonStyle(MainActionStyle()).keyboardShortcut(.space, modifiers: [])
                }
            }
            .frame(minHeight: SessionSize.bar)
            .padding(.horizontal, SessionSize.margin).padding(.bottom, 16)
        }
        .id(card.id)
    }

    @ViewBuilder
    private func grades(_ card: Flashcard) -> some View {
        grade("Non la sapevo", "xmark", .red, "1") { answer(card, .again) }
        grade("Difficile", "minus", .orange, "2") { answer(card, .hard) }
        grade("La sapevo", "checkmark", .green, "3") { answer(card, .good) }
    }

    private func grade(_ title: String, _ symbol: String, _ color: Color, _ key: Character, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(color) }
                .lineLimit(1).fixedSize().padding(.horizontal, 4)
        }
        .secondaryAction()
        .keyboardShortcut(KeyEquivalent(key), modifiers: [])
        .help("Tasto \(String(key))")
    }

    private var done: some View {
        VStack(spacing: 0) {
            Text("Ripasso finito").font(Look.screenTitle)
            Text("\(known) su \(reviewed) le sapevi al primo colpo")
                .font(Look.body).foregroundStyle(.secondary).padding(.top, 6)
            Button("Torna all'inizio") { started = false }.secondaryAction().padding(.top, 24)
        }
        .padding(SessionSize.margin)
    }

    private func reveal() {
        withAnimation(.smooth(duration: 0.2)) { showBack = true }
    }

    private func begin(_ list: [Flashcard]) {
        queue = list.map(\.id)
        reviewed = 0
        known = 0
        showBack = false
        started = true
    }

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

struct QuizSession: View {
    @Bindable var item: StudyItem
    /// Chiede al tutor di rispiegare le domande sbagliate; dove il tutor non c'è, il pulsante non si mostra.
    /// Riceve anche cosa si era risposto: il tutor parte da quell'errore.
    var explain: (([QuizQuestion], [UUID: String]) -> Void)?
    @State private var index = 0
    @State private var chosen: Int?
    @State private var wrong: [QuizQuestion] = []
    @State private var wrongChoice: [UUID: String] = [:]
    @State private var finished = false

    private var set: QuizSet { item.decode(QuizSet.self) ?? QuizSet(questions: []) }

    var body: some View {
        let questions = set.questions
        if finished || questions.isEmpty {
            ScrollView { result(questions.count).sessionColumn() }
        } else {
            let q = questions[min(index, questions.count - 1)]
            VStack(spacing: 0) {
                SessionProgress(done: index, total: questions.count)
                    .padding(.horizontal, SessionSize.margin).padding(.top, 20)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        MaterialText(text: q.question, kind: .question).fontWeight(.semibold).padding(.bottom, 18)
                        ForEach(Array(q.options.enumerated()), id: \.offset) { i, text in
                            if i > 0 { Divider().padding(.leading, SessionSize.mark + 12) }
                            option(q, i, text)
                        }
                        if chosen != nil, !q.explanation.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Spiegazione").font(Look.row)
                                MaterialText(text: q.explanation, kind: .small).foregroundStyle(.secondary)
                            }
                            .padding(.top, 24)
                        }
                    }
                    .sessionColumn()
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(index)
                // Il posto è sempre occupato: quando compare "Avanti" le risposte non si spostano.
                Button(index + 1 < questions.count ? "Avanti" : "Vedi il risultato") { next(questions.count) }
                    .buttonStyle(MainActionStyle()).keyboardShortcut(.defaultAction)
                    .opacity(chosen == nil ? 0 : 1).disabled(chosen == nil).accessibilityHidden(chosen == nil)
                    .frame(minHeight: SessionSize.bar).padding(.bottom, 16)
            }
        }
    }

    private func option(_ q: QuizQuestion, _ i: Int, _ text: String) -> some View {
        let answered = chosen != nil
        let right = answered && i == q.answer
        let mistake = answered && chosen == i && i != q.answer
        return Button {
            guard chosen == nil else { return }
            withAnimation(.smooth(duration: 0.2)) { chosen = i }
            if i != q.answer { wrong.append(q); wrongChoice[q.id] = text }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Group {
                    if right {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: SessionSize.mark)).foregroundStyle(.green)
                    } else if mistake {
                        Image(systemName: "xmark.circle.fill").font(.system(size: SessionSize.mark)).foregroundStyle(.red)
                    } else {
                        Text(String(UnicodeScalar(65 + i).map(Character.init) ?? "?"))
                            .font(Look.detail.weight(.semibold)).foregroundStyle(.secondary)
                            .frame(width: SessionSize.mark, height: SessionSize.mark)
                            .overlay(Circle().strokeBorder(.tertiary))
                    }
                }
                .frame(width: SessionSize.mark, height: SessionSize.mark)
                MaterialText(text: text)
                    // Il testo selezionabile si prenderebbe il clic: qui conta la riga.
                    .allowsHitTesting(false)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .frame(minHeight: Look.rowHeight - 8)
            .opacity(answered && !right && !mistake ? 0.45 : 1)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(right ? "Giusta" : mistake ? "Sbagliata" : "")
        .keyboardShortcut(KeyEquivalent(Character(String(min(i + 1, 9)))), modifiers: [])
    }

    private func next(_ count: Int) {
        if index + 1 < count {
            index += 1
            chosen = nil
        } else {
            var updated = set
            let score = count - wrong.count
            updated.lastScore = score
            updated.lastWrong = wrong.map(\.id)
            updated.bestScore = max(updated.bestScore ?? 0, score)
            item.encode(updated)
            finished = true
        }
    }

    private func result(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(count - wrong.count) su \(count)").font(Look.screenTitle)
            if let best = set.bestScore {
                Text("Il tuo migliore: \(best) su \(count)").font(Look.body).foregroundStyle(.secondary).padding(.top, 4)
            }
            HStack(spacing: 10) {
                if let explain, !wrong.isEmpty {
                    Button("Rispiegami gli errori") { explain(wrong, wrongChoice) }.buttonStyle(MainActionStyle())
                }
                Button("Rifai il quiz") {
                    index = 0
                    chosen = nil
                    wrong = []
                    finished = false
                }
                .secondaryAction().disabled(count == 0)
            }
            .padding(.top, 20)
            if !wrong.isEmpty {
                Text("Da rivedere").font(Look.section).padding(.top, 36).padding(.bottom, 6)
                ForEach(wrong) { q in
                    if q.id != wrong.first?.id { Divider() }
                    VStack(alignment: .leading, spacing: 4) {
                        MaterialText(text: q.question)
                        if q.answer < q.options.count {
                            MaterialText(text: "Risposta giusta: \(q.options[q.answer])", kind: .small).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
        }
    }
}

// MARK: - Esercizi

struct ExerciseList: View {
    @Bindable var item: StudyItem
    /// Chiede un suggerimento al tutor; dove il tutor non c'è, il pulsante non si mostra.
    var hint: ((Int, Exercise) -> Void)?
    @State private var shown: Set<UUID> = []

    var body: some View {
        let list = item.decode([Exercise].self) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ForEach(Array(list.enumerated()), id: \.element.id) { n, exercise in
                    if n > 0 { Divider() }
                    row(n, exercise)
                }
            }
            .sessionColumn()
        }
    }

    private func row(_ n: Int, _ exercise: Exercise) -> some View {
        let open = shown.contains(exercise.id)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Esercizio \(n + 1)").font(Look.section)
            MaterialText(text: exercise.text)
            HStack(spacing: 10) {
                Button(open ? "Nascondi la soluzione" : "Mostra la soluzione") {
                    withAnimation(.smooth(duration: 0.2)) {
                        if open { shown.remove(exercise.id) } else { shown.insert(exercise.id) }
                    }
                }
                .secondaryAction()
                if let hint {
                    Button("Chiedi un suggerimento") { hint(n + 1, exercise) }.secondaryAction()
                }
            }
            if open {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Soluzione").font(Look.row)
                    MaterialText(text: exercise.solution)
                }
                .padding(.top, 6)
            }
        }
    }
}

// MARK: - Simulazione d'esame

struct ExamSimulationView: View {
    @Bindable var item: StudyItem
    @State private var remaining: Int?
    @State private var running = false
    @State private var showSolutions = false
    @State private var confirmSolutions = false

    var body: some View {
        let sim = item.decode(ExamSimulation.self) ?? ExamSimulation(minutes: 120, exam: "", solutions: "")
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(clock(remaining ?? sim.minutes * 60))
                    .font(Look.section).monospacedDigit()
                    .foregroundStyle(remaining == 0 ? .red : .primary)
                if remaining == 0 { Text("Tempo scaduto").font(Look.detail).foregroundStyle(.red) }
                Spacer()
                if remaining != nil {
                    Button("Azzera") { running = false; remaining = nil }.secondaryAction().help("Azzera il tempo")
                }
                if remaining != 0 {
                    Button(running ? "Pausa" : remaining == nil ? "Inizia la prova" : "Riprendi") {
                        if remaining == nil { remaining = sim.minutes * 60 }
                        running.toggle()
                    }
                    .buttonStyle(MainActionStyle())
                }
            }
            .frame(maxWidth: SessionSize.column)
            .padding(.horizontal, SessionSize.margin).frame(minHeight: SessionSize.bar)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    MaterialText(text: sim.exam)
                    Divider()
                    if showSolutions {
                        Text("Soluzioni").font(Look.section)
                        MaterialText(text: sim.solutions)
                    } else {
                        Button("Mostra le soluzioni") { if running { confirmSolutions = true } else { showSolutions = true } }
                            .secondaryAction()
                    }
                }
                .sessionColumn()
            }
        }
        .task(id: running) {
            while running, let left = remaining, left > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard running else { break }
                remaining = left - 1
                if remaining == 0 {
                    running = false
                    timeUp()
                }
            }
        }
        #if os(iOS)
        // Lo schermo resta acceso durante la prova.
        .onChange(of: running) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        #endif
        .confirmationDialog("La prova è ancora in corso. Vuoi vedere le soluzioni?", isPresented: $confirmSolutions) {
            Button("Ferma la prova e mostra") { running = false; showSolutions = true }
            Button("Continua la prova", role: .cancel) {}
        }
    }

    private func timeUp() {
        #if os(macOS)
        NSSound.beep()
        #else
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }
}
