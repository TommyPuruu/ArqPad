import SwiftUI
import UIKit

extension NSAttributedString.Key {
    /// Lo stile di Quaderno di un tratto di testo, salvato nel testo mentre si scrive.
    static let quadernoFormat = NSAttributedString.Key("quadernoFormat")
}

/// Contenitore dello stile: due tratti con lo stesso stile sono uguali, così scrivendo si allungano.
nonisolated final class PadFormatBox: NSObject {
    let format: InlineFormat
    init(_ format: InlineFormat) { self.format = format }
    override func isEqual(_ object: Any?) -> Bool { (object as? PadFormatBox)?.format == format }
    override var hash: Int { format.hashValue }
}

/// Aspetto di base di un blocco (dimensione, colore, barrato per i to-do fatti).
struct PadTextStyle: Equatable {
    var font: UIFont
    var color: UIColor
    var strike = false
    /// Con i quadretti o le righe: altezza fissa di ogni riga (un multiplo del quadretto), così il testo poggia sulle linee.
    var lineHeight: CGFloat?
}

enum PadAttributed {
    static func make(_ text: String, runs: [InlineRun], style: PadTextStyle, dark: Bool = false,
                     onImageReady: (() -> Void)? = nil) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: attributes(InlineFormat(), style: style))
        let length = result.length
        let ns = text as NSString
        for run in runs where run.location >= 0 && run.end <= length && run.length > 0 {
            let range = NSRange(location: run.location, length: run.length)
            result.setAttributes(attributes(run.format, style: style), range: range)
            // Formula o menzione: un solo carattere segnaposto disegnato come immagine, come sul Mac.
            if run.format.isAtomic, run.length == 1, ns.character(at: run.location) == 0xFFFC {
                result.addAttribute(.attachment, value: atomicAttachment(run.format, style: style, dark: dark, onImageReady: onImageReady), range: range)
            }
        }
        return result
    }

    /// Immagine della formula (KaTeX) o pillola della menzione, allineata alla riga del testo.
    static func atomicAttachment(_ format: InlineFormat, style: PadTextStyle, dark: Bool, onImageReady: (() -> Void)?) -> NSTextAttachment {
        let attachment = NSTextAttachment()
        let font = style.font
        if let tex = format.equation {
            let key = PadMathRenderer.Key(tex: Typst.tex(tex), display: false, fontSize: font.pointSize, dark: dark)
            if !tex.isEmpty, let image = PadMathRenderer.shared.cached(key) {
                attachment.image = image
                // Centrata sull'altezza delle minuscole, come una formula scritta nel testo.
                let y = (font.capHeight - image.size.height) / 2
                attachment.bounds = CGRect(x: 0, y: y, width: image.size.width, height: image.size.height)
                return attachment
            }
            if !tex.isEmpty, let onImageReady {
                Task { @MainActor in
                    if await PadMathRenderer.shared.render(key) != nil { onImageReady() }
                }
            }
            let label = tex.isEmpty ? "Nuova equazione" : tex
            let mono = UIFont.monospacedSystemFont(ofSize: font.pointSize * 0.9, weight: .regular)
            return pill(label, font: mono, color: .secondaryLabel, background: .tertiarySystemFill, base: font, into: attachment)
        }
        let mention = format.mention.flatMap(Mention.init(raw:))
        if case .page = mention {
            let medium = UIFont.systemFont(ofSize: font.pointSize, weight: .medium)
            return pill(mention?.label ?? "?", font: medium, color: style.color, background: nil, base: font, underline: true, into: attachment)
        }
        return pill(mention?.label ?? "?", font: font, color: .secondaryLabel, background: nil, base: font, into: attachment)
    }

    private static func pill(_ label: String, font: UIFont, color: UIColor, background: UIColor?, base: UIFont,
                             underline: Bool = false, into attachment: NSTextAttachment) -> NSTextAttachment {
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if underline {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attributes[.underlineColor] = UIColor.separator
        }
        let string = NSAttributedString(string: label, attributes: attributes)
        let textSize = string.size()
        let padding: CGFloat = background == nil ? 1 : 5
        let size = CGSize(width: ceil(textSize.width) + padding * 2, height: ceil(max(textSize.height, base.lineHeight)))
        let format = UIGraphicsImageRendererFormat.preferred()
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            if let background {
                background.setFill()
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 5).fill()
            }
            string.draw(at: CGPoint(x: padding, y: (size.height - textSize.height) / 2))
        }
        attachment.image = image
        attachment.bounds = CGRect(x: 0, y: base.descender, width: size.width, height: size.height)
        return attachment
    }

    static func attributes(_ format: InlineFormat, style: PadTextStyle) -> [NSAttributedString.Key: Any] {
        var font = style.font
        if format.code {
            font = .monospacedSystemFont(ofSize: style.font.pointSize * 0.92, weight: format.bold ? .semibold : .regular)
        } else {
            var traits = font.fontDescriptor.symbolicTraits
            if format.bold { traits.insert(.traitBold) }
            if format.italic { traits.insert(.traitItalic) }
            if let descriptor = font.fontDescriptor.withSymbolicTraits(traits) {
                font = UIFont(descriptor: descriptor, size: font.pointSize)
            }
        }
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: style.color]
        let colors = TextColorOption.parts(format.color)
        if let text = colors.text { attributes[.foregroundColor] = text.text }
        if let background = colors.background { attributes[.backgroundColor] = background.text.withAlphaComponent(0.22) }
        if format.code, colors.background == nil { attributes[.backgroundColor] = UIColor.secondarySystemFill }
        if format.underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if format.strike || style.strike { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if format.link != nil {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attributes[.foregroundColor] = UIColor.tintColor
        }
        if !format.isPlain { attributes[.quadernoFormat] = PadFormatBox(format) }
        if let lineHeight = style.lineHeight {
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = lineHeight
            paragraph.maximumLineHeight = lineHeight
            attributes[.paragraphStyle] = paragraph
        }
        return attributes
    }

    static func runs(from text: NSAttributedString) -> [InlineRun] {
        var runs: [InlineRun] = []
        let ns = text.string as NSString
        text.enumerateAttribute(.quadernoFormat, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let box = value as? PadFormatBox, !box.format.isPlain else { return }
            guard box.format.isAtomic else {
                runs.append(InlineRun(location: range.location, length: range.length, format: box.format))
                return
            }
            // Un carattere scritto accanto a una formula non diventa parte della formula.
            var plain = box.format
            plain.equation = nil
            plain.mention = nil
            for index in range.location..<range.location + range.length {
                if ns.character(at: index) == 0xFFFC {
                    runs.append(InlineRun(location: index, length: 1, format: box.format))
                } else if !plain.isPlain {
                    runs.append(InlineRun(location: index, length: 1, format: plain))
                }
            }
        }
        return runs.normalized(maxLength: text.length)
    }

    /// Stile per i caratteri che si scrivono: mai quello di una formula o di una menzione.
    static func typing(from attributes: [NSAttributedString.Key: Any], style: PadTextStyle) -> [NSAttributedString.Key: Any]? {
        guard attributes[.attachment] != nil || ((attributes[.quadernoFormat] as? PadFormatBox)?.format.isAtomic ?? false) else { return nil }
        var format = (attributes[.quadernoFormat] as? PadFormatBox)?.format ?? InlineFormat()
        format.equation = nil
        format.mention = nil
        return Self.attributes(format, style: style)
    }

    /// "red+bg_blue": cambia solo la parte indicata (testo o sfondo).
    static func combine(_ current: String?, text: String?? = nil, background: String?? = nil) -> String? {
        let parts = TextColorOption.parts(current)
        let newText = text ?? parts.text?.id
        let newBackground = background ?? parts.background?.id
        let pieces = [newText, newBackground.map { "bg_" + $0 }].compactMap { $0 }
        return pieces.isEmpty ? nil : pieces.joined(separator: "+")
    }
}

