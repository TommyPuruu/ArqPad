#if os(macOS)
import AppKit
import SwiftUI

/// La "maniglia" a sei puntini: clic = menu del blocco, trascinamento = sposta il blocco.
struct GripHandle: NSViewRepresentable {
    var blockID: UUID
    var makeMenu: () -> NSMenu
    var onDragStart: () -> Void
    var onDragEnd: () -> Void

    func makeNSView(context: Context) -> GripNSView {
        let view = GripNSView()
        view.configure(self)
        return view
    }

    func updateNSView(_ view: GripNSView, context: Context) {
        view.configure(self)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: GripNSView, context: Context) -> CGSize? {
        CGSize(width: 18, height: 24)
    }
}

final class GripNSView: NSView, NSDraggingSource {
    private var blockID = UUID()
    private var makeMenu: (() -> NSMenu)?
    private var onDragStart: (() -> Void)?
    private var onDragEnd: (() -> Void)?
    private var hovering = false
    private var tracking: NSTrackingArea?

    func configure(_ handle: GripHandle) {
        blockID = handle.blockID
        makeMenu = handle.makeMenu
        onDragStart = handle.onDragStart
        onDragEnd = handle.onDragEnd
        toolTip = "Trascina per spostare\nFai clic per aprire il menu"
    }

    override var intrinsicContentSize: NSSize { NSSize(width: 18, height: 24) }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        if hovering {
            Palette.hover.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
        }
        Palette.tertiaryText.setFill()
        let dot: CGFloat = 2.6
        let cols: [CGFloat] = [bounds.midX - 3, bounds.midX + 3]
        let rows: [CGFloat] = [bounds.midY - 5, bounds.midY, bounds.midY + 5]
        for x in cols {
            for y in rows {
                NSBezierPath(ovalIn: NSRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)).fill()
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let start = event.locationInWindow
        while let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            if next.type == .leftMouseUp {
                showMenu(with: event)
                return
            }
            let p = next.locationInWindow
            if hypot(p.x - start.x, p.y - start.y) > 4 {
                beginDrag(with: event)
                return
            }
        }
    }

    private func showMenu(with event: NSEvent) {
        guard let menu = makeMenu?() else { return }
        menu.showItemImages()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: self)
    }

    private func beginDrag(with event: NSEvent) {
        let item = NSPasteboardItem()
        item.setString(blockID.uuidString, forType: .quadernoBlock)
        let draggingItem = NSDraggingItem(pasteboardWriter: item)
        let image = NSImage(size: NSSize(width: 18, height: 24), flipped: false) { rect in
            Palette.tertiaryText.setFill()
            NSBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 6), xRadius: 2, yRadius: 2).fill()
            return true
        }
        draggingItem.setDraggingFrame(bounds, contents: image)
        onDragStart?()
        beginDraggingSession(with: [draggingItem], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? [.move, .copy] : []
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onDragEnd?()
    }
}

/// NSMenuItem con azione a closure, comodo per costruire menu al volo.
nonisolated final class ClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(_ title: String, symbol: String? = nil, key: String = "", handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }

    required init(coder: NSCoder) { fatalError("init(coder:) non supportato") }

    @MainActor @objc private func run() { handler() }
}

extension NSMenu {
    /// macOS 27 nasconde le immagini nei menu contestuali: le nostre (icone e campioni colore) devono vedersi, come in Notion.
    func showItemImages() {
        for item in items {
            if item.image != nil, #available(macOS 27.0, *) { item.preferredImageVisibility = .visible }
            item.submenu?.showItemImages()
        }
    }
}

/// Campo di ricerca in cima a un menu: filtra le voci mentre si scrive (come "Cerca azioni…" di Notion).
enum MenuSearchItem {
    static func make(placeholder: String) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        let view = MenuSearchView(frame: NSRect(x: 0, y: 0, width: 260, height: 34))
        view.field.placeholderString = placeholder
        view.item = item
        item.view = view
        return item
    }
}

final class MenuSearchView: NSView, NSSearchFieldDelegate {
    let field = NSSearchField()
    weak var item: NSMenuItem?

    override init(frame: NSRect) {
        super.init(frame: frame)
        field.frame = NSRect(x: 12, y: 5, width: frame.width - 24, height: 24)
        field.delegate = self
        field.sendsSearchStringImmediately = true
        addSubview(field)
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Si può scrivere subito, come in Notion.
        if let window { DispatchQueue.main.async { window.makeFirstResponder(self.field) } }
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let item, let menu = item.menu else { return }
        let query = field.stringValue.trimmingCharacters(in: .whitespaces)
        for other in menu.items where other !== item {
            if query.isEmpty { other.isHidden = false; continue }
            if other.isSeparatorItem || !other.isEnabled { other.isHidden = true; continue }
            var match = other.title.localizedCaseInsensitiveContains(query)
            if !match, let sub = other.submenu {
                match = sub.items.contains { $0.title.localizedCaseInsensitiveContains(query) }
            }
            other.isHidden = !match
        }
    }
}
#endif
