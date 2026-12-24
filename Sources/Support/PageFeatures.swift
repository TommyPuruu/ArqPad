#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Versioni della pagina (cronologia)

struct BlockSnapshot: Codable {
    var kind: String
    var text: String
    var indent: Int
    var sortIndex: Double
    var isChecked = false
    var isCollapsed = false
    var calloutIcon = ""
    var language = ""
    var formatting: Data?
    var color: String?
    var tableData: Data?
    var isToggleHeading = false
    var fileName: String?
    var urlString: String?
    var mediaWidth = 0.0
    var hasCaption = false
    var linkedPageID: UUID?
    var columnGroup: UUID?
    var columnIndex = 0
}

struct PageVersion: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var title: String
    var blocks: [BlockSnapshot]
    var note = ""
}

extension Page {
    var versions: [PageVersion] {
        get { versionsData.flatMap { try? JSONDecoder().decode([PageVersion].self, from: $0) } ?? [] }
        set { versionsData = try? JSONEncoder().encode(newValue) }
    }
}

extension Workspace {
    private func snapshot(_ block: Block) -> BlockSnapshot {
        BlockSnapshot(kind: block.kind.rawValue, text: block.text, indent: block.indent, sortIndex: block.sortIndex,
                      isChecked: block.isChecked, isCollapsed: block.isCollapsed, calloutIcon: block.calloutIcon,
                      language: block.language, formatting: block.formatting, color: block.color, tableData: block.tableData,
                      isToggleHeading: block.isToggleHeading, fileName: block.fileName, urlString: block.urlString,
                      mediaWidth: block.mediaWidth, hasCaption: block.hasCaption, linkedPageID: block.linkedPageID,
                      columnGroup: block.columnGroup, columnIndex: block.columnIndex)
    }

    /// Salva una versione della pagina (al massimo 30, le più vecchie vengono scartate).
    func saveVersion(_ page: Page, note: String = "") {
        var list = page.versions
        let blocks = page.sortedBlocks.map(snapshot)
        // Niente duplicati consecutivi identici.
        if let last = list.last, last.title == page.title, last.blocks.map(\.text) == blocks.map(\.text), last.blocks.map(\.kind) == blocks.map(\.kind) { return }
        list.append(PageVersion(title: page.title, blocks: blocks, note: note))
        page.versions = Array(list.suffix(30))
        save()
    }

    func restoreVersion(_ version: PageVersion, in page: Page) {
        saveVersion(page, note: "Prima del ripristino")
        for block in page.blocks ?? [] { context.delete(block) }
        page.title = version.title
        for snap in version.blocks {
            let b = Block(kind: BlockKind(rawValue: snap.kind) ?? .text, text: snap.text, indent: snap.indent, sortIndex: snap.sortIndex)
            b.isChecked = snap.isChecked; b.isCollapsed = snap.isCollapsed; b.calloutIcon = snap.calloutIcon
            b.language = snap.language; b.formatting = snap.formatting; b.color = snap.color; b.tableData = snap.tableData
            b.isToggleHeading = snap.isToggleHeading; b.fileName = snap.fileName; b.urlString = snap.urlString
            b.mediaWidth = snap.mediaWidth; b.hasCaption = snap.hasCaption; b.linkedPageID = snap.linkedPageID
            b.columnGroup = snap.columnGroup; b.columnIndex = snap.columnIndex
            context.insert(b)
            b.page = page
        }
        page.touch()
        save()
    }

    // MARK: Esporta / importa / link

    func markdown(of page: Page) -> String {
        let body = EditorController.markdown(for: page.sortedBlocks.filter { $0.kind != .page }, workspace: self)
        return (page.title.isEmpty ? "" : "# \(page.title)\n\n") + body
    }

