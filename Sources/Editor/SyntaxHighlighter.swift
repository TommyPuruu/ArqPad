#if os(macOS)
import AppKit

/// Evidenziazione della sintassi nei blocchi di codice.
/// Ogni linguaggio usa i colori del suo tema "tipico" (Xcode per Swift, i colori del logo per Python, ecc.).
enum SyntaxHighlighter {
    struct Theme {
        let keyword: NSColor
        let string: NSColor
        let comment: NSColor
        let number: NSColor
        let type: NSColor
        let function: NSColor
    }

    struct Grammar {
        var keywords: Set<String>
        var lineComment: [String] = ["//"]
        var blockComment: (String, String)? = ("/*", "*/")
        var quotes: [Character] = ["\"", "'"]
        var typesStartUppercase = true
    }

    static let languages = [
        "Testo semplice", "Bash", "C", "C#", "C++", "CSS", "Dart", "Diff", "Docker", "Elixir", "Go", "GraphQL", "Haskell",
        "HTML", "Java", "JavaScript", "JSON", "Kotlin", "LaTeX", "Lua", "Makefile", "Markdown", "MATLAB", "Objective-C",
        "Perl", "PHP", "PowerShell", "Python", "R", "Ruby", "Rust", "Sass", "Scala", "Shell", "SQL", "Swift",
        "TypeScript", "XML", "YAML",
    ]

    // MARK: Temi

    private static func c(_ light: UInt32, _ dark: UInt32) -> NSColor { .dynamic(light, dark) }

