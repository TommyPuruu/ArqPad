import SwiftUI

/// Dove mettere il cursore quando un campo riceve il fuoco.
enum Caret: Equatable {
    case start, end
    case offset(Int)
}

enum FocusTarget: Hashable {
    case title
    case block(UUID)
    case cell(UUID, row: Int, column: Int)
    case search
}

struct EquationEditRequest: Equatable {
    var location: Int
    var nonce = UUID()
}

struct FocusRequest: Equatable {
    var target: FocusTarget
    var caret: Caret = .end
    var nonce = UUID()
}

/// Comandi da tastiera intercettati prima che arrivino al testo.
enum TextCommand {
    case returnKey(caret: Int)
    case shiftReturn
    case commandReturn
    case deleteAtStart
    case up(onFirstLine: Bool)
    case down(onLastLine: Bool)
    case leftAtStart
    case rightAtEnd
    case tab
    case shiftTab
    case escape
    case shortcut(BlockShortcut)
    /// ⌘A con tutto il testo già selezionato: seleziona il blocco.
    case selectBlock
    /// Incolla di testo su più righe.
    case paste(String, caret: Int)
    /// Incolla o trascina file e immagini.
    case pasteFiles([URL])
    case pasteImage(Data)
}

/// Scorciatoie che agiscono sull'intero blocco.
enum BlockShortcut {
    case duplicate
    case moveUp
    case moveDown
    case turnInto(BlockKind)
    case toggleAll
    case lastColor

    #if os(macOS)
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (flags, event.keyCode) {
        case ([.command, .shift], 126): self = .moveUp; return
        case ([.command, .shift], 125): self = .moveDown; return
        default: break
        }
        // ⌘⌥ + numero: usa il codice del tasto, perché ⌥ cambia il carattere.
        if flags == [.command, .option] {
            let digits: [UInt16: Int] = [29: 0, 18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9]
            if let n = digits[event.keyCode] {
                let kinds: [BlockKind] = [.text, .heading1, .heading2, .heading3, .todo, .bullet, .numbered, .toggle, .code, .page]
                self = .turnInto(kinds[n])
                return
            }
            if event.keyCode == 17 { self = .toggleAll; return } // T
        }
        switch (flags, key) {
        case ([.command], "d"): self = .duplicate
        case ([.command, .shift], "h"): self = .lastColor
        default: return nil
        }
    }
    #endif
}

#if os(macOS)
import AppKit

struct TextStyle: Equatable {
    var font: NSFont
    var color: NSColor
    var strikethrough = false
    var lineSpacing: CGFloat = 4
    /// Linguaggio per l'evidenziazione della sintassi (solo blocchi di codice).
    var syntax: String?

    var lineHeight: CGFloat {
        ceil(font.ascender - font.descender + font.leading) + lineSpacing
    }

    var attributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: paragraph,
        ]
        if strikethrough {
            attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            attrs[.strikethroughColor] = color
        }
        return attrs
    }
}

