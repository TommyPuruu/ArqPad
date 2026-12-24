import SwiftUI

/// Una formula già disegnata, con la sua linea di base per allinearla alle parole.
struct MathPicture {
    #if os(macOS)
    var native: NSImage
    #else
    var native: UIImage
    #endif
    /// Distanza dal bordo superiore alla linea di base.
    var baseline: CGFloat
    var size: CGSize { native.size }

    var image: Image {
        #if os(macOS)
        Image(nsImage: native)
        #else
        Image(uiImage: native)
        #endif
    }

    /// Rimpicciolita se è più larga dello spazio, così non esce dal fumetto.
    func fitting(_ width: CGFloat) -> MathPicture {
        guard width > 0, size.width > width else { return self }
        let factor = width / size.width
        #if os(macOS)
        guard let copy = native.copy() as? NSImage else { return self }
        copy.size = CGSize(width: size.width * factor, height: size.height * factor)
        return MathPicture(native: copy, baseline: baseline * factor)
        #else
        guard let cg = native.cgImage else { return self }
        return MathPicture(native: UIImage(cgImage: cg, scale: native.scale / factor, orientation: .up), baseline: baseline * factor)
        #endif
    }
}

extension MathPicture {
    /// Senza lo spazio vuoto sopra e sotto: una formula semplice non allarga la riga in cui si trova.
    var trimmed: MathPicture {
        #if os(macOS)
        guard let cg = native.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return self }
        #else
        guard let cg = native.cgImage else { return self }
        #endif
        let w = cg.width, h = cg.height
        guard w > 0, h > 0, w * h < 4_000_000 else { return self }
        var alpha = [UInt8](repeating: 0, count: w * h)
        let drawn = alpha.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return false }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        func isInk(_ row: Int) -> Bool { alpha[(row * w)..<((row + 1) * w)].contains { $0 > 8 } }
        guard drawn, let top = (0..<h).first(where: isInk), let bottom = (0..<h).last(where: isInk), bottom - top + 1 < h,
              let cut = cg.cropping(to: CGRect(x: 0, y: top, width: w, height: bottom - top + 1)) else { return self }
        let scale = CGFloat(h) / size.height
        let height = CGFloat(bottom - top + 1) / scale
        #if os(macOS)
        let image = NSImage(cgImage: cut, size: CGSize(width: size.width, height: height))
        #else
        let image = UIImage(cgImage: cut, scale: scale, orientation: .up)
        #endif
        return MathPicture(native: image, baseline: baseline - CGFloat(top) / scale)
    }
}

/// Testo del tutor e dei materiali: titoli, elenchi, tabelle, codice e formule LaTeX, dentro le frasi e su riga propria.
struct StudyMarkdown: View {
    let text: String
    var size: CGFloat = 14
    /// Il testo sta ancora arrivando.
    var streaming = false
    /// Nelle carte il testo sta al centro: segue l'allineamento di chi lo contiene.
    @Environment(\.multilineTextAlignment) private var alignment
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(alignment: alignment == .center ? .center : .leading, spacing: size * 0.4) {
            ForEach(Array(StudyParser.pieces(text.withoutEmoji, streaming: streaming).enumerated()), id: \.offset) { _, piece in
                row(piece)
            }
        }
        .textSelection(.enabled)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    @ViewBuilder
    private func row(_ piece: StudyParser.Piece) -> some View {
        switch piece {
        case .gap:
            Color.clear.frame(height: 2)
        case .divider:
            Divider()
        case .heading(let level, let title):
            StudyLine(text: title, size: size + (level <= 1 ? 5 : level == 2 ? 3 : 1), weight: .semibold, width: width)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let line):
            StudyLine(text: line, size: size, width: width)
        case .bullet(let indent, let line):
            item(indent == 0 ? "•" : "–", line, indent)
        case .numbered(let indent, let label, let line):
            item(label, line, indent)
        case .quote(let line):
            StudyLine(text: line, size: size, width: width - 12)
                .foregroundStyle(.secondary)
                .padding(.leading, 11)
                .overlay(alignment: .leading) { Capsule().fill(Look.accent).frame(width: 3) }
        case .code(let code):
            ScrollView(.horizontal) {
                Text(code).font(.system(size: size * 0.9, design: .monospaced)).lineSpacing(size * 0.2).padding(12)
            }
            .scrollIndicators(.never)
            .background(.primary.opacity(0.06), in: .rect(cornerRadius: 10, style: .continuous))
        case .graph(let text):
            GraphBlockContent(text: text, data: nil, height: 240)
        case .table(let rows):
            table(rows)
        case .math(let tex):
            MathBlock(tex: tex, size: size + 1)
        case .pendingMath:
            Label("Scrivo la formula", systemImage: "function")
                .font(.system(size: size * 0.85)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private func item(_ label: String, _ line: String, _ indent: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.45) {
            Text(label).font(.system(size: size)).monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: size * 0.8, alignment: .trailing)
            StudyLine(text: line, size: size, width: width - CGFloat(indent) * size * 1.3 - size * 1.6)
        }
        .padding(.leading, CGFloat(indent) * size * 1.3)
    }