    static func theme(for language: String) -> Theme {
        let comment = c(0x8A8F98, 0x7F8C98)
        switch language {
        case "Swift": // Xcode
            return Theme(keyword: c(0xAD3DA4, 0xFF7AB2), string: c(0xD12F1B, 0xFC6A5D), comment: c(0x5D6C79, 0x7F8C98),
                         number: c(0x272AD8, 0xD9C97C), type: c(0x0B4F79, 0x5DD8FF), function: c(0x326D74, 0x67B7A4))
        case "Python": // blu e giallo del logo
            return Theme(keyword: c(0x3776AB, 0x4B8BBE), string: c(0xA67C00, 0xFFD43B), comment: comment,
                         number: c(0x0B7A75, 0x8ED1C6), type: c(0x2B5B84, 0x9CC3E6), function: c(0x795E26, 0xF0D480))
        case "JavaScript": // giallo JS
            return Theme(keyword: c(0x9A7B00, 0xF7DF1E), string: c(0x2E7D32, 0x98C379), comment: comment,
                         number: c(0xC2410C, 0xD19A66), type: c(0x1565C0, 0x61AFEF), function: c(0x6A1B9A, 0xC678DD))
        case "TypeScript": // blu TS
            return Theme(keyword: c(0x3178C6, 0x569CD6), string: c(0xA31515, 0xCE9178), comment: c(0x008000, 0x6A9955),
                         number: c(0x098658, 0xB5CEA8), type: c(0x267F99, 0x4EC9B0), function: c(0x795E26, 0xDCDCAA))
        case "Rust": // ruggine
            return Theme(keyword: c(0xB7410E, 0xDEA584), string: c(0x2E7D32, 0xA5D6A7), comment: comment,
                         number: c(0x6A1B9A, 0xCE93D8), type: c(0x8D4004, 0xF4B183), function: c(0x1565C0, 0x82AAFF))
        case "Go": // azzurro Go
            return Theme(keyword: c(0x007D9C, 0x00ADD8), string: c(0xB45309, 0xFDDD9F), comment: comment,
                         number: c(0x6A1B9A, 0xCE93D8), type: c(0x00636F, 0x5DC9E2), function: c(0x374151, 0xE5E7EB))
        case "Kotlin": // viola Kotlin
            return Theme(keyword: c(0x7F52FF, 0xB39DFF), string: c(0x067D17, 0x6AAB73), comment: comment,
                         number: c(0x1750EB, 0x2AACB8), type: c(0xC2410C, 0xE88A4F), function: c(0x00627A, 0x56A8F5))
        case "Java": // arancio e blu Java
            return Theme(keyword: c(0xC25700, 0xE76F00), string: c(0x067D17, 0x6AAB73), comment: comment,
                         number: c(0x1750EB, 0x2AACB8), type: c(0x2B5F87, 0x5382A1), function: c(0x00627A, 0x56A8F5))
        case "HTML", "XML":
            return Theme(keyword: c(0xC2410C, 0xE34F26), string: c(0x1D4ED8, 0x9CDCFE), comment: comment,
                         number: c(0x098658, 0xB5CEA8), type: c(0xB45309, 0xF59E0B), function: c(0x800000, 0xF0A3A3))
        case "CSS", "Sass":
            return Theme(keyword: c(0x1572B6, 0x33A9DC), string: c(0xA31515, 0xCE9178), comment: comment,
                         number: c(0x663399, 0xC39BD3), type: c(0x800000, 0xD7BA7D), function: c(0x795E26, 0xDCDCAA))
        case "Bash", "Shell", "PowerShell", "Makefile", "Docker":
            return Theme(keyword: c(0x2E7D32, 0x4EAA25), string: c(0xB45309, 0xE5C07B), comment: comment,
                         number: c(0x6A1B9A, 0xC678DD), type: c(0x0E7490, 0x56B6C2), function: c(0x1D4ED8, 0x61AFEF))
        case "SQL": // blu PostgreSQL
            return Theme(keyword: c(0x336791, 0x6FA8DC), string: c(0xA31515, 0xCE9178), comment: comment,
                         number: c(0x098658, 0xB5CEA8), type: c(0x7C3AED, 0xC4B5FD), function: c(0x795E26, 0xDCDCAA))
        case "C", "C++", "C#", "Objective-C":
            return Theme(keyword: c(0x00599C, 0x659AD2), string: c(0xA31515, 0xCE9178), comment: comment,
                         number: c(0x098658, 0xB5CEA8), type: c(0x267F99, 0x4EC9B0), function: c(0x795E26, 0xDCDCAA))
        case "Ruby":
            return Theme(keyword: c(0xCC342D, 0xFF6B6B), string: c(0x2E7D32, 0xA5D6A7), comment: comment,
                         number: c(0x6A1B9A, 0xCE93D8), type: c(0xB45309, 0xF4B183), function: c(0x1D4ED8, 0x82AAFF))
        case "PHP":
            return Theme(keyword: c(0x777BB4, 0xA5A8D8), string: c(0xA31515, 0xCE9178), comment: comment,
                         number: c(0x098658, 0xB5CEA8), type: c(0x267F99, 0x4EC9B0), function: c(0x795E26, 0xDCDCAA))
        case "JSON", "YAML", "GraphQL":
            return Theme(keyword: c(0x0451A5, 0x9CDCFE), string: c(0xA31515, 0xCE9178), comment: comment,
                         number: c(0x098658, 0xB5CEA8), type: c(0x0451A5, 0x9CDCFE), function: c(0x0451A5, 0x9CDCFE))
        default: // stile Notion
            return Theme(keyword: c(0x0077AA, 0x6FA8DC), string: c(0x669900, 0xA6C46A), comment: comment,
                         number: c(0x990055, 0xE38AAE), type: c(0xDD4A68, 0xF19A9A), function: c(0xDD4A68, 0xF19A9A))
        }
    }

    // MARK: Grammatiche (semplici, a parole chiave)

