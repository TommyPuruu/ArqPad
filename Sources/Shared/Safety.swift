import CryptoKit
import Foundation
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

/// Scarica solo da http e https: un indirizzo file:// in una pagina importata non deve leggere i file del dispositivo.
/// Niente cookie: chi ospita un'immagine non riconosce il lettore da una pagina all'altra.
enum SafeNet {
    nonisolated static func isWeb(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased() ?? "") }

    nonisolated static func data(from url: URL, limit: Int = 200_000_000, agent: String? = nil) async -> Data? {
        guard isWeb(url) else { return nil }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.timeoutInterval = 30
        if let agent { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let final = response.url, isWeb(final), data.count <= limit else { return nil }
        return data
    }
}

#if os(macOS)
/// Apre link e file scritti nelle pagine senza avviare programmi per sbaglio.
enum SafeOpen {
    private static let trusted: Set<String> = ["http", "https", "mailto", "tel", "sms", "facetime", "ical", "maps", "x-apple.systempreferences"]

    @discardableResult
    static func open(_ url: URL) -> Bool {
        let scheme = url.scheme?.lowercased() ?? ""
        if trusted.contains(scheme) { return NSWorkspace.shared.open(url) }
        if url.isFileURL {
            if isProgram(url) {
                // App, script, installatori e dischi: si mostrano nel Finder, decide l'utente.
                NSWorkspace.shared.activateFileViewerSelecting([url])
                return true
            }
            return NSWorkspace.shared.open(url)
        }
        let alert = NSAlert()
        alert.messageText = "Aprire questo link con un'altra app?"
        alert.informativeText = String(url.absoluteString.prefix(300))
        alert.addButton(withTitle: "Annulla")
        alert.addButton(withTitle: "Apri")
        return alert.runModal() == .alertSecondButtonReturn && NSWorkspace.shared.open(url)
    }

    static func isProgram(_ url: URL) -> Bool {
        let resolved = url.resolvingSymlinksInPath()
        let risky: Set<String> = ["app", "command", "tool", "terminal", "workflow", "action", "scpt", "scptd", "applescript", "pkg", "mpkg", "dmg",
                                  "iso", "sh", "zsh", "bash", "csh", "py", "rb", "pl", "jar", "prefpane", "mobileconfig", "webloc", "inetloc", "fileloc", "shortcut"]
        if risky.contains(resolved.pathExtension.lowercased()) { return true }
        let values = try? resolved.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey])
        if let type = values?.contentType, [UTType.application, .executable, .script, .diskImage].contains(where: { type.conforms(to: $0) }) { return true }
        return values?.isDirectory != true && FileManager.default.isExecutableFile(atPath: resolved.path) && resolved.pathExtension.isEmpty
    }
}
#endif
