import SwiftData
import SwiftUI

// Parte di studio sull'iPad, come la Dashboard del Mac: materie, argomenti, materiali.
// I materiali nuovi li prepara il tutor sul Mac (usa i programmi installati lì); sull'iPad si studiano.

extension PadStore {
    /// Materie dello spazio aperto, in ordine.
    func subjects() -> [Subject] {
        let all = (try? context.fetch(FetchDescriptor<Subject>(sortBy: [SortDescriptor(\.sortIndex), SortDescriptor(\.createdAt)]))) ?? []
        return all.filter { $0.spaceID == currentSpaceID }
    }

    func subject(with id: UUID) -> Subject? {
        try? context.fetch(FetchDescriptor<Subject>(predicate: #Predicate { $0.id == id })).first
    }

    /// Argomenti: le pagine collegate e le loro sottopagine (non cartelle, database o righe), come sul Mac.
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

    func progress(of subject: Subject) -> Double {
        let list = topics(of: subject)
        guard !list.isEmpty else { return 0 }
        return list.reduce(0) { $0 + $1.topicStatus.weight } / Double(list.count)
    }

    func materials(of subject: Subject) -> [StudyItem] {
        let id = subject.id
        let all = (try? context.fetch(FetchDescriptor<StudyItem>(predicate: #Predicate { $0.subjectID == id }, sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))) ?? []
        return all.filter { $0.materialKind != nil }
    }

    /// Passaggi segnati come "non capito" e non ancora chiariti.
    func notUnderstood() -> [StudyItem] {
        let all = (try? context.fetch(FetchDescriptor<StudyItem>(predicate: #Predicate { $0.kind == "nonCapito" }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        return all.filter { $0.resolvedAt == nil }
    }

    func createSubject() -> Subject {
        let subject = Subject(name: "", spaceID: currentSpaceID)
        subject.sortIndex = (subjects().map(\.sortIndex).max() ?? -1) + 1
        context.insert(subject)
        save()
        return subject
    }
}

extension Subject {
    @MainActor var tint: Color { TextColorOption.color(colorID) }
}

// MARK: - Dashboard

private enum PadSmartList: String, CaseIterable, Identifiable {
    case review, exams, toStudy, notUnderstood, studied, mastered
    var id: String { rawValue }
    var title: String {
        switch self {
        case .review: "Ripasso"
        case .exams: "Esami"
        case .toStudy: "Da studiare"
        case .notUnderstood: "Non capito"
        case .studied: "Studiato"
        case .mastered: "Padroneggiato"
        }
    }
    var symbol: String {
        switch self {
        case .review: "rectangle.on.rectangle.angled"
        case .exams: "calendar"
        case .toStudy: "tray.full.fill"
        case .notUnderstood: "questionmark.circle.fill"
        case .studied: "book.fill"
        case .mastered: "checkmark.seal.fill"
        }
    }
    var tint: Color {
        switch self {
        case .review: .blue
        case .exams: .red
        case .toStudy: .gray
        case .notUnderstood: .orange
        case .studied: .indigo
        case .mastered: .green
        }
    }
    var status: TopicStatus? {
        switch self {
        case .toStudy: .toStudy
        case .notUnderstood: .notUnderstood
        case .studied: .studied
        case .mastered: .mastered
        default: nil
        }
    }
}

struct PadStudyView: View {
    @Environment(PadStore.self) private var store
    @Query private var allItems: [StudyItem]
    @Query private var allSubjects: [Subject]
    @State private var list: PadSmartList?
    @State private var editing: Subject?

    var body: some View {
        let subjects = store.subjects()
        // Le query fanno ridisegnare quando arrivano materie o materiali dalla sincronizzazione.
        let _ = (allItems.count, allSubjects.count)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "it_IT"))).capitalized)
                        .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    Text("Studio").font(.largeTitle.bold())
                }
                tiles(subjects)
                if let list {
                    listSection(list, subjects)
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Materie").font(.title2.bold())
                        Spacer()
                        Button {
                            editing = store.createSubject()
                        } label: { Label("Nuova materia", systemImage: "plus") }
                            .buttonStyle(.glass)
                    }
                    if subjects.isEmpty {
                        ContentUnavailableView("Nessuna materia", systemImage: "graduationcap",
                                               description: Text("Crea una materia e collega le pagine degli appunti: ogni pagina diventa un argomento da studiare."))
                    } else {
                        VStack(spacing: 0) {
                            ForEach(subjects) { subject in
                                Button { store.route = .subject(subject.id) } label: { PadSubjectRow(subject: subject) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button { editing = subject } label: { Label("Modifica", systemImage: "pencil") }
                                        Button(role: .destructive) {
                                            store.context.delete(subject)
                                            store.save()
                                        } label: { Label("Elimina materia", systemImage: "trash") }
                                    }
                                if subject.id != subjects.last?.id { Divider().padding(.leading, 64) }
                            }
                        }
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("")
        .sheet(item: $editing) { subject in
            PadSubjectEditor(subject: subject).tint(PadAccent.color)
        }
    }

    private func count(_ list: PadSmartList, _ subjects: [Subject]) -> Int {
        switch list {
        case .review: subjects.flatMap { store.materials(of: $0) }.reduce(0) { $0 + $1.dueCards }
        case .exams: subjects.filter { ($0.daysToExam ?? -1) >= 0 }.count
        case .notUnderstood:
            subjects.flatMap { store.topics(of: $0) }.filter { $0.topicStatus == .notUnderstood }.count + store.notUnderstood().count
        default: subjects.flatMap { store.topics(of: $0) }.filter { $0.topicStatus == list.status }.count
        }
    }

    private func tiles(_ subjects: [Subject]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
            ForEach(PadSmartList.allCases) { item in
                Button { withAnimation(.snappy) { list = list == item ? nil : item } } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: item.symbol).font(.title3).foregroundStyle(.white)
                                .frame(width: 36, height: 36).background(item.tint, in: .circle)
                            Spacer()
                            Text("\(count(item, subjects))").font(.title.bold()).monospacedDigit()
                        }
                        Text(item.title).font(.headline).foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(list == item ? item.tint : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func listSection(_ list: PadSmartList, _ subjects: [Subject]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(list.title).font(.title2.bold())
            VStack(spacing: 0) {
                switch list {
                case .review:
                    let decks = subjects.flatMap { s in store.materials(of: s).filter { $0.dueCards > 0 }.map { (s, $0) } }
                    if decks.isEmpty { emptyRow("Nessuna carta da ripassare oggi.") }
                    ForEach(decks, id: \.1.id) { subject, item in
                        PadMaterialRow(item: item, subjectName: subject.name)
                    }
                case .exams:
                    let exams = subjects.filter { ($0.daysToExam ?? -1) >= 0 }.sorted { ($0.examDate ?? .distantFuture) < ($1.examDate ?? .distantFuture) }
                    if exams.isEmpty { emptyRow("Nessun esame in programma.") }
                    ForEach(exams) { subject in
                        Button { store.route = .subject(subject.id) } label: { PadSubjectRow(subject: subject) }.buttonStyle(.plain)
                    }
                default:
                    let topics = subjects.flatMap { s in store.topics(of: s).filter { $0.topicStatus == list.status }.map { (s, $0) } }
                    if topics.isEmpty && (list != .notUnderstood || store.notUnderstood().isEmpty) { emptyRow("Niente qui.") }
                    ForEach(topics, id: \.1.id) { subject, page in
                        PadTopicRow(page: page, detail: subject.name)
                    }
                    if list == .notUnderstood {
                        ForEach(store.notUnderstood()) { item in PadNotUnderstoodRow(item: item) }
                    }
                }
            }
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
        }
    }

    private func emptyRow(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 56)
    }
}

/// Riga di una materia: anello dell'avanzamento, nome, esame e argomenti.
struct PadSubjectRow: View {
    let subject: Subject
    @Environment(PadStore.self) private var store

    var body: some View {
        let progress = store.progress(of: subject)
        let topics = store.topics(of: subject)
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(subject.tint.opacity(0.2), lineWidth: 5)
                Circle().trim(from: 0, to: progress).stroke(subject.tint, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                Text("\(Int(progress * 100))").font(.caption2.bold()).monospacedDigit()
            }
            .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(subject.name.isEmpty ? "Nuova materia" : subject.name).font(.headline)
                    .foregroundStyle(subject.name.isEmpty ? .secondary : .primary)
                Text([subject.examLabel, "\(topics.count) argomenti", subject.cfu > 0 ? "\(subject.cfu) CFU" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

/// Un argomento: titolo, materia e menu dello stato.
struct PadTopicRow: View {
    @Bindable var page: Page
    var detail: String?
    @Environment(PadStore.self) private var store

    var body: some View {
        HStack(spacing: 12) {
            Button { store.open(page) } label: {
                HStack(spacing: 10) {
                    PadIcon(icon: page.icon)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(page.displayTitle).lineLimit(1)
                        if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu {
                Picker("Stato", selection: Binding(get: { page.topicStatus }, set: { page.topicStatus = $0; store.save() })) {
                    ForEach(TopicStatus.allCases) { status in
                        Label(status.title, systemImage: "circle.fill").tag(status)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Circle().fill(page.topicStatus.color).frame(width: 9, height: 9)
                    Text(page.topicStatus.title).font(.subheadline)
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color(.tertiarySystemFill), in: .capsule)
            }
            .foregroundStyle(.primary)
        }
        .padding(.horizontal, 14).frame(minHeight: 52)
    }
}

struct PadNotUnderstoodRow: View {
    @Bindable var item: StudyItem
    @Environment(PadStore.self) private var store

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.text).lineLimit(4)
                if let id = item.pageID, let page = store.page(with: id) {
                    Button(page.displayTitle) { store.open(page) }.font(.caption).buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                item.resolvedAt = Date()
                item.updatedAt = Date()
                store.save()
            } label: { Label("Capito", systemImage: "checkmark") }
                .buttonStyle(.glass)
        }
        .padding(14)
    }
}

// MARK: - Materia

struct PadSubjectView: View {
    let id: UUID
    @Environment(PadStore.self) private var store
    @Query private var allItems: [StudyItem]
    @State private var filter: TopicStatus?
    @State private var editing = false
    @State private var open: StudyItem?

    var body: some View {
        let _ = allItems.count
        if let subject = store.subject(with: id) {
            let topics = store.topics(of: subject)
            let materials = store.materials(of: subject)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    HStack(alignment: .center, spacing: 16) {
                        PadSubjectRing(progress: store.progress(of: subject), tint: subject.tint)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(subject.name.isEmpty ? "Nuova materia" : subject.name).font(.largeTitle.bold())
                            Text([subject.examLabel, subject.examDate?.formatted(date: .long, time: .omitted), subject.cfu > 0 ? "\(subject.cfu) CFU" : nil]
                                .compactMap { $0 }.joined(separator: " · "))
                                .foregroundStyle(.secondary)
                        }
                    }
                    ScrollView(.horizontal) { HStack(spacing: 8) {
                        ForEach(TopicStatus.allCases) { status in
                            let n = topics.filter { $0.topicStatus == status }.count
                            Button { filter = filter == status ? nil : status } label: {
                                HStack(spacing: 6) {
                                    Circle().fill(status.color).frame(width: 9, height: 9)
                                    Text("\(status.title) \(n)").font(.subheadline).lineLimit(1)
                                }
                                .fixedSize()
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(filter == status ? status.color.opacity(0.25) : Color(.tertiarySystemFill), in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    } }
                    .scrollIndicators(.hidden)
                    section("Materiali") {
                        if materials.isEmpty {
                            Text("Nessun materiale. Flashcard, quiz, esercizi e simulazioni li prepari con il tutor sul Mac: con la sincronizzazione arrivano qui.")
                                .foregroundStyle(.secondary).padding(14)
                        }
                        ForEach(materials) { item in
                            PadMaterialRow(item: item)
                            if item.id != materials.last?.id { Divider().padding(.leading, 56) }
                        }
                    }
                    section("Argomenti") {
                        let shown = topics.filter { filter == nil || $0.topicStatus == filter }
                        if topics.isEmpty {
                            Text("Collega le pagine degli appunti dalla modifica della materia.").foregroundStyle(.secondary).padding(14)
                        }
                        ForEach(shown) { page in
                            PadTopicRow(page: page)
                            if page.id != shown.last?.id { Divider().padding(.leading, 44) }
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(subject.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = true } label: { Label("Modifica materia", systemImage: "pencil") }
                }
            }
            .sheet(isPresented: $editing) { PadSubjectEditor(subject: subject).tint(PadAccent.color) }
        } else {
            ContentUnavailableView("Materia non trovata", systemImage: "graduationcap")
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title2.bold())
            VStack(spacing: 0) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
        }
    }
}

struct PadSubjectRing: View {
    let progress: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.2), lineWidth: 8)
            Circle().trim(from: 0, to: progress).stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
            Text("\(Int(progress * 100))%").font(.headline).monospacedDigit()
        }
        .frame(width: 72, height: 72)
    }
}

/// Modifica della materia: nome, esame, CFU, colore e pagine collegate.
struct PadSubjectEditor: View {
    @Bindable var subject: Subject
    @Environment(PadStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nome della materia", text: $subject.name)
                    Toggle("Data dell'esame", isOn: Binding(get: { subject.examDate != nil }, set: { subject.examDate = $0 ? (subject.examDate ?? Date()) : nil }))
                    if subject.examDate != nil {
                        DatePicker("Esame", selection: Binding(get: { subject.examDate ?? Date() }, set: { subject.examDate = $0 }), displayedComponents: .date)
                    }
                    Stepper("CFU: \(subject.cfu)", value: $subject.cfu, in: 0...30)
                    HStack(spacing: 10) {
                        ForEach(PageIcon.colors, id: \.self) { id in
                            Button { subject.colorID = id } label: {
                                Circle().fill(TextColorOption.color(id)).frame(width: 26, height: 26).padding(3)
                                    .overlay(Circle().strokeBorder(subject.colorID == id ? TextColorOption.color(id) : .clear, lineWidth: 2.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Section("Pagine degli appunti") {
                    let linked = subject.pageIDs.compactMap { store.page(with: $0) }
                    ForEach(linked) { page in
                        PadPageLabel(page: page, showPath: true)
                            .swipeActions {
                                Button(role: .destructive) { subject.pageIDs.removeAll { $0 == page.id } } label: { Label("Scollega", systemImage: "minus.circle") }
                            }
                    }
                    TextField("Cerca una pagina da collegare", text: $query)
                    if !query.isEmpty {
                        let found = store.allPages().filter { !$0.isEffectivelyTrashed && !$0.isTeamspace && !$0.isDatabaseRow
                            && !subject.pageIDs.contains($0.id) && $0.displayTitle.localizedCaseInsensitiveContains(query) }
                        ForEach(found.prefix(20)) { page in
                            Button {
                                subject.pageIDs.append(page.id)
                                query = ""
                            } label: { PadPageLabel(page: page, showPath: true) }
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
            .navigationTitle(subject.name.isEmpty ? "Nuova materia" : subject.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fine", systemImage: "checkmark") { store.save(); dismiss() }
                }
            }
        }
    }
}

// MARK: - Materiali

struct PadMaterialRow: View {
    @Bindable var item: StudyItem
    var subjectName: String?
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                Image(systemName: item.materialKind?.symbol ?? "doc").font(.title3).foregroundStyle(PadAccent.color).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title.isEmpty ? (item.materialKind?.title ?? "Materiale") : item.title).font(.headline).lineLimit(1)
                    Text([subjectName, item.failure == nil ? item.materialSummary : "Preparazione non riuscita"].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if item.dueCards > 0 {
                    Text("\(item.dueCards)").font(.subheadline.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(.blue, in: .capsule)
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14).frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fullScreenCover(isPresented: $open) { PadMaterialViewer(item: item).tint(PadAccent.color) }
        #if DEBUG
        // Prova: "-apri-materiale <tipo>" apre il primo materiale di quel tipo.
        .task {
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-apri-materiale"), i + 1 < args.count, args[i + 1] == item.kind { open = true }
        }
        #endif
    }
}

struct PadMaterialViewer: View {
    @Bindable var item: StudyItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch item.materialKind {
                case .flashcards: PadFlashcards(item: item)
                case .quiz: PadQuiz(item: item)
                case .exercises: PadExercises(item: item)
                case .simulation: PadSimulation(item: item)
                default:
                    ScrollView {
                        PadStudyMarkdown(text: item.text, size: 18)
                            .frame(maxWidth: 720, alignment: .leading).padding(28).frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fine", systemImage: "checkmark") { dismiss() }
                }
                if item.materialKind?.isDocument == true {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: item.text) { Label("Condividi", systemImage: "square.and.arrow.up") }
                    }
                }
            }
        }
    }
}

/// Flashcard con ripasso a intervalli (scatole di Leitner), come sul Mac.
private struct PadFlashcards: View {
    @Bindable var item: StudyItem
    @State private var queue: [UUID] = []
    @State private var showBack = false
    @State private var started = false
    @State private var reviewed = 0
    @State private var known = 0

    private var cards: [Flashcard] { item.decode([Flashcard].self) ?? [] }

    var body: some View {
        VStack(spacing: 22) {
            if !started {
                let due = cards.filter(\.isDue)
                Spacer()
                Image(systemName: "rectangle.on.rectangle.angled").font(.system(size: 50)).foregroundStyle(PadAccent.color)
                Text("\(cards.count) carte").font(.title.bold())
                Text(due.isEmpty ? "Le hai ripassate tutte: le prossime tornano nei giorni giusti." : "\(due.count) da ripassare oggi")
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    if !due.isEmpty {
                        Button { begin(due) } label: { Label("Ripassa", systemImage: "play.fill").frame(minWidth: 160, minHeight: 34) }
                            .buttonStyle(.glassProminent)
                    }
                    Button { begin(cards.shuffled()) } label: { Label("Tutte le carte", systemImage: "shuffle").frame(minWidth: 160, minHeight: 34) }
                        .buttonStyle(.glass)
                }
                HStack(spacing: 8) {
                    ForEach(0..<6) { box in
                        VStack(spacing: 3) {
                            Text("\(cards.filter { $0.box == box }.count)").font(.headline).monospacedDigit()
                            Text("Livello \(box)").font(.caption2).foregroundStyle(.secondary)
                        }
                        .frame(width: 76, height: 56)
                        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))
                    }
                }
                Spacer()
            } else if let id = queue.first, let card = cards.first(where: { $0.id == id }) {
                Text("\(reviewed + 1) di \(reviewed + queue.count)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        PadStudyMarkdown(text: card.front, size: 22)
                        if showBack {
                            Divider()
                            PadStudyMarkdown(text: card.back, size: 19)
                        }
                    }
                    .padding(30)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: 700, maxHeight: .infinity)
                .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 24))
                // Tocco sulla carta: la si gira.
                .onTapGesture { withAnimation(.easeOut(duration: 0.2)) { showBack = true } }
                if showBack {
                    HStack(spacing: 12) {
                        grade("Non la sapevo", "xmark", .red) { answer(card, 0) }
                        grade("Difficile", "minus", .orange) { answer(card, 1) }
                        grade("La sapevo", "checkmark", .green) { answer(card, 2) }
                    }
                } else {
                    Button { withAnimation(.easeOut(duration: 0.2)) { showBack = true } } label: {
                        Label("Mostra la risposta", systemImage: "eye").frame(minWidth: 240, minHeight: 34)
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.space, modifiers: [])
                }
            } else {
                Spacer()
                Image(systemName: "checkmark.seal.fill").font(.system(size: 50)).foregroundStyle(.green)
                Text("Ripasso finito").font(.title.bold())
                Text("\(known) su \(reviewed) le sapevi al primo colpo").foregroundStyle(.secondary)
                Button { started = false } label: { Label("Torna all'inizio", systemImage: "arrow.uturn.backward") }.buttonStyle(.glass)
                Spacer()
            }
        }
        .padding(28)
    }

