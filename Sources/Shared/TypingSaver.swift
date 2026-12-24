import SwiftData
import SwiftUI

/// Salva poco dopo l'ultima lettera scritta, in qualsiasi campo. Il salvataggio automatico del sistema può arrivare
/// anche 15 secondi dopo: se l'app si blocca in quel momento, le ultime parole si perdono.
@MainActor
final class TypingSaver {
    static let shared = TypingSaver()
    private var context: ModelContext?
    private var pending: Task<Void, Never>?

    func start(_ context: ModelContext) {
        guard self.context == nil else { return }
        self.context = context
        #if os(macOS)
        let typed = [NSText.didChangeNotification]
        let leaving = NSApplication.didResignActiveNotification
        #else
        let typed = [UITextView.textDidChangeNotification, UITextField.textDidChangeNotification]
        let leaving = UIApplication.willResignActiveNotification
        #endif
        for name in typed {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { TypingSaver.shared.typed() }
            }
        }
        // Si passa a un'altra app: subito.
        NotificationCenter.default.addObserver(forName: leaving, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if TypingSaver.shared.pending != nil { TypingSaver.shared.save() } }
        }
    }

    /// A ogni lettera si ricomincia ad aspettare: mentre si scrive non si salva.
    private func typed() {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    private func save() {
        pending?.cancel()
        pending = nil
        if let context, context.hasChanges { try? context.save() }
    }
}
