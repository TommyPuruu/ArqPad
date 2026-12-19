#if os(macOS)
import AppKit
import SwiftUI

/// I menu "/" e "@" sono disegnati sopra le righe di testo della pagina: quelle righe sono viste AppKit
/// che si prendono la rotella del mouse e fanno scorrere la pagina. Qui la rotella sopra il menu
/// viene intercettata e fa scorrere il menu.
struct WheelScrollFix: ViewModifier {
    @State private var position = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @State private var maxOffset: CGFloat = 0
    @State private var frame: CGRect = .zero
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGSize.self) { geo in
                CGSize(width: geo.contentOffset.y, height: max(0, geo.contentSize.height - geo.containerSize.height))
            } action: { _, value in
                offset = value.width
                maxOffset = value.height
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .onAppear {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                    MainActor.assumeIsolated { handle(event) } ? nil : event
                }
            }
            .onDisappear {
                if let monitor { NSEvent.removeMonitor(monitor) }
                monitor = nil
            }
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let content = event.window?.contentView else { return false }
        let p = event.locationInWindow
        let point = CGPoint(x: p.x, y: content.isFlipped ? p.y : content.bounds.height - p.y)
        guard frame.contains(point) else { return false }
        let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 12)
        let target = min(max(0, offset - delta), maxOffset)
        offset = target
        position.scrollTo(y: target)
        return true
    }
}

extension View {
    func wheelScrollFix() -> some View { modifier(WheelScrollFix()) }
}
#endif
