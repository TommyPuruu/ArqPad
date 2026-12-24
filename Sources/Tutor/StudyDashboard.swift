#if os(macOS)
import SwiftData
import SwiftUI

/// La Dashboard di studio sul Mac: prepara i dati per `ExamDashboard`, la schermata comune con l'iPad.
struct StudyDashboard: View {
    @Environment(Workspace.self) private var workspace
    @Query(sort: [SortDescriptor(\Subject.sortIndex), SortDescriptor(\Subject.createdAt)]) private var allSubjects: [Subject]
    @Query(filter: #Predicate<StudyItem> { $0.resolvedAt == nil }, sort: \StudyItem.createdAt, order: .reverse) private var openItems: [StudyItem]
    // Ridisegna quando cambia lo stato di una pagina.
    @Query(filter: #Predicate<Page> { $0.isTrashed == false }, sort: \Page.updatedAt, order: .reverse) private var pages: [Page]
    @State private var editing: Subject?
    @State private var creating = false
    @State private var opened: OpenMaterial?
    /// La pagina da riprendere si sceglie quando si apre la Dashboard: segnare un argomento non la cambia.
    @State private var resumeID: UUID?

    var body: some View {
        ExamDashboard(data: data, actions: actions) { item in
            MaterialRow(item: item, generating: false, subjectName: allSubjects.first { $0.id == item.subjectID }?.name) { opened = OpenMaterial(item: item) }
        } pieceRow: { item in
            NotUnderstoodRow(item: item)
        }
        .id(workspace.currentSpaceID)
        .onAppear { resumeID = latest?.id }
        .onChange(of: workspace.currentSpaceID) { resumeID = latest?.id }
        .sheet(isPresented: $creating) {
            SubjectEditor(subject: nil) { creating = false }.environment(workspace)
        }
        .sheet(item: $editing) { subject in
            SubjectEditor(subject: subject) { editing = nil }.environment(workspace)
        }
        .sheet(item: $opened) { open in
            MaterialViewer(item: open.item, startNow: open.start) { opened = nil }.environment(workspace)
        }
    }

    private var latest: Page? { pages.first(where: canResume) }

    private func canResume(_ page: Page) -> Bool {
        !page.isFolder && !page.isTeamspace && !page.isDatabaseRow && !page.isDatabaseTemplate
            && !page.isEffectivelyTrashed && workspace.isInCurrentSpace(page)
    }

    private var data: ExamDashboardData {
        let subjects = allSubjects.filter { $0.spaceID == workspace.currentSpaceID }
        let ids = Set(subjects.map(\.id))
        var owner: [UUID: UUID] = [:]
        var entries = ExamEntry.sorted(subjects.map { subject in
            ExamEntry(subject: subject, topics: workspace.topics(of: subject), progress: workspace.progress(of: subject))
        })
        for entry in entries { for page in entry.topics where owner[page.id] == nil { owner[page.id] = entry.id } }

        var loose: [StudyItem] = []
        for item in openItems where item.kind == "nonCapito" {
            guard let id = item.pageID else {
                if workspace.currentSpaceID == nil { loose.append(item) }
                continue
            }
            guard let page = workspace.page(with: id), workspace.isInCurrentSpace(page), !page.isEffectivelyTrashed else { continue }
            if let index = entries.firstIndex(where: { $0.id == owner[id] }) { entries[index].pieces.append(item) } else { loose.append(item) }
        }
        return ExamDashboardData(
            decks: openItems.filter { ($0.subjectID.map(ids.contains) ?? false) && $0.dueCards > 0 },
            resume: resumeID.flatMap { id in pages.first { $0.id == id && canResume($0) } } ?? latest,
            entries: entries, loose: loose)
    }

    private var actions: ExamDashboardActions {
        ExamDashboardActions(
            openPage: { workspace.open($0) },
            openSubject: { workspace.open(.subject($0.id)) },
            openDeck: { opened = OpenMaterial(item: $0, start: true) },
            newSubject: { creating = true },
            edit: { editing = $0 },
            delete: { workspace.context.delete($0); workspace.save() },
            setStatus: { page, status in page.topicStatus = status; page.touch() },
            explain: { page in
                workspace.setTutorShown(true)
                workspace.tutor.send(
                    "Non ho capito l'argomento della pagina «\(page.displayTitle)» (id: \(page.id.uuidString)). Leggila e spiegamela passo per passo, con un esempio.",
                    display: "Spiegami «\(page.displayTitle)»")
            })
    }
}

/// Pallino colorato con il menu degli stati.
struct TopicStatusMenu: View {
    @Bindable var page: Page
    var showsTitle = false

    var body: some View {
        Menu {
            Picker("Stato", selection: Binding(get: { page.topicStatus }, set: { page.topicStatus = $0; page.touch() })) {
                ForEach(TopicStatus.ordered) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: page.topicStatus.symbol)
                    .foregroundStyle(page.topicStatus == .notUnderstood ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                if showsTitle { Text(page.topicStatus.title).foregroundStyle(.secondary) }
            }
            .font(Look.detail)
            .frame(height: 22).contentShape(.rect)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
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
