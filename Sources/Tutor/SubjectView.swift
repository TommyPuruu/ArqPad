#if os(macOS)
import SwiftData
import SwiftUI

/// Pagina di una materia sul Mac: a sinistra `SubjectPage`, comune con l'iPad; a destra la chat del tutor, salvata.
struct SubjectView: View {
    let subject: Subject
    @Environment(Workspace.self) private var workspace
    @Query(sort: \StudyItem.createdAt, order: .reverse) private var allItems: [StudyItem]
    // Ridisegna quando cambia lo stato di una pagina.
    @Query(filter: #Predicate<Page> { $0.isTrashed == false }) private var pages: [Page]
    @State private var editing = false
    @State private var creating: MaterialKind?
    @State private var writingNotes = false
    @State private var opened: OpenMaterial?
    /// Larghezza della pagina con la chat, per limitare quanto si può allargare la chat.
    @State private var totalWidth: CGFloat = 1000

    private var materials: [StudyItem] { allItems.filter { $0.subjectID == subject.id && $0.materialKind != nil } }

    var body: some View {
        let topics = workspace.topics(of: subject)
        // La chat è un pannello laterale di sistema (inspector): si apre e si chiude con il pulsante Tutor
        // e si ridimensiona trascinando il bordo, come in Finder o Pages.
        SubjectPage(
            subject: subject, topics: topics, progress: workspace.progress(of: subject),
            decks: materials.filter { $0.dueCards > 0 },
            pieces: pieces(topics), actions: actions
        ) {
            NativeMenuButton {
                [.item("Appunti", symbol: "doc.richtext") { writingNotes = true }, .separator]
                    + MaterialKind.allCases.map { kind in .item(kind.shortTitle, symbol: kind.symbol) { creating = kind } }
            } label: {
                QuietIcon(symbol: "plus")
            }
            .buttonStyle(.plain).fixedSize()
            .help("Nuovo materiale").accessibilityLabel("Nuovo materiale")
            .flushTrailing()
        } materials: {
            materialList
        } deckRow: { item in
            MaterialRow(item: item, generating: false) { opened = OpenMaterial(item: item) }
        } pieceRow: { item in
            pieceRow(item)
        }
        .frame(minWidth: 580)
        .inspector(isPresented: Binding(get: { workspace.subjectTutorVisible }, set: { workspace.subjectTutorVisible = $0 })) {
            // Al massimo quanto lascia 580 punti alla pagina: la materia non viene mai tagliata o coperta.
            TutorPanel(tutor: workspace.tutor(for: subject), scope: .subject(subject.name))
                .inspectorColumnWidth(min: 280, ideal: 400, max: max(280, totalWidth - 580))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { totalWidth = $0 }
        .sheet(isPresented: $editing) {
            SubjectEditor(subject: subject) { editing = false }.environment(workspace)
        }
        .sheet(item: $creating) { kind in
            MaterialCreator(subject: subject, kind: kind) { creating = nil }.environment(workspace)
        }
        .sheet(isPresented: $writingNotes) {
            NotesCreator(subject: subject) { writingNotes = false }.environment(workspace)
        }
        .sheet(item: $opened) { open in
            MaterialViewer(item: open.item, startNow: open.start) { opened = nil }.environment(workspace)
        }
        #if DEBUG
        // Prova: "-apri-materiale <tipo>" apre il primo materiale di quel tipo, solo con l'archivio di prova.
        .task {
            let args = CommandLine.arguments
            if SyncConfig.testFolder != nil, let i = args.firstIndex(of: "-apri-materiale"), i + 1 < args.count {
                opened = materials.first { $0.kind == args[i + 1] }.map { OpenMaterial(item: $0) }
            }
        }
        #endif
    }

    private var actions: SubjectPageActions {
        SubjectPageActions(
            edit: { editing = true },
            openPage: { workspace.open($0) },
            openDeck: { opened = OpenMaterial(item: $0, start: true) },
            setStatus: { page, status in page.topicStatus = status; page.touch() },
            ask: { page, request in
                workspace.tutor(for: subject).send(
                    "\(request) della pagina «\(page.displayTitle)» (id: \(page.id.uuidString)). Leggila prima di rispondere.",
                    display: "\(request) «\(page.displayTitle)»")
            })
    }

    // MARK: Materiali

    @ViewBuilder
    private var materialList: some View {
        if materials.isEmpty && workspace.notesJobs.isEmpty {
            Text("Fai preparare al tutor flashcard, quiz, esercizi, simulazioni d'esame, un piano di studio, riassunti, formulari o appunti completi.")
                .font(Look.detail).foregroundStyle(.secondary)
        }
        ForEach(workspace.notesJobs.sorted(by: { $0.value < $1.value }), id: \.key) { _, status in
            HStack(spacing: 12) {
                Image(systemName: "doc.richtext").foregroundStyle(.secondary).frame(width: 26)
                Text(status).font(Look.body)
                Spacer()
                ProgressView().controlSize(.small)
            }
            .frame(minHeight: 48)
        }
        ForEach(materials) { item in
            if item.id != materials.first?.id { Divider().padding(.leading, 38) }
            MaterialRow(item: item, generating: workspace.generatingMaterials.contains(item.id)) { opened = OpenMaterial(item: item) }
        }
    }

    // MARK: Non capito

    private func pieces(_ topics: [Page]) -> [StudyItem] {
        let ids = Set(topics.map(\.id))
        return allItems.filter { $0.kind == "nonCapito" && $0.resolvedAt == nil && ($0.pageID.map(ids.contains) ?? false) }
    }

    private func pieceRow(_ item: StudyItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "questionmark.circle").foregroundStyle(.red).frame(width: 24)
            Text("«\(item.text)»").font(Look.body).lineLimit(3)
            Spacer(minLength: 6)
            Button("Spiegamelo") {
                workspace.tutor(for: subject).send(
                    "Non ho capito questo passaggio dei miei appunti\(item.pageID.flatMap { workspace.page(with: $0) }.map { " (pagina «\($0.displayTitle)», id: \($0.id.uuidString))" } ?? ""). Spiegamelo in modo chiaro, con un esempio:\n\n> \(item.text)",
                    display: "Spiegamelo: «\(item.text.prefix(140))»")
            }
            Button("Capito") { item.resolvedAt = Date(); workspace.save() }
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
        .controlSize(.small)
    }
}

/// Un materiale preparato: icona, titolo e riassunto; in preparazione o con errore.
struct MaterialRow: View {
    let item: StudyItem
    let generating: Bool
    var subjectName: String? = nil
    let open: () -> Void
    @Environment(Workspace.self) private var workspace
    @State private var hovered = false
    @State private var confirmDelete = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: item.materialKind?.symbol ?? "doc")
                .font(Look.body).foregroundStyle(.secondary).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(Look.body.weight(.medium)).lineLimit(1)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { if !generating && item.failure == nil { open() } }
                Group {
                    if generating {
                        Text("Il tutor lo sta preparando…")
                    } else if let failure = item.failure {
                        Text(failure).foregroundStyle(.orange)
                    } else {
                        Text((subjectName.map { $0 + " · " } ?? "") + item.materialSummary)
                    }
                }
                .font(Look.detail).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if generating {
                ProgressView().controlSize(.small)
            } else if item.failure != nil {
                Button("Riprova") { workspace.prepare(item) }.controlSize(.small)
            }
            Menu {
                actions
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .opacity(hovered ? 1 : 0.0001)
            .help("Altre azioni")
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .rowHover()
        .onHover { hovered = $0 }
        .onTapGesture { if !generating && item.failure == nil { open() } }
        .contextMenu { actions }
        .confirmationDialog("Eliminare «\(item.title)»?", isPresented: $confirmDelete) {
            Button("Elimina", role: .destructive) { workspace.deleteMaterial(item) }
        } message: {
            Text("Si perdono anche i progressi di ripasso. Non si può annullare.")
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button("Apri", systemImage: "arrow.up.forward.square") { open() }
            .disabled(generating || item.failure != nil)
        Button("Rifallo da capo", systemImage: "arrow.clockwise") { workspace.prepare(item) }
            .disabled(generating)
        Divider()
        Button("Elimina…", systemImage: "trash", role: .destructive) { confirmDelete = true }
    }
}

extension Workspace {
    func deleteMaterial(_ item: StudyItem) {
        generatingMaterials.remove(item.id)
        context.delete(item)
        save()
        showToast("Materiale eliminato")
    }
}

#endif
