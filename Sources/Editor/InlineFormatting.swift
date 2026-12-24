#if os(macOS)
import AppKit
import SwiftUI

// MARK: - Attributi "semantici" salvati nel testo

extension NSAttributedString.Key {
    static let qBold = NSAttributedString.Key("quaderno.bold")
    static let qItalic = NSAttributedString.Key("quaderno.italic")
    static let qUnderline = NSAttributedString.Key("quaderno.underline")
    static let qStrike = NSAttributedString.Key("quaderno.strike")
    static let qCode = NSAttributedString.Key("quaderno.code")
    static let qColor = NSAttributedString.Key("quaderno.color")
    static let qLink = NSAttributedString.Key("quaderno.link")
    static let qEquation = NSAttributedString.Key("quaderno.equation")
    static let qMention = NSAttributedString.Key("quaderno.mention")
}

/// Carattere segnaposto che rappresenta un'equazione in linea nel testo.
let equationPlaceholder = "\u{FFFC}"

enum InlineFormatKey: CaseIterable {
    case bold, italic, underline, strike, code

    var attribute: NSAttributedString.Key {
        switch self {
        case .bold: .qBold
        case .italic: .qItalic
        case .underline: .qUnderline
        case .strike: .qStrike
        case .code: .qCode
        }
    }
}

extension InlineFormat {
    init(attributes: [NSAttributedString.Key: Any]) {
        self.init()
        bold = attributes[.qBold] as? Bool ?? false
        italic = attributes[.qItalic] as? Bool ?? false
        underline = attributes[.qUnderline] as? Bool ?? false
        strike = attributes[.qStrike] as? Bool ?? false
        code = attributes[.qCode] as? Bool ?? false
        color = attributes[.qColor] as? String
        link = attributes[.qLink] as? String
        equation = attributes[.qEquation] as? String
        mention = attributes[.qMention] as? String
    }

    var semanticAttributes: [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [:]
        if bold { attrs[.qBold] = true }
        if italic { attrs[.qItalic] = true }
        if underline { attrs[.qUnderline] = true }
        if strike { attrs[.qStrike] = true }
        if code { attrs[.qCode] = true }
        if let color { attrs[.qColor] = color }
        if let link { attrs[.qLink] = link }
        if let equation { attrs[.qEquation] = equation }
        if let mention { attrs[.qMention] = mention }
        return attrs
    }

    subscript(key: InlineFormatKey) -> Bool {
        get {
            switch key {
            case .bold: bold
            case .italic: italic
            case .underline: underline
            case .strike: strike
            case .code: code
            }
        }
        set {
            switch key {
            case .bold: bold = newValue
            case .italic: italic = newValue
            case .underline: underline = newValue
            case .strike: strike = newValue
            case .code: code = newValue
            }
        }
    }
}

// MARK: - Colori del testo

struct TextColorOption: Identifiable {
    let id: String
    let label: String
    let text: NSColor
    /// Sfondo di un blocco intero: la tinta di sistema, trasparente.
    var background: NSColor { highlight }

    /// Sfondo del testo come in Note: la stessa tinta del colore, trasparente, con angoli arrotondati.
    var highlight: NSColor {
        let base = text
        return NSColor(name: nil) { appearance in
            var resolved = base
            appearance.performAsCurrentDrawingAppearance { resolved = base.usingColorSpace(.sRGB) ?? base }
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return resolved.withAlphaComponent(dark ? 0.24 : 0.16)
        }
    }

    static let all: [TextColorOption] = [
        .init(id: "gray", label: "Grigio", text: .systemGray),
        .init(id: "brown", label: "Marrone", text: .systemBrown),
        .init(id: "orange", label: "Arancione", text: .systemOrange),
        .init(id: "yellow", label: "Giallo", text: .systemYellow),
        .init(id: "green", label: "Verde", text: .systemGreen),
        .init(id: "blue", label: "Blu", text: .systemBlue),
        .init(id: "purple", label: "Viola", text: .systemPurple),
        .init(id: "pink", label: "Rosa", text: .systemPink),
        .init(id: "red", label: "Rosso", text: .systemRed),
    ]

