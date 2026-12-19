import Foundation
import SwiftUI
#if os(macOS)
import AppKit
import UserNotifications

// MARK: - Menzioni in linea (@pagina, @data, promemoria) ed emoji con ":"

enum EmojiNames {
    /// Parole italiane per le emoji più comuni, oltre al nome ufficiale inglese.
    static let italian: [String: String] = [
        "😀": "sorriso felice", "😂": "ridere lacrime", "😍": "innamorato cuori", "😎": "occhiali figo", "🤔": "pensare dubbio",
        "😭": "piangere triste", "😱": "paura urlo", "👍": "pollice ok bene", "👎": "pollice giu male", "👏": "applauso bravo",
        "🙏": "grazie preghiera", "💪": "forza muscoli", "🧠": "cervello", "👀": "occhi guardare", "❤️": "cuore amore rosso",
        "🔥": "fuoco", "✨": "brillantini stelle", "⭐️": "stella", "✅": "fatto spunta", "❌": "croce no sbagliato",
        "⚠️": "attenzione avviso", "💡": "idea lampadina", "📌": "puntina fissare", "📅": "calendario data", "📝": "nota appunti scrivere",
        "📚": "libri studio", "🎯": "obiettivo bersaglio", "🚀": "razzo lancio", "🎉": "festa coriandoli", "☕️": "caffe",
        "🍕": "pizza", "🍎": "mela", "🐶": "cane", "🐱": "gatto", "🌞": "sole", "🌙": "luna notte", "🌈": "arcobaleno",
        "💰": "soldi denaro", "🏠": "casa", "💻": "computer portatile", "📱": "telefono cellulare", "🎵": "musica nota",
        "⏰": "sveglia orologio", "🔒": "lucchetto chiuso", "🔑": "chiave", "📦": "pacco scatola", "🎁": "regalo",
        "😊": "sorriso contento", "😴": "sonno dormire", "🤯": "esplosione testa", "🥳": "festa compleanno", "👋": "ciao saluto mano",
    ]

    static func name(_ emoji: String) -> String {
        let mutable = NSMutableString(string: emoji)
        CFStringTransform(mutable, nil, "Any-Name" as CFString, false)
        let english = (mutable as String).replacingOccurrences(of: "\\N{", with: "").replacingOccurrences(of: "}", with: " ").lowercased()
        return (italian[emoji] ?? "") + " " + english
    }

    static func matches(_ emoji: String, _ query: String) -> Bool {
        name(emoji).localizedCaseInsensitiveContains(query)
    }

    static let all: [String] = {
        var seen = Set<String>()
        var result: [String] = []
        for (_, list) in EmojiCatalog.categories { for e in list where seen.insert(e).inserted { result.append(e) } }
        for e in ["🎉", "🌞", "🎵"] where seen.insert(e).inserted { result.append(e) }
        return result
    }()
}