    static func grammar(for language: String) -> Grammar? {
        let cLike = "if else for while do return break continue switch case default goto struct union enum typedef const static void int char float double long short unsigned signed sizeof extern volatile inline auto register bool true false NULL"
        switch language {
        case "Swift":
            return Grammar(keywords: words("import let var func class struct enum protocol extension if else guard for in while repeat return break continue switch case default where throws throw try catch do defer self Self super init deinit nil true false public private fileprivate internal open static final override mutating lazy weak unowned async await actor some any is as inout get set willSet didSet typealias associatedtype subscript operator"))
        case "Python":
            return Grammar(keywords: words("def class if elif else for while in not and or is return yield import from as with try except finally raise pass break continue lambda global nonlocal None True False async await assert del print self"), lineComment: ["#"], blockComment: nil, quotes: ["\"", "'"])
        case "JavaScript", "TypeScript":
            return Grammar(keywords: words("var let const function return if else for while do switch case default break continue new delete typeof instanceof in of class extends super this null undefined true false try catch finally throw async await yield import export from as interface type enum implements public private protected readonly static get set void any number string boolean never unknown"))
        case "Rust":
            return Grammar(keywords: words("fn let mut const static struct enum trait impl for in while loop if else match return break continue use mod pub crate self Self super as where type unsafe async await move ref dyn true false Some None Ok Err"))
        case "Go":
            return Grammar(keywords: words("package import func var const type struct interface map chan go defer if else for range switch case default return break continue fallthrough select nil true false string int bool error byte rune float64"))
        case "Kotlin":
            return Grammar(keywords: words("fun val var class object interface if else when for while do return break continue in is as null true false this super package import private public internal protected override open data sealed suspend companion"))
        case "Java", "C#", "Dart", "Scala":
            return Grammar(keywords: words("public private protected class interface extends implements static final void int long double float boolean char byte short new return if else for while do switch case default break continue try catch finally throw throws import package this super null true false var abstract synchronized using namespace string bool"))
        case "C", "C++", "Objective-C":
            return Grammar(keywords: words(cLike + " class public private protected virtual template typename namespace using new delete this nullptr include define ifdef endif @interface @implementation @end id"))
        case "Bash", "Shell", "Makefile", "Docker":
            return Grammar(keywords: words("if then else elif fi for in do done while until case esac function return local export echo exit source cd ls sudo FROM RUN COPY CMD ENV WORKDIR"), lineComment: ["#"], blockComment: nil)
        case "PowerShell":
            return Grammar(keywords: words("function param if else elseif foreach for while return Write-Host Get-Item Set-Item"), lineComment: ["#"], blockComment: ("<#", "#>"))
        case "SQL":
            return Grammar(keywords: Set(words("select from where insert into values update set delete create table drop alter join left right inner outer on group by order having limit offset as and or not null is in like distinct union primary key foreign references index view count sum avg min max case when then else end").flatMap { [$0, $0.uppercased()] }), lineComment: ["--"], typesStartUppercase: false)
        case "Ruby":
            return Grammar(keywords: words("def end class module if elsif else unless while until for in do return yield begin rescue ensure raise self nil true false require puts attr_accessor"), lineComment: ["#"], blockComment: nil)
        case "PHP", "Perl":
            return Grammar(keywords: words("function class public private protected return if else elseif foreach for while echo new null true false array use namespace my sub"), lineComment: ["//", "#"])
        case "Lua":
            return Grammar(keywords: words("function local end if then else elseif for in do while repeat until return nil true false and or not"), lineComment: ["--"], blockComment: nil)
        case "Haskell", "Elixir", "R", "MATLAB":
            return Grammar(keywords: words("let in where if then else case of do module import data type class instance def defmodule end fn function return TRUE FALSE NULL"), lineComment: ["--", "#", "%"], blockComment: nil)
        case "HTML", "XML":
            return Grammar(keywords: [], lineComment: [], blockComment: ("<!--", "-->"), typesStartUppercase: false)
        case "CSS", "Sass":
            return Grammar(keywords: words("important media import from to"), lineComment: ["//"], typesStartUppercase: false)
        case "JSON", "YAML", "GraphQL":
            return Grammar(keywords: words("true false null query mutation type"), lineComment: language == "JSON" ? [] : ["#"], blockComment: nil, typesStartUppercase: false)
        case "Diff", "Markdown", "LaTeX":
            return Grammar(keywords: [], lineComment: [], blockComment: nil, quotes: [], typesStartUppercase: false)
        default:
            return nil
        }
    }

    private static func words(_ s: String) -> Set<String> { Set(s.split(separator: " ").map(String.init)) }

    // MARK: Colorazione