    /// Un colore salvato può contenere testo e sfondo insieme: "red+bg_blue".
    static func parts(_ name: String?) -> (text: TextColorOption?, background: TextColorOption?) {
        var text: TextColorOption?, background: TextColorOption?
        for piece in (name ?? "").split(separator: "+").map(String.init) {
            if piece.hasPrefix("bg_") { background = all.first { $0.id == piece.dropFirst(3) } }
            else { text = all.first { $0.id == piece } }
        }
        return (text, background)
    }

    /// Applica un colore mantenendo l'altro: "bg_x" cambia solo lo sfondo, "x" solo il testo,
    /// "text:none" / "bg:none" tolgono la parte corrispondente, nil toglie tutto.
    /// Il colore scelto dall'utente: un solo nome dà testo e sfondo della stessa tinta, come in Note.
    static func unified(_ id: String?) -> String? {
        guard let id, id != "none" else { return nil }
        return id + "+bg_" + id
    }

    static func combine(_ current: String?, _ applying: String?) -> String? {
        guard let applying else { return nil }
        let p = parts(current)
        var text = p.text?.id, bg = p.background?.id
        if applying == "text:none" { text = nil }
        else if applying == "bg:none" { bg = nil }
        else if applying.hasPrefix("bg_") { bg = String(applying.dropFirst(3)) }
        else { text = applying }
        let joined = [text, bg.map { "bg_" + $0 }].compactMap { $0 }.joined(separator: "+")
        return joined.isEmpty ? nil : joined
    }

    static func find(_ name: String?) -> (option: TextColorOption, isBackground: Bool)? {
        let p = parts(name)
        if let t = p.text { return (t, false) }
        if let b = p.background { return (b, true) }
        guard let name else { return nil }
        if name.hasPrefix("bg_") {
            let id = String(name.dropFirst(3))
            return all.first { $0.id == id }.map { ($0, true) }
        }
        return all.first { $0.id == name }.map { ($0, false) }
    }
}

private let inlineCodeColor = NSColor(hex: 0xEB5757)
private let inlineCodeBackground = NSColor.dynamic(0x878378, 0x878378, lightAlpha: 0.15, darkAlpha: 0.15)

extension TextStyle {
    /// Attributi di visualizzazione per un tratto con la formattazione indicata.
    func displayAttributes(for format: InlineFormat, appearance: NSAppearance? = nil) -> [NSAttributedString.Key: Any] {
        var attrs = attributes
        if let mention = format.mention {
            attrs[.attachment] = Self.mentionAttachment(mention, font: font, color: color)
            attrs.merge(format.semanticAttributes) { _, new in new }
            return attrs
        }
        if let tex = format.equation {
            attrs[.attachment] = Self.equationAttachment(tex: tex, font: font, color: color, appearance: appearance)
            attrs.merge(format.semanticAttributes) { _, new in new }
            return attrs
        }
        var font = self.font
        if format.code {
            font = .monospacedSystemFont(ofSize: font.pointSize * 0.85, weight: format.bold ? .semibold : .regular)
            attrs[.foregroundColor] = inlineCodeColor
            attrs[.backgroundColor] = inlineCodeBackground
        }
        var traits = font.fontDescriptor.symbolicTraits
        if format.bold { traits.insert(.bold) }
        if format.italic { traits.insert(.italic) }
        if traits != font.fontDescriptor.symbolicTraits {
            font = NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: font.pointSize) ?? font
        }
        attrs[.font] = font
        let colors = TextColorOption.parts(format.color)
        if let bg = colors.background {
            attrs[.backgroundColor] = bg.highlight
            // Come in Note il testo evidenziato prende lo stesso colore, se non ne ha già uno.
            if colors.text == nil, !format.code { attrs[.foregroundColor] = bg.text }
        }
        if let text = colors.text, !format.code { attrs[.foregroundColor] = text.text }
        if format.underline || format.link != nil {
            attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attrs[.underlineColor] = format.link != nil ? Palette.tertiaryText : nil
        }
        if format.strike {
            attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        if let link = format.link, let url = URL(string: link) {
            attrs[.link] = url
        }
        attrs.merge(format.semanticAttributes) { _, new in new }
        return attrs
    }
}

