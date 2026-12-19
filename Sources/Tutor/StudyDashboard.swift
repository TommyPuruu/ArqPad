#if os(macOS)
import SwiftData
import SwiftUI

/// Dashboard di studio: in cima i riquadri con il riassunto (come gli elenchi smart di Promemoria),
/// sotto le materie in un unico pannello. Un riquadro apre la sua libreria, divisa per materia.
struct StudyDashboard: View {
    @Environment(Workspace.self) private var workspace
    @Query(sort: [SortDescriptor(\Subject.sortIndex), SortDescriptor(\Subject.createdAt)]) private var allSubjects: [Subject]
    @Query(filter: #Predicate<StudyItem> { $0.resolvedAt == nil }, sort: \StudyItem.createdAt, order: .reverse) private var openItems: [StudyItem]
    // Ridisegna quando cambia lo stato di una pagina.
    @Query(filter: #Predicate<Page> { $0.isTrashed == false }) private var pages: [Page]
    @State private var editing: Subject?
    @State private var creating = false
    @State private var opened: StudyItem?
    @State private var deleting: Subject?
    /// Libreria aperta da un riquadro; nil = Dashboard.
    @State private var library: SmartList?
    @State private var contentWidth: CGFloat = 800
    @State private var measured = false

    private var subjects: [Subject] { allSubjects.filter { $0.spaceID == workspace.currentSpaceID } }

    var body: some View {
        let subjects = self.subjects
        let data = DashboardData(subjects: subjects, workspace: workspace, openItems: openItems)
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let library {
                    libraryView(library, data)
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                } else {
                    Group {
                        header
                        if !subjects.isEmpty {
                            // 6 riquadri su 3 o 2 colonne: le righe sono sempre piene.
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: contentWidth >= 520 ? 3 : 2), spacing: 10) {
                                ForEach(SmartList.allCases) { list in
                                    SmartTile(list: list, count: data.count(list)) {
                                        withAnimation(.smooth(duration: 0.35)) { library = list }
                                    }
                                }
                            }
                            .animation(measured ? .smooth(duration: 0.35) : nil, value: contentWidth >= 520)
                        }
                        subjectsSection(subjects)
                    }
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 32).padding(.top, 24).padding(.bottom, 40)
            .frame(maxWidth: 980, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                contentWidth = width
                // Alla prima misura niente animazione: si anima solo quando cambia la finestra.
                if !measured { DispatchQueue.main.async { measured = true } }
            }
            .frame(maxWidth: .infinity)
        }
        .onExitCommand { if library != nil { withAnimation(.smooth(duration: 0.3)) { library = nil } } }
        .onChange(of: workspace.currentSpaceID) { library = nil }
        .sheet(isPresented: $creating) {
            SubjectEditor(subject: nil) { creating = false }.environment(workspace)
        }
        .sheet(item: $editing) { subject in
            SubjectEditor(subject: subject) { editing = nil }.environment(workspace)
        }
        .sheet(item: $opened) { item in
            MaterialViewer(item: item) { opened = nil }.environment(workspace)
        }
        .confirmationDialog("Eliminare la materia «\(deleting?.name ?? "")»?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Elimina la materia", role: .destructive) {
                if let deleting { workspace.context.delete(deleting); workspace.save() }
                deleting = nil
            }
        } message: {
            Text("Le pagine degli appunti restano dove sono: si perdono solo la materia, la sua chat e i suoi materiali.")
        }
    }

    // MARK: Titolo

    private var header: some View {
        HStack(alignment: .center) {
            Text("Dashboard").font(.largeTitle.weight(.bold))
            Spacer()
            Button { creating = true } label: { Label("Nuova materia", systemImage: "plus") }
                .buttonStyle(.glassProminent)
                .tint(Theme.accent)
                .controlSize(.large)
        }
    }

    // MARK: Libreria di un riquadro

    private func libraryView(_ list: SmartList, _ data: DashboardData) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Button {
                withAnimation(.smooth(duration: 0.3)) { library = nil }
            } label: {
                Label("Dashboard", systemImage: "chevron.left")
            }
            .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
            .controlSize(.large)
            .keyboardShortcut("[", modifiers: .command)

            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(list.title).font(.largeTitle.weight(.bold)).foregroundStyle(list.tint)
                    Text(list.subtitle).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(data.count(list))").font(.largeTitle.weight(.bold)).foregroundStyle(list.tint).monospacedDigit()
            }

            let groups = data.groups(list)
            if groups.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: list.symbol).font(.system(size: 28)).foregroundStyle(.tertiary)
                    Text("Niente qui per ora").font(.headline)
                    Text(list.emptyText).font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 32)
                .cardBackground()
            } else {
                ForEach(groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(group.subject?.color ?? Color.secondary).frame(width: 10, height: 10)
                            Text(group.subject.map { $0.name.isEmpty ? "Senza nome" : $0.name } ?? "Altre pagine")
                                .font(.subheadline.weight(.semibold))
                            Text("\(group.entries.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .padding(.horizontal, 4)
                        CardList(group.entries) { entry in
                            switch entry {
                            case .deck(let item): MaterialRow(item: item, generating: false) { opened = item }
                            case .exam(let subject): ExamRow(subject: subject)
                            case .topic(let t): TopicRow(page: t.page, subject: t.subject, explain: list == .notUnderstood, showsSubject: false)
                            case .piece(let item): NotUnderstoodRow(item: item)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Materie

    private func subjectsSection(_ subjects: [Subject]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Materie").font(.title.weight(.bold))
                Spacer()
                if !subjects.isEmpty { Text("\(subjects.count)").font(.title.weight(.bold)).monospacedDigit() }
            }
            .foregroundStyle(Theme.accent)
            if subjects.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "books.vertical").font(.system(size: 34)).foregroundStyle(.secondary)
                    Text("Nessuna materia").font(.title3.weight(.semibold))
                    Text("Crea una materia con il nome dell'esame, la data e le cartelle degli appunti. Ogni pagina diventa un argomento: segnandolo come studiato vedi crescere l'avanzamento.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                        .frame(maxWidth: 420)
                    Button("Nuova materia") { creating = true }
                        .buttonStyle(.glassProminent).tint(Theme.accent).controlSize(.large)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 32)
                .cardBackground()
            } else {
                // Un solo pannello; tra una materia e l'altra una linea rientrata da entrambi i lati.
                VStack(spacing: 0) {
                    let sorted = subjects.sorted { ($0.daysToExam ?? .max) < ($1.daysToExam ?? .max) }
                    ForEach(Array(sorted.enumerated()), id: \.element.id) { index, subject in
                        if index > 0 { Divider().padding(.horizontal, 20) }
                        SubjectRow(subject: subject, topics: workspace.topics(of: subject), progress: workspace.progress(of: subject))
                            .contextMenu {
                                Button("Apri") { workspace.open(.subject(subject.id)) }
                                Button("Modifica…") { editing = subject }
                                Divider()
                                Button("Elimina la materia…", role: .destructive) { deleting = subject }
                            }
                    }
                }
                .cardBackground()
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

/// Gli elenchi smart della Dashboard.
private enum SmartList: String, CaseIterable, Identifiable {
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

    var subtitle: String {
        switch self {
        case .review: "Mazzi di flashcard con carte da ripassare oggi, per materia"
        case .exams: "Esami in programma, dal più vicino"
        case .toStudy: "Argomenti ancora da affrontare, divisi per materia"
        case .notUnderstood: "Argomenti e passaggi segnati come non capiti, divisi per materia"
        case .studied: "Argomenti studiati, divisi per materia"
        case .mastered: "Argomenti che sai bene, divisi per materia"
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
        case .toStudy: Color(nsColor: .systemGray)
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

    var emptyText: String {
        switch self {
        case .review: "Nessuna carta da ripassare oggi. Prepara delle flashcard dalla pagina di una materia."
        case .exams: "Nessun esame in programma. Aggiungi la data con Modifica… nella materia."
        case .toStudy: "Hai già affrontato tutti gli argomenti."
        case .notUnderstood: "Quando qualcosa non ti è chiaro, selezionalo in una pagina, premi le stelline nella barra di formattazione e scegli Segna come non capito."
        case .studied: "Quando studi un argomento, segnalo come Studiato dal pallino accanto al titolo."
        case .mastered: "Gli argomenti che sai bene, segnali come Padroneggiato."
        }
    }
}

/// Una riga della libreria.
private enum LibraryEntry: Identifiable {
    case deck(StudyItem)
    case exam(Subject)
    case topic(TopicEntry)
    case piece(StudyItem)
    var id: UUID {
        switch self {
        case .deck(let item), .piece(let item): item.id
        case .exam(let subject): subject.id
        case .topic(let t): t.page.id
        }
    }
}

/// Le righe di una materia nella libreria.
private struct LibraryGroup: Identifiable {
    let subject: Subject?
    var entries: [LibraryEntry]
    var id: UUID? { subject?.id }
}

/// Numeri ed elenchi della Dashboard, calcolati una volta per disegno.
@MainActor
private struct DashboardData {
    let subjects: [Subject]
    let decks: [StudyItem]
    let pieces: [(item: StudyItem, subject: Subject?)]
    let exams: [Subject]
    private let topicsByStatus: [TopicStatus: [TopicEntry]]
    /// Materie dall'esame più vicino.
    private let ordered: [Subject]

    init(subjects: [Subject], workspace: Workspace, openItems: [StudyItem]) {
        self.subjects = subjects
        let ids = Set(subjects.map(\.id))
        decks = openItems.filter { $0.materialKind == .flashcards && ($0.subjectID.map(ids.contains) ?? false) && $0.dueCards > 0 }
        exams = subjects.filter { ($0.daysToExam ?? -1) >= 0 }.sorted { ($0.daysToExam ?? 0) < ($1.daysToExam ?? 0) }
        ordered = subjects.sorted(by: { ($0.daysToExam ?? .max) < ($1.daysToExam ?? .max) })
        var grouped: [TopicStatus: [TopicEntry]] = [:]
        var owner: [UUID: Subject] = [:]
        for subject in ordered {
            for page in workspace.topics(of: subject) {
                grouped[page.topicStatus, default: []].append(TopicEntry(page: page, subject: subject))
                if owner[page.id] == nil { owner[page.id] = subject }
            }
        }
        topicsByStatus = grouped
        pieces = openItems.compactMap { item in
            guard item.kind == "nonCapito" else { return nil }
            guard let id = item.pageID else { return workspace.currentSpaceID == nil ? (item, nil) : nil }
            guard let page = workspace.page(with: id), workspace.isInCurrentSpace(page), !page.isEffectivelyTrashed else { return nil }
            return (item, owner[id])
        }
    }

    var due: Int { decks.reduce(0) { $0 + $1.dueCards } }

    func topics(_ status: TopicStatus) -> [TopicEntry] { topicsByStatus[status] ?? [] }

    func count(_ list: SmartList) -> Int {
        switch list {
        case .review: due
        case .exams: exams.count
        case .notUnderstood: topics(.notUnderstood).count + pieces.count
        default: topics(list.status!).count
        }
    }

    /// Le righe della libreria, divise per materia (dall'esame più vicino).
    func groups(_ list: SmartList) -> [LibraryGroup] {
        var entries: [(Subject?, LibraryEntry)] = []
        switch list {
        case .review:
            entries = decks.map { item in (subjects.first { $0.id == item.subjectID }, .deck(item)) }
        case .exams:
            entries = exams.map { ($0, .exam($0)) }
        case .notUnderstood:
            entries = topics(.notUnderstood).map { ($0.subject, .topic($0)) } + pieces.map { ($0.subject, .piece($0.item)) }
        default:
            entries = topics(list.status!).map { ($0.subject, .topic($0)) }
        }
        var result: [LibraryGroup] = ordered.compactMap { subject in
            let rows = entries.filter { $0.0?.id == subject.id }.map(\.1)
            return rows.isEmpty ? nil : LibraryGroup(subject: subject, entries: rows)
        }
        let loose = entries.filter { $0.0 == nil }.map(\.1)
        if !loose.isEmpty { result.append(LibraryGroup(subject: nil, entries: loose)) }
        return result
    }
}

/// Riquadro come gli elenchi smart di Promemoria: colore con la luce, icona e numero in alto, nome in basso.
private struct SmartTile: View {
    let list: SmartList
    let count: Int
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top) {
                    Image(systemName: list.symbol).font(.system(size: 17, weight: .semibold))
                    Spacer(minLength: 2)
                    Text("\(count)").font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                }
                Text(list.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 11).padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(list.tint.gradient.opacity(0.85)))
            .overlay {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center), lineWidth: 0.5)
            }
            .brightness(hovered ? 0.04 : 0)
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel("\(list.title), \(count)")
        .accessibilityHint("Apre l'elenco")
    }
}

/// Un esame: materia, data e quanti giorni mancano.
private struct ExamRow: View {
    let subject: Subject
    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "book.closed.fill")
                .font(.system(size: 11)).foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(subject.color.gradient))
            VStack(alignment: .leading, spacing: 1) {
                Text(subject.name).lineLimit(1)
                if let date = subject.examDate {
                    Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(Locale(identifier: "it_IT"))))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let days = subject.daysToExam {
                Text(days == 0 ? "Oggi" : days == 1 ? "Domani" : "tra \(days) giorni")
                    .font(.callout.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(days <= 7 ? AnyShapeStyle(Color.orange) : AnyShapeStyle(HierarchicalShapeStyle.secondary))
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .onTapGesture { workspace.open(.subject(subject.id)) }
    }
}