    private func table(_ rows: [[String]]) -> some View {
        let columns = rows.map(\.count).max() ?? 1
        return Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 7) {
            ForEach(Array(rows.enumerated()), id: \.offset) { r, row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { c in
                        StudyLine(text: c < row.count ? row[c] : "", size: size * 0.95, weight: r == 0 ? .semibold : .regular,
                                  width: max(60, (width - 24) / CGFloat(columns) - 14))
                    }
                }
                if r < rows.count - 1 { Divider() }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        // Come le tabelle nelle pagine: un bordo sottile tutto attorno.
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.14), lineWidth: 1) }
        .padding(.vertical, 3)
    }
}

/// Una riga di testo con le formule disegnate in mezzo alle parole: va a capo come il testo normale.
struct StudyLine: View {
    let text: String
    var size: CGFloat
    var weight: Font.Weight = .regular
    var width: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    @State private var pictures: [String: MathPicture] = [:]

    var body: some View {
        let line = StudyParser.line(text)
        composed(line)
            .font(.system(size: size, weight: weight))
            .fixedSize(horizontal: false, vertical: true)
            .task(id: "\(colorScheme == .dark)|\(size)|\(line.formulas.joined(separator: "|"))") {
                for tex in line.formulas {
                    guard !Task.isCancelled else { return }
                    // KaTeX disegna più grande del testo attorno: così lettere e formule hanno la stessa altezza.
                    pictures[tex] = await MathPicture.render(tex, display: false, size: (size * 0.9).rounded(), dark: colorScheme == .dark)?.trimmed
                }
            }
    }

    private func composed(_ line: StudyParser.Line) -> Text {
        guard !line.formulas.isEmpty else { return Text(line.text) }
        var out = Text(verbatim: "")
        var next = 0
        for run in line.text.runs {
            for part in StudyParser.split(String(line.text[run.range].characters)) {
                if part == String(StudyParser.placeholder), next < line.formulas.count {
                    out = Text("\(out)\(formula(line.formulas[next]))")
                    next += 1
                } else {
                    out = Text("\(out)\(Text(AttributedString(part, attributes: run.attributes)))")
                }
            }
        }
        return out
    }

    private func formula(_ tex: String) -> Text {
        guard let picture = pictures[tex]?.fitting(width) else {
            // Mentre si disegna, o se il LaTeX è sbagliato.
            return Text(verbatim: tex).font(.system(size: size * 0.85, design: .monospaced)).foregroundStyle(.secondary)
        }
        return Text(picture.image).baselineOffset(picture.baseline - picture.size.height).accessibilityLabel(Text(verbatim: tex))
    }
}

/// Una formula su riga propria, al centro. Se è più larga dello spazio si rimpicciolisce un po', poi si scorre di lato.
struct MathBlock: View {
    let tex: String
    var size: CGFloat = 15
    @Environment(\.colorScheme) private var colorScheme
    @State private var picture: MathPicture?
    @State private var failed = false
    @State private var width: CGFloat = 0

    var body: some View {
        Group {
            if let picture {
                if width > 0, picture.size.width > width / 0.75 {
                    ScrollView(.horizontal) { picture.image }
                } else {
                    picture.fitting(width).image
                }
            } else {
                Text(verbatim: tex).font(.system(size: size * 0.85, design: .monospaced)).foregroundStyle(.secondary)
                    .opacity(failed ? 1 : 0.5)
            }
        }
        .accessibilityLabel(Text(verbatim: tex))
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.vertical, 4)
        .contextMenu {
            Button("Copia il LaTeX", systemImage: "doc.on.doc") {
                #if os(macOS)
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(tex, forType: .string)
                #else
                UIPasteboard.general.string = tex
                #endif
            }
        }
        .task(id: "\(tex)|\(size)|\(colorScheme == .dark)") {
            picture = await MathPicture.render(tex, display: true, size: size, dark: colorScheme == .dark)
            failed = picture == nil
        }
    }
}