extension TextStyle {
    static func equationAttachment(tex: String, font: NSFont, color: NSColor, appearance: NSAppearance?) -> NSTextAttachment {
        let attachment = NSTextAttachment()
        let trimmed = tex.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let image = placeholderImage("√x  Nuova equazione", font: font)
            attachment.attachmentCell = EquationAttachmentCell(image: image, baselineOffset: font.descender)
            return attachment
        }
        let key = MathRenderer.Key(tex: Typst.tex(trimmed), display: false, fontSize: font.pointSize, colorHex: MathRenderer.hex(color, appearance: appearance))
        if let result = MathRenderer.shared.cached(key) {
            let size = result.image.size
            attachment.attachmentCell = EquationAttachmentCell(image: result.image, baselineOffset: -(size.height - result.baseline))
        } else {
            MathRenderer.shared.request(key)
            let image = placeholderImage(trimmed, font: .monospacedSystemFont(ofSize: font.pointSize * 0.8, weight: .regular))
            attachment.attachmentCell = EquationAttachmentCell(image: image, baselineOffset: font.descender)
        }
        return attachment
    }

    private static func placeholderImage(_ text: String, font: NSFont) -> NSImage {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Palette.secondaryText]
        let string = NSAttributedString(string: text, attributes: attrs)
        let size = string.size()
        let padded = NSSize(width: ceil(size.width) + 8, height: ceil(size.height) + 2)
        return NSImage(size: padded, flipped: false) { rect in
            Palette.chip.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
            string.draw(at: NSPoint(x: 4, y: 1))
            return true
        }
    }
}

// MARK: - Operazioni sul campo di testo

extension BlockNSTextView {
    private var style: TextStyle {
        baseStyle ?? TextStyle(font: .systemFont(ofSize: 16), color: Palette.text)
    }

    /// Imposta testo e formattazione insieme (senza registrare annullamenti).
    func setContent(text: String, runs: [InlineRun]) {
        let attributed = NSMutableAttributedString(string: text, attributes: style.displayAttributes(for: InlineFormat()))
        let length = attributed.length
        for run in runs.normalized(maxLength: length) {
            if run.format.isAtomic {
                // Ogni equazione ha il suo allegato: un carattere alla volta.
                for i in run.location..<(run.location + run.length) {
                    attributed.setAttributes(style.displayAttributes(for: run.format, appearance: effectiveAppearance), range: NSRange(location: i, length: 1))
                }
            } else {
                attributed.setAttributes(style.displayAttributes(for: run.format, appearance: effectiveAppearance), range: NSRange(location: run.location, length: run.length))
            }
        }
        textStorage?.setAttributedString(attributed)
        if let language = style.syntax, let storage = textStorage { SyntaxHighlighter.apply(to: storage, language: language) }
        else if allowsFormatting, let storage = textStorage { Hashtags.style(storage) }
        typingAttributes = style.displayAttributes(for: InlineFormat())
        needsDisplay = true
    }

