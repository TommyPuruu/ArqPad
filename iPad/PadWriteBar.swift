import SwiftUI
import UIKit

/// Il blocco in cui si sta scrivendo: il pannello del formato legge da qui lo stile e lo cambia.
@Observable
final class PadActiveText {
    static let shared = PadActiveText()
    /// Stile sotto il cursore o della selezione; nil se non si scrive.
    private(set) var format: InlineFormat?
    @ObservationIgnored private weak var editor: PadTextEditor.Coordinator?

    func update(_ coordinator: PadTextEditor.Coordinator) {
        editor = coordinator
        let new = coordinator.currentFormat
        if format != new { format = new }
    }

    func end(_ coordinator: PadTextEditor.Coordinator) {
        guard editor === coordinator else { return }
        editor = nil
        format = nil
    }

    func toggle(_ path: WritableKeyPath<InlineFormat, Bool>) {
        guard let editor else { return }
        editor.toggle(path)
        update(editor)
    }

    /// Come in Note e sul Mac: un colore dà al testo la tinta e lo sfondo dello stesso colore.
    /// Separati si scelgono ancora dalla barra della tastiera.
    func setColor(_ id: String?) {
        guard let editor else { return }
        editor.setColor(text: .some(id), background: .some(id))
        update(editor)
    }
}

/// La barra di scrittura dell'iPad: gli strumenti scelti in "Personalizza barra strumenti", "+" e, accanto, la penna.
struct PadWriteBar: View {
    let page: Page
    let startPen: () -> Void
    @Environment(PadStore.self) private var store
    @State private var showFormat = false

    private var focusedKind: BlockKind? {
        store.focusedBlock.flatMap { store.block(with: $0) }.flatMap { $0.page?.id == page.id ? $0.kind : nil }
    }

    var body: some View {
        WriteBarShell(showPanel: showFormat) {
            WriteFormatPanel(state: FormatState(kind: focusedKind, inline: PadActiveText.shared.format),
                             actions: FormatActions(
                                kind: { store.insertFromToolbar($0, in: page) },
                                toggle: { PadActiveText.shared.toggle($0) },
                                color: { PadActiveText.shared.setColor($0) }
                             ))
        } tools: {
            let tools = PadBarSettings.shared.enabledTools
            ForEach(tools) { tool in
                // Una linea sottile separa il testo da ciò che si allega.
                if tool.id == "allega", tool != tools.first { WriteBarRule() }
                button(tool)
            }
            Menu {
                ForEach(store.slashSections(for: "").filter { $0.title != "Suggerimenti" && $0.title != "Colori" }, id: \.title) { section in
                    Section(section.title) { inserts(section.kinds) }
                }
            } label: { WriteBarIcon(symbol: "plus") }
                .menuOrder(.fixed)
                .accessibilityLabel("Inserisci")
        } side: {
            PadPenToggle(isOn: false, title: "Scrivi a mano sulla pagina", onGlass: true, action: startPen)
        }
        .tint(.primary)
    }

    @ViewBuilder
    private func button(_ tool: PadBarTool) -> some View {
        switch tool.id {
        case "formato":
            WriteBarButton(title: tool.title, symbol: "textformat", isOn: showFormat) {
                withAnimation(.smooth(duration: 0.22)) { showFormat.toggle() }
            }
        case "allega":
            Menu { inserts(PadPageView.attachKinds) } label: { WriteBarIcon(symbol: tool.symbol) }
                .menuOrder(.fixed)
                .accessibilityLabel(tool.title)
        case "pdf":
            WriteBarButton(title: tool.title, symbol: tool.symbol) { PadPDFExport.share(page, store: store) }
        default:
            WriteBarButton(title: tool.title, symbol: tool.symbol) {
                if let kind = tool.kind { store.insertFromToolbar(kind, in: page) }
            }
        }
    }

    private func inserts(_ kinds: [BlockKind]) -> some View {
        ForEach(kinds, id: \.self) { kind in
            Button { store.insertFromToolbar(kind, in: page) } label: { Label(kind.title, systemImage: kind.symbol) }
        }
    }
}