/// UITextView che avvisa quando si cancella all'inizio del blocco e risponde a ⌘B, ⌘I, ⌘U e Tab.
final class PadUITextView: UITextView {
    var onDeleteAtStart: (() -> Void)?
    var onIndent: ((Int) -> Void)?
    var onToggle: ((WritableKeyPath<InlineFormat, Bool>) -> Void)?
    /// Menu "/" aperto: frecce ed Esc della tastiera lo comandano.
    var slashActive: (() -> Bool)?
    var onSlashKey: ((Int) -> Void)?
    /// Tocco su una formula o una menzione: posizione nel testo e rettangolo dove compare.
    var onAtomicTap: ((Int, CGRect) -> Void)?

    /// Carattere segnaposto (formula o menzione) sotto il dito, se c'è.
    func atomicIndex(at point: CGPoint) -> (Int, CGRect)? {
        guard let position = closestPosition(to: point) else { return nil }
        let offset = self.offset(from: beginningOfDocument, to: position)
        let ns = text as NSString
        for index in [offset, offset - 1] where index >= 0 && index < ns.length && ns.character(at: index) == 0xFFFC {
            guard textStorage.attribute(.attachment, at: index, effectiveRange: nil) != nil,
                  let start = self.position(from: beginningOfDocument, offset: index),
                  let end = self.position(from: start, offset: 1),
                  let range = textRange(from: start, to: end) else { continue }
            let rect = firstRect(for: range)
            if rect.insetBy(dx: -6, dy: -6).contains(point) { return (index, rect) }
        }
        return nil
    }