    /// Ricalcola l'aspetto a partire dagli attributi semantici.
    func restyle() {
        guard let storage = textStorage else { return }
        let style = self.style
        if storage.length > 0 {
            storage.beginEditing()
            let appearance = effectiveAppearance
            storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attrs, range, _ in
                let format = InlineFormat(attributes: attrs)
                if format.isAtomic {
                    for i in range.location..<(range.location + range.length) {
                        storage.setAttributes(style.displayAttributes(for: format, appearance: appearance), range: NSRange(location: i, length: 1))
                    }
                } else {
                    storage.setAttributes(style.displayAttributes(for: format, appearance: appearance), range: range)
                }
            }
            if let language = style.syntax { SyntaxHighlighter.apply(to: storage, language: language) }
            else if allowsFormatting { Hashtags.style(storage) }
            storage.endEditing()
        }
        var typing = InlineFormat(attributes: typingAttributes)
        typing.equation = nil
        typing.mention = nil
        typingAttributes = style.displayAttributes(for: typing)
        needsDisplay = true
    }

    var currentRuns: [InlineRun] {
        guard let storage = textStorage, storage.length > 0 else { return [] }
        var runs: [InlineRun] = []
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attrs, range, _ in
            let format = InlineFormat(attributes: attrs)
            if !format.isPlain { runs.append(InlineRun(location: range.location, length: range.length, format: format)) }
        }
        return runs.normalized(maxLength: storage.length)
    }

    /// Formattazione comune all'intera selezione (per lo stato dei pulsanti).
    var selectionFormat: InlineFormat {
        let range = selectedRange()
        guard let storage = textStorage, range.length > 0 else { return InlineFormat(attributes: typingAttributes) }
        var result = InlineFormat(bold: true, italic: true, underline: true, strike: true, code: true)
        var first = true
        storage.enumerateAttributes(in: range) { attrs, _, _ in
            let f = InlineFormat(attributes: attrs)
            for key in InlineFormatKey.allCases where !f[key] { result[key] = false }
            if first {
                result.color = f.color
                result.link = f.link
                first = false
            } else {
                if result.color != f.color { result.color = nil }
                if result.link != f.link { result.link = nil }
            }
        }
        return result
    }

    /// Modifica gli attributi della selezione (o del testo che si sta per scrivere).
    private func editSelection(_ transform: (inout InlineFormat) -> Void) {
        let range = selectedRange()
        guard allowsFormatting else { return }
        if range.length == 0 {
            var format = InlineFormat(attributes: typingAttributes)
            transform(&format)
            typingAttributes = style.displayAttributes(for: format)
            return
        }
        guard let storage = textStorage, shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        storage.enumerateAttributes(in: range) { attrs, subrange, _ in
            var format = InlineFormat(attributes: attrs)
            transform(&format)
            storage.setAttributes(style.displayAttributes(for: format), range: subrange)
        }
        storage.endEditing()
        didChangeText()
        setSelectedRange(range)
        selectionDidChange()
    }

    func toggle(_ key: InlineFormatKey) {
        let enable = !selectionFormat[key]
        editSelection { $0[key] = enable }
    }

    func setColor(_ name: String?) {
        editSelection { format in
            // Come in Note: un colore dà al testo la tinta e lo sfondo dello stesso colore;
            // poi testo e sfondo si cambiano anche separatamente.
            if name == "none" {
                format.color = nil
            } else if let name, !name.hasPrefix("bg_"), !name.hasSuffix(":none") {
                format.color = TextColorOption.unified(name)
            } else {
                format.color = TextColorOption.combine(format.color, name)
            }
        }
    }

    func setLink(_ link: String?) {
        editSelection { $0.link = link }
    }

    func removeTypingFormat(_ key: InlineFormatKey) {
        var format = InlineFormat(attributes: typingAttributes)
        format[key] = false
        typingAttributes = style.displayAttributes(for: format)
    }

    func handleFormattingShortcut(_ event: NSEvent) -> Bool {
        guard allowsFormatting else { return false }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (flags, key) {
        case ([.command], "b"): toggle(.bold)
        case ([.command], "i"): toggle(.italic)
        case ([.command], "u"): toggle(.underline)
        case ([.command, .shift], "s"), ([.command, .shift], "x"): toggle(.strike)
        case ([.command], "e"): toggle(.code)
        case ([.command, .shift], "e"): insertOrConvertEquation()
        case ([.command], "k"):
            guard selectedRange().length > 0 else { return false }
            promptForLink()
        default:
            return false
        }
        return true
    }

    /// Scorciatoie Markdown in linea: **grassetto**, *corsivo*, `codice`, ~barrato~.
    func applyInlineMarkdown() -> InlineFormatKey? {
        let ns = string as NSString
        let selection = selectedRange()
        guard selection.length == 0, let storage = textStorage else { return nil }
        let caret = selection.location
        if let converted = applyDollarEquation(caret: caret, ns: ns, storage: storage) { return converted }
        let rules: [(String, InlineFormatKey)] = [("**", .bold), ("`", .code), ("~", .strike), ("*", .italic), ("_", .italic)]
        for (delimiter, key) in rules {
            let d = (delimiter as NSString).length
            guard caret >= d * 2 + 1, caret <= ns.length,
                  ns.substring(with: NSRange(location: caret - d, length: d)) == delimiter else { continue }
            if delimiter == "*", ns.substring(with: NSRange(location: caret - 2, length: 1)) == "*" { continue }
            let open = ns.range(of: delimiter, options: .backwards, range: NSRange(location: 0, length: caret - d))
            guard open.location != NSNotFound else { continue }
            let innerStart = open.location + d
            let innerLength = caret - d - innerStart
            guard innerLength > 0 else { continue }
            let inner = ns.substring(with: NSRange(location: innerStart, length: innerLength))
            guard !inner.hasPrefix(" "), !inner.hasSuffix(" "), !inner.contains(delimiter) else { continue }
            if open.location > 0 {
                let before = ns.substring(with: NSRange(location: open.location - 1, length: 1))
                if delimiter == "*" && before == "*" { continue }
                if delimiter == "_" && before.rangeOfCharacter(from: .alphanumerics) != nil { continue }
            }
            let full = NSRange(location: open.location, length: caret - open.location)
            guard let replacement = storage.attributedSubstring(from: NSRange(location: innerStart, length: innerLength)).mutableCopy() as? NSMutableAttributedString,
                  shouldChangeText(in: full, replacementString: inner) else { continue }
            replacement.addAttribute(key.attribute, value: true, range: NSRange(location: 0, length: replacement.length))
            storage.replaceCharacters(in: full, with: replacement)
            didChangeText()
            setSelectedRange(NSRange(location: open.location + innerLength, length: 0))
            return key
        }
        return nil
    }

    /// `$$x^2$$` diventa un'equazione in linea appena si chiude con il secondo `$$`.
    private func applyDollarEquation(caret: Int, ns: NSString, storage: NSTextStorage) -> InlineFormatKey?? {
        guard caret >= 5, ns.substring(with: NSRange(location: caret - 2, length: 2)) == "$$" else { return nil }
        let open = ns.range(of: "$$", options: .backwards, range: NSRange(location: 0, length: caret - 2))
        guard open.location != NSNotFound else { return nil }
        let innerStart = open.location + 2
        let innerLength = caret - 2 - innerStart
        guard innerLength > 0 else { return nil }
        let tex = ns.substring(with: NSRange(location: innerStart, length: innerLength))
        guard !tex.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let full = NSRange(location: open.location, length: caret - open.location)
        guard shouldChangeText(in: full, replacementString: equationPlaceholder) else { return nil }
        var format = InlineFormat(attributes: storage.attributes(at: innerStart, effectiveRange: nil))
        format.equation = tex
        storage.replaceCharacters(in: full, with: NSAttributedString(string: equationPlaceholder, attributes: style.displayAttributes(for: format, appearance: effectiveAppearance)))
        didChangeText()
        setSelectedRange(NSRange(location: open.location + 1, length: 0))
        return .some(nil)
    }

    /// ⌘⇧E o √x: trasforma la selezione in equazione, oppure ne inserisce una vuota.
    func insertOrConvertEquation() {
        guard allowsFormatting, let storage = textStorage else { return }
        let range = selectedRange()
        let tex = range.length > 0 ? (string as NSString).substring(with: range) : ""
        guard shouldChangeText(in: range, replacementString: equationPlaceholder) else { return }
        var format = range.length > 0 ? InlineFormat(attributes: storage.attributes(at: range.location, effectiveRange: nil)) : InlineFormat(attributes: typingAttributes)
        format.equation = tex
        storage.replaceCharacters(in: range, with: NSAttributedString(string: equationPlaceholder, attributes: style.displayAttributes(for: format, appearance: effectiveAppearance)))
        didChangeText()
        setSelectedRange(NSRange(location: range.location + 1, length: 0))
        FormatToolbar.shared.hide(for: self)
        if tex.isEmpty { editEquation(at: range.location) }
    }

    func equationTeX(at index: Int) -> String? {
        guard let storage = textStorage, index >= 0, index < storage.length else { return nil }
        return storage.attribute(.qEquation, at: index, effectiveRange: nil) as? String
    }

    func setEquation(_ tex: String, at index: Int) {
        guard let storage = textStorage, equationTeX(at: index) != nil else { return }
        let range = NSRange(location: index, length: 1)
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        var format = InlineFormat(attributes: storage.attributes(at: index, effectiveRange: nil))
        format.equation = tex
        storage.setAttributes(style.displayAttributes(for: format, appearance: effectiveAppearance), range: range)
        didChangeText()
    }

    func setMention(_ mention: Mention, at index: Int) {
        guard let storage = textStorage, index < storage.length,
              storage.attribute(.qMention, at: index, effectiveRange: nil) != nil else { return }
        let range = NSRange(location: index, length: 1)
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        var format = InlineFormat(attributes: storage.attributes(at: index, effectiveRange: nil))
        format.mention = mention.raw
        storage.setAttributes(style.displayAttributes(for: format, appearance: effectiveAppearance), range: range)
        didChangeText()
    }

    func removeEquation(at index: Int) {
        guard let storage = textStorage, equationTeX(at: index) != nil else { return }
        let range = NSRange(location: index, length: 1)
        guard shouldChangeText(in: range, replacementString: "") else { return }
        storage.replaceCharacters(in: range, with: "")
        didChangeText()
        setSelectedRange(NSRange(location: index, length: 0))
    }

    /// Apre il riquadro per modificare l'equazione in linea alla posizione indicata.
    func editEquation(at index: Int) {
        guard let tex = equationTeX(at: index), let lm = layoutManager, let tc = textContainer else { return }
        let glyphs = lm.glyphRange(forCharacterRange: NSRange(location: index, length: 1), actualCharacterRange: nil)
        var rect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        EquationPopover.shared.show(tex: tex, relativeTo: rect, of: self, index: index)
    }

    func promptForLink() {
        let range = selectedRange()
        guard range.length > 0, let window else { return }
        FormatToolbar.shared.hide(for: self)
        let alert = NSAlert()
        alert.messageText = "Aggiungi un link"
        alert.informativeText = "Incolla o scrivi l'indirizzo web."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "https://…"
        field.stringValue = selectionFormat.link ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Applica")
        alert.addButton(withTitle: "Annulla")
        if selectionFormat.link != nil { alert.addButton(withTitle: "Rimuovi link") }
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            window.makeFirstResponder(self)
            self.setSelectedRange(range)
            switch response {
            case .alertFirstButtonReturn:
                var value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { return }
                if !value.contains("://") && !value.hasPrefix("mailto:") { value = "https://" + value }
                self.setLink(value)
            case .alertThirdButtonReturn:
                self.setLink(nil)
            default:
                break
            }
        }
    }

    /// Mostra o nasconde la barra di formattazione in base alla selezione.
    func selectionDidChange() {
        guard allowsFormatting, window?.firstResponder === self, selectedRange().length > 0 else {
            FormatToolbar.shared.hide(for: self)
            return
        }
        FormatToolbar.shared.scheduleShow(for: self)
    }

    /// Rettangolo della selezione in coordinate dello schermo.
    var selectionScreenRect: NSRect? {
        guard let lm = layoutManager, let tc = textContainer, let window else { return nil }
        let glyphs = lm.glyphRange(forCharacterRange: selectedRange(), actualCharacterRange: nil)
        var rect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y
        // Se la selezione è scrollata fuori dalla vista non mostriamo nulla.
        let visible = visibleRect
        guard visible.intersects(rect) else { return nil }
        return window.convertToScreen(convert(rect, to: nil))
    }
}

