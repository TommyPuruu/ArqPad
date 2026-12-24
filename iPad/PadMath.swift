import SwiftUI
import UIKit
import WebKit

/// Disegna le formule LaTeX con KaTeX, come sul Mac, e le trasforma in immagini.
/// Una sola WKWebView nascosta fa da tipografo; parte alla prima formula e si spegne dopo un minuto
/// senza lavoro, così non resta un processo web acceso a consumare batteria.
@MainActor
final class PadMathRenderer: NSObject, WKNavigationDelegate {
    static let shared = PadMathRenderer()

    struct Key: Hashable {
        var tex: String
        var display: Bool
        var fontSize: CGFloat
        var dark: Bool
    }

    private var webView: WKWebView?
    private var isReady = false
    private var isBusy = false
    private var queue: [(Key, [(UIImage?) -> Void])] = []
    private let cache = NSCache<NSString, UIImage>()
    /// Linea di base e validità di ogni formula disegnata (il testo dei materiali le allinea alle parole).
    private var details: [NSString: (baseline: CGFloat, valid: Bool)] = [:]
    private var idleTask: Task<Void, Never>?

    private override init() {
        super.init()
        cache.countLimit = 300
    }

    func cached(_ key: Key) -> UIImage? { cache.object(forKey: Self.cacheKey(key)) }
    func detail(_ key: Key) -> (baseline: CGFloat, valid: Bool)? { details[Self.cacheKey(key)] }

    func render(_ key: Key) async -> UIImage? {
        if let hit = cached(key) { return hit }
        return await withCheckedContinuation { continuation in
            if let index = queue.firstIndex(where: { $0.0 == key }) {
                queue[index].1.append { continuation.resume(returning: $0) }
            } else {
                queue.append((key, [{ continuation.resume(returning: $0) }]))
            }
            processNext()
        }
    }

    private static func cacheKey(_ key: Key) -> NSString {
        "\(key.display ? 1 : 0)|\(key.fontSize)|\(key.dark ? 1 : 0)|\(key.tex)" as NSString
    }

    private func startEngine() {
        guard webView == nil else { return }
        isReady = false
        let configuration = WKWebViewConfiguration()
        configuration.suppressesIncrementalRendering = true
        // Su iPad senza questa riga la pagina usa una larghezza "virtuale" e le misure non coincidono coi punti.
        let viewport = WKUserScript(source: "var m=document.createElement('meta');m.name='viewport';m.content='width=device-width,initial-scale=1,maximum-scale=1';document.head.appendChild(m);", injectionTime: .atDocumentEnd, forMainFrameOnly: true)
        configuration.userContentController.addUserScript(viewport)
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1600, height: 800), configuration: configuration)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.isUserInteractionEnabled = false
        webView.navigationDelegate = self
        // Fuori dallo schermo ma dentro la finestra: serve perché la pagina venga davvero disegnata.
        webView.frame.origin = CGPoint(x: -4000, y: 0)
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        window?.addSubview(webView)
        self.webView = webView
        if let url = Bundle.main.url(forResource: "math", withExtension: "html", subdirectory: "KaTeX") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    private func stopEngine() {
        guard !isBusy, queue.isEmpty, let webView else { return }
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.removeFromSuperview()
        self.webView = nil
        isReady = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        processNext()
    }

    private func processNext() {
        guard !queue.isEmpty else {
            idleTask?.cancel()
            idleTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                self?.stopEngine()
            }
            return
        }
        idleTask?.cancel()
        if webView == nil { startEngine(); return }
        guard isReady, !isBusy, let webView else { return }
        isBusy = true
        let (key, completions) = queue.removeFirst()
        let arguments: [String: Any] = ["tex": key.tex, "display": key.display, "size": Double(key.fontSize),
                                        "color": key.dark ? "#FFFFFF" : "#1D1D1F"]
        webView.callAsyncJavaScript("return await renderTeX(tex, display, size, color)", arguments: arguments, in: nil, in: .page) { [weak self] outcome in
            guard let self else { return }
            guard case .success(let value) = outcome, let json = value as? String,
                  let info = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
                  let width = info["width"] as? Double, let height = info["height"] as? Double, width > 0, height > 0 else {
                self.finish(key, image: nil, completions: completions)
                return
            }
            if self.details.count > 2000 { self.details.removeAll() }
            self.details[Self.cacheKey(key)] = (info["baseline"] as? Double ?? height * 0.75, info["error"] as? String == nil)
            let config = WKSnapshotConfiguration()
            config.rect = CGRect(x: 0, y: 0, width: width, height: height)
            config.afterScreenUpdates = true
            webView.takeSnapshot(with: config) { image, _ in
                self.finish(key, image: image, completions: completions)
            }
        }
    }

    private func finish(_ key: Key, image: UIImage?, completions: [(UIImage?) -> Void]) {
        if let image { cache.setObject(image, forKey: Self.cacheKey(key)) }
        isBusy = false
        completions.forEach { $0(image) }
        processNext()
    }
}

/// Formula disegnata; mentre si prepara (o se non si riesce) mostra il LaTeX.
struct PadMathView: View {
    let tex: String
    var display = true
    var fontSize: CGFloat = 19
    @Environment(\.colorScheme) private var colorScheme
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: image.size.width)
            } else {
                Text(tex).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
            }
        }
        .task(id: key) {
            image = PadMathRenderer.shared.cached(key)
            if image == nil { image = await PadMathRenderer.shared.render(key) }
        }
    }

    private var key: PadMathRenderer.Key {
        .init(tex: Typst.tex(tex), display: display, fontSize: fontSize, dark: colorScheme == .dark)
    }
}

extension MathPicture {
    /// Disegna una formula per i materiali di studio; nil se il LaTeX non è valido.
    static func render(_ tex: String, display: Bool, size: CGFloat, dark: Bool) async -> MathPicture? {
        let tex = tex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tex.isEmpty else { return nil }
        let key = PadMathRenderer.Key(tex: tex, display: display, fontSize: size, dark: dark)
        guard let image = await PadMathRenderer.shared.render(key) else { return nil }
        let detail = PadMathRenderer.shared.detail(key) ?? (image.size.height * 0.75, true)
        return detail.valid ? MathPicture(native: image, baseline: detail.baseline) : nil
    }
}
