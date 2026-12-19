#if os(macOS)
import SwiftUI

/// Colonna con le pagine della cartella, come l'elenco delle note in Note:
/// gruppi per data, titolo in grassetto, ora e anteprima sotto.
struct FolderListColumn: View {
    let folder: Page
    let current: Page?
    let workspace: Workspace

    private var groups: [(title: String, pages: [Page])] {
        let pages = folder.visibleChildren.sorted { $0.updatedAt > $1.updatedAt }
        let calendar = Calendar.current
        var today: [Page] = [], yesterday: [Page] = [], week: [Page] = [], older: [Page] = []
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: Date()) ?? .distantPast
        for page in pages {
            if calendar.isDateInToday(page.updatedAt) { today.append(page) }
            else if calendar.isDateInYesterday(page.updatedAt) { yesterday.append(page) }
            else if page.updatedAt > weekAgo { week.append(page) }
            else { older.append(page) }
        }
        return [("Oggi", today), ("Ieri", yesterday), ("Ultimi 7 giorni", week), ("Precedenti", older)].filter { !$0.1.isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(folder.displayTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button { workspace.createPage(in: folder) } label: {
                    Image(systemName: "square.and.pencil").font(.system(size: 13))
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain).hoverBackground(cornerRadius: 6).help("Nuova pagina in questa cartella")
                if current != nil {
                    Button { withAnimation(.easeOut(duration: 0.2)) { workspace.folderListCollapsed = true } } label: {
                        Image(systemName: "sidebar.squares.left").font(.system(size: 13))
                            .frame(width: 26, height: 26).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).hoverBackground(cornerRadius: 6).help("Chiudi l'elenco")
                }
            }
            .foregroundStyle(Theme.secondaryText)
            .padding(.leading, 18).padding(.trailing, 8)
            .frame(height: 36)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                ForEach(groups, id: \.title) { group in
                    Section {
                        VStack(spacing: 2) {
                            ForEach(group.pages, id: \.id) { page in
                                FolderListCard(page: page, isCurrent: page.id == current?.id, today: group.title == "Oggi") {
                                    workspace.open(page)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                    } header: {
                        Text(group.title)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
                            .background(Theme.listColumn)
                            .overlay(alignment: .bottom) { Rectangle().fill(Theme.divider).frame(height: 0.5) }
                    }
                }
                if groups.isEmpty {
                    Text("Nessuna pagina")
                        .font(.system(size: 13)).foregroundStyle(Theme.tertiaryText)
                        .frame(maxWidth: .infinity).padding(.top, 40)
                }
            }
        }
        .scrollIndicators(.never)
        }
        .frame(width: 236)
        .transition(.move(edge: .leading).combined(with: .opacity))
        .background(Theme.listColumn)
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.divider).frame(width: 0.5) }
    }
}

/// Vista a galleria come in Note: una scheda per pagina con l'anteprima del contenuto,
/// raggruppate per data. Un clic apre la pagina; Indietro torna alla galleria.
struct NotesGalleryView: View {
    let folder: Page
    let workspace: Workspace

    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 210), spacing: 18)]

    var body: some View {
        let pages = folder.visibleChildren.sorted { $0.updatedAt > $1.updatedAt }
        ScrollView {
            if pages.isEmpty {
                ContentUnavailableView("Cartella vuota", systemImage: "folder",
                                       description: Text("Crea una pagina con il pulsante Nuova pagina nella barra strumenti."))
                    .padding(.top, 80)
            } else {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 22) {
                    ForEach(pages, id: \.id) { page in
                        GalleryCard(page: page) { workspace.open(page) }
                    }
                }
                .padding(28)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}

struct GalleryCard: View {
    let page: Page
    let action: () -> Void
    @State private var hovering = false

    private var lines: [String] {
        page.sortedBlocks.map(\.text).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.prefix(9).map { $0 }
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Theme.chip)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(page.displayTitle).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.text)
                        if page.isDatabase {
                            Image(systemName: "tablecells").font(.system(size: 26)).foregroundStyle(Theme.tertiaryText)
                                .frame(maxWidth: .infinity).padding(.top, 30)
                        } else if page.isFolder {
                            Image(systemName: "folder.fill").font(.system(size: 30)).foregroundStyle(Theme.accent)
                                .frame(maxWidth: .infinity).padding(.top, 30)
                        } else {
                            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                                Text(line).font(.system(size: 7.5)).foregroundStyle(Theme.secondaryText).lineLimit(2)
                            }
                        }
                    }
                    .padding(12)
                }
                .frame(height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(hovering ? Theme.accent : Theme.divider, lineWidth: hovering ? 2 : 0.5))
                VStack(spacing: 2) {
                    Text(page.displayTitle).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(page.updatedAt.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                        .font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                }
                .frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct FolderListCard: View {
    let page: Page
    let isCurrent: Bool
    let today: Bool
    let action: () -> Void
    @State private var hovering = false

    private var time: String {
        today ? page.updatedAt.formatted(date: .omitted, time: .shortened)
              : page.updatedAt.formatted(.dateTime.day().month(.abbreviated))
    }

    private var preview: String {
        if page.isDatabase { return "Database" }
        if page.isFolder { return "Cartella" }
        let text = page.plainText.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        return text ?? "Nessun testo aggiuntivo"
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(page.displayTitle)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(isCurrent ? Color.white : Theme.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(time).foregroundStyle(isCurrent ? Color.white.opacity(0.95) : Theme.text)
                    Text(preview).foregroundStyle(isCurrent ? Color.white.opacity(0.7) : Theme.secondaryText)
                }
                .font(.system(size: 12))
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isCurrent ? Theme.accent.opacity(0.78) : (hovering ? Theme.hover : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
#endif
