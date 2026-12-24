import Foundation
import MapKit
import SwiftUI
import UniformTypeIdentifiers
#if canImport(AppKit)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif

// Pezzi dei blocchi uguali su Mac e iPad: link incorporabili, anteprima dei segnalibri,
// mappe e configurazione dei pulsanti.

enum MediaKindInfo {
    static func emptyLabel(_ kind: BlockKind) -> String {
        switch kind {
        case .image: "Aggiungi un'immagine"
        case .video: "Incorpora o carica un video"
        case .audio: "Incorpora o carica un audio"
        case .file: "Carica o incorpora un file"
        case .pdf: "Incorpora o carica un PDF"
        case .bookmark: "Aggiungi un segnalibro web"
        default: "Incorpora qualsiasi cosa"
        }
    }

    static func linkButton(_ kind: BlockKind) -> String {
        switch kind {
        case .image: "Incorpora immagine"
        case .video: "Incorpora video"
        case .audio: "Incorpora audio"
        case .pdf: "Incorpora PDF"
        case .bookmark: "Crea segnalibro"
        case .embed: "Incorpora link"
        default: "Incorpora file"
        }
    }

    static func allowsUpload(_ kind: BlockKind) -> Bool { kind != .bookmark && kind != .embed }

    static func contentTypes(_ kind: BlockKind) -> [UTType] {
        switch kind {
        case .image: [.image]
        case .video: [.movie, .video]
        case .audio: [.audio]
        case .pdf: [.pdf]
        default: [.item]
        }
    }

    static func kind(for url: URL) -> BlockKind {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return .file }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .pdf) { return .pdf }
        return .file
    }

    /// Trasforma i link "da guardare" (YouTube, Vimeo, Spotify…) in link incorporabili.
    static func embedURL(for url: URL) -> URL {
        let string = url.absoluteString
        let host = url.host?.lowercased() ?? ""
        if host.contains("youtube.com"), let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "v" })?.value {
            return URL(string: "https://www.youtube.com/embed/\(id)") ?? url
        }
        if host == "youtu.be" {
            return URL(string: "https://www.youtube.com/embed\(url.path)") ?? url
        }
        if host.contains("vimeo.com"), !host.contains("player"), let id = url.pathComponents.last, Int(id) != nil {
            return URL(string: "https://player.vimeo.com/video/\(id)") ?? url
        }
        if host == "open.spotify.com", !string.contains("/embed/") {
            return URL(string: string.replacingOccurrences(of: "open.spotify.com/", with: "open.spotify.com/embed/")) ?? url
        }
        if host.contains("soundcloud.com") {
            let encoded = string.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? string
            return URL(string: "https://w.soundcloud.com/player/?url=\(encoded)") ?? url
        }
        if host.contains("google.") && url.path.hasPrefix("/maps"), !string.contains("output=embed") {
            return URL(string: string + (string.contains("?") ? "&" : "?") + "output=embed") ?? url
        }
        return url
    }

    static func isDirectFile(_ url: URL, kind: BlockKind) -> Bool {
        // Flussi HLS e file video: si aprono nel lettore di sistema, che non parte da solo.
        if kind == .video, ["m3u8", "mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()) { return true }
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        switch kind {
        case .video: return type.conforms(to: .movie) || type.conforms(to: .video)
        case .audio: return type.conforms(to: .audio)
        default: return false
        }
    }
}