/// Campo di testo multilinea che cresce col contenuto, basato su NSTextView.
/// È il mattone dell'editor a blocchi: ogni blocco e il titolo della pagina ne usano uno.
struct EditableText: NSViewRepresentable {
    var text: String
    var style: TextStyle
    var placeholder: String = ""
    var alwaysShowPlaceholder = false
    var singleLine = false
    var focusRequest: FocusRequest?
    /// Formattazione in linea: attiva solo nei blocchi (non nel titolo o nella ricerca).
    var runs: [InlineRun] = []
    var allowsFormatting = false
    /// Pagina bloccata: il testo si può selezionare e copiare ma non modificare.
    var readOnly = false
    var turnIntoTitle: String?
    var makeTurnIntoMenu: (() -> NSMenu)?
    var onChange: (String, [InlineRun], Int) -> Void
    var onCommand: (TextCommand) -> Bool = { _ in false }
    var onFocusChange: (Bool) -> Void = { _ in }
    var onFocusHandled: (FocusRequest) -> Void = { _ in }
    var onLayoutChange: () -> Void = {}
    /// Posizione di un'equazione in linea appena inserita da aprire in modifica.
    var equationEditRequest: EquationEditRequest?
    var onEquationEditHandled: () -> Void = {}
    /// Voci aggiunte al menu del tasto destro (es. righe e colonne della tabella).
    var contextMenuItems: (() -> [NSMenuItem])?

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> BlockNSTextView {
        let tv = BlockNSTextView(usingTextLayoutManager: false)
        tv.textContainer?.replaceLayoutManager(RoundedBackgroundLayoutManager())
        tv.delegate = context.coordinator
        tv.isRichText = true
        tv.usesFontPanel = false
        tv.usesRuler = false
        tv.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isEditable = true
        tv.isSelectable = true
        // Un piccolo margine ai lati: lo sfondo arrotondato del testo sporge di qualche punto.
        tv.textContainerInset = NSSize(width: highlightOverhang, height: 0)
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = true
        tv.isAutomaticLinkDetectionEnabled = false
        tv.focusRingType = .none
        tv.setContentHuggingPriority(.defaultLow, for: .horizontal)
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.onFocusChange = { [weak coordinator = context.coordinator] focused in
            coordinator?.parent.onFocusChange(focused)
        }
        tv.contextMenuItems = { [weak coordinator = context.coordinator] in
            coordinator?.parent.contextMenuItems?() ?? []
        }
        tv.onRawCommand = { [weak coordinator = context.coordinator] command in
            coordinator?.parent.onCommand(command) ?? false
        }
        tv.onBlockShortcut = { [weak coordinator = context.coordinator] shortcut in
            coordinator?.parent.onCommand(.shortcut(shortcut)) ?? false
        }
        tv.onLayoutChange = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onLayoutChange()
        }
        tv.baseStyle = style
        tv.allowsFormatting = allowsFormatting
        tv.placeholderFont = style.font
        tv.setContent(text: text, runs: allowsFormatting ? runs : [])
        context.coordinator.lastStyle = style
        return tv
    }

    static func dismantleNSView(_ tv: BlockNSTextView, coordinator: Coordinator) {
        coordinator.undo.removeAllActions()
        tv.delegate = nil
    }

    func updateNSView(_ tv: BlockNSTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self

        tv.allowsFormatting = allowsFormatting && !readOnly
        if tv.isEditable == readOnly { tv.isEditable = !readOnly }
        tv.turnIntoTitle = turnIntoTitle
        tv.makeTurnIntoMenu = makeTurnIntoMenu
        let styleChanged = coordinator.lastStyle != style
        if styleChanged {
            coordinator.lastStyle = style
            tv.baseStyle = style
            tv.placeholderFont = style.font
        }
        let wantedRuns = allowsFormatting ? runs : []
        if !tv.hasMarkedText() && (tv.string != text || tv.currentRuns != wantedRuns.normalized(maxLength: (text as NSString).length)) {
            let selection = tv.selectedRange()
            tv.setContent(text: text, runs: wantedRuns)
            let length = (text as NSString).length
            let location = min(selection.location, length)
            tv.setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
        } else if styleChanged {
            tv.restyle()
        }

        if tv.placeholder != placeholder || tv.alwaysShowPlaceholder != alwaysShowPlaceholder {
            tv.placeholder = placeholder
            tv.alwaysShowPlaceholder = alwaysShowPlaceholder
            tv.needsDisplay = true
        }

        if let request = equationEditRequest, request.nonce != coordinator.lastEquationNonce {
            coordinator.lastEquationNonce = request.nonce
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak tv] in
                tv?.editEquation(at: request.location)
                self.onEquationEditHandled()
            }
        }

        if let request = focusRequest, request.nonce != coordinator.lastHandledNonce {
            coordinator.lastHandledNonce = request.nonce
            coordinator.applyFocus(request, to: tv, attempts: 6)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView tv: BlockNSTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 1,
              let lm = tv.layoutManager, let tc = tv.textContainer else { return nil }
        tc.containerSize = NSSize(width: max(1, width - highlightOverhang * 2), height: .greatestFiniteMagnitude)
        lm.ensureLayout(for: tc)
        var height = lm.usedRect(for: tc).height
        height = max(height, style.lineHeight)
        return CGSize(width: width, height: ceil(height))
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: EditableText
        var lastHandledNonce: UUID?
        var lastEquationNonce: UUID?
        var lastStyle: TextStyle?
        private var isProcessingChange = false
        /// Ogni riga ha la sua cronologia di annullamento: se la riga viene eliminata, la sua cronologia
        /// sparisce con lei. Con quella condivisa della finestra, "Annulla" chiamava una riga già distrutta
        /// e l'app si chiudeva.
        let undo = UndoManager()

        init(parent: EditableText) { self.parent = parent }

        func undoManager(for view: NSTextView) -> UndoManager? { undo }

        func applyFocus(_ request: FocusRequest, to tv: BlockNSTextView, attempts: Int) {
            DispatchQueue.main.async { [weak self, weak tv] in
                guard let self, let tv else { return }
                guard let window = tv.window else {
                    if attempts > 0 { self.applyFocus(request, to: tv, attempts: attempts - 1) }
                    return
                }
                window.makeFirstResponder(tv)
                let length = (tv.string as NSString).length
                let location: Int = switch request.caret {
                case .start: 0
                case .end: length
                case .offset(let o): max(0, min(o, length))
                }
                tv.setSelectedRange(NSRange(location: location, length: 0))
                tv.scrollRangeToVisible(tv.selectedRange())
                self.parent.onFocusHandled(request)
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? BlockNSTextView, !isProcessingChange else { return }
            isProcessingChange = true
            defer { isProcessingChange = false }
            if !tv.hasMarkedText() {
                let applied = tv.allowsFormatting ? tv.applyInlineMarkdown() : nil
                tv.restyle()
                if let applied { tv.removeTypingFormat(applied) }
            }
            parent.onChange(tv.string, tv.allowsFormatting ? tv.currentRuns : [], tv.selectedRange().location)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = notification.object as? BlockNSTextView else { return }
            tv.selectionDidChange()
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard let tv = textView as? BlockNSTextView else { return false }
            let selection = tv.selectedRange()
            let length = (tv.string as NSString).length
            let flags = NSApp.currentEvent?.modifierFlags ?? []

            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                if flags.contains(.command) { return parent.onCommand(.commandReturn) }
                if flags.contains(.shift) {
                    if parent.onCommand(.shiftReturn) { return true }
                    if parent.singleLine { return true }
                    tv.insertText("\n", replacementRange: selection)
                    return true
                }
                return parent.onCommand(.returnKey(caret: selection.location))
            case #selector(NSResponder.insertLineBreak(_:)),
                 #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
                if parent.singleLine { return true }
                if parent.onCommand(.shiftReturn) { return true }
                tv.insertText("\n", replacementRange: selection)
                return true
            case #selector(NSResponder.deleteBackward(_:)):
                if selection.location == 0 && selection.length == 0 {
                    return parent.onCommand(.deleteAtStart)
                }
                return false
            case #selector(NSResponder.moveUp(_:)):
                return parent.onCommand(.up(onFirstLine: tv.caretIsOnFirstLine))
            case #selector(NSResponder.moveDown(_:)):
                return parent.onCommand(.down(onLastLine: tv.caretIsOnLastLine))
            case #selector(NSResponder.moveLeft(_:)):
                if selection.location == 0 && selection.length == 0 { return parent.onCommand(.leftAtStart) }
                return false
            case #selector(NSResponder.moveRight(_:)):
                if selection.location == length && selection.length == 0 { return parent.onCommand(.rightAtEnd) }
                return false
            case #selector(NSResponder.insertTab(_:)):
                return parent.onCommand(.tab) || true
            case #selector(NSResponder.insertBacktab(_:)):
                return parent.onCommand(.shiftTab) || true
            case #selector(NSResponder.cancelOperation(_:)):
                return parent.onCommand(.escape)
            default:
                return false
            }
        }
    }
}