// MARK: - Barra di formattazione flottante

final class ToolbarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class FormatToolbar {
    static let shared = FormatToolbar()

    private var panel: ToolbarPanel?
    private weak var target: BlockNSTextView?
    private var pending: DispatchWorkItem?

    func scheduleShow(for textView: BlockNSTextView) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self, weak textView] in
            guard let self, let textView else { return }
            // Aspetta che il mouse venga rilasciato prima di comparire.
            if NSEvent.pressedMouseButtons != 0 {
                self.scheduleShow(for: textView)
                return
            }
            self.show(for: textView)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    func hide(for textView: BlockNSTextView? = nil) {
        if let textView, let target, target !== textView { return }
        pending?.cancel()
        panel?.parent?.removeChildWindow(panel!)
        panel?.orderOut(nil)
        target = nil
    }

    func show(for textView: BlockNSTextView) {
        guard textView.selectedRange().length > 0, textView.window?.firstResponder === textView,
              let window = textView.window, let selectionRect = textView.selectionScreenRect else {
            hide(for: textView)
            return
        }
        target = textView
        let view = FormatToolbarView(
            format: textView.selectionFormat,
            turnIntoTitle: textView.turnIntoTitle,
            action: { [weak self] action in self?.perform(action) }
        )
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = hosting

        var origin = NSPoint(x: selectionRect.minX, y: selectionRect.maxY + 8)
        let frame = window.frame
        origin.x = min(max(origin.x, frame.minX + 8), frame.maxX - size.width - 8)
        if origin.y + size.height > frame.maxY - 40 {
            origin.y = selectionRect.minY - size.height - 8
        }
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    private func makePanel() -> ToolbarPanel {
        let panel = ToolbarPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.becomesKeyOnlyIfNeeded = true
        return panel
    }

    enum Action {
        case equation
        case toggle(InlineFormatKey)
        case link
        case colorMenu(NSView?)
        case turnInto(NSView?)
        case study(NSView?)
    }

    private func perform(_ action: Action) {
        guard let target else { return }
        switch action {
        case .equation:
            target.insertOrConvertEquation()
        case .toggle(let key):
            target.toggle(key)
        case .link:
            target.promptForLink()
        case .colorMenu(let anchor):
            let menu = colorMenu(for: target)
            popUp(menu, from: anchor)
        case .turnInto(let anchor):
            guard let menu = target.makeTurnIntoMenu?() else { return }
            popUp(menu, from: anchor)
        case .study(let anchor):
            let range = target.selectedRange()
            guard range.length > 0 else { return }
            let text = (target.string as NSString).substring(with: range)
            popUp(StudyMenu.menu(for: text), from: anchor)
        }
    }

    private func popUp(_ menu: NSMenu, from anchor: NSView?) {
        if let anchor {
            menu.showItemImages()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: anchor)
        } else if let target {
            menu.showItemImages()
            menu.popUp(positioning: nil, at: .zero, in: target)
        }
    }

    /// Un solo elenco di colori: ogni colore dà al testo la tinta e uno sfondo dello stesso colore.
    private func colorMenu(for textView: BlockNSTextView) -> NSMenu {
        let menu = NSMenu()
        let current = TextColorOption.parts(textView.selectionFormat.color)
        let active = current.text?.id ?? current.background?.id
        let reset = ClosureMenuItem("Nessun colore") { [weak textView] in textView?.setColor("none") }
        reset.image = swatch(text: Palette.text, background: nil)
        reset.state = active == nil ? .on : .off
        menu.addItem(reset)
        menu.addItem(.separator())
        for option in TextColorOption.all {
            let item = ClosureMenuItem(option.label) { [weak textView] in textView?.setColor(option.id) }
            item.image = swatch(text: option.text, background: option.highlight)
            item.state = active == option.id ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    private func swatch(text: NSColor, background: NSColor?) -> NSImage {
        NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let box = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
            (background ?? .clear).setFill()
            box.fill()
            Palette.divider.setStroke()
            box.stroke()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: text]
            let a = NSAttributedString(string: "A", attributes: attrs)
            let size = a.size()
            a.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
            return true
        }
    }
}