    @objc func handleAtomicTap(_ gesture: UITapGestureRecognizer) {
        guard let (index, rect) = atomicIndex(at: gesture.location(in: self)) else { return }
        onAtomicTap?(index, rect)
    }

    override func deleteBackward() {
        if selectedRange.location == 0, selectedRange.length == 0 {
            onDeleteAtStart?()
            return
        }
        super.deleteBackward()
    }

    override var keyCommands: [UIKeyCommand]? {
        let more = UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(indentMore))
        let less = UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(indentLess))
        let strike = UIKeyCommand(title: "Barrato", action: #selector(toggleStrike), input: "s", modifierFlags: [.command, .shift])
        let code = UIKeyCommand(title: "Codice", action: #selector(toggleCode), input: "e", modifierFlags: .command)
        var commands = [more, less, strike, code]
        if slashActive?() == true {
            let up = UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: #selector(slashUp))
            let down = UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: #selector(slashDown))
            let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(slashEscape))
            commands += [up, down, escape]
        }
        for command in commands where command.input != "s" && command.input != "e" { command.wantsPriorityOverSystemBehavior = true }
        return commands
    }

    @objc private func slashUp() { onSlashKey?(-1) }
    @objc private func slashDown() { onSlashKey?(1) }
    @objc private func slashEscape() { onSlashKey?(0) }

    @objc private func indentMore() { onIndent?(1) }
    @objc private func indentLess() { onIndent?(-1) }
    @objc private func toggleStrike() { onToggle?(\.strike) }
    @objc private func toggleCode() { onToggle?(\.code) }

    override func toggleBoldface(_ sender: Any?) { onToggle?(\.bold) }
    override func toggleItalics(_ sender: Any?) { onToggle?(\.italic) }
    override func toggleUnderline(_ sender: Any?) { onToggle?(\.underline) }
}