/// Quanto sporge lo sfondo arrotondato del testo a sinistra e a destra.
let highlightOverhang: CGFloat = 4

/// Disegna gli sfondi del testo con gli angoli arrotondati, come in Note.
/// La selezione resta quella normale di macOS.
nonisolated final class RoundedBackgroundLayoutManager: NSLayoutManager {
    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int, forCharacterRange charRange: NSRange, color: NSColor) {
        guard let storage = textStorage, charRange.location < storage.length,
              let stored = storage.attribute(.backgroundColor, at: charRange.location, effectiveRange: nil) as? NSColor,
              stored == color else {
            super.fillBackgroundRectArray(rectArray, count: rectCount, forCharacterRange: charRange, color: color)
            return
        }
        // AppKit limita il disegno al rettangolo del testo: si allarga per lo sfondo che sporge.
        let context = NSGraphicsContext.current?.cgContext
        context?.saveGState()
        context?.resetClip()
        defer { context?.restoreGState() }
        color.setFill()
        for i in 0..<rectCount {
            let rect = rectArray[i].insetBy(dx: -3, dy: 0.5)
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
        }
    }
}

final class BlockNSTextView: NSTextView {
    var placeholder = ""
    var alwaysShowPlaceholder = false
    var placeholderFont: NSFont?
    var onFocusChange: ((Bool) -> Void)?
    /// Avvisa SwiftUI che l'altezza può essere cambiata (es. formula appena disegnata).
    var onLayoutChange: (() -> Void)?
    var onBlockShortcut: ((BlockShortcut) -> Bool)?
    var onRawCommand: ((TextCommand) -> Bool)?
    var contextMenuItems: (() -> [NSMenuItem])?

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        var extra = contextMenuItems?() ?? []
        // Testo selezionato: in cima le azioni del tutor (Spiegamelo, Esempio, Semplifica, Non capito).
        let selection = selectedRange()
        if allowsFormatting, selection.length > 0,
           let item = StudyMenu.menuItem(for: (string as NSString).substring(with: selection)) {
            extra.insert(item, at: 0)
        }
        guard !extra.isEmpty else { return menu }
        let result = NSMenu()
        extra.forEach { result.addItem($0) }
        result.addItem(.separator())
        for item in menu.items {
            menu.removeItem(item)
            result.addItem(item)
        }
        return result
    }
    var baseStyle: TextStyle?
    var allowsFormatting = false
    var turnIntoTitle: String?
    var makeTurnIntoMenu: (() -> NSMenu)?
    var scrollObserver: NSObjectProtocol?
    var mathObserver: NSObjectProtocol?

    private var isFocused: Bool { window?.firstResponder === self }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            needsDisplay = true
            onFocusChange?(true)
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted {
            needsDisplay = true
            onFocusChange?(false)
            FormatToolbar.shared.hide(for: self)
        }
        return accepted
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, handleFormattingShortcut(event) { return true }
        if window?.firstResponder === self, let shortcut = BlockShortcut(event: event), onBlockShortcut?(shortcut) == true { return true }
        if window?.firstResponder === self,
           event.modifierFlags.intersection([.command, .shift, .option, .control]) == [.command],
           event.charactersIgnoringModifiers?.lowercased() == "a" {
            let all = NSRange(location: 0, length: (string as NSString).length)
            if selectedRange() == all || all.length == 0, onRawCommand?(.selectBlock) == true { return true }
        }
        return super.performKeyEquivalent(with: event)
    }

    /// I link del testo passano dal controllo: niente programmi o script aperti con un clic.
    override func clicked(onLink link: Any, at charIndex: Int) {
        guard let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:)) else { return }
        if url.scheme == "quaderno" { super.clicked(onLink: link, at: charIndex) } else { SafeOpen.open(url) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    override func mouseDown(with event: NSEvent) {
        // Clic su un'equazione in linea: si apre il riquadro di modifica.
        if allowsFormatting, let lm = layoutManager, let tc = textContainer {
            var point = convert(event.locationInWindow, from: nil)
            point.x -= textContainerOrigin.x
            point.y -= textContainerOrigin.y
            let glyph = lm.glyphIndex(for: point, in: tc)
            let rect = lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tc)
            let index = lm.characterIndexForGlyph(at: glyph)
            if rect.contains(point), equationTeX(at: index) != nil {
                window?.makeFirstResponder(self)
                setSelectedRange(NSRange(location: index + 1, length: 0))
                editEquation(at: index)
                return
            }
            if rect.contains(point), let storage = textStorage, index < storage.length,
               let raw = storage.attribute(.qMention, at: index, effectiveRange: nil) as? String, let mention = Mention(raw: raw) {
                var anchor = rect
                anchor.origin.x += textContainerOrigin.x
                anchor.origin.y += textContainerOrigin.y
                switch mention {
                case .page(let id):
                    MentionResolver.openPage(id)
                case .date(let date), .reminder(let date):
                    let isReminder: Bool = if case .reminder = mention { true } else { false }
                    MentionDatePopover.shared.show(date: date, reminder: isReminder, relativeTo: anchor, of: self) { [weak self] newDate in
                        self?.setMention(isReminder ? .reminder(newDate) : .date(newDate), at: index)
                    }
                }
                return
            }
        }
        super.mouseDown(with: event)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if mathObserver == nil {
            mathObserver = NotificationCenter.default.addObserver(forName: MathRenderer.didRender, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let storage = self.textStorage, storage.length > 0 else { return }
                    var hasEquation = false
                    storage.enumerateAttribute(.qEquation, in: NSRange(location: 0, length: storage.length)) { value, _, stop in
                        if value != nil { hasEquation = true; stop.pointee = true }
                    }
                    if hasEquation {
                        self.restyle()
                        self.onLayoutChange?()
                    }
                }
            }
        }
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        scrollObserver = nil
        guard let clip = enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.selectionDidChange() }
        }
    }

    // Il testo non scorre da solo: la rotellina va passata alla pagina che lo contiene.
    override func scrollWheel(with event: NSEvent) {
        if let scrollView = enclosingScrollView {
            scrollView.scrollWheel(with: event)
        } else {
            nextResponder?.scrollWheel(with: event)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, !placeholder.isEmpty, alwaysShowPlaceholder || isFocused else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: placeholderFont ?? font ?? NSFont.systemFont(ofSize: 16),
            .foregroundColor: Palette.placeholder,
        ]
        let rect = NSRect(x: textContainerInset.width, y: textContainerInset.height, width: bounds.width, height: bounds.height)
        (placeholder as NSString).draw(with: rect, options: [.usesLineFragmentOrigin], attributes: attrs)
    }

    // I blocchi non devono accettare il trascinamento interno dei blocchi come testo.
    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if allowsFormatting, onRawCommand != nil {
            if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty,
               onRawCommand?(.pasteFiles(urls)) == true { return }
            if pasteboard.string(forType: .string) == nil,
               let image = NSImage(pasteboard: pasteboard), let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]),
               onRawCommand?(.pasteImage(png)) == true { return }
        }
        if let string = NSPasteboard.general.string(forType: .string), string.contains("\n"), onRawCommand != nil {
            let range = selectedRange()
            if range.length > 0, shouldChangeText(in: range, replacementString: "") {
                textStorage?.replaceCharacters(in: range, with: "")
                didChangeText()
            }
            if onRawCommand?(.paste(string, caret: range.location)) == true { return }
        }
        super.paste(sender)
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        // Si incolla solo testo semplice: niente caratteri o colori estranei da altre app.
        [.string]
    }

    private func caretLineRect() -> NSRect? {
        guard let lm = layoutManager, let tc = textContainer else { return nil }
        let ns = string as NSString
        guard ns.length > 0 else { return nil }
        lm.ensureLayout(for: tc)
        let location = selectedRange().location
        if location >= ns.length {
            if ns.character(at: ns.length - 1) == 10 { return lm.extraLineFragmentRect }
            let glyph = lm.glyphIndexForCharacter(at: ns.length - 1)
            return lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        }
        let glyph = lm.glyphIndexForCharacter(at: location)
        return lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    }

    var caretIsOnFirstLine: Bool {
        guard let rect = caretLineRect(), let lm = layoutManager else { return true }
        let first = lm.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        return rect.minY <= first.minY + 1
    }

    var caretIsOnLastLine: Bool {
        guard let rect = caretLineRect(), let lm = layoutManager, let tc = textContainer else { return true }
        return rect.maxY >= lm.usedRect(for: tc).maxY - 1
    }
}

extension NSPasteboard.PasteboardType {
    static let quadernoBlock = NSPasteboard.PasteboardType("com.personal.quaderno.block")
}
#endif
