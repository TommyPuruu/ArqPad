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

/// La Dashboard sull'iPad: prepara i dati per `ExamDashboard`, la schermata comune con il Mac.
struct PadStudyView: View {
    @Environment(PadStore.self) private var store
    // Le query fanno ridisegnare quando arrivano materie, materiali o pagine dalla sincronizzazione.
    @Query(sort: [SortDescriptor(\Subject.sortIndex), SortDescriptor(\Subject.createdAt)]) private var allSubjects: [Subject]
    @Query(filter: #Predicate<StudyItem> { $0.resolvedAt == nil }, sort: \StudyItem.createdAt, order: .reverse) private var openItems: [StudyItem]
    @Query private var recent: [Page]
    @State private var editing: Subject?
    @State private var opened: OpenMaterial?
    /// La pagina da riprendere si sceglie quando si apre la Dashboard: segnare un argomento non la cambia.
    @State private var resumeID: UUID?

    init() {
        var descriptor = FetchDescriptor<Page>(
            predicate: #Predicate { !$0.isTrashed && !$0.isTeamspace && !$0.isFolder },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = 60
        _recent = Query(descriptor)
    }

    var body: some View {
        ExamDashboard(data: data, actions: actions) { item in
            PadMaterialRow(item: item, subjectName: allSubjects.first { $0.id == item.subjectID }?.name)
        } pieceRow: { item in
            PadNotUnderstoodRow(item: item)
        }
        .id(store.currentSpaceID)
        .navigationTitle("")
        .onAppear { resumeID = latest?.id }
        .onChange(of: store.currentSpaceID) { resumeID = latest?.id }
        .sheet(item: $editing) { subject in
            PadSubjectEditor(subject: subject).tint(PadAccent.color)
        }
        .fullScreenCover(item: $opened) { open in
            PadMaterialViewer(item: open.item, startNow: open.start).tint(PadAccent.color)
        }
    }

    private var latest: Page? { recent.first(where: canResume) }

    private func canResume(_ page: Page) -> Bool {
        !page.isEffectivelyTrashed && !page.isDatabaseRow && !page.isDatabaseTemplate && page.teamspace?.id == store.currentSpaceID
    }

    private var data: ExamDashboardData {
        let subjects = allSubjects.filter { $0.spaceID == store.currentSpaceID }
        let ids = Set(subjects.map(\.id))
        var owner: [UUID: UUID] = [:]
        var entries = ExamEntry.sorted(subjects.map { subject in
            ExamEntry(subject: subject, topics: store.topics(of: subject), progress: store.progress(of: subject))
        })
        for entry in entries { for page in entry.topics where owner[page.id] == nil { owner[page.id] = entry.id } }

        var loose: [StudyItem] = []
        for item in openItems where item.kind == "nonCapito" {
            if let index = entries.firstIndex(where: { $0.id == item.pageID.flatMap { owner[$0] } }) {
                entries[index].pieces.append(item)
            } else {
                loose.append(item)
            }
        }
        return ExamDashboardData(
            decks: openItems.filter { ($0.subjectID.map(ids.contains) ?? false) && $0.dueCards > 0 },
            resume: resumeID.flatMap { id in recent.first { $0.id == id && canResume($0) } } ?? latest,
            entries: entries, loose: loose)
    }

    private var actions: ExamDashboardActions {
        ExamDashboardActions(
            openPage: { store.open($0) },
            openSubject: { store.route = .subject($0.id) },
            openDeck: { opened = OpenMaterial(item: $0, start: true) },
            newSubject: { editing = store.createSubject() },
            edit: { editing = $0 },
            delete: { store.context.delete($0); store.save() },
            setStatus: { page, status in page.topicStatus = status; store.save() })
    }
}

struct PadNotUnderstoodRow: View {
    @Bindable var item: StudyItem
    @Environment(PadStore.self) private var store

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "questionmark.circle").foregroundStyle(.red).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text("«\(item.text)»").font(Look.body).lineLimit(4)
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
        .padding(.vertical, 8)
    }
}

// MARK: - Materia

/// Pagina di una materia sull'iPad: prepara i dati per `SubjectPage`, comune con il Mac.
struct PadSubjectView: View {
    let id: UUID
    @Environment(PadStore.self) private var store
    @Query(filter: #Predicate<StudyItem> { $0.resolvedAt == nil }, sort: \StudyItem.createdAt, order: .reverse) private var openItems: [StudyItem]
    @State private var editing = false
    @State private var opened: OpenMaterial?

    var body: some View {
        if let subject = store.subject(with: id) {
            let topics = store.topics(of: subject)
            let materials = store.materials(of: subject)
            let topicIDs = Set(topics.map(\.id))
            SubjectPage(
                subject: subject, topics: topics, progress: store.progress(of: subject),
                decks: materials.filter { $0.dueCards > 0 },
                pieces: openItems.filter { $0.kind == "nonCapito" && ($0.pageID.map(topicIDs.contains) ?? false) },
                actions: SubjectPageActions(
                    edit: { editing = true },
                    openPage: { store.open($0) },
                    openDeck: { opened = OpenMaterial(item: $0, start: true) },
                    setStatus: { page, status in page.topicStatus = status; store.save() })
            ) {
                // I materiali li prepara il tutor sul Mac.
            } materials: {
                if materials.isEmpty {
                    Text("Nessun materiale. Flashcard, quiz, esercizi e simulazioni li prepari con il tutor sul Mac: con la sincronizzazione arrivano qui.")
                        .font(Look.detail).foregroundStyle(.secondary)
                }
                ForEach(materials) { item in
                    if item.id != materials.first?.id { Divider().padding(.leading, 38) }
                    PadMaterialRow(item: item)
                }
            } deckRow: { item in
                PadMaterialRow(item: item)
            } pieceRow: { item in
                PadNotUnderstoodRow(item: item)
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { store.route = .study } label: { Label("Dashboard", systemImage: "chevron.left") }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = true } label: { Label("Modifica materia", systemImage: "pencil") }
                }
            }
            .tint(Color(.label))
            .sheet(isPresented: $editing) { PadSubjectEditor(subject: subject).tint(PadAccent.color) }
            .fullScreenCover(item: $opened) { PadMaterialViewer(item: $0.item, startNow: $0.start).tint(PadAccent.color) }
        } else {
            ContentUnavailableView("Materia non trovata", systemImage: "graduationcap")
        }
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
                    PadDoneButton { store.save(); dismiss() }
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
                Image(systemName: item.materialKind?.symbol ?? "doc").font(Look.body).foregroundStyle(.secondary).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title.isEmpty ? (item.materialKind?.title ?? "Materiale") : item.title).font(Look.body.weight(.medium)).lineLimit(1)
                    Text([subjectName, item.failure == nil ? item.materialSummary : "Preparazione non riuscita"].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .frame(minHeight: 60)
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
    var startNow = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch item.materialKind {
                case .flashcards: FlashcardSession(item: item, startNow: startNow)
                case .quiz: QuizSession(item: item)
                case .exercises: ExerciseList(item: item)
                case .simulation: ExamSimulationView(item: item)
                default:
                    ScrollView {
                        StudyMarkdown(text: item.text, size: 18)
                            .frame(maxWidth: 720, alignment: .leading).padding(28).frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Neutra: il comando giallo della schermata è quello in basso.
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fine", systemImage: "checkmark") { dismiss() }.tint(.primary)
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