extension EditorController {
    func mentionItems(for state: MentionState) -> [MentionItem] {
        let q = state.query.lowercased().trimmingCharacters(in: .whitespaces)
        switch state.trigger {
        case .colon:
            guard !q.isEmpty else { return [] }
            return EmojiNames.all
                .map { ($0, EmojiNames.name($0)) }
                .filter { $0.1.split(separator: " ").contains { $0.hasPrefix(q) } }
                .prefix(8)
                .map { MentionItem.emoji($0.0, $0.1.trimmingCharacters(in: .whitespaces).components(separatedBy: " ").first ?? "") }
        case .at, .brackets:
            var items: [MentionItem] = []
            let pages = workspace.allPages()
                .filter { !$0.isEffectivelyTrashed && $0.id != page.id }
                .filter { q.isEmpty || $0.displayTitle.lowercased().contains(q) }
                .sorted { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }
                .prefix(q.isEmpty ? 4 : 6)
            var dateItems: [MentionItem] = []
            if state.trigger == .at {
                let dates = Self.parseDates(q)
                dateItems += dates.map { .date($0.0, $0.1) }
                if q.hasPrefix("remind") || q.hasPrefix("promemoria") || q.hasPrefix("ricorda") || q.isEmpty {
                    let tomorrow9 = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date().addingTimeInterval(86_400)) ?? Date()
                    dateItems.append(.reminder(tomorrow9, "Domani alle 9:00"))
                }
            }
            // Se la ricerca sembra una data, le date vengono prima delle pagine.
            if !q.isEmpty, !dateItems.isEmpty { items = dateItems }
            items += pages.map { .page($0.id, $0.icon, $0.displayTitle) }
            if q.isEmpty || dateItems.isEmpty { items += dateItems.filter { !items.contains($0) } }
            if state.trigger == .brackets || !q.isEmpty {
                items.append(.newSubpage(state.query.trimmingCharacters(in: .whitespaces)))
            }
            return items
        }
    }

    static func parseDates(_ q: String) -> [(Date, String)] { MentionDates.parse(q) }

    /// Controlla se si sta scrivendo una menzione (@, [[ o :) e aggiorna il menu.
    func updateMention(for block: Block, text: String, caret: Int) {
        let ns = text as NSString
        if var state = mention, state.blockID == block.id {
            let triggerLength = (state.trigger.rawValue as NSString).length
            guard caret >= state.location + triggerLength, state.location + triggerLength <= ns.length,
                  ns.substring(with: NSRange(location: state.location, length: triggerLength)) == state.trigger.rawValue else {
                mention = nil
                return
            }
            state.query = ns.substring(with: NSRange(location: state.location + triggerLength, length: caret - state.location - triggerLength))
            state.selection = 0
            // Chiude il menu se la ricerca non trova nulla per un po' o contiene a capo.
            if state.query.contains("\n") || state.query.count > 40 || (state.trigger == .colon && state.query.contains(" ")) {
                mention = nil
                return
            }
            mention = state
            if mentionItems(for: state).isEmpty && state.query.count > 2 && state.trigger != .colon { mention = nil }
            return
        }
        guard caret > 0, caret <= ns.length, block.kind.isTextual, block.kind != .code else { return }
        let last = ns.substring(with: NSRange(location: caret - 1, length: 1))
        let before = caret >= 2 ? ns.substring(with: NSRange(location: caret - 2, length: 1)) : " "
        let boundary = before == " " || before == "\n" || before == "(" || caret == 1
        if last == "@", boundary {
            mention = MentionState(blockID: block.id, location: caret - 1, trigger: .at)
        } else if last == "[", before == "[" {
            mention = MentionState(blockID: block.id, location: caret - 2, trigger: .brackets)
        }
    }

    func handleMentionCommand(_ command: TextCommand) -> Bool {
        guard var state = mention else { return false }
        let items = mentionItems(for: state)
        switch command {
        case .up:
            guard !items.isEmpty else { return false }
            state.selection = (state.selection - 1 + items.count) % items.count
            mention = state
            return true
        case .down:
            guard !items.isEmpty else { return false }
            state.selection = (state.selection + 1) % items.count
            mention = state
            return true
        case .returnKey, .tab:
            guard items.indices.contains(state.selection) else { mention = nil; return false }
            applyMention(items[state.selection])
            return true
        case .escape:
            mention = nil
            return true
        default:
            return false
        }
    }

    func applyMention(_ item: MentionItem) {
        guard let state = mention, let block = block(with: state.blockID) else { return }
        mention = nil
        let ns = block.text as NSString
        let length = min((state.trigger.rawValue as NSString).length + (state.query as NSString).length, ns.length - state.location)
        let removed = NSRange(location: state.location, length: max(0, length))
        var runs = block.runs.removing(removed)
        var text = ns.replacingCharacters(in: removed, with: "")
        let at = state.location

        func insert(_ mention: Mention) {
            var format = InlineFormat()
            format.mention = mention.raw
            text = (text as NSString).replacingCharacters(in: NSRange(location: at, length: 0), with: "\u{FFFC} ")
            runs = runs.inserting([InlineRun(location: 0, length: 1, format: format)], at: at, length: 2)
            block.text = text
            block.runs = runs
            focus(block, caret: .offset(at + 2))
        }

        switch item {
        case .page(let id, _, _):
            insert(.page(id))
        case .newSubpage(let title):
            let sub = workspace.createPage(in: page, title: title, open: false, addLink: false)
            insert(.page(sub.id))
        case .date(let date, _):
            insert(.date(date))
        case .reminder(let date, _):
            insert(.reminder(date))
            Reminders.schedule(date, pageTitle: page.displayTitle, pageID: page.id)
        case .emoji(let emoji, _):
            text = (text as NSString).replacingCharacters(in: NSRange(location: at, length: 0), with: emoji)
            let len = (emoji as NSString).length
            runs = runs.inserting([], at: at, length: len)
            block.text = text
            block.runs = runs
            focus(block, caret: .offset(at + len))
        }
        page.touch()
    }
}

