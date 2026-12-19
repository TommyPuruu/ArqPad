import Foundation
import SwiftUI

/// Formattazione dei blocchi (grassetto, colori, link…) sull'iPad: si mostra come sul Mac
/// e si conserva mentre si scrive.
enum PadRuns {
    /// Sposta gli stili dopo una modifica del testo: quello che c'è prima e dopo la modifica resta
    /// com'era, e scrivendo dentro un tratto formattato il tratto si allunga.
    static func adjust(_ runs: [InlineRun], from old: String, to new: String) -> [InlineRun] {
        let a = Array(old.utf16), b = Array(new.utf16)
        var prefix = 0
        while prefix < a.count, prefix < b.count, a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < a.count - prefix, suffix < b.count - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        let oldEnd = a.count - suffix
        let delta = b.count - a.count
        var result: [InlineRun] = []
        for run in runs {
            if run.end <= prefix {
                result.append(run)
            } else if run.location >= oldEnd {
                var moved = run
                moved.location += delta
                result.append(moved)
            } else if run.location <= prefix, run.end >= oldEnd, !run.format.isAtomic {
                var grown = run
                grown.length += delta
                result.append(grown)
            } else {
                // Tratto toccato in parte dalla modifica: restano i pezzi fuori.
                if run.location < prefix {
                    var head = run
                    head.length = prefix - run.location
                    result.append(head)
                }
                if run.end > oldEnd, !run.format.isAtomic {
                    var tail = run
                    tail.location = oldEnd + delta
                    tail.length = run.end - oldEnd
                    result.append(tail)
                }
            }
        }
        return result.normalized(maxLength: b.count)
    }

    static func hasAtomic(_ runs: [InlineRun]) -> Bool { runs.contains { $0.format.isAtomic } }

    /// Testo con gli stili, pronto per SwiftUI.
    static func attributed(_ text: String, runs: [InlineRun], pageTitle: (UUID) -> String?) -> AttributedString {
        var result = AttributedString(text)
        let ns = text as NSString
        for run in runs.sorted(by: { $0.location > $1.location }) {
            guard run.location >= 0, run.end <= ns.length,
                  let stringRange = Range(NSRange(location: run.location, length: run.length), in: text),
                  let range = Range(stringRange, in: result) else { continue }
            let format = run.format
            if let latex = format.equation {
                var piece = AttributedString(latex)
                piece.font = .system(.body, design: .monospaced)
                piece.foregroundColor = .secondary
                result.replaceSubrange(range, with: piece)
                continue
            }
            if let mention = format.mention {
                var piece = AttributedString(mentionText(mention, pageTitle: pageTitle))
                piece.foregroundColor = .accentColor
                result.replaceSubrange(range, with: piece)
                continue
            }
            var intent: InlinePresentationIntent = []
            if format.bold { intent.insert(.stronglyEmphasized) }
            if format.italic { intent.insert(.emphasized) }
            if format.code { intent.insert(.code) }
            if format.strike { intent.insert(.strikethrough) }
            if !intent.isEmpty { result[range].inlinePresentationIntent = intent }
            if format.underline { result[range].underlineStyle = .single }
            let colors = TextColorOption.parts(format.color)
            if let text = colors.text { result[range].foregroundColor = Color(text.text) }
            if let background = colors.background { result[range].backgroundColor = background.highlight }
            if let link = format.link, let url = URL(string: link) { result[range].link = url }
        }
        return result
    }

    private static func mentionText(_ mention: String, pageTitle: (UUID) -> String?) -> String {
        let parts = mention.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return mention }
        if parts[0] == "page", let id = UUID(uuidString: parts[1]) { return pageTitle(id) ?? "Pagina" }
        if let date = try? Date(parts[1], strategy: .iso8601) {
            let text = date.formatted(.dateTime.day().month(.wide).year())
            return parts[0] == "remind" ? "Promemoria " + date.formatted(.dateTime.day().month(.abbreviated).hour().minute()) : text
        }
        return parts[1]
    }
}