/// Contenuto SwiftUI della barra flottante.
struct FormatToolbarView: View {
    let format: InlineFormat
    let turnIntoTitle: String?
    let action: (FormatToolbar.Action) -> Void

    var body: some View {
        HStack(spacing: 0) {
            if StudyMenu.isEnabled {
                AnchoredButton(help: "Chiedi al tutor") { anchor in action(.study(anchor)) } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "sparkles").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    }
                    .frame(width: 36)
                }
                separator
            }
            if let turnIntoTitle {
                AnchoredButton(help: "Trasforma in") { anchor in action(.turnInto(anchor)) } label: {
                    HStack(spacing: 3) {
                        Text(turnIntoTitle).font(.system(size: 13, weight: .medium)).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                    }
                    .padding(.horizontal, 8)
                }
                separator
            }
            toggleButton(.bold, "bold", "Grassetto ⌘B")
            toggleButton(.italic, "italic", "Corsivo ⌘I")
            toggleButton(.underline, "underline", "Sottolineato ⌘U")
            toggleButton(.strike, "strikethrough", "Barrato ⌘⇧S")
            toggleButton(.code, "chevron.left.forwardslash.chevron.right", "Codice in linea ⌘E")
            AnchoredButton(help: "Crea equazione ⌘⇧E") { _ in action(.equation) } label: {
                Image(systemName: "x.squareroot")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 30)
            }
            separator
            AnchoredButton(help: "Link ⌘K") { _ in action(.link) } label: {
                Image(systemName: "link")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(format.link != nil ? Theme.accent : Theme.text)
                    .frame(width: 30)
            }
            AnchoredButton(help: "Colore") { anchor in action(.colorMenu(anchor)) } label: {
                HStack(spacing: 2) {
                    Text("A")
                        .font(.system(size: 14, weight: .semibold))
                        .underline()
                        .foregroundStyle(colorPreview)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .frame(width: 36)
            }
        }
        .foregroundStyle(Theme.text)
        .frame(height: 36)
        .padding(.horizontal, 8)
        .glassEffect(.regular, in: .capsule)
        .padding(10)
        .fixedSize()
    }

    private var colorPreview: Color {
        if let (option, isBackground) = TextColorOption.find(format.color), !isBackground {
            return Color(option.text)
        }
        return Theme.text
    }

    private var separator: some View {
        Rectangle().fill(Theme.divider).frame(width: 1, height: 20).padding(.horizontal, 2)
    }

    private func toggleButton(_ key: InlineFormatKey, _ symbol: String, _ help: String) -> some View {
        AnchoredButton(help: help) { _ in action(.toggle(key)) } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(format[key] ? Theme.accent : Theme.text)
                .frame(width: 30)
        }
    }
}