/// Il testo di un blocco: modificabile, con gli stili di Quaderno.
struct PadTextEditor: UIViewRepresentable {
    let text: String
    let runs: [InlineRun]
    let style: PadTextStyle
    let editable: Bool
    let allowsNewlines: Bool
    let focused: Bool
    let cursor: Int?
    var onChange: (String, [InlineRun], Int) -> Void
    /// Vero se il cursore passa a un altro blocco.
    var onReturn: (Int) -> Bool
    var onDeleteAtStart: () -> Void
    var onIndent: (Int) -> Void
    var onFocusChange: (Bool) -> Void
    var slashActive: () -> Bool = { false }
    var onSlashKey: (Int) -> Void = { _ in }
    var onAtomicTap: (Int, CGRect) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> PadUITextView {
        let view = PadUITextView()
        // Niente Scribble sui blocchi: sulla pagina la Apple Pencil scrive a mano (inchiostro). Con Scribble
        // il sistema spostava il testo per fare spazio mentre si scriveva, e poi lo rimetteva a posto.
        view.addInteraction(UIScribbleInteraction(delegate: PadNoScribble.shared))
        view.isScrollEnabled = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.delegate = context.coordinator
        view.attributedText = context.coordinator.attributed(text, runs: runs, style: style, in: view)
        view.typingAttributes = PadAttributed.attributes(InlineFormat(), style: style)
        context.coordinator.textView = view
        context.coordinator.lastStyle = style
        let coordinator = context.coordinator
        view.onDeleteAtStart = { if !coordinator.holdBack("") { coordinator.parent.onDeleteAtStart() } }
        view.onIndent = { coordinator.parent.onIndent($0) }
        view.onToggle = { coordinator.toggle($0) }
        view.slashActive = { coordinator.parent.slashActive() }
        view.onSlashKey = { coordinator.parent.onSlashKey($0) }
        view.onAtomicTap = { coordinator.parent.onAtomicTap($0, $1) }
        let tap = UITapGestureRecognizer(target: view, action: #selector(PadUITextView.handleAtomicTap(_:)))
        tap.delegate = coordinator
        view.addGestureRecognizer(tap)
        coordinator.installShortcutBar(on: view)
        return view
    }

    func updateUIView(_ view: PadUITextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        view.isEditable = editable
        view.isSelectable = true
        // Il testo cambia da fuori (unione di blocchi, sincronizzazione): si ridisegna mantenendo il cursore.
        let dark = view.traitCollection.userInterfaceStyle == .dark
        if view.text != text || coordinator.lastStyle != style || coordinator.lastDark != dark
            || coordinator.lastRuns != runs && !view.isFirstResponder {
            let selection = view.selectedRange
            view.attributedText = coordinator.attributed(text, runs: runs, style: style, in: view)
            let length = (text as NSString).length
            view.selectedRange = NSRange(location: min(selection.location, length), length: 0)
            // Riga vuota diventata titolo, elenco o codice: si scrive subito con il carattere nuovo.
            if length == 0 { view.typingAttributes = PadAttributed.attributes(InlineFormat(), style: style) }
            coordinator.lastStyle = style
        }
        coordinator.lastRuns = runs
        if focused, !view.isFirstResponder, editable {
            DispatchQueue.main.async {
                // Già a posto (due aggiornamenti di fila): il cursore non torna indietro mentre si scrive.
                guard !view.isFirstResponder else { return }
                view.becomeFirstResponder()
                if let cursor {
                    let length = (view.text as NSString).length
                    view.selectedRange = NSRange(location: min(max(0, cursor), length), length: 0)
                }
                coordinator.takeTypedAhead()
            }
        } else if !focused, view.isFirstResponder {
            DispatchQueue.main.async { view.resignFirstResponder() }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PadUITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 600
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(size.height, uiView.font?.lineHeight ?? 20))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var parent: PadTextEditor
        weak var textView: PadUITextView?
        var lastStyle: PadTextStyle?
        var lastRuns: [InlineRun] = []
        var lastDark = false

        init(parent: PadTextEditor) { self.parent = parent }

        func attributed(_ text: String, runs: [InlineRun], style: PadTextStyle, in view: UITextView) -> NSAttributedString {
            let dark = view.traitCollection.userInterfaceStyle == .dark
            lastDark = dark
            return PadAttributed.make(text, runs: runs, style: style, dark: dark) { [weak self] in self?.redrawAttachments() }
        }

        /// Una formula appena disegnata da KaTeX prende il posto del testo provvisorio.
        func redrawAttachments() {
            guard let textView else { return }
            let selection = textView.selectedRange
            textView.attributedText = attributed(textView.text, runs: PadAttributed.runs(from: textView.attributedText), style: parent.style, in: textView)
            textView.selectedRange = selection
            textView.typingAttributes = PadAttributed.attributes(InlineFormat(), style: parent.style)
            textView.invalidateIntrinsicContentSize()
        }

        // Il tocco su una formula o menzione la apre, invece di spostare il cursore.
        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard let view = gesture.view as? PadUITextView else { return false }
            return view.atomicIndex(at: gesture.location(in: view)) != nil
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { false }

        func textViewDidChangeSelection(_ textView: UITextView) {
            if chosen?.location != textView.selectedRange.location || textView.selectedRange.length > 0 { chosen = nil }
            AudioNotes.shared.caret = textView.selectedRange.location
            if let clean = PadAttributed.typing(from: textView.typingAttributes, style: parent.style) {
                textView.typingAttributes = clean
            }
            if textView.isFirstResponder { PadActiveText.shared.update(self) }
        }

        // MARK: Lettere arrivate tra Invio e la riga nuova

        /// La riga nuova compare un attimo dopo Invio: ciò che si scrive intanto aspetta qui, poi va lì.
        private static var typedAhead = ""
        private static var typedAt = Date.distantPast
        private var handedOver: Date?

        private func sendReturn(at location: Int) {
            if parent.onReturn(location) { handedOver = Date() }
        }

        /// Mette da parte il testo se il cursore sta passando alla riga nuova ("" = cancella). Falso: si scrive qui come sempre.
        func holdBack(_ text: String) -> Bool {
            guard let since = handedOver else { return false }
            // La riga nuova non è mai arrivata: non si aspetta per sempre.
            guard Date().timeIntervalSince(since) < 1.5 else { handedOver = nil; takeTypedAhead(); return false }
            Self.typedAt = Date()
            if text.isEmpty { Self.typedAhead = String(Self.typedAhead.dropLast()) } else { Self.typedAhead += text }
            return true
        }

        func takeTypedAhead() {
            guard let textView else { return }
            // Avanzo di una riga chiusa da tempo: non deve comparire altrove.
            if Date().timeIntervalSince(Self.typedAt) > 3 { Self.typedAhead = "" }
            while !Self.typedAhead.isEmpty, handedOver == nil {
                let line = parent.allowsNewlines ? Self.typedAhead : String(Self.typedAhead.prefix { $0 != "\n" })
                Self.typedAhead.removeFirst(line.count)
                if !line.isEmpty {
                    textView.typingAttributes = PadAttributed.attributes(typingFormat, style: parent.style)
                    textView.insertText(line)
                }
                if Self.typedAhead.first == "\n" {
                    Self.typedAhead.removeFirst()
                    sendReturn(at: textView.selectedRange.location)
                }
            }
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if holdBack(text) { return false }
            if text == "\n", !parent.allowsNewlines {
                // Invio: la parte dopo il cursore va in un blocco nuovo.
                if range.length > 0 {
                    textView.textStorage.replaceCharacters(in: range, with: "")
                    textViewDidChange(textView)
                }
                sendReturn(at: range.location)
                return false
            }
            // UITextView toglie dallo stile di scrittura le chiavi che non conosce: senza rimetterlo a ogni lettera,
            // di una parola scritta in grassetto si salvava in grassetto solo la prima lettera.
            if !text.isEmpty {
                let format = range.length > 0 ? self.format(at: range.location) : typingFormat
                textView.typingAttributes = PadAttributed.attributes(format, style: parent.style)
            }
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            let runs = PadAttributed.runs(from: textView.attributedText)
            lastRuns = runs
            parent.onChange(textView.text, runs, textView.selectedRange.location)
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            parent.onFocusChange(true)
            PadActiveText.shared.update(self)
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            handedOver = nil
            parent.onFocusChange(false)
            PadActiveText.shared.end(self)
        }

        // MARK: Formattazione

        /// Stile scelto con il cursore fermo in un punto: vale per la prossima lettera scritta lì.
        private var chosen: (location: Int, format: InlineFormat)?

        /// Stile di ciò che si sta per scrivere: quello scelto, altrimenti quello della lettera prima del cursore.
        private var typingFormat: InlineFormat {
            guard let textView else { return InlineFormat() }
            let location = textView.selectedRange.location
            if let chosen, chosen.location == location { return chosen.format }
            guard location > 0 else { return InlineFormat() }
            var format = format(at: location - 1)
            // Un collegamento continua solo se si scrive al suo interno.
            if format.link != nil, self.format(at: location).link != format.link { format.link = nil }
            return format
        }

        /// Stile di una lettera; di una formula o di una menzione solo la parte che vale per il testo.
        private func format(at index: Int) -> InlineFormat {
            guard let storage = textView?.textStorage, index >= 0, index < storage.length else { return InlineFormat() }
            var format = (storage.attribute(.quadernoFormat, at: index, effectiveRange: nil) as? PadFormatBox)?.format ?? InlineFormat()
            format.equation = nil
            format.mention = nil
            return format
        }

        private func choose(_ format: InlineFormat) {
            guard let textView else { return }
            chosen = (textView.selectedRange.location, format)
            textView.typingAttributes = PadAttributed.attributes(format, style: parent.style)
        }

        /// Stile della selezione (ciò che vale per tutta) o di quello che si sta per scrivere.
        var currentFormat: InlineFormat {
            guard let textView, textView.selectedRange.length > 0 else { return typingFormat }
            var result: InlineFormat?
            textView.textStorage.enumerateAttribute(.quadernoFormat, in: textView.selectedRange) { value, _, _ in
                let format = (value as? PadFormatBox)?.format ?? InlineFormat()
                guard var all = result else { result = format; return }
                all.bold = all.bold && format.bold
                all.italic = all.italic && format.italic
                all.underline = all.underline && format.underline
                all.strike = all.strike && format.strike
                if all.color != format.color { all.color = nil }
                result = all
            }
            return result ?? InlineFormat()
        }

        func toggle(_ keyPath: WritableKeyPath<InlineFormat, Bool>) {
            guard let textView, textView.isEditable else { return }
            let range = textView.selectedRange
            if range.length == 0 {
                var format = typingFormat
                format[keyPath: keyPath].toggle()
                choose(format)
                return
            }
            var allOn = true
            textView.textStorage.enumerateAttribute(.quadernoFormat, in: range) { value, _, _ in
                if (value as? PadFormatBox)?.format[keyPath: keyPath] != true { allOn = false }
            }
            apply(in: range) { $0[keyPath: keyPath] = !allOn }
        }

        func setColor(text: String?? = nil, background: String?? = nil) {
            guard let textView, textView.isEditable else { return }
            let range = textView.selectedRange
            if range.length == 0 {
                var format = typingFormat
                format.color = PadAttributed.combine(format.color, text: text, background: background)
                choose(format)
                return
            }
            apply(in: range) { $0.color = PadAttributed.combine($0.color, text: text, background: background) }
        }

        private func apply(in range: NSRange, _ change: (inout InlineFormat) -> Void) {
            guard let textView else { return }
            let storage = textView.textStorage
            var pieces: [(NSRange, InlineFormat)] = []
            storage.enumerateAttribute(.quadernoFormat, in: range) { value, sub, _ in
                var format = (value as? PadFormatBox)?.format ?? InlineFormat()
                change(&format)
                pieces.append((sub, format))
            }
            storage.beginEditing()
            for (sub, format) in pieces { storage.setAttributes(PadAttributed.attributes(format, style: parent.style), range: sub) }
            storage.endEditing()
            textView.selectedRange = range
            textViewDidChange(textView)
        }

        // MARK: Barra sopra la tastiera (e barra flottante con la tastiera fisica)

        func installShortcutBar(on view: UITextView) {
            func item(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> UIBarButtonItem {
                let item = UIBarButtonItem(image: UIImage(systemName: symbol), primaryAction: UIAction(title: title) { _ in action() })
                item.accessibilityLabel = title
                return item
            }
            let styles = [
                item("bold", "Grassetto") { [weak self] in self?.toggle(\.bold) },
                item("italic", "Corsivo") { [weak self] in self?.toggle(\.italic) },
                item("underline", "Sottolineato") { [weak self] in self?.toggle(\.underline) },
                item("strikethrough", "Barrato") { [weak self] in self?.toggle(\.strike) },
                item("chevron.left.forwardslash.chevron.right", "Codice") { [weak self] in self?.toggle(\.code) },
            ]
            let textColors = TextColorOption.all.map { option in
                UIAction(title: option.label, image: UIImage(systemName: "circle.fill")?.withTintColor(option.text, renderingMode: .alwaysOriginal)) { [weak self] _ in
                    self?.setColor(text: .some(option.id))
                }
            }
            let backgrounds = TextColorOption.all.map { option in
                UIAction(title: option.label, image: UIImage(systemName: "highlighter")?.withTintColor(option.text, renderingMode: .alwaysOriginal)) { [weak self] _ in
                    self?.setColor(background: .some(option.id))
                }
            }
            let clear = UIAction(title: "Nessun colore", image: UIImage(systemName: "xmark.circle")) { [weak self] _ in
                self?.setColor(text: .some(nil), background: .some(nil))
            }
            let colorMenu = UIMenu(children: [
                UIMenu(title: "Colore del testo", options: .displayInline, children: textColors),
                UIMenu(title: "Evidenziatore", image: UIImage(systemName: "highlighter"), children: backgrounds),
                clear,
            ])
            let colors = UIBarButtonItem(image: UIImage(systemName: "paintpalette"), menu: colorMenu)
            colors.accessibilityLabel = "Colore"
            let indent = [
                item("decrease.indent", "Riduci rientro") { [weak self] in self?.parent.onIndent(-1) },
                item("increase.indent", "Aumenta rientro") { [weak self] in self?.parent.onIndent(1) },
            ]
            let formatGroup = UIBarButtonItemGroup(barButtonItems: styles + [colors],
                                                   representativeItem: UIBarButtonItem(image: UIImage(systemName: "textformat")))
            let indentGroup = UIBarButtonItemGroup(barButtonItems: indent, representativeItem: nil)
            view.inputAssistantItem.trailingBarButtonGroups = [formatGroup, indentGroup]
        }
    }
}

/// Spegne Scribble (scrittura a mano trasformata in testo) dove è aggiunto, come indica Apple.
final class PadNoScribble: NSObject, UIScribbleInteractionDelegate {
    static let shared = PadNoScribble()

    func scribbleInteraction(_ interaction: UIScribbleInteraction, shouldBeginAt location: CGPoint) -> Bool { false }
}