    func html(of page: Page) -> String {
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        }
        var out = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>\(esc(page.displayTitle))</title>"
        out += "<style>body{font-family:-apple-system,sans-serif;max-width:720px;margin:40px auto;line-height:1.55;color:#37352f}table{border-collapse:collapse}td,th{border:1px solid #ddd;padding:4px 8px}pre{background:#f7f6f3;padding:12px;border-radius:4px}blockquote{border-left:3px solid #37352f;margin-left:0;padding-left:14px}</style></head><body>"
        out += "<h1>\(esc(page.displayTitle))</h1>\n"
        var list: String?
        func closeList() { if let l = list { out += "</\(l)>\n"; list = nil } }
        for b in page.sortedBlocks where b.kind != .page {
            let text = esc(b.text.replacingOccurrences(of: "\u{FFFC}", with: ""))
            switch b.kind {
            case .bullet, .numbered:
                let tag = b.kind == .bullet ? "ul" : "ol"
                if list != tag { closeList(); out += "<\(tag)>"; list = tag }
                out += "<li>\(text)</li>"
                continue
            default: closeList()
            }
            switch b.kind {
            case .heading1: out += "<h1>\(text)</h1>\n"
            case .heading2: out += "<h2>\(text)</h2>\n"
            case .heading3: out += "<h3>\(text)</h3>\n"
            case .todo: out += "<p>\(b.isChecked ? "☑" : "☐") \(text)</p>\n"
            case .quote: out += "<blockquote>\(text)</blockquote>\n"
            case .code: out += "<pre><code>\(text)</code></pre>\n"
            case .divider: out += "<hr>\n"
            case .callout: out += "<p>\(esc(b.calloutIcon)) \(text)</p>\n"
            case .graph: out += b.text.split(separator: "\n").map { "<p>\\[\(esc(GraphText.tex(String($0))))\\]</p>\n" }.joined()
            case .equation: out += "<p>\\[\(esc(Typst.tex(b.text)))\\]</p>\n"
            case .table:
                out += "<table>" + b.table.rows.enumerated().map { i, row in
                    "<tr>" + row.map { "<\(i == 0 && b.table.headerRow ? "th" : "td")>\(esc($0))</\(i == 0 && b.table.headerRow ? "th" : "td")>" }.joined() + "</tr>"
                }.joined() + "</table>\n"
            case .recording:
                out += "<p><strong>Registrazione: \(esc(b.text.isEmpty ? "Registrazione" : b.text))</strong></p>\n"
                if !b.transcript.isEmpty { out += "<blockquote>\(esc(b.transcriptText))</blockquote>\n" }
            case .image, .video, .audio, .file, .pdf, .bookmark, .embed:
                if let url = b.urlString { out += "<p><a href=\"\(esc(url))\">\(esc(b.fileName ?? url))</a></p>\n" }
            default: out += "<p>\(text)</p>\n"
            }
        }
        closeList()
        return out + "</body></html>"
    }

    func copyLink(_ page: Page) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("quaderno://page/\(page.id.uuidString)", forType: .string)
    }

    func copyMarkdown(_ page: Page) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown(of: page), forType: .string)
    }

    func export(_ page: Page, html asHTML: Bool) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (page.displayTitle) + (asHTML ? ".html" : ".md")
        panel.allowedContentTypes = [asHTML ? .html : UTType(filenameExtension: "md") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? (asHTML ? html(of: page) : markdown(of: page)).write(to: url, atomically: true, encoding: .utf8)
    }

    /// Crea una nuova pagina dal contenuto di un file Markdown o di testo.
    func importMarkdown() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText, .plainText]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            var lines = EditorController.parseMarkdown(text)
            var title = url.deletingPathExtension().lastPathComponent
            if let first = lines.first, first.kind == .heading1 { title = first.text; lines.removeFirst() }
            let page = createPage(title: title, open: false, addLink: false)
            for b in page.blocks ?? [] { context.delete(b) }
            for (i, line) in lines.enumerated() {
                let b = Block(kind: line.kind, text: line.text, indent: line.indent, sortIndex: Double(i))
                b.isChecked = line.checked
                b.language = line.language
                context.insert(b)
                b.page = page
            }
            if lines.isEmpty {
                let b = Block(kind: .text, sortIndex: 0)
                context.insert(b)
                b.page = page
            }
            save()
            open(page)
        }
    }
}

// MARK: - Cronologia versioni (popover)

struct VersionHistoryView: View {
    @Bindable var page: Page
    let workspace: Workspace
    let onRestore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Cronologia versioni").font(.system(size: 15, weight: .bold))
                Spacer()
                Button("Salva ora") { workspace.saveVersion(page, note: "Manuale") }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.small)
            }
            let versions = page.versions.reversed()
            if versions.isEmpty {
                Text("Nessuna versione salvata. Le versioni si salvano anche da sole ogni volta che apri la pagina dopo averla modificata.")
                    .font(.system(size: 12)).foregroundStyle(Theme.tertiaryText).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(versions.enumerated()), id: \.element.id) { index, v in
                        if index > 0 { Divider().padding(.leading, 40) }
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath").foregroundStyle(Theme.secondaryText).frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(v.date.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 13, weight: .medium))
                                Text("\(v.blocks.count) blocchi\(v.note.isEmpty ? "" : " · " + v.note)")
                                    .font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                            }
                            Spacer()
                            Button("Ripristina") { workspace.restoreVersion(v, in: page); onRestore() }
                                .controlSize(.small)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
            }
            .frame(maxHeight: 280)
        }
        .padding(16).frame(width: 380)
    }
}

// MARK: - Cerca nella pagina

struct FindBar: View {
    let editor: EditorController
    @Binding var isPresented: Bool
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool

    private var matches: [Block] {
        guard !query.isEmpty else { return [] }
        return editor.blocks.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.secondaryText)
            TextField("Cerca nella pagina", text: $query).textFieldStyle(.plain).focused($focused)
                .font(.system(size: 13))
                .onSubmit { step(1) }
                .onExitCommand { close() }
            if !query.isEmpty {
                Text(matches.isEmpty ? "Nessuno" : "\(min(index, matches.count - 1) + 1) di \(matches.count)")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(matches.isEmpty ? Color(nsColor: .systemRed) : Theme.secondaryText)
                    .fixedSize()
            }
            HStack(spacing: 0) {
                findButton("chevron.up", "Precedente (⇧↩)") { step(-1) }
                findButton("chevron.down", "Successivo (↩)") { step(1) }
            }
            .disabled(matches.isEmpty)
            findButton("xmark", "Chiudi (esc)") { close() }
        }
        .padding(.leading, 14).padding(.trailing, 6)
        .frame(width: 360, height: 38)
        .glassEffect(.regular, in: .capsule)
        .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
        .onChange(of: query) { _, _ in index = 0; jump(select: false) }
    }

    private func findButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.secondaryText)
        .hoverBackground(cornerRadius: 13)
        .help(help)
    }

    private func step(_ d: Int) {
        guard !matches.isEmpty else { return }
        index = (index + d + matches.count) % matches.count
        jump()
    }

    private func jump(select: Bool = true) {
        guard !matches.isEmpty else { return }
        let block = matches[min(index, matches.count - 1)]
        editor.scroll(to: block)
        guard select else { return }
        editor.selectBlock(block)
        // La selezione del blocco toglie il fuoco: lo restituiamo al campo di ricerca.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { focused = true }
    }

    private func close() {
        isPresented = false
        editor.clearBlockSelection()
    }
}
#endif