private struct TopicEntry: Identifiable {
    let page: Page
    let subject: Subject
    var id: UUID { page.id }
}

// MARK: - Pezzi della dashboard

/// Sfondo delle schede: riempimento di sistema, angoli continui.
private extension View {
    func cardBackground() -> some View {
        background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator.opacity(0.4), lineWidth: 0.5))
    }
}

/// Elenco a righe dentro una scheda, con i separatori rientrati come negli elenchi di sistema.
private struct CardList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let row: (Item) -> Row

    init(_ items: [Item], @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.row = row
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider().padding(.leading, 44) }
                HoverRow { row(item) }
            }
        }
        .padding(.vertical, 4)
        .cardBackground()
    }
}

private struct HoverRow<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var hovered = false

    var body: some View {
        content
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hovered ? Color.primary.opacity(0.06) : Color.clear).padding(.horizontal, 4))
            .onHover { hovered = $0 }
    }
}

/// Riga di una materia: anello blu con la percentuale, nome, dettagli con le ore e i pallini degli stati.
private struct SubjectRow: View {
    let subject: Subject
    let topics: [Page]
    let progress: Double
    @Environment(Workspace.self) private var workspace
    @State private var hovered = false

    private static let states: [(TopicStatus, Color)] = [
        (.toStudy, Color(nsColor: .systemGray)), (.studied, .indigo), (.notUnderstood, .orange), (.mastered, .green),
    ]

