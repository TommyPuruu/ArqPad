import SwiftData
import SwiftUI

/// Home: saluto, pagine recenti e libreria, come sul Mac.
struct PadHomeView: View {
    @Environment(PadStore.self) private var store
    @Query private var recent: [Page]

    init() {
        var descriptor = FetchDescriptor<Page>(
            predicate: #Predicate { !$0.isTrashed && !$0.isTeamspace },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        // Solo le pagine che servono: la Home non carica tutto l'archivio.
        descriptor.fetchLimit = 60
        _recent = Query(descriptor)
    }

    private var shown: [Page] {
        recent.filter { page in
            !page.isEffectivelyTrashed && !page.isDatabaseRow && (page.teamspace?.id == store.currentSpaceID)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(greeting).font(.largeTitle.bold())
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(.subheadline).foregroundStyle(.secondary)
                }

                if !shown.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Recenti").font(.title3.weight(.semibold))
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(shown.prefix(10)) { page in
                                    Button { store.open(page) } label: { PadRecentCard(page: page) }
                                        .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollClipDisabled()
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Libreria").font(.title3.weight(.semibold))
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { page in
                            Button { store.open(page) } label: {
                                HStack(spacing: 12) {
                                    PadIcon(icon: page.icon, fallback: page.isFolder ? "folder" : page.isDatabase ? "tablecells" : "doc.text")
                                        .frame(width: 24)
                                    Text(page.displayTitle).lineLimit(1)
                                    Spacer()
                                    Text(page.updatedAt, format: .relative(presentation: .named))
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Home")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<13: "Buongiorno"
        case 13..<18: "Buon pomeriggio"
        default: "Buonasera"
        }
    }
}

private struct PadRecentCard: View {
    let page: Page

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PadIcon(icon: page.icon, fallback: page.isFolder ? "folder" : page.isDatabase ? "tablecells" : "doc.text")
                .font(.title3)
            Text(page.displayTitle).font(.headline).lineLimit(2)
            Text(preview).font(.caption).foregroundStyle(.secondary).lineLimit(3)
            Spacer(minLength: 0)
            Text(page.updatedAt, format: .dateTime.day().month(.abbreviated))
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(width: 156, height: 156, alignment: .topLeading)
        .background(.background.secondary, in: .rect(cornerRadius: 16))
    }

    private var preview: String {
        String(page.sortedBlocks.prefix(4).map(\.text).filter { !$0.isEmpty }.joined(separator: " · ").prefix(140))
    }
}

/// Eliminati di recente: ripristina o elimina per sempre.
struct PadTrashView: View {
    @Environment(PadStore.self) private var store
    @Query(filter: #Predicate<Page> { $0.isTrashed }, sort: \Page.trashedAt, order: .reverse) private var trashed: [Page]
    @State private var pendingDelete: Page?

    var body: some View {
        List {
            if trashed.isEmpty {
                ContentUnavailableView("Il cestino è vuoto", systemImage: "trash")
            }
            ForEach(trashed) { page in
                PadPageLabel(page: page)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { pendingDelete = page } label: { Label("Elimina", systemImage: "trash") }
                        Button { store.restore(page) } label: { Label("Ripristina", systemImage: "arrow.uturn.backward") }
                            .tint(.blue)
                    }
                    .contextMenu {
                        Button { store.restore(page) } label: { Label("Ripristina", systemImage: "arrow.uturn.backward") }
                        Button(role: .destructive) { pendingDelete = page } label: { Label("Elimina definitivamente", systemImage: "trash") }
                    }
            }
        }
        .navigationTitle("Eliminati di recente")
        .confirmationDialog("Eliminare definitivamente \"\(pendingDelete?.displayTitle ?? "")\"?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Elimina definitivamente", role: .destructive) {
                if let page = pendingDelete { store.deleteForever(page) }
                pendingDelete = nil
            }
        } message: {
            Text("Non potrai recuperarla.")
        }
    }
}
