#if os(macOS)
import Foundation

/// Motore di ricerca sugli appunti, tutto in memoria: divide i testi in brani e li ordina per pertinenza (BM25).
/// Non guarda maiuscole, accenti, singolari e plurali.
actor StudySearch {
    struct Hit: Sendable {
        var source: String
        var section: Int
        var label: String
        var text: String
        var score: Double
    }

    private struct Passage { var section: Int; var label: String; var text: String; var folded: String; var length: Double }
    private struct Entry { var stamp: String; var passages: [Passage]; var terms: [String: [(Int, Double)]]; var title: Set<String> }
    private var entries: [String: Entry] = [:]

    func stamp(of source: String) -> String? { entries[source]?.stamp }

    func update(_ source: String, stamp: String, title: String, document: StudyDocument) {
        guard entries[source]?.stamp != stamp else { return }
        var passages: [Passage] = []
        var terms: [String: [(Int, Double)]] = [:]
        for (index, section) in document.sections.enumerated() where !section.text.isEmpty {
            for text in Self.split(section.text) {
                var counts: [String: Double] = [:]
                let words = Self.words(text)
                for word in words { counts[word, default: 0] += 1 }
                // Il titolo della sezione vale come se fosse ripetuto nel brano.
                for word in Self.words(section.label) { counts[word, default: 0] += 2 }
                for (word, count) in counts { terms[word, default: []].append((passages.count, count)) }
                passages.append(Passage(section: index, label: section.label, text: text, folded: Self.fold(text), length: Double(words.count)))
            }
        }
        entries[source] = Entry(stamp: stamp, passages: passages, terms: terms, title: Set(Self.words(title)))
    }

    func keep(only sources: Set<String>) {
        for key in entries.keys where !sources.contains(key) { entries[key] = nil }
    }

    /// I brani migliori tra le fonti indicate, al massimo `perSource` per fonte.
    func search(_ query: String, in sources: Set<String>, limit: Int, perSource: Int = 3) -> [Hit] {
        let wanted = Array(Set(Self.words(query)))
        guard !wanted.isEmpty else { return [] }
        let scope = entries.filter { sources.contains($0.key) }
        let total = Double(scope.values.reduce(0) { $0 + $1.passages.count })
        guard total > 0 else { return [] }
        let average = max(1, scope.values.reduce(0) { $0 + $1.passages.reduce(0) { $0 + $1.length } } / total)

        // Per ogni parola cercata: in quali brani sta, anche con un'altra desinenza ("derivat" e "derivabil" con meno peso).
        var found: [String: [String: [Int: Double]]] = [:]
        var frequency: [String: Double] = [:]
        for word in wanted {
            let root = word.count >= 6 ? String(word.prefix(max(5, word.count - 2))) : nil
            for (source, entry) in scope {
                var here: [Int: Double] = [:]
                for (index, count) in entry.terms[word] ?? [] { here[index] = count }
                if let root {
                    for (term, places) in entry.terms where term != word && term.hasPrefix(root) {
                        for (index, count) in places { here[index, default: 0] += count * 0.4 }
                    }
                }
                guard !here.isEmpty else { continue }
                found[word, default: [:]][source] = here
                frequency[word, default: 0] += Double(here.count)
            }
        }
        let phrase = Self.fold(query).trimmingCharacters(in: .whitespacesAndNewlines)
        var hits: [Hit] = []
        for (source, entry) in scope {
            var scores: [Int: (sum: Double, words: Int)] = [:]
            for word in wanted {
                guard let here = found[word]?[source] else { continue }
                let n = frequency[word] ?? 1
                let rarity = log(1 + (total - n + 0.5) / (n + 0.5))
                for (index, count) in here {
                    let length = entry.passages[index].length / average
                    let value = rarity * count * 2.2 / (count + 1.2 * (0.25 + 0.75 * length))
                    let old = scores[index] ?? (0, 0)
                    scores[index] = (old.sum + value, old.words + 1)
                }
            }
            let titled = Double(wanted.count { entry.title.contains($0) }) / Double(wanted.count)
            // Parole solo nel titolo: vale l'inizio della fonte.
            if scores.isEmpty, titled > 0, !entry.passages.isEmpty { scores[0] = (1, 0) }
            var best = scores.map { index, value -> Hit in
                let passage = entry.passages[index]
                let covered = Double(value.words) / Double(wanted.count)
                var score = value.sum * (0.4 + 0.6 * covered) * (1 + 0.6 * titled)
                if phrase.contains(" "), passage.folded.contains(phrase) { score *= 1.6 }
                return Hit(source: source, section: passage.section, label: passage.label, text: passage.text, score: score)
            }
            best.sort { ($0.score, -$0.section) > ($1.score, -$1.section) }
            hits += best.prefix(perSource)
        }
        hits.sort { ($0.score, $0.source) > ($1.score, $1.source) }
        // In coda restano i brani che hanno in comune solo una parola qualsiasi: confondono e basta.
        let floor = (hits.first?.score ?? 0) * 0.2
        return Array(hits.prefix(limit).filter { $0.score >= floor })
    }

    // MARK: Testo

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "it_IT"))
    }

    private static let common: Set<String> = [
        "il", "lo", "la", "le", "gli", "un", "uno", "una", "di", "del", "dello", "della", "dei", "degli", "delle", "da", "dal", "dalla", "in", "nel",
        "nella", "nei", "con", "su", "sul", "sulla", "per", "tra", "fra", "che", "chi", "cui", "non", "si", "se", "ma", "ed", "al", "allo", "alla", "ai",
        "agli", "alle", "come", "cosa", "sono", "essere", "ha", "ho", "hai", "mi", "ti", "ci", "vi", "ne", "quale", "quali", "questo", "questa", "quando",
        "the", "of", "and", "to", "is", "are", "for", "with", "on", "an", "by",
    ]

    /// Parole senza accenti, articoli e desinenze: "gli integrali" e "integrale" diventano uguali.
    static func words(_ text: String) -> [String] {
        fold(text).split { !$0.isLetter && !$0.isNumber }.compactMap { raw in
            var word = String(raw)
            guard word.count > 1 || word.first?.isNumber == true, !common.contains(word) else { return nil }
            if word.count > 4, word.first?.isNumber == false {
                if word.hasSuffix("s") { word.removeLast() }
                var cut = 0
                while cut < 2, word.count > 4, let last = word.last, "aeiou".contains(last) { word.removeLast(); cut += 1 }
                // "-che" e "-chi" con "-ca" e "-co", "-ghe" con "-ga".
                if cut > 0, word.count > 4, word.hasSuffix("ch") || word.hasSuffix("gh") { word.removeLast() }
            }
            return word
        }
    }

    /// Brani da circa 900 caratteri: ognuno riprende l'ultima riga di quello prima, per non spezzare i discorsi.
    static func split(_ text: String, size: Int = 900) -> [String] {
        guard text.count > size + 200 else { return [text] }
        var out: [String] = [], current: [Substring] = [], length = 0
        func flush() {
            guard !current.isEmpty else { return }
            out.append(current.joined(separator: "\n"))
            let last = current.last.map { $0.count < 200 ? [$0] : [] } ?? []
            current = last
            length = last.first?.count ?? 0
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            var rest = line
            while rest.count > size {
                flush()
                let end = rest.index(rest.startIndex, offsetBy: size)
                let cut = rest[..<end].lastIndex(of: " ") ?? end
                out.append((current + [rest[..<cut]]).joined(separator: "\n"))
                current = []; length = 0
                rest = rest[cut...].drop { $0 == " " }
            }
            if length + rest.count > size { flush() }
            current.append(rest)
            length += rest.count
        }
        if !current.isEmpty { out.append(current.joined(separator: "\n")) }
        return out
    }
}
#endif