    var body: some View {
        Button { workspace.open(.subject(subject.id)) } label: {
            HStack(spacing: 20) {
                ProgressRing(progress: progress)
                VStack(alignment: .leading, spacing: 4) {
                    Text(subject.name.isEmpty ? "Senza nome" : subject.name)
                        .font(.system(size: 16, weight: .bold)).lineLimit(1)
                    Text(details).font(.caption).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 26) {
                        ForEach(Self.states, id: \.0) { status, color in
                            HStack(spacing: 6) {
                                Circle().fill(color).frame(width: 8, height: 8)
                                Text("\(topics.filter { $0.topicStatus == status }.count)")
                                    .font(.system(size: 14, weight: .bold)).monospacedDigit()
                                Text(status.title).font(.caption).foregroundStyle(.secondary)
                            }
                            .fixedSize()
                        }
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 20).padding(.vertical, 18)
            .background(hovered ? Color.primary.opacity(0.04) : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help("Apri la materia")
    }

    /// Esame, CFU, argomenti e ore: ogni CFU vale 25 ore, quelle fatte seguono l'avanzamento.
    private var details: String {
        var parts: [String] = []
        if let exam = subject.examLabel { parts.append(exam) }
        if subject.cfu > 0 { parts.append("\(subject.cfu) CFU") }
        parts.append(topics.count == 1 ? "1 argomento" : "\(topics.count) argomenti")
        if subject.cfu > 0 {
            let total = subject.cfu * 25
            parts.append("\(Int((Double(total) * progress).rounded())) di \(total) ore")
        }
        return parts.joined(separator: " · ")
    }
}

/// Anello dell'avanzamento, sempre blu di sistema, con la percentuale al centro.
private struct ProgressRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 8)
            Circle()
                .trim(from: 0, to: max(0.001, progress))
                .stroke(Color.blue, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int((progress * 100).rounded()))%")
                .font(.system(size: 14, weight: .bold)).monospacedDigit()
                .minimumScaleFactor(0.8).lineLimit(1)
                .padding(.horizontal, 12)
        }
        .padding(4)
        .frame(width: 72, height: 72)
        .animation(.smooth(duration: 0.4), value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Avanzamento \(Int((progress * 100).rounded())) per cento")
    }
}

