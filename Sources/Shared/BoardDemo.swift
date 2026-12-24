#if DEBUG
import SwiftUI

extension BoardModel {
    /// Una mappa inventata per le prove e le schermate, solo su una tela vuota.
    func seedDemo() {
        func put(_ shape: BoardShape, _ text: String, _ x: Double, _ y: Double, color: String) -> UUID? {
            add(shape, at: CGPoint(x: x, y: y))
            guard let id = selection.first else { return nil }
            setColor(color)
            beginEditing(id)
            draft = text
            endEditing()
            return id
        }
        func join(_ a: UUID?, _ b: UUID?) {
            selection = Set([a, b].compactMap { $0 })
            connect()
        }
        let fall = put(.note, "476 d.C.\nFine dell'Impero romano d'Occidente", -220, -260, color: "yellow")
        let crisis = put(.rounded, "Crisi economica", 160, -380, color: "blue")
        let people = put(.rounded, "Popoli germanici", 160, -220, color: "green")
        let split = put(.rounded, "Divisione dell'impero", 160, -60, color: "purple")
        let odoacer = put(.ellipse, "Odoacre depone Romolo Augustolo", -220, 60, color: "orange")
        for cause in [crisis, people, split] { join(fall, cause) }
        join(fall, odoacer)
        selection = []
    }
}
#endif