    private func grade(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: symbol).frame(minWidth: 150, minHeight: 34) }
            .buttonStyle(.glass).tint(color)
    }

    private func begin(_ list: [Flashcard]) {
        queue = list.map(\.id)
        reviewed = 0
        known = 0
        showBack = false
        started = true
    }

    /// 0 = non la sapevo, 1 = difficile, 2 = la sapevo: stessi intervalli del Mac.
    private func answer(_ card: Flashcard, _ grade: Int) {
        var all = cards
        guard let index = all.firstIndex(where: { $0.id == card.id }) else { return }
        let today = Calendar.current.startOfDay(for: Date())
        switch grade {
        case 0:
            all[index].box = 0
            all[index].due = Date()
        case 1:
            all[index].box = max(all[index].box - 1, 0)
            all[index].due = Calendar.current.date(byAdding: .day, value: 1, to: today)
        default:
            all[index].box = min(all[index].box + 1, Flashcard.intervals.count - 1)
            all[index].due = Calendar.current.date(byAdding: .day, value: Flashcard.intervals[all[index].box], to: today)
        }
        item.encode(all)
        queue.removeFirst()
        if grade == 0 { queue.append(card.id) } else {
            reviewed += 1
            if grade == 2 { known += 1 }
        }
        showBack = false
    }
}

