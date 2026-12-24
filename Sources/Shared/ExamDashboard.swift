import SwiftUI

// La Dashboard, uguale su Mac e iPad: che cosa fare oggi e quando sono gli esami.
// Chi la usa prepara i dati una volta sola e dice come aprire le cose.

/// Una materia con i suoi argomenti e i passaggi non capiti.
struct ExamEntry: Identifiable {
    let subject: Subject
    let topics: [Page]
    let progress: Double
    var pieces: [StudyItem] = []
    var id: UUID { subject.id }

    /// Prima gli esami in arrivo, dal più vicino; poi le materie senza data e quelle già date.
    static func sorted(_ entries: [ExamEntry]) -> [ExamEntry] {
        func rank(_ s: Subject) -> Int {
            guard let days = s.daysToExam else { return .max - 1 }
            return days >= 0 ? days : .max
        }
        return entries.enumerated()
            .sorted { (rank($0.element.subject), $0.offset) < (rank($1.element.subject), $1.offset) }
            .map(\.element)
    }
}

struct ExamDashboardData {
    /// Mazzi di flashcard con carte da ripassare oggi.
    var decks: [StudyItem]
    /// L'ultima pagina modificata.
    var resume: Page?
    var entries: [ExamEntry]
    /// Passaggi non capiti in pagine che non appartengono a nessuna materia.
    var loose: [StudyItem]
}

struct ExamDashboardActions {
    var openPage: (Page) -> Void
    var openSubject: (Subject) -> Void
    var openDeck: (StudyItem) -> Void
    var newSubject: () -> Void
    var edit: (Subject) -> Void
    var delete: (Subject) -> Void
    var setStatus: (Page, TopicStatus) -> Void
    /// Chiede al tutor di spiegare l'argomento (solo sul Mac).
    var explain: ((Page) -> Void)?
}

struct ExamDashboard<DeckRow: View, PieceRow: View>: View {
    let data: ExamDashboardData
    let actions: ExamDashboardActions
    @ViewBuilder let deckRow: (StudyItem) -> DeckRow
    @ViewBuilder let pieceRow: (StudyItem) -> PieceRow

