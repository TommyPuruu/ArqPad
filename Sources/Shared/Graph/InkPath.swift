import PencilKit

nonisolated enum InkPath {
    /// I punti di un tratto di PencilKit, abbastanza fitti da leggerne la forma.
    /// `step`: ogni quanto; su una tela ingrandita i segni sono piccoli e servono punti più vicini.
    static func points(_ stroke: PKStroke, step: CGFloat = 3) -> [CGPoint] {
        let path = stroke.path
        guard path.count > 0 else { return [] }
        var out = path.interpolatedPoints(by: .distance(step)).map { $0.location.applying(stroke.transform) }
        if out.isEmpty { out = path.map { $0.location.applying(stroke.transform) } }
        // Un puntino può essere un punto solo.
        return out
    }
}