/// Pulsante che passa alla sua azione la NSView su cui ancorare un menu.
struct AnchoredButton<Label: View>: View {
    let help: String
    let action: (NSView?) -> Void
    @ViewBuilder let label: () -> Label
    @State private var anchor = AnchorBox()

    var body: some View {
        Button { action(anchor.view) } label: {
            label()
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverBackground(cornerRadius: 5)
        .padding(.vertical, 3)
        .help(help)
        .background(AnchorReader(box: anchor))
    }
}

final class AnchorBox {
    weak var view: NSView?
}

private struct AnchorReader: NSViewRepresentable {
    let box: AnchorBox
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        box.view = view
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) { box.view = nsView }
}
#endif

#if os(macOS)
// MARK: - Riquadro per modificare un'equazione in linea

@MainActor
final class EquationPopover: NSObject, NSPopoverDelegate {
    static let shared = EquationPopover()

    private var popover: NSPopover?
    private weak var textView: BlockNSTextView?
    private var index = 0

    func show(tex: String, relativeTo rect: NSRect, of textView: BlockNSTextView, index: Int) {
        popover?.close()
        self.textView = textView
        self.index = index
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        let editor = InlineEquationEditor(initial: tex) { [weak self] tex in
            guard let self, let textView = self.textView else { return }
            textView.setEquation(tex, at: self.index)
        } onDone: { [weak self] in
            self?.popover?.close()
        }
        popover.contentViewController = NSHostingController(rootView: editor)
        popover.show(relativeTo: rect, of: textView, preferredEdge: .maxY)
        self.popover = popover
    }

