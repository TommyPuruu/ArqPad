#if os(macOS)
import AppKit
import WebKit

/// Disegna formule LaTeX con KaTeX (lo stesso motore usato da Notion) e le trasforma in immagini.
/// Un'unica WKWebView nascosta fa da "tipografo"; i risultati restano in cache.
@MainActor
final class MathRenderer: NSObject, WKNavigationDelegate {
    static let shared = MathRenderer()
    static let didRender = Notification.Name("MathRendererDidRender")

    struct Key: Hashable {
        var tex: String
        var display: Bool
        var fontSize: CGFloat
        var colorHex: String
    }

    struct Result {
        var image: NSImage
        /// Distanza dal bordo superiore alla linea di base (in punti).
        var baseline: CGFloat
        var error: String?
    }

    private var webView: WKWebView?
    private var window: NSWindow?
    private var idleTimer: Timer?
    private var isReady = false
    private var isBusy = false
    private var queue: [(Key, [(Result?) -> Void])] = []
    private var cache: [Key: Result] = [:]

    private override init() {
        super.init()
    }

    /// Il motore web parte alla prima formula da disegnare (le formule già pronte vengono dalla cache).
    private func startEngine() {
        guard webView == nil else { return }
        isReady = false
        let configuration = WKWebViewConfiguration()
        configuration.suppressesIncrementalRendering = true
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1600, height: 800), configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = self
        self.webView = webView
        // Finestra fuori dallo schermo: serve perché la pagina venga davvero disegnata.
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1600, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .clear
        window.isOpaque = false
        window.ignoresMouseEvents = true
        window.contentView = webView
        window.orderBack(nil)
        self.window = window
        if let url = Bundle.main.url(forResource: "math", withExtension: "html", subdirectory: "KaTeX") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    /// Dopo un minuto senza formule nuove il motore si spegne: libera il processo web e la sua memoria.
    private func scheduleShutdown() {
        idleTimer?.invalidate()
        let timer = Timer(timeInterval: 60, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopEngine() }
        }
        timer.tolerance = 15
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
    }

    private func stopEngine() {
        guard !isBusy, queue.isEmpty, let webView else { return }
        webView.navigationDelegate = nil
        webView.stopLoading()
        window?.contentView = nil
        window?.close()
        self.webView = nil
        window = nil
        isReady = false
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isReady = true
        processNext()
    }

    func cached(_ key: Key) -> Result? { cache[key] }

    func render(_ key: Key, completion: @escaping (Result?) -> Void) {
        if let hit = cache[key] {
            completion(hit)
            return
        }
        if let index = queue.firstIndex(where: { $0.0 == key }) {
            queue[index].1.append(completion)
        } else {
            queue.append((key, [completion]))
        }
        processNext()
    }

    /// Chiede il disegno e avvisa con una notifica quando è pronto (per gli usi "pigri").
    func request(_ key: Key) {
        render(key) { _ in
            NotificationCenter.default.post(name: MathRenderer.didRender, object: nil)
        }
    }

    private func processNext() {
        guard !queue.isEmpty else { scheduleShutdown(); return }
        idleTimer?.invalidate()
        if webView == nil { startEngine(); return }
        guard isReady, !isBusy, let webView else { return }
        isBusy = true
        let (key, completions) = queue.removeFirst()
        let script = "return await renderTeX(tex, display, size, color)"
        let arguments: [String: Any] = ["tex": key.tex, "display": key.display, "size": Double(key.fontSize), "color": "#" + key.colorHex]
        webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page) { [weak self] outcome in
            MainActor.assumeIsolated {
                guard let self else { return }
                let value: Any?
                switch outcome {
                case .success(let v): value = v
                case .failure(let e):
                    value = nil
                    NSLog("Quaderno KaTeX: %@", String(describing: e))
                }
                guard let json = value as? String, let data = json.data(using: .utf8),
                      let info = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let width = info["width"] as? Double, let height = info["height"] as? Double,
                      width > 0, height > 0 else {
                    self.finish(key, result: nil, completions: completions)
                    return
                }
                let baseline = info["baseline"] as? Double ?? height * 0.75
                let error = info["error"] as? String
                let config = WKSnapshotConfiguration()
                config.rect = CGRect(x: 0, y: 0, width: width, height: height)
                webView.takeSnapshot(with: config) { image, _ in
                    MainActor.assumeIsolated {
                        let result = image.map { Result(image: $0, baseline: CGFloat(baseline), error: error) }
                        self.finish(key, result: result, completions: completions)
                    }
                }
            }
        }
    }

    private func finish(_ key: Key, result: Result?, completions: [(Result?) -> Void]) {
        if let result { cache[key] = result }
        if cache.count > 600 { cache.removeAll() }
        isBusy = false
        completions.forEach { $0(result) }
        processNext()
    }

    private static func jsonString(_ string: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [string])) ?? Data("[\"\"]".utf8)
        let array = String(decoding: data, as: UTF8.self)
        return String(array.dropFirst().dropLast())
    }

    /// Colore esadecimale del testo per l'aspetto (chiaro/scuro) attuale.
    static func hex(_ color: NSColor, appearance: NSAppearance? = NSApp.effectiveAppearance) -> String {
        var result = "37352F"
        (appearance ?? NSAppearance(named: .aqua)!).performAsCurrentDrawingAppearance {
            if let rgb = color.usingColorSpace(.sRGB) {
                result = String(format: "%02X%02X%02X", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255))
            }
        }
        return result
    }
}

extension MathPicture {
    /// Disegna una formula per il tutor e i materiali; nil se il LaTeX non è valido.
    static func render(_ tex: String, display: Bool, size: CGFloat, dark: Bool) async -> MathPicture? {
        let tex = tex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tex.isEmpty else { return nil }
        let key = MathRenderer.Key(tex: tex, display: display, fontSize: size,
                                   colorHex: MathRenderer.hex(.labelColor, appearance: NSAppearance(named: dark ? .darkAqua : .aqua)))
        let result: MathRenderer.Result? = await withCheckedContinuation { continuation in
            MathRenderer.shared.render(key) { continuation.resume(returning: $0) }
        }
        guard let result, result.error == nil else { return nil }
        return MathPicture(native: result.image, baseline: result.baseline)
    }
}
#endif