/// Un argomento: stato, titolo e materia. Clic = apre la pagina; "Spiegamelo" risponde nella chat generale, accanto.
struct TopicRow: View {
    @Bindable var page: Page
    let subject: Subject
    var explain = false
    var showsSubject = true
    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(spacing: 10) {
            TopicStatusMenu(page: page)
            PageGlyph(page: page, size: 14).frame(width: 20)
            Text(page.displayTitle).lineLimit(1)
            if showsSubject { Text(subject.name).font(.caption).foregroundStyle(.secondary) }
            Spacer(minLength: 8)
            if explain {
                Button("Spiegamelo") {
                    workspace.setTutorShown(true)
                    workspace.tutor.send(
                        "Non ho capito l'argomento della pagina «\(page.displayTitle)» (id: \(page.id.uuidString)). Leggila e spiegamela passo per passo, con un esempio.",
                        display: "Spiegami «\(page.displayTitle)»")
                }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.small)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { workspace.open(page) }
    }
}

/// Pallino colorato con il menu degli stati.
struct TopicStatusMenu: View {
    @Bindable var page: Page
    var showsTitle = false

    var body: some View {
        Menu {
            Picker("Stato", selection: Binding(get: { page.topicStatus }, set: { page.topicStatus = $0; page.touch() })) {
                ForEach(TopicStatus.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Circle().fill(page.topicStatus.color).frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(.separator, lineWidth: page.topicStatus == .toStudy ? 1 : 0))
                if showsTitle {
                    Text(page.topicStatus.title).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(showsTitle ? .visible : .hidden)
        .fixedSize()
        .help("Stato dell'argomento: \(page.topicStatus.title)")
    }
}

private struct NotUnderstoodRow: View {
    let item: StudyItem
    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "questionmark.circle").foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 3) {
                Text("«\(item.text)»").lineLimit(3)
                if let id = item.pageID, let page = workspace.page(with: id) {
                    Button(page.displayTitle) { workspace.open(page) }
                        .buttonStyle(.link).font(.caption)
                }
            }
            Spacer(minLength: 8)
            Button("Spiegamelo") { StudyMenu.perform(.explain, text: item.text, pageID: item.pageID) }
            Button("Capito") { item.resolvedAt = Date(); workspace.save() }
                .help("Toglilo dall'elenco")
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
        .controlSize(.small)
    }
}
#endif