    func popoverDidClose(_ notification: Notification) {
        guard let textView else { return }
        let tex = textView.equationTeX(at: index) ?? ""
        textView.window?.makeFirstResponder(textView)
        if tex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            textView.removeEquation(at: index)
        } else {
            textView.setSelectedRange(NSRange(location: index + 1, length: 0))
        }
        popover = nil
    }
}

struct InlineEquationEditor: View {
    let initial: String
    let onChange: (String) -> Void
    let onDone: () -> Void
    @State private var tex = ""
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("integral_0^1 x^2 dif x", text: $tex, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: .monospaced))
                    .lineLimit(1...6)
                    .focused($focused)
                    .onSubmit(onDone)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.chip))
                Button("Fatto ↵", action: onDone)
                    .buttonStyle(.glassProminent)
                    .controlSize(.small)
            }
            if let error {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }
        }
        .padding(10)
        .frame(width: 360)
        .onAppear {
            tex = initial
            focused = true
        }
        .onChange(of: tex) { _, value in
            onChange(value)
            checkError(value)
        }
    }

    private func checkError(_ value: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { error = nil; return }
        let key = MathRenderer.Key(tex: Typst.tex(trimmed), display: false, fontSize: 16, colorHex: "000000")
        MathRenderer.shared.render(key) { result in
            if trimmed == tex.trimmingCharacters(in: .whitespacesAndNewlines) { error = result?.error }
        }
    }
}
#endif

#if os(macOS)
/// Cella che disegna l'immagine di una formula allineata alla linea di base del testo.
nonisolated final class EquationAttachmentCell: NSTextAttachmentCell {
    private let offset: CGFloat

    init(image: NSImage, baselineOffset: CGFloat) {
        offset = baselineOffset
        super.init(imageCell: image)
    }

    required init(coder: NSCoder) {
        fatalError("non usato")
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?, characterIndex charIndex: Int, layoutManager: NSLayoutManager) {
        draw(withFrame: cellFrame, in: controlView)
    }

    nonisolated override func cellSize() -> NSSize { image?.size ?? .zero }
    nonisolated override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: offset) }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        image?.draw(in: cellFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}
#endif