/// Legge titolo, descrizione e icona di una pagina web (come l'anteprima dei segnalibri di Notion).
enum BookmarkFetcher {
    @MainActor
    static func fetch(for block: Block) {
        guard let url = block.url else { return }
        Task {
            let host = url.host ?? url.absoluteString
            guard let data = await SafeNet.data(from: url, limit: 20_000_000, agent: "Mozilla/5.0") else {
                block.bookmark = BookmarkInfo(title: host, summary: "", host: host)
                return
            }
            let html = String(decoding: data.prefix(400_000), as: UTF8.self)
            let title = meta(html, "og:title") ?? tag(html, "title") ?? host
            let summary = meta(html, "og:description") ?? meta(html, "description") ?? ""
            block.bookmark = BookmarkInfo(title: decode(title), summary: decode(summary), host: host)
            if let iconURL = URL(string: "https://\(host)/favicon.ico"),
               let iconData = await SafeNet.data(from: iconURL, limit: 2_000_000), PlatformImage(data: iconData) != nil {
                block.fileData = iconData
            }
        }
    }

    private static func meta(_ html: String, _ name: String) -> String? {
        let pattern = "<meta[^>]+(?:property|name)=[\"']\(NSRegularExpression.escapedPattern(for: name))[\"'][^>]*content=[\"']([^\"']*)[\"']"
        let reversed = "<meta[^>]+content=[\"']([^\"']*)[\"'][^>]*(?:property|name)=[\"']\(NSRegularExpression.escapedPattern(for: name))[\"']"
        return firstMatch(html, pattern) ?? firstMatch(html, reversed)
    }

    private static func tag(_ html: String, _ name: String) -> String? {
        firstMatch(html, "<\(name)[^>]*>([^<]*)</\(name)>")
    }

    private static func firstMatch(_ text: String, _ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        let value = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    private static func decode(_ string: String) -> String {
        guard let data = string.data(using: .utf8),
              let attributed = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil)
        else { return string }
        return attributed.string
    }
}

/// Azione di un blocco Pulsante (salvata in JSON nel blocco).
nonisolated struct ButtonConfig: Codable, Equatable {
    enum Action: String, Codable, CaseIterable, Identifiable {
        case insert, addToDatabase, openPage, openURL
        var id: String { rawValue }
        var title: String {
            switch self {
            case .insert: "Inserisci blocchi"
            case .addToDatabase: "Aggiungi una pagina a un database"
            case .openPage: "Apri una pagina"
            case .openURL: "Apri un link"
            }
        }
        var symbol: String {
            switch self {
            case .insert: "text.badge.plus"
            case .addToDatabase: "tablecells.badge.ellipsis"
            case .openPage: "doc"
            case .openURL: "link"
            }
        }
    }
    var action: Action = .insert
    /// Testo Markdown da inserire, o link da aprire.
    var value: String = ""
    /// Pagina o database di destinazione.
    var target: UUID?
}

extension Block {
    var buttonConfig: ButtonConfig {
        get { bookmarkData.flatMap { try? JSONDecoder().decode(ButtonConfig.self, from: $0) } ?? ButtonConfig() }
        set { bookmarkData = try? JSONEncoder().encode(newValue) }
    }
}


/// Un luogo letto da un link di Apple Maps, OpenStreetMap o Google Maps.
struct MapPlace: Equatable {
    var center: CLLocationCoordinate2D?
    var span: Double
    var query: String?
    var name: String?

    static func == (a: MapPlace, b: MapPlace) -> Bool {
        a.center?.latitude == b.center?.latitude && a.center?.longitude == b.center?.longitude && a.query == b.query && a.span == b.span
    }

    init?(url: URL) {
        let host = url.host?.lowercased() ?? ""
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        func pair(_ text: String?) -> CLLocationCoordinate2D? {
            guard let parts = text?.split(separator: ",").compactMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), parts.count >= 2 else { return nil }
            return CLLocationCoordinate2D(latitude: parts[0], longitude: parts[1])
        }
        func spanFor(zoom: Double?) -> Double { zoom.map { 360 / pow(2, $0) } ?? 0.05 }