// MARK: - Vista del menu

struct MentionMenuView: View {
    let editor: EditorController
    let state: MentionState
    @Environment(\.popupMaxHeight) private var maxHeight

    var body: some View {
        let items = editor.mentionItems(for: state)
        VStack(alignment: .leading, spacing: 0) {
            if items.isEmpty {
                Text(state.trigger == .colon ? "Scrivi il nome di un'emoji" : "Nessun risultato")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .padding(12)
            } else {
                ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(items.enumerated()), id: \.element) { index, item in
                        if index == 0 || items[index - 1].section != item.section {
                            Text(item.section)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.secondaryText)
                                .padding(.horizontal, 10)
                                .padding(.top, 8)
                                .padding(.bottom, 2)
                        }
                        row(item, selected: index == state.selection)
                            .onHover { inside in
                                if inside, editor.mention?.selection != index { editor.mention?.selection = index }
                            }
                            .onTapGesture { editor.applyMention(item) }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 6)
                }
                .frame(maxHeight: maxHeight).wheelScrollFix()
            }
        }
        .frame(width: 300)
        .fixedSize(horizontal: false, vertical: true)
        .glassPanel(cornerRadius: 16)
    }

    @ViewBuilder
    private func row(_ item: MentionItem, selected: Bool) -> some View {
        HStack(spacing: 8) {
            switch item {
            case .page(_, let icon, let title):
                IconView(icon).frame(width: 20)
                Text(title).lineLimit(1)
            case .newSubpage(let title):
                Image(systemName: "plus").frame(width: 20)
                Text(title.isEmpty ? "Aggiungi una nuova sottopagina" : "Nuova sottopagina \u{201C}\(title)\u{201D}").lineLimit(1)
            case .date(_, let label):
                Image(systemName: "calendar").frame(width: 20)
                Text(label)
            case .reminder(_, let label):
                Image(systemName: "alarm").frame(width: 20)
                Text("Ricordamelo: " + label)
            case .emoji(let emoji, let name):
                Text(emoji).frame(width: 20)
                Text(":" + name).foregroundStyle(Theme.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 14))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 8)
        .frame(height: 30)
        .menuRowBackground(selected)
        .contentShape(Rectangle())
    }
}

// MARK: - Pillola della menzione nel testo

extension TextStyle {
    static func mentionAttachment(_ raw: String, font: NSFont, color: NSColor) -> NSTextAttachment {
        let attachment = NSTextAttachment()
        let label = Mention(raw: raw)?.label ?? "?"
        let isPage: Bool = if case .page = Mention(raw: raw) { true } else { false }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: isPage ? NSFont.systemFont(ofSize: font.pointSize, weight: .medium) : font,
            .foregroundColor: isPage ? color : Palette.secondaryText,
            .underlineStyle: isPage ? NSUnderlineStyle.single.rawValue : 0,
            .underlineColor: Palette.divider,
        ]
        let string = NSAttributedString(string: label, attributes: attrs)
        let size = string.size()
        let image = NSImage(size: NSSize(width: ceil(size.width) + 2, height: ceil(size.height)), flipped: false) { _ in
            string.draw(at: NSPoint(x: 1, y: 0))
            return true
        }
        attachment.attachmentCell = EquationAttachmentCell(image: image, baselineOffset: font.descender)
        return attachment
    }
}

// MARK: - Modifica della data di una menzione

@MainActor
final class MentionDatePopover: NSObject, NSPopoverDelegate {
    static let shared = MentionDatePopover()
    private var popover: NSPopover?

    func show(date: Date, reminder: Bool, relativeTo rect: NSRect, of view: NSView, onChange: @escaping (Date) -> Void) {
        popover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: MentionDateEditor(date: date, reminder: reminder, onChange: onChange))
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        self.popover = popover
    }

    func popoverDidClose(_ notification: Notification) { popover = nil }
}

struct MentionDateEditor: View {
    @State var date: Date
    let reminder: Bool
    let onChange: (Date) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if reminder {
                Label("Promemoria", systemImage: "bell.fill").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            MonthPicker(selection: $date, showsTime: reminder)
        }
        .padding(14)
        .frame(width: 250)
        .environment(\.locale, Locale(identifier: "it_IT"))
        .onChange(of: date) { _, value in onChange(value) }
    }
}
#endif
