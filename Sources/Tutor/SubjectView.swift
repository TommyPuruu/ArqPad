#if os(macOS)
import SwiftData
import SwiftUI

/// Pagina di una materia: a sinistra materiali e argomenti in sezioni raggruppate (come Impostazioni di Sistema),
/// a destra la chat del tutor della materia, salvata.
struct SubjectView: View {
    let subject: Subject
    @Environment(Workspace.self) private var workspace
    @Query(sort: \StudyItem.createdAt, order: .reverse) private var allItems: [StudyItem]
    // Ridisegna quando cambia lo stato di una pagina.
    @Query(filter: #Predicate<Page> { $0.isTrashed == false }) private var pages: [Page]
    @State private var filter: TopicStatus?
    @State private var editing = false
    @State private var creating: MaterialKind?
    @State private var writingNotes = false
    @State private var opened: StudyItem?
    /// Larghezza della pagina con la chat, per limitare quanto si può allargare la chat.
    @State private var totalWidth: CGFloat = 1000

    private var materials: [StudyItem] { allItems.filter { $0.subjectID == subject.id && $0.materialKind != nil } }

    var body: some View {
        let topics = workspace.topics(of: subject)
        // La chat è un pannello laterale di sistema (inspector): si apre e si chiude con il pulsante Tutor
        // e si ridimensiona trascinando il bordo, come in Finder o Pages.
        // La pagina prende la larghezza che le lascia la finestra, non quella del contenuto:
        // cambiando categoria degli argomenti non si allarga e non finisce sotto la chat.
        GeometryReader { geo in
            Form {
                overview(topics)
                materialsSection
                topicsSection(topics)
                notUnderstoodSection(topics)
            }
            .formStyle(.grouped)
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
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
        .sheet(item: $opened) { item in
            MaterialViewer(item: item) { opened = nil }.environment(workspace)
        }
    }

    // MARK: Riepilogo

    private func overview(_ topics: [Page]) -> some View {
        let progress = workspace.progress(of: subject)
        return Section {
            HStack(spacing: 14) {
                Gauge(value: progress) {
                    EmptyView()
                } currentValueLabel: {
                    Text("\(Int((progress * 100).rounded()))%").font(.system(size: 11, weight: .bold)).monospacedDigit()
                        .minimumScaleFactor(0.7)
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(.blue)
                VStack(alignment: .leading, spacing: 3) {
                    Text(subject.name).font(.title2.weight(.semibold)).lineLimit(2)
                    Text(details(topics, progress: progress)).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Modifica…") { editing = true }.buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).fixedSize()
            }
            .padding(.vertical, 4)
        }
    }

    /// Come nella Dashboard: esame, CFU, argomenti e ore (25 per CFU, fatte secondo l'avanzamento).
    private func details(_ topics: [Page], progress: Double) -> String {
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

    // MARK: Materiali

    private var materialsSection: some View {
        Section {
            if materials.isEmpty && workspace.notesJobs.isEmpty {
                Text("Fai preparare al tutor flashcard, quiz, esercizi, simulazioni d'esame, un piano di studio, riassunti, formulari o appunti completi.")
                    .foregroundStyle(.secondary)
            }
            ForEach(workspace.notesJobs.sorted(by: { $0.value < $1.value }), id: \.key) { _, status in
                HStack {
                    Label(status, systemImage: "doc.richtext")
                    Spacer()
                    ProgressView().controlSize(.small)
                }
            }
            ForEach(materials) { item in
                MaterialRow(item: item, generating: workspace.generatingMaterials.contains(item.id)) { opened = item }
            }
        } header: {
            HStack {
                Text("Materiali")
                Spacer()
                NativeMenuButton {
                    [.item("Appunti", symbol: "doc.richtext") { writingNotes = true }, .separator]
                        + MaterialKind.allCases.map { kind in .item(kind.shortTitle, symbol: kind.symbol) { creating = kind } }
                } label: {
                    Label("Nuovo", systemImage: "plus")
                }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                .fixedSize()
            }
        }
    }

    // MARK: Argomenti

    @ViewBuilder
    private func filterButton(_ title: String, value: TopicStatus?) -> some View {
        if filter == value {
            Button(title) { filter = value }
                .buttonStyle(.glassProminent).buttonBorderShape(.capsule).tint(Theme.accent)
        } else {
            Button(title) { withAnimation(.smooth(duration: 0.2)) { filter = value } }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
        }
    }

    private func topicsSection(_ topics: [Page]) -> some View {
        let shown = filter.map { f in topics.filter { $0.topicStatus == f } } ?? topics
        return Section {
            // Filtri come pulsanti in vetro di sistema: quello scelto nel colore del tema.
            GlassEffectContainer {
                HStack(spacing: 6) {
                    filterButton("Tutti", value: nil)
                    ForEach(TopicStatus.allCases) { status in
                        filterButton(status.title, value: status)
                    }
                }
            }
            if topics.isEmpty {
                Text("Nessuna pagina: aggiungi una cartella o delle pagine con Modifica…").foregroundStyle(.secondary)
            } else if shown.isEmpty {
                Text("Nessun argomento in questo stato.").foregroundStyle(.secondary)
            }
            ForEach(shown) { page in
                SubjectTopicRow(page: page, subject: subject)
            }
        } header: {
            Text("Argomenti")
        }
    }

    // MARK: Non capito

    @ViewBuilder
    private func notUnderstoodSection(_ topics: [Page]) -> some View {
        let ids = Set(topics.map(\.id))
        let items = allItems.filter { $0.kind == "nonCapito" && $0.resolvedAt == nil && ($0.pageID.map(ids.contains) ?? false) }
        if !items.isEmpty {
            Section("Pezzi non capiti") {
                ForEach(items) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "questionmark.circle").foregroundStyle(.red)
                        Text("«\(item.text)»").lineLimit(3)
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
        }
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
        HStack(spacing: 10) {
            Image(systemName: item.materialKind?.symbol ?? "doc")
                .foregroundStyle(.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).lineLimit(1)
                Group {
                    if generating {
                        Text("Il tutor lo sta preparando…")
                    } else if let failure = item.failure {
                        Text(failure).foregroundStyle(.orange)
                    } else {
                        Text((subjectName.map { $0 + " · " } ?? "") + item.materialSummary)
                    }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            if generating {
                ProgressView().controlSize(.small)
            } else if item.failure != nil {
                Button("Riprova") { workspace.prepare(item) }.controlSize(.small)
            } else {
                if item.dueCards > 0 {
                    Text("\(item.dueCards)").font(.caption.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 7).padding(.vertical, 1)
                        .background(Capsule().fill(.quaternary))
                        .help("Carte da ripassare oggi")
                }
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
        .contentShape(Rectangle())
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

/// Riga di un argomento: stato (menu), titolo e cartella. Clic = apre la pagina; tasto destro = tutor e stato.
private struct SubjectTopicRow: View {
    @Bindable var page: Page
    let subject: Subject
    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(spacing: 10) {
            TopicStatusMenu(page: page)
            PageGlyph(page: page, size: 14).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(page.displayTitle).lineLimit(1)
                let path = page.pathAncestors.map(\.displayTitle).joined(separator: " › ")
                if !path.isEmpty {
                    Text(path).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
        .onTapGesture { workspace.open(page) }
        .contextMenu {
            Button("Spiegami questo argomento") { ask("Spiegami l'argomento") }
            Button("Interrogami su questo argomento") { ask("Fammi un quiz, una domanda alla volta, sull'argomento") }
            Button("Riassumilo in punti chiave") { ask("Riassumi in punti chiave l'argomento") }
            Divider()
            Picker("Stato", selection: Binding(get: { page.topicStatus }, set: { page.topicStatus = $0; page.touch() })) {
                ForEach(TopicStatus.allCases) { Text($0.title).tag($0) }
            }
            Divider()
            Button("Apri la pagina") { workspace.open(page) }
        }
    }

    private func ask(_ request: String) {
        workspace.tutor(for: subject).send(
            "\(request) della pagina «\(page.displayTitle)» (id: \(page.id.uuidString)). Leggila prima di rispondere.",
            display: "\(request) «\(page.displayTitle)»")
    }
}
#endif
