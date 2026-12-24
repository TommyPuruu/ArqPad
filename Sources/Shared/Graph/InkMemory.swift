import Foundation

/// La calligrafia di chi scrive: ogni simbolo corretto a mano diventa un modello in più. Resta su questo dispositivo.
@MainActor
final class InkMemory {
    static let shared = InkMemory()
    private static let key = "calligrafiaMatematica"

    private struct Saved: Codable { var label: String; var cloud: InkCloud }
    private var saved: [Saved]

    var templates: [InkSymbols.Template] { saved.map { .init(label: $0.label, cloud: $0.cloud, own: true) } }
    var isEmpty: Bool { saved.isEmpty }

    private init() {
        saved = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Saved].self, from: $0) } ?? []
        saved.removeAll { $0.cloud.x.count != InkCloud.size || $0.cloud.y.count != InkCloud.size || $0.cloud.dx.count != InkCloud.size || $0.cloud.dy.count != InkCloud.size }
    }

    func learn(_ strokes: [[CGPoint]], as label: String) {
        guard InkSymbols.labels.contains(label), let cloud = InkCloud(strokes) else { return }
        // Gli stessi segni insegnati prima con un altro nome erano un errore.
        saved.removeAll { $0.label != label && $0.cloud.distance(to: cloud, limit: 0.05) < 0.03 }
        saved.append(Saved(label: label, cloud: cloud))
        let same = saved.indices.filter { saved[$0].label == label }
        if same.count > 5 { saved.remove(at: same[0]) }
        if saved.count > 120 { saved.removeFirst(saved.count - 120) }
        store()
    }

    func forget() { saved = []; store() }

    private func store() {
        if saved.isEmpty { UserDefaults.standard.removeObject(forKey: Self.key) }
        else if let data = try? JSONEncoder().encode(saved) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}