    /// Mostra solo gli argomenti in questo stato.
    @State private var filter: TopicStatus?
    /// Materie aperte; nil = la prima, finché non si tocca niente.
    @State private var expanded: Set<UUID>?
    @State private var twoColumns = false
    @State private var deleting: Subject?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Dashboard").font(Look.screenTitle)
                    .accessibilityAddTraits(.isHeader)
                Text(StudyText.today).font(Look.detail).foregroundStyle(.secondary)
                    .padding(.top, 2).padding(.bottom, 22)
                todo
                if data.entries.isEmpty { empty } else { exams }
            }
            .frame(maxWidth: Look.column, alignment: .leading)
            .onGeometryChange(for: Bool.self) { $0.size.width > 520 } action: { twoColumns = $0 }
            .padding(.horizontal, Look.margin).padding(.top, 20).padding(.bottom, 48)
            .frame(maxWidth: .infinity)
        }
        .background(Look.paper)
        .confirmationDialog("Eliminare la materia «\(deleting.map(Self.name) ?? "")»?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Elimina la materia", role: .destructive) {
                if let deleting { actions.delete(deleting) }
                deleting = nil
            }
        } message: {
            Text("Le pagine degli appunti restano dove sono: si perdono solo la materia, la sua chat e i suoi materiali.")
        }
        #if os(macOS)
        .onExitCommand { withAnimation(.smooth(duration: 0.25)) { filter = nil } }
        #endif
    }

    // MARK: Da fare

    @ViewBuilder
    private var todo: some View {
        ReviewLead(decks: data.decks, open: actions.openDeck, deckRow: deckRow)
        if let page = data.resume {
            if !data.decks.isEmpty { Divider() }
            Button { actions.openPage(page) } label: {
                HStack(spacing: 12) {
                    LeadText(verb: "Riprendi", what: page.displayTitle)
                    Spacer(minLength: 0)
                    Text(StudyText.when(page.updatedAt)).font(Look.detail).foregroundStyle(.secondary).fixedSize()
                }
                .frame(minHeight: 52).contentShape(.rect)
                .rowHover()
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Esami

    @ViewBuilder
    private var exams: some View {
        HStack(spacing: 4) {
            Text("Esami").font(Look.section).accessibilityAddTraits(.isHeader)
            Spacer()
            StatusFilterMenu(filter: $filter, count: count)
            Button(action: actions.newSubject) { QuietIcon(symbol: "plus") }
                .buttonStyle(.plain).help("Nuova materia").accessibilityLabel("Nuova materia")
                .flushTrailing()
        }
        .padding(.top, 36).padding(.bottom, 4)

        ForEach(data.entries) { entry in
            if entry.id != data.entries.first?.id { Divider() }
            exam(entry)
        }
        if !data.loose.isEmpty, filter == nil || filter == .notUnderstood {
            Divider()
            Text("Non capito in altre pagine").font(Look.row).padding(.top, 16).padding(.bottom, 6)
            ForEach(data.loose) { pieceRow($0) }
        }
    }

    private func count(_ status: TopicStatus) -> Int {
        // Una pagina collegata a due materie conta una volta sola.
        let pages = Set(data.entries.flatMap(\.topics).filter { $0.topicStatus == status }.map(\.id)).count
        guard status == .notUnderstood else { return pages }
        return pages + data.loose.count + data.entries.reduce(0) { $0 + $1.pieces.count }
    }

    private func isOpen(_ entry: ExamEntry) -> Bool {
        filter != nil || (expanded.map { $0.contains(entry.id) } ?? (entry.id == data.entries.first?.id))
    }

    private func toggle(_ entry: ExamEntry) {
        var set = expanded ?? Set(data.entries.first.map { [$0.id] } ?? [])
        set.formSymmetricDifference([entry.id])
        withAnimation(.smooth(duration: 0.25)) { expanded = set }
    }

    @ViewBuilder
    private func exam(_ entry: ExamEntry) -> some View {
        let subject = entry.subject
        let open = isOpen(entry)
        Button { if filter == nil { toggle(entry) } else { actions.openSubject(subject) } } label: {
            HStack(spacing: 12) {
                Image(systemName: "book.closed").font(Look.row).foregroundStyle(Self.tint(subject))
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.name(subject)).font(Look.row).lineLimit(2)
                        .foregroundStyle(subject.name.isEmpty ? .secondary : .primary)
                    Text(StudyText.studied(entry.topics)).font(Look.detail).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    if let date = subject.examDate {
                        Text(StudyText.day(date)).font(Look.row)
                        Text(StudyText.distance(subject.daysToExam ?? 0)).font(Look.detail).foregroundStyle(.secondary)
                    } else {
                        Text("Senza data").font(Look.detail).foregroundStyle(.secondary)
                    }
                }
                .fixedSize()
                DisclosureArrow(open: open)
            }
            .frame(minHeight: Look.rowHeight).contentShape(.rect)
            .rowHover()
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "Aperta" : "Chiusa")
        .contextMenu {
            Button("Apri", systemImage: "arrow.up.forward.square") { actions.openSubject(subject) }
            Button("Modifica…", systemImage: "pencil") { actions.edit(subject) }
            Divider()
            Button("Elimina la materia…", systemImage: "trash", role: .destructive) { deleting = subject }
        }
        if open { content(entry) }
    }

    private func content(_ entry: ExamEntry) -> some View {
        let shown = entry.topics.filter { filter == nil || $0.topicStatus == filter }
        let pieces = filter == nil || filter == .notUnderstood ? entry.pieces : []
        return VStack(alignment: .leading, spacing: 0) {
            if shown.isEmpty, pieces.isEmpty {
                Text(entry.topics.isEmpty ? "Collega le pagine degli appunti da Modifica…" : "Nessun argomento")
                    .font(Look.detail).foregroundStyle(.secondary).frame(minHeight: Look.target)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 28), count: twoColumns ? 2 : 1), alignment: .leading, spacing: 0) {
                ForEach(shown) { topic($0) }
            }
            ForEach(pieces) { pieceRow($0).padding(.vertical, 4) }
            HStack {
                Button { actions.openSubject(entry.subject) } label: {
                    HStack(spacing: 5) {
                        Text("Apri la materia").fontWeight(.medium)
                        Image(systemName: "arrow.right").imageScale(.small)
                    }
                    .foregroundStyle(.primary)
                    .frame(minHeight: Look.target).contentShape(.rect)
                }
                .buttonStyle(.plain)
                Spacer()
                if let hours = StudyText.hours(entry.subject, progress: entry.progress) { Text(hours) }
            }
            .font(Look.detail).foregroundStyle(.secondary)
        }
        .padding(.leading, 38).padding(.bottom, 12)
    }

    private func topic(_ page: Page) -> some View {
        StudyTopicRow(
            page: page,
            open: { actions.openPage(page) },
            setStatus: { actions.setStatus(page, $0) },
            showsExplain: filter == .notUnderstood,
            explain: actions.explain.map { explain in { explain(page) } })
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Nessuna materia", systemImage: "graduationcap")
        } description: {
            Text("Crea una materia con il nome dell'esame, la data e le cartelle degli appunti. Ogni pagina diventa un argomento da studiare.")
        } actions: {
            Button("Nuova materia", action: actions.newSubject).buttonStyle(MainActionStyle())
        }
        .padding(.top, 36)
    }

    // MARK: Testi

    private static func tint(_ subject: Subject) -> Color {
        #if os(macOS)
        subject.color
        #else
        subject.tint
        #endif
    }

    private static func name(_ subject: Subject) -> String { subject.name.isEmpty ? "Senza nome" : subject.name }
}
