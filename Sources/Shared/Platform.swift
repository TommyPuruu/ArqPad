import SwiftUI
#if os(macOS)
import AppKit
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
#else
import UIKit
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
#endif

/// Stili di carattere selezionabili per ogni pagina (Predefinito / Serif / Mono).
enum PageFontStyle: String, CaseIterable, Identifiable {
    case `default`, serif, mono
    var id: String { rawValue }

    var label: String {
        switch self {
        case .default: "Predefinito"
        case .serif: "Serif"
        case .mono: "Mono"
        }
    }

    var design: Font.Design {
        switch self {
        case .default: .default
        case .serif: .serif
        case .mono: .monospaced
        }
    }

    func platformFont(size: CGFloat, weight: PlatformFont.Weight) -> PlatformFont {
        let base = PlatformFont.systemFont(ofSize: size, weight: weight)
        #if os(macOS)
        let design: NSFontDescriptor.SystemDesign = switch self {
        case .default: .default
        case .serif: .serif
        case .mono: .monospaced
        }
        if let descriptor = base.fontDescriptor.withDesign(design) {
            return NSFont(descriptor: descriptor, size: size) ?? base
        }
        return base
        #else
        let design: UIFontDescriptor.SystemDesign = switch self {
        case .default: .default
        case .serif: .serif
        case .mono: .monospaced
        }
        if let descriptor = base.fontDescriptor.withDesign(design) {
            return UIFont(descriptor: descriptor, size: size)
        }
        return base
        #endif
    }
}
