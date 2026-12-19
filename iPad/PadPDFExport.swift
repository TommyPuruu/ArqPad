import SwiftUI
import UIKit

/// Trova la UIScrollView della pagina aperta, per esportarla in PDF.
struct PadScrollProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> ProbeView { ProbeView() }
    func updateUIView(_ view: ProbeView, context: Context) {}

    final class ProbeView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            var view = superview
            while let current = view {
                if let scroll = current as? UIScrollView { PadPDFExport.scrollView = scroll; return }
                view = current.superview
            }
        }
    }
}

/// La pagina in PDF, un foglio per pagina: si va a capo dove la griglia segna la fine del foglio.
@MainActor
enum PadPDFExport {
    static weak var scrollView: UIScrollView?
    static var isExporting = false

    /// Condivide un PDF già pronto (tela infinita).
    static func share(_ data: Data?, name: String) {
        guard let data else { return }
        let url = FileManager.default.temporaryDirectory.appending(path: name.replacingOccurrences(of: "/", with: "-") + ".pdf")
        do { try data.write(to: url, options: [.atomic, .completeFileProtection]) } catch { return }
        present(UIActivityViewController(activityItems: [url], applicationActivities: nil))
    }

    static func share(_ page: Page, store: PadStore) {
        guard !isExporting, let scroll = scrollView, let window = scroll.window else { return }
        isExporting = true
        store.focus(nil)
        Task {
            defer { isExporting = false }
            // Il PDF è chiaro anche con il tema scuro, così si può stampare.
            let style = window.overrideUserInterfaceStyle
            window.overrideUserInterfaceStyle = .light
            let originalOffset = scroll.contentOffset
            // Formule, menzioni e immagini si ridisegnano con i colori chiari: si aspetta un momento.
            try? await Task.sleep(for: .milliseconds(600))
            let bands = await capture(scroll)
            scroll.setContentOffset(originalOffset, animated: false)
            window.overrideUserInterfaceStyle = style
            guard !bands.isEmpty else { return }

            let width = bands.first?.rect.width ?? scroll.bounds.width, height = PaperStyle.sheetHeight
            let sheets = (bands.map(\.sheet).max() ?? 0) + 1
            let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: width, height: height))
            let data = renderer.pdfData { context in
                for sheet in 0..<sheets {
                    context.beginPage()
                    UIColor.white.setFill()
                    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                    for band in bands where band.sheet == sheet {
                        band.image.draw(in: band.rect)
                    }
                }
            }
            let name = page.displayTitle.replacingOccurrences(of: "/", with: "-")
            let url = FileManager.default.temporaryDirectory.appending(path: (name.isEmpty ? "Pagina" : name) + ".pdf")
            do {
                try data.write(to: url, options: [.atomic, .completeFileProtection])
            } catch { return }
            present(UIActivityViewController(activityItems: [url], applicationActivities: nil))
        }
    }

    private struct Band { let sheet: Int; let rect: CGRect; let image: UIImage }

    /// Scorre la pagina un pezzo alla volta e fotografa la parte visibile tra le barre.
    private static func capture(_ scroll: UIScrollView) async -> [Band] {
        let height = PaperStyle.sheetHeight
        // Solo la parte della pagina: senza la striscia sotto la barra laterale.
        let left = scroll.safeAreaInsets.left
        let width = scroll.bounds.width - left - scroll.safeAreaInsets.right
        let insetTop = scroll.adjustedContentInset.top, insetBottom = scroll.adjustedContentInset.bottom
        let total = scroll.contentSize.height
        guard total > 0, scroll.bounds.height - insetTop - insetBottom > 50 else { return [] }
        let sheets = PaperStyle.sheets(for: total)
        var bands: [Band] = []
        for sheet in 0..<sheets {
            let sheetTop = CGFloat(sheet) * height
            let sheetBottom = min(sheetTop + height, total)
            var y = sheetTop
            while y < sheetBottom - 0.5 {
                let maxOffset = max(-insetTop, scroll.contentSize.height + insetBottom - scroll.bounds.height)
                let offset = min(y - insetTop, maxOffset)
                scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: offset), animated: false)
                scroll.layoutIfNeeded()
                // Si lascia a SwiftUI il tempo di disporre i blocchi appena entrati in vista.
                try? await Task.sleep(for: .milliseconds(80))
                let visibleBottom = offset + scroll.bounds.height - insetBottom
                let to = min(visibleBottom, sheetBottom)
                guard to > y else { break }
                let piece = CGRect(x: 0, y: y - offset, width: width, height: to - y)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 2
                let image = UIGraphicsImageRenderer(size: piece.size, format: format).image { _ in
                    scroll.drawHierarchy(in: CGRect(x: -left, y: -piece.minY, width: scroll.bounds.width, height: scroll.bounds.height),
                                         afterScreenUpdates: true)
                }
                bands.append(Band(sheet: sheet, rect: CGRect(x: 0, y: y - sheetTop, width: width, height: to - y), image: image))
                y = to
            }
        }
        return bands
    }

    private static func present(_ controller: UIViewController) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        guard let root = scene?.keyWindow?.rootViewController else { return }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        controller.popoverPresentationController?.sourceView = top.view
        controller.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.maxX - 330, y: 60, width: 1, height: 1)
        top.present(controller, animated: true)
    }
}