        if host.contains("maps.apple.com") || host.contains("maps.apple") {
            center = pair(value("ll") ?? value("sll") ?? value("coordinate"))
            query = value("q") ?? value("address") ?? value("name")
            name = value("q") ?? value("name")
            span = spanFor(zoom: value("z").flatMap(Double.init))
        } else if host.contains("openstreetmap.org") {
            if let box = value("bbox")?.split(separator: ",").compactMap({ Double($0) }), box.count == 4 {
                center = CLLocationCoordinate2D(latitude: (box[1] + box[3]) / 2, longitude: (box[0] + box[2]) / 2)
                span = max(abs(box[3] - box[1]), abs(box[2] - box[0]))
            } else if let m = value("mlat").flatMap(Double.init), let l = value("mlon").flatMap(Double.init) {
                center = CLLocationCoordinate2D(latitude: m, longitude: l)
                span = 0.02
            } else { return nil }
        } else if host.contains("google.") && url.path.contains("/maps") {
            // …/maps/@45.46,9.19,14z
            if let at = url.path.components(separatedBy: "@").last, at != url.path {
                let parts = at.split(separator: ",")
                center = pair(parts.prefix(2).joined(separator: ","))
                span = spanFor(zoom: parts.dropFirst(2).first.flatMap { Double($0.replacingOccurrences(of: "z", with: "")) })
            } else {
                span = 0.05
            }
            query = value("q")
            if center == nil && query == nil { return nil }
        } else {
            return nil
        }
        if center == nil && query == nil { return nil }
    }
}

/// Mappa di Apple (MapKit) al posto della pagina web incorporata.
struct MapEmbedView: View {
    let place: MapPlace
    @State private var position: MapCameraPosition = .automatic
    @State private var pin: CLLocationCoordinate2D?
    @State private var title = ""

    var body: some View {
        Map(position: $position) {
            if let pin { Marker(title, coordinate: pin).tint(.red) }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .all))
        .mapControls {
            #if os(macOS)
            MapZoomStepper()
            #endif
            MapCompass()
            MapScaleView()
        }
        .overlay(alignment: .bottomLeading) {
            Button { open() } label: {
                Label("Apri in Mappe", systemImage: "map")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
            .padding(10)
        }
        .task(id: place.center?.latitude ?? 0) { await locate() }
    }

    private func locate() async {
        title = place.name ?? ""
        if let center = place.center {
            pin = place.name == nil ? nil : center
            position = .region(MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: place.span, longitudeDelta: place.span)))
            return
        }
        guard let query = place.query else { return }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let item = try? await MKLocalSearch(request: request).start().mapItems.first {
            let coordinate = item.location.coordinate
            pin = coordinate
            title = item.name ?? query
            position = .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 3000, longitudinalMeters: 3000))
        }
    }

    @Environment(\.openURL) private var openURL

    private func open() {
        var components = URLComponents(string: "maps://")!
        var items: [URLQueryItem] = []
        if let c = pin ?? place.center { items.append(URLQueryItem(name: "ll", value: "\(c.latitude),\(c.longitude)")) }
        if let q = place.query { items.append(URLQueryItem(name: "q", value: q)) }
        components.queryItems = items
        if let url = components.url { openURL(url) }
    }
}


