#if os(macOS)
import SwiftUI

/// Finestra per far preparare un materiale al tutor, come un pannello di Impostazioni di Sistema.
struct MaterialCreator: View {
    let subject: Subject
    let close: () -> Void
    @Environment(Workspace.self) private var workspace
    @State private var options: MaterialOptions

    init(subject: Subject, kind: MaterialKind, close: @escaping () -> Void) {
        self.subject = subject
        self.close = close
        var options = MaterialOptions()
        options.kind = kind
        options.count = kind.defaultCount
        if let exam = subject.examDate, exam < Date() { options.reviewDays = 0 }
        _options = State(initialValue: options)
    }

    private var topics: [Page] { workspace.topics(of: subject) }

    private var canCreate: Bool {
        switch options.kind {
        case .simulation: return options.sourcePageID != nil
        case .custom: return !options.custom.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .plan: return !options.studyDays.isEmpty && (options.scope != .chosen || !options.chosen.isEmpty)
        default: return options.scope != .chosen || !options.chosen.isEmpty
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Tipo", selection: $options.kind) {
                        ForEach(MaterialKind.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    .onChange(of: options.kind) { _, kind in options.count = kind.defaultCount }
                } header: {
                    Text("Prepara per \(subject.name)")
                } footer: {
                    Text(options.kind.detail).font(.footnote).foregroundStyle(.secondary)
                }

                Section("Opzioni") { specificFields }

                if options.kind != .simulation {
                    Section("Argomenti") {
                        Picker("Su cosa", selection: $options.scope) {
                            ForEach(MaterialScope.allCases) { Text($0.title).tag($0) }
                        }
                        if options.scope == .chosen { topicChooser }
                    }
                }

                Section {
                    Picker("Lingua", selection: $options.language) {
                        ForEach(["Italiano", "Inglese"], id: \.self) { Text($0) }
                    }
                    TextField("Indicazioni", text: $options.notes, prompt: Text("Facoltativo: es. concentrati sugli integrali"), axis: .vertical)
                        .lineLimit(1...4)
                }
            }
            .formStyle(.grouped)

            HStack {
                Text("Lo prepara il tutor con il tuo abbonamento Claude: puoi chiudere e continuare a studiare.")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("Annulla", action: close).keyboardShortcut(.cancelAction)
                Button("Prepara") {
                    workspace.createMaterial(options, for: subject)
                    close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canCreate)
            }
            .padding(16)
        }
        .frame(width: 560, height: 620)
    }

    @ViewBuilder
    private var specificFields: some View {
        if let range = options.kind.countRange {
            Stepper(value: $options.count, in: range) {
                LabeledContent(options.kind.countLabel.capitalized, value: "\(options.count)")
            }
        }
        switch options.kind {
        case .flashcards:
            Picker("Tipo di carte", selection: $options.cardStyle) {
                ForEach(["Domanda e risposta", "Definizioni", "Formule", "Date e fatti", "Misto"], id: \.self) { Text($0) }
            }
            Toggle("Esempio sul retro", isOn: $options.cardsWithExamples)
        case .quiz:
            Picker("Tipo di domande", selection: $options.questionType) {
                ForEach(["Scelta multipla", "Vero o falso", "Misto"], id: \.self) { Text($0) }
            }
            if options.questionType != "Vero o falso" {
                Picker("Opzioni per domanda", selection: $options.optionCount) {
                    ForEach([3, 4, 5], id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
            }
            difficultyPicker
        case .exercises:
            Picker("Tipo di esercizi", selection: $options.exerciseType) {
                ForEach(["Misti", "Di calcolo", "Di teoria", "Dimostrazioni", "Problemi applicati"], id: \.self) { Text($0) }
            }
            difficultyPicker
            Toggle("Soluzioni passo per passo", isOn: $options.stepByStep)
        case .simulation:
            if topics.isEmpty {
                Label("Aggiungi alla materia la pagina con la simulazione del professore (anche un PDF).", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            } else {
                Picker("Simulazione del professore", selection: $options.sourcePageID) {
                    Text("Scegli la pagina…").tag(UUID?.none)
                    ForEach(topics) { page in Text(page.displayTitle).tag(UUID?.some(page.id)) }
                }
            }
            Picker("Durata", selection: $options.minutesOverride) {
                Text("Come quella del professore").tag(0)
                ForEach([60, 90, 120, 150, 180], id: \.self) { Text("\($0) minuti").tag($0) }
            }
            Toggle("Punteggio per ogni domanda", isOn: $options.withScores)
        case .plan:
            DatePicker("Inizio", selection: $options.startDate, displayedComponents: .date)
            Stepper(value: $options.hoursPerDay, in: 1...12) {
                LabeledContent("Ore al giorno", value: "\(options.hoursPerDay)")
            }
            LabeledContent("Giorni di studio") {
                HStack(spacing: 4) {
                    ForEach([(2, "L"), (3, "M"), (4, "M"), (5, "G"), (6, "V"), (7, "S"), (1, "D")], id: \.0) { day, letter in
                        Toggle(letter, isOn: Binding(
                            get: { options.studyDays.contains(day) },
                            set: { if $0 { options.studyDays.insert(day) } else { options.studyDays.remove(day) } }
                        ))
                        .toggleStyle(.button)
                        .controlSize(.small)
                    }
                }
            }
            Picker("Sessioni", selection: $options.sessionStyle) {
                ForEach(["Pomodoro: 25 minuti + 5 di pausa", "Blocchi da 50 minuti + 10 di pausa", "Mattina e pomeriggio", "Libere"], id: \.self) { Text($0) }
            }
            Stepper(value: $options.reviewDays, in: 0...14) {
                LabeledContent("Giorni di solo ripasso", value: options.reviewDays == 0 ? "Nessuno" : "\(options.reviewDays)")
            }
            Toggle("Simulazioni d'esame verso la fine", isOn: $options.includeSimulations)
            if subject.examDate == nil {
                Label("La materia non ha la data dell'esame: aggiungila con Modifica… per un piano preciso.", systemImage: "calendar.badge.exclamationmark")
                    .foregroundStyle(.orange)
            }
        case .summary:
            lengthPicker
            Picker("Stile", selection: $options.summaryStyle) {
                ForEach(["Elenchi puntati", "Discorsivo", "Schema e mappa concettuale", "Domande e risposte"], id: \.self) { Text($0) }
            }
        case .formulas:
            ForEach(["Significato dei simboli", "Quando si usa", "Esempio numerico", "Derivazione"], id: \.self) { extra in
                Toggle(extra, isOn: Binding(
                    get: { options.formulaExtras.contains(extra) },
                    set: { if $0 { options.formulaExtras.insert(extra) } else { options.formulaExtras.remove(extra) } }
                ))
            }
        case .custom:
            TextField("Cosa vuoi", text: $options.custom, prompt: Text("es. una mappa dei teoremi con le dimostrazioni da sapere"), axis: .vertical)
                .lineLimit(2...5)
            lengthPicker
        }
    }

    private var difficultyPicker: some View {
        Picker("Difficoltà", selection: $options.difficulty) {
            ForEach(["Facile", "Media", "Difficile", "Mista"], id: \.self) { Text($0) }
        }
        .pickerStyle(.segmented)
    }

    private var lengthPicker: some View {
        Picker("Lunghezza", selection: $options.length) {
            ForEach(["Breve", "Medio", "Dettagliato"], id: \.self) { Text($0) }
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder
    private var topicChooser: some View {
        ForEach(topics) { page in
            Toggle(isOn: Binding(
                get: { options.chosen.contains(page.id) },
                set: { if $0 { options.chosen.insert(page.id) } else { options.chosen.remove(page.id) } }
            )) {
                HStack(spacing: 6) {
                    Image(systemName: page.topicStatus.symbol)
                        .foregroundStyle(page.topicStatus == .notUnderstood ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    Text(page.displayTitle).lineLimit(1)
                }
            }
            .toggleStyle(.checkbox)
        }
    }
}
#endif