private struct PadQuiz: View {
    @Bindable var item: StudyItem
    @State private var index = 0
    @State private var chosen: Int?
    @State private var wrong: [QuizQuestion] = []
    @State private var finished = false

    private var set: QuizSet { item.decode(QuizSet.self) ?? QuizSet(questions: []) }

    var body: some View {
        let questions = set.questions
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if finished || questions.isEmpty {
                    result(questions.count)
                } else {
                    let q = questions[min(index, questions.count - 1)]
                    ProgressView(value: Double(index), total: Double(questions.count))
                    Text("Domanda \(index + 1) di \(questions.count)").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    PadStudyMarkdown(text: q.question, size: 20)
                    ForEach(Array(q.options.enumerated()), id: \.offset) { i, text in optionButton(q, i, text) }
                    if chosen != nil {
                        if !q.explanation.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Spiegazione", systemImage: "lightbulb").font(.headline)
                                PadStudyMarkdown(text: q.explanation, size: 17)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(PadAccent.color.opacity(0.1), in: .rect(cornerRadius: 16))
                        }
                        HStack {
                            Spacer()
                            Button { next(questions.count) } label: {
                                Label(index + 1 < questions.count ? "Avanti" : "Vedi il risultato", systemImage: "arrow.right").frame(minHeight: 34)
                            }
                            .buttonStyle(.glassProminent)
                        }
                    }
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }

    private func optionButton(_ q: QuizQuestion, _ i: Int, _ text: String) -> some View {
        let answered = chosen != nil
        let isRight = i == q.answer
        let isChosen = chosen == i
        let fill: Color = !answered ? Color(.secondarySystemBackground) : isRight ? .green.opacity(0.2) : isChosen ? .red.opacity(0.2) : Color(.secondarySystemBackground).opacity(0.6)
        return Button {
            guard chosen == nil else { return }
            chosen = i
            if i != q.answer { wrong.append(q) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Text(String(UnicodeScalar(65 + i).map(Character.init) ?? "?")).font(.headline).frame(width: 30, height: 30)
                    .background(Color(.tertiarySystemFill), in: .circle)
                PadStudyMarkdown(text: text, size: 17)
                Spacer(minLength: 0)
                if answered && isRight { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                if answered && isChosen && !isRight { Image(systemName: "xmark.circle.fill").foregroundStyle(.red) }
            }
            .padding(14)
            .frame(minHeight: 56)
            .background(fill, in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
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
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: score == count ? "checkmark.seal.fill" : "chart.bar.fill").font(.system(size: 40))
                    .foregroundStyle(score == count ? .green : PadAccent.color)
                VStack(alignment: .leading) {
                    Text("\(score) su \(count)").font(.title.bold())
                    if let best = set.bestScore { Text("Il tuo migliore: \(best) su \(count)").foregroundStyle(.secondary) }
                }
            }
            if !wrong.isEmpty {
                Text("Da rivedere").font(.title3.bold())
                ForEach(wrong) { q in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "xmark.circle").foregroundStyle(.red)
                        VStack(alignment: .leading, spacing: 3) {
                            PadStudyMarkdown(text: q.question, size: 16)
                            if q.answer < q.options.count {
                                Text("Risposta giusta: \(q.options[q.answer])").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Button {
                index = 0
                chosen = nil
                wrong = []
                finished = false
            } label: { Label("Rifai il quiz", systemImage: "arrow.counterclockwise") }
                .buttonStyle(.glass)
        }
    }
}

private struct PadExercises: View {
    @Bindable var item: StudyItem
    @State private var shown: Set<UUID> = []

    var body: some View {
        let list = item.decode([Exercise].self) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ForEach(Array(list.enumerated()), id: \.element.id) { n, exercise in
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Esercizio \(n + 1)").font(.title3.bold())
                        PadStudyMarkdown(text: exercise.text, size: 18)
                        Button {
                            if shown.contains(exercise.id) { shown.remove(exercise.id) } else { shown.insert(exercise.id) }
                        } label: {
                            Label(shown.contains(exercise.id) ? "Nascondi la soluzione" : "Mostra la soluzione",
                                  systemImage: shown.contains(exercise.id) ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.glass)
                        if shown.contains(exercise.id) {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Soluzione", systemImage: "checkmark.circle").font(.headline).foregroundStyle(.green)
                                PadStudyMarkdown(text: exercise.solution, size: 17)
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.green.opacity(0.08), in: .rect(cornerRadius: 16))
                        }
                    }
                    Divider()
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct PadSimulation: View {
    @Bindable var item: StudyItem
    @State private var remaining: Int?
    @State private var running = false
    @State private var showSolutions = false
    @State private var confirmSolutions = false

    var body: some View {
        let sim = item.decode(ExamSimulation.self) ?? ExamSimulation(minutes: 120, exam: "", solutions: "")
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "timer").foregroundStyle(running ? PadAccent.color : .secondary)
                Text(clock(remaining ?? sim.minutes * 60)).font(.title2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(remaining == 0 ? .red : .primary)
                if remaining == 0 { Text("Tempo scaduto").foregroundStyle(.red).font(.subheadline.weight(.medium)) }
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
                    Button { running = false; remaining = nil } label: { Label("Azzera", systemImage: "arrow.counterclockwise") }
                        .buttonStyle(.glass)
                }
            }
            .padding(.horizontal, 24).frame(height: 64)
            .background(Color(.secondarySystemBackground))
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    PadStudyMarkdown(text: sim.exam, size: 18)
                    Divider()
                    if showSolutions {
                        Label("Soluzioni", systemImage: "checkmark.circle").font(.title3.bold()).foregroundStyle(.green)
                        PadStudyMarkdown(text: sim.solutions, size: 17)
                    } else {
                        Button { if running { confirmSolutions = true } else { showSolutions = true } } label: {
                            Label("Mostra le soluzioni", systemImage: "eye")
                        }
                        .buttonStyle(.glass)
                    }
                }
                .frame(maxWidth: 720, alignment: .leading)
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
                    UINotificationFeedbackGenerator().notificationOccurred(.warning)
                }
            }
        }
        // Lo schermo resta acceso durante la prova.
        .onChange(of: running) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .confirmationDialog("La prova è ancora in corso. Vuoi vedere le soluzioni?", isPresented: $confirmSolutions) {
            Button("Ferma la prova e mostra") { running = false; showSolutions = true }
            Button("Continua la prova", role: .cancel) {}
        }
    }

    private func clock(_ seconds: Int) -> String {
        String(format: "%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }
}

// MARK: - Testo dei materiali

/// Markdown semplice come sul Mac: titoli, elenchi, formattazione in linea e formule su riga propria ($$…$$).
struct PadStudyMarkdown: View {
    let text: String
    var size: CGFloat = 17

    private enum Piece { case line(String), math(String) }

    private var pieces: [Piece] {
        var out: [Piece] = []
        var buffer: [String]?
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if var open = buffer {
                if line.hasSuffix("$$") || line.hasSuffix("\\]") {
                    open.append(String(line.dropLast(2)))
                    out.append(.math(open.joined(separator: " ")))
                    buffer = nil
                } else {
                    open.append(line)
                    buffer = open
                }
                continue
            }
            if line.hasPrefix("$$") || line.hasPrefix("\\[") {
                let closes = line.hasPrefix("$$") ? "$$" : "\\]"
                let rest = String(line.dropFirst(2))
                if rest.hasSuffix(closes), rest.count >= 2 { out.append(.math(String(rest.dropLast(2)))) }
                else if rest.isEmpty || !rest.contains(closes) { buffer = rest.isEmpty ? [] : [rest] }
                else { out.append(.line(raw)) }
            } else {
                out.append(.line(raw))
            }
        }
        if let buffer { out.append(.line("$$" + buffer.joined(separator: " "))) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                switch piece {
                case .line(let raw): row(raw)
                case .math(let tex):
                    PadMathView(tex: tex.trimmingCharacters(in: .whitespaces)).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func row(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty {
            Color.clear.frame(height: 2)
        } else if line.hasPrefix("#") {
            let level = line.prefix { $0 == "#" }.count
            Text(inline(line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)))
                .font(.system(size: size + (level <= 1 ? 6 : level == 2 ? 4 : 2), weight: .semibold)).padding(.top, 6)
        } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").foregroundStyle(.secondary)
                Text(inline(String(line.dropFirst(2))))
            }
            .font(.system(size: size))
            .padding(.leading, CGFloat(raw.prefix { $0 == " " }.count / 2) * 16)
        } else if line == "---" {
            Divider()
        } else if let tex = Self.inlineMath(line) {
            PadMathView(tex: tex, display: false, fontSize: size)
                .frame(maxWidth: .infinity, minHeight: size * 1.8, alignment: .leading)
        } else {
            Text(inline(line)).font(.system(size: size))
        }
    }

    /// "Quanto vale $x^2$?" → \text{Quanto vale }x^2\text{?}: solo righe corte, che non devono andare a capo.
    static func inlineMath(_ line: String) -> String? {
        let parts = line.components(separatedBy: "$")
        guard parts.count >= 3, parts.count % 2 == 1, line.count <= 90 else { return nil }
        var tex = ""
        for (i, part) in parts.enumerated() {
            if i % 2 == 1 { tex += part }
            else if !part.isEmpty {
                let clean = part.replacingOccurrences(of: "\\", with: "\\textbackslash ")
                    .replacingOccurrences(of: "{", with: "\\{").replacingOccurrences(of: "}", with: "\\}")
                    .replacingOccurrences(of: "**", with: "")
                    .replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "&", with: "\\&")
                    .replacingOccurrences(of: "#", with: "\\#").replacingOccurrences(of: "_", with: "\\_")
                tex += "\\textsf{\(clean)}"
            }
        }
        return tex
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
