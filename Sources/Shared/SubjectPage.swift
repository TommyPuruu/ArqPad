import SwiftUI

/// La pagina di una materia, uguale su Mac e iPad: esame, ripasso di oggi, materiali e argomenti.
/// Ogni app passa le proprie righe per i materiali e per i passaggi non capiti.
struct SubjectPage<AddMaterial: View, MaterialList: View, DeckRow: View, PieceRow: View>: View {
    let subject: Subject
    let topics: [Page]
    let progress: Double
    /// Mazzi con carte da ripassare oggi.
    let decks: [StudyItem]
    let pieces: [StudyItem]
    let actions: SubjectPageActions
    @ViewBuilder let addMaterial: () -> AddMaterial
    @ViewBuilder let materials: () -> MaterialList
    @ViewBuilder let deckRow: (StudyItem) -> DeckRow
    @ViewBuilder let pieceRow: (StudyItem) -> PieceRow

    @State private var filter: TopicStatus?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                if !decks.isEmpty {
                    ReviewLead(decks: decks, open: actions.openDeck, deckRow: deckRow).padding(.top, 22)
                }
                sectionTitle("Materiali", trailing: addMaterial).padding(.top, 32)
                materials()
                sectionTitle("Argomenti") {
                    if !topics.isEmpty {
                        StatusFilterMenu(filter: $filter, count: count)
                            .modifier(FlushWhen(on: filter == nil))
                    }
                }
                .padding(.top, 32)
                topicList
            }
            .frame(maxWidth: Look.column, alignment: .leading)
            .padding(.horizontal, Look.margin).padding(.top, 20).padding(.bottom, 48)
            .frame(maxWidth: .infinity)
        }
        .background(Look.paper)
        #if os(macOS)
        .onExitCommand { withAnimation(.smooth(duration: 0.25)) { filter = nil } }
        #endif
    }

    // MARK: Titolo

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(subject.name.isEmpty ? "Nuova materia" : subject.name).font(Look.screenTitle)
                    .accessibilityAddTraits(.isHeader)
                Text(exam).font(Look.row)
                Text([StudyText.studied(topics), StudyText.hours(subject, progress: progress)].compactMap { $0 }.joined(separator: " · "))
                    .font(Look.detail).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            #if os(macOS)
            // Sull'iPad la matita sta nella barra in alto.
            Button(action: actions.edit) { QuietIcon(symbol: "pencil") }
                .buttonStyle(.plain).help("Modifica la materia").accessibilityLabel("Modifica la materia")
                .flushTrailing()
                .padding(.top, 5)
            #endif
        }
    }

    private var exam: String {
        guard let date = subject.examDate else { return "Data dell'esame da decidere" }
        return "Esame il \(StudyText.day(date)), \(StudyText.distance(subject.daysToExam ?? 0))"
    }

    private func sectionTitle<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 4) {
            Text(title).font(Look.section).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
        .frame(minHeight: Look.target).padding(.bottom, 4)
    }

    // MARK: Argomenti

    private func count(_ status: TopicStatus) -> Int {
        topics.filter { $0.topicStatus == status }.count + (status == .notUnderstood ? pieces.count : 0)
    }

    @ViewBuilder
    private var topicList: some View {
        let shown = topics.filter { filter == nil || $0.topicStatus == filter }
        let shownPieces = filter == nil || filter == .notUnderstood ? pieces : []
        if topics.isEmpty {
            note("Nessuna pagina: collega gli appunti con la matita in alto.")
        } else if shown.isEmpty, shownPieces.isEmpty {
            note("Nessun argomento in questo stato.")
        }
        ForEach(shown) { page in
            StudyTopicRow(
                page: page,
                detail: page.pathAncestors.map(\.displayTitle).joined(separator: " › "),
                open: { actions.openPage(page) },
                setStatus: { actions.setStatus(page, $0) },
                showsExplain: filter == .notUnderstood,
                explain: actions.ask.map { ask in { ask(page, "Spiegami l'argomento") } },
                quiz: actions.ask.map { ask in { ask(page, "Fammi un quiz, una domanda alla volta, sull'argomento") } },
                summarize: actions.ask.map { ask in { ask(page, "Riassumi in punti chiave l'argomento") } })
        }
        if !shownPieces.isEmpty {
            Text("Pezzi non capiti").font(Look.row).padding(.top, 20).padding(.bottom, 4)
            ForEach(shownPieces) { pieceRow($0).padding(.vertical, 4) }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Look.detail).foregroundStyle(.secondary).frame(minHeight: Look.target, alignment: .leading)
    }
}

/// Al bordo solo quando è un'icona: la capsula del filtro attivo ci arriva già.
private struct FlushWhen: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View { if on { content.flushTrailing() } else { content } }
}

struct SubjectPageActions {
    var edit: () -> Void
    var openPage: (Page) -> Void
    var openDeck: (StudyItem) -> Void
    var setStatus: (Page, TopicStatus) -> Void
    /// Chiede qualcosa al tutor su una pagina (solo sul Mac).
    var ask: ((Page, String) -> Void)?
}