    static func apply(to storage: NSTextStorage, language: String) {
        guard let grammar = grammar(for: language) else { return }
        let theme = theme(for: language)
        let text = storage.string as NSString
        let length = text.length
        guard length > 0 else { return }
        func paint(_ range: NSRange, _ color: NSColor) { storage.addAttribute(.foregroundColor, value: color, range: range) }

        // Righe speciali (diff, markdown, latex).
        if language == "Diff" || language == "Markdown" || language == "LaTeX" {
            text.enumerateSubstrings(in: NSRange(location: 0, length: length), options: .byLines) { line, range, _, _ in
                guard let line else { return }
                if language == "Diff" {
                    if line.hasPrefix("+") { paint(range, theme.string) } else if line.hasPrefix("-") { paint(range, theme.type) } else if line.hasPrefix("@@") { paint(range, theme.keyword) }
                } else if language == "Markdown" {
                    if line.hasPrefix("#") { paint(range, theme.keyword) } else if line.hasPrefix(">") { paint(range, theme.comment) }
                } else if line.hasPrefix("%") { paint(range, theme.comment) }
            }
            if language == "LaTeX", let regex = try? NSRegularExpression(pattern: "\\\\[A-Za-z]+") {
                for m in regex.matches(in: storage.string, range: NSRange(location: 0, length: length)) { paint(m.range, theme.keyword) }
            }
            return
        }

        // Tag HTML/XML e attributi.
        if language == "HTML" || language == "XML", let regex = try? NSRegularExpression(pattern: "</?[A-Za-z][A-Za-z0-9-]*|/?>") {
            for m in regex.matches(in: storage.string, range: NSRange(location: 0, length: length)) { paint(m.range, theme.keyword) }
            if let attr = try? NSRegularExpression(pattern: "\\s([a-zA-Z-]+)=") {
                for m in attr.matches(in: storage.string, range: NSRange(location: 0, length: length)) { paint(m.range(at: 1), theme.type) }
            }
        }
        if language == "CSS" || language == "Sass", let regex = try? NSRegularExpression(pattern: "([a-zA-Z-]+)\\s*:") {
            for m in regex.matches(in: storage.string, range: NSRange(location: 0, length: length)) { paint(m.range(at: 1), theme.function) }
        }

        var i = 0
        let chars = Array(storage.string.utf16)
        func starts(with token: String, at index: Int) -> Bool {
            let t = Array(token.utf16)
            guard index + t.count <= chars.count else { return false }
            return Array(chars[index..<(index + t.count)]) == t
        }
        func isIdentStart(_ c: UInt16) -> Bool { (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 64 }
        func isIdent(_ c: UInt16) -> Bool { isIdentStart(c) || (c >= 48 && c <= 57) || c == 45 && language == "PowerShell" }
        var quoteUnits: [UInt16] = grammar.quotes.compactMap { $0.utf16.first }
        if language == "JavaScript" || language == "TypeScript" || language == "Go" { quoteUnits.append(96) }

        while i < chars.count {
            let ch = chars[i]
            // Commenti di riga
            if let token = grammar.lineComment.first(where: { starts(with: $0, at: i) }) {
                _ = token
                var j = i
                while j < chars.count && chars[j] != 10 { j += 1 }
                paint(NSRange(location: i, length: j - i), theme.comment)
                i = j
                continue
            }
            // Commenti a blocco
            if let (open, close) = grammar.blockComment, starts(with: open, at: i) {
                var j = i + open.utf16.count
                while j < chars.count && !starts(with: close, at: j) { j += 1 }
                j = min(chars.count, j + close.utf16.count)
                paint(NSRange(location: i, length: j - i), theme.comment)
                i = j
                continue
            }
            // Stringhe
            if quoteUnits.contains(ch) {
                var j = i + 1
                while j < chars.count && chars[j] != ch && (chars[j] != 10 || ch == 96) {
                    if chars[j] == 92 { j += 1 }
                    j += 1
                }
                j = min(chars.count, j + 1)
                // In JSON le chiavi (stringhe seguite da ":") prendono il colore delle parole chiave.
                var k = j
                while k < chars.count && (chars[k] == 32 || chars[k] == 9) { k += 1 }
                let isKey = (language == "JSON" || language == "YAML") && k < chars.count && chars[k] == 58
                paint(NSRange(location: i, length: j - i), isKey ? theme.keyword : theme.string)
                i = j
                continue
            }
            // Numeri
            if ch >= 48 && ch <= 57 && (i == 0 || !isIdent(chars[i - 1])) {
                var j = i
                while j < chars.count && (isIdent(chars[j]) || chars[j] == 46) { j += 1 }
                paint(NSRange(location: i, length: j - i), theme.number)
                i = j
                continue
            }
            // Parole
            if isIdentStart(ch) {
                var j = i
                while j < chars.count && isIdent(chars[j]) { j += 1 }
                let word = text.substring(with: NSRange(location: i, length: j - i))
                if grammar.keywords.contains(word) {
                    paint(NSRange(location: i, length: j - i), theme.keyword)
                } else if j < chars.count && chars[j] == 40 {
                    paint(NSRange(location: i, length: j - i), theme.function)
                } else if grammar.typesStartUppercase, let first = word.unicodeScalars.first, CharacterSet.uppercaseLetters.contains(first) {
                    paint(NSRange(location: i, length: j - i), theme.type)
                }
                i = j
                continue
            }
            i += 1
        }
    }
}
#endif