@MainActor
/// Ricerca di un luogo per il blocco Mappa: suggerimenti di Apple Mappe mentre scrivi.
final class PlaceSearch: NSObject, ObservableObject, @preconcurrency MKLocalSearchCompleterDelegate {
    @Published var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    func update(_ query: String) {
        if query.trimmingCharacters(in: .whitespaces).isEmpty { results = [] } else { completer.queryFragment = query }
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        results = Array(completer.results.prefix(8))
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {}

    /// Link di Apple Mappe per il risultato scelto.
    func link(for completion: MKLocalSearchCompletion) async -> String? {
        let search = MKLocalSearch(request: MKLocalSearch.Request(completion: completion))
        guard let item = try? await search.start().mapItems.first else { return nil }
        let c = item.location.coordinate
        let name = (item.name ?? completion.title).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return "https://maps.apple.com/?ll=\(c.latitude),\(c.longitude)&q=\(name)&z=15"
    }
}


/// Righe di Markdown trasformate in blocchi (incolla, pulsanti, importazioni), uguale su Mac e iPad.
nonisolated enum MarkdownLines {
    struct ParsedLine {
        var kind: BlockKind
        var text: String
        var indent = 0
        var checked = false
        var language = ""
    }

    static func parse(_ string: String) -> [ParsedLine] {
        var result: [ParsedLine] = []
        var codeLines: [String]?
        var codeLanguage = ""
        var mathLines: [String]?
        for rawLine in string.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if var lines = codeLines {
                if rawLine.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    result.append(ParsedLine(kind: codeLanguage.lowercased() == "grafico" ? .graph : .code, text: lines.joined(separator: "\n"), language: codeLanguage.lowercased() == "grafico" ? "" : codeLanguage))
                    codeLines = nil
                } else {
                    lines.append(rawLine)
                    codeLines = lines
                }
                continue
            }
            if var lines = mathLines {
                if rawLine.trimmingCharacters(in: .whitespaces) == "$$" {
                    result.append(ParsedLine(kind: .equation, text: lines.joined(separator: "\n")))
                    mathLines = nil
                } else {
                    lines.append(rawLine)
                    mathLines = lines
                }
                continue
            }
            let leading = rawLine.prefix { $0 == " " || $0 == "\t" }
            let width = leading.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            let indent = min(6, width >= 4 ? width / 4 : width / 2)
            let line = String(rawLine.dropFirst(leading.count))
            if line.hasPrefix("```") {
                codeLines = []
                codeLanguage = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                continue
            }
            if line.trimmingCharacters(in: .whitespaces) == "$$" {
                mathLines = []
                continue
            }
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                // Le righe vuote separano i paragrafi: non creano blocchi vuoti in serie.
                if let last = result.last, last.kind == .text, last.text.isEmpty { continue }
                if result.isEmpty { continue }
                result.append(ParsedLine(kind: .text, text: ""))
                continue
            }
            let rules: [(String, BlockKind, Bool)] = [
                ("### ", .heading3, false), ("## ", .heading2, false), ("# ", .heading1, false),
                ("- [ ] ", .todo, false), ("- [x] ", .todo, true), ("- [X] ", .todo, true), ("[] ", .todo, false),
                ("- ", .bullet, false), ("* ", .bullet, false), ("+ ", .bullet, false), ("• ", .bullet, false),
                ("> ", .quote, false),
            ]
            var matched: ParsedLine?
            for (prefix, kind, checked) in rules where line.hasPrefix(prefix) {
                matched = ParsedLine(kind: kind, text: String(line.dropFirst(prefix.count)), indent: indent, checked: checked)
                break
            }
            if matched == nil, line == "---" || line == "***" {
                matched = ParsedLine(kind: .divider, text: "")
            }
            if matched == nil, let range = line.range(of: #"^\d+[.)] "#, options: .regularExpression) {
                matched = ParsedLine(kind: .numbered, text: String(line[range.upperBound...]), indent: indent)
            }
            result.append(matched ?? ParsedLine(kind: .text, text: line, indent: indent))
        }
        if let lines = codeLines { result.append(ParsedLine(kind: codeLanguage.lowercased() == "grafico" ? .graph : .code, text: lines.joined(separator: "\n"), language: codeLanguage.lowercased() == "grafico" ? "" : codeLanguage)) }
        if let lines = mathLines { result.append(ParsedLine(kind: .equation, text: lines.joined(separator: "\n"))) }
        while let last = result.last, last.kind == .text, last.text.isEmpty, result.count > 1 { result.removeLast() }
        return result
    }
}

extension Block {
    func setLink(_ string: String) {
        var link = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else { return }
        if !link.contains("://") { link = "https://" + link }
        urlString = link
        fileData = nil
        fileName = nil
        mediaWidth = 0
    }
}
