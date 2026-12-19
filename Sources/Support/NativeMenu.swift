#if os(macOS)
import SwiftUI
import AppKit

/// Voce di un menu nativo di macOS.
enum MenuEntry {
    case item(String, symbol: String? = nil, checked: Bool = false, action: @MainActor () -> Void)
    case color(String, NSColor, checked: Bool = false, action: @MainActor () -> Void)
    case header(String)
    case separator
    /// Sottomenu (ad esempio Agente, Modello…).
    case submenu(String, symbol: String? = nil, [MenuEntry])
    /// Riga di testo non cliccabile (nota o voce non disponibile).
    case note(String, symbol: String? = nil)
}

extension NSMenu {
    /// Costruisce un NSMenu dalle voci, anche annidate.
    @MainActor static func build(_ entries: [MenuEntry]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in entries {
            switch entry {
            case .separator:
                menu.addItem(.separator())
            case .header(let title):
                menu.addItem(NSMenuItem.sectionHeader(title: title))
            case .color(let title, let color, let checked, let action):
                let item = ClosureMenuItem(title, handler: action)
                item.image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
                    color.setFill()
                    NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
                    return true
                }
                item.state = checked ? .on : .off
                menu.addItem(item)
            case .item(let title, let symbol, let checked, let action):
                let item = ClosureMenuItem(title, symbol: symbol, handler: action)
                item.state = checked ? .on : .off
                menu.addItem(item)
            case .submenu(let title, let symbol, let children):
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
                item.submenu = build(children)
                menu.addItem(item)
            case .note(let title, let symbol):
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
                item.isEnabled = false
                menu.addItem(item)
            }
        }
        return menu
    }
}

/// Pulsante che apre un vero NSMenu: le voci si allargano quanto serve e non vengono mai tagliate,
/// come i menu a comparsa di Note e Finder.
struct NativeMenuButton<Label: View>: View {
    let entries: () -> [MenuEntry]
    @ViewBuilder let label: () -> Label
    @State private var anchor = MenuAnchor()

    var body: some View {
        Button { present() } label: { label() }
            .background(MenuAnchorView(anchor: anchor))
    }

    private func present() {
        guard let view = anchor.view else { return }
        let menu = NSMenu.build(entries())
        menu.showItemImages()
        let y = view.isFlipped ? view.bounds.height + 4 : -4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: view)
    }
}

@MainActor final class MenuAnchor { weak var view: NSView? }

private struct MenuAnchorView: NSViewRepresentable {
    let anchor: MenuAnchor
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}
#endif
