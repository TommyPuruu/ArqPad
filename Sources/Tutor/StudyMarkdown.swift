#if os(macOS)
import AppKit
import SwiftUI

/// Markdown semplice per il tutor e i materiali: titoli, elenchi, formattazione in linea e formule su riga propria ($$…$$).
extension String {
    /// Il testo senza emoji: nell'app si usano solo icone.
    var withoutEmoji: String {
        var out = ""
        for character in self {
            let scalars = character.unicodeScalars
            let isEmoji = scalars.contains { $0.properties.isEmojiPresentation }
                || (scalars.count > 1 && scalars.contains { $0.properties.isEmoji && $0.value > 0x238C })
                || scalars.contains { $0.value == 0xFE0F }
            if !isEmoji { out.append(character) }
        }
        // Spazio rimasto prima della fine della riga o della punteggiatura.
        return out.replacingOccurrences(of: " +(?=\\n|$|[.,!?])", with: "", options: .regularExpression)
    }
}

struct StudyMarkdown: View {
    let text: String
    var size: CGFloat = 14

    private enum Piece {
        case line(String)
        case math(String)
    }

    private var pieces: [Piece] {
        var out: [Piece] = []
        var mathBuffer: [String]?
        for raw in text.withoutEmoji.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if var buffer = mathBuffer {
                if line.hasSuffix("$$") || line.hasSuffix("\\]") {
                    buffer.append(String(line.dropLast(2)))
                    out.append(.math(buffer.joined(separator: " ")))
                    mathBuffer = nil
                } else {
                    buffer.append(line)
                    mathBuffer = buffer
                }
                continue
            }
            let opens = line.hasPrefix("$$") ? "$$" : line.hasPrefix("\\[") ? "\\[" : nil
            if let opens {
                let rest = String(line.dropFirst(2))
                let closes = opens == "$$" ? "$$" : "\\]"
                if rest.hasSuffix(closes), rest.count >= 2 {
                    out.append(.math(String(rest.dropLast(2))))
                } else if rest.isEmpty || !rest.contains(closes) {
                    mathBuffer = rest.isEmpty ? [] : [rest]
                } else {
                    out.append(.line(raw))
                }
            } else {
                out.append(.line(raw))
            }
        }
        if let buffer = mathBuffer { out.append(.line("$$" + buffer.joined(separator: " "))) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                switch piece {
                case .line(let raw): row(raw)
                case .math(let tex): MathLine(tex: tex.trimmingCharacters(in: .whitespaces), size: size + 1)
                }
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func row(_ raw: String) -> some View {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty {
            Color.clear.frame(height: 2)
        } else if line.hasPrefix("#") {
            let level = line.prefix { $0 == "#" }.count
            let title = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
            Text(inline(title)).font(.system(size: size + (level <= 1 ? 5 : level == 2 ? 3 : 1), weight: .semibold)).padding(.top, 6)
        } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
            let indent = CGFloat(raw.prefix { $0 == " " }.count / 2) * 14
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•").foregroundStyle(Theme.secondaryText)
                Text(inline(String(line.dropFirst(2))))
            }
            .font(.system(size: size)).padding(.leading, indent)
        } else if line == "---" {
            Divider()
        } else {
            Text(inline(line)).font(.system(size: size))
        }
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// Una formula disegnata con lo stesso motore delle equazioni delle pagine.
struct MathLine: View {
    let tex: String
    var size: CGFloat = 15
    @Environment(\.colorScheme) private var colorScheme
    @State private var result: MathRenderer.Result?

    private var key: MathRenderer.Key {
        MathRenderer.Key(tex: tex, display: true, fontSize: size, colorHex: MathRenderer.hex(.labelColor, appearance: NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)))
    }

    var body: some View {
        Group {
            if let result, result.error == nil {
                Image(nsImage: result.image)
                    .help(tex)
            } else if result?.error != nil {
                Text(tex).font(.system(size: size - 2, design: .monospaced)).foregroundStyle(Theme.secondaryText)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 4)
        .task(id: "\(tex)-\(colorScheme == .dark)") {
            let key = self.key
            if let cached = MathRenderer.shared.cached(key) {
                result = cached
                return
            }
            MathRenderer.shared.render(key) { rendered in result = rendered }
        }
    }
}
#endif
