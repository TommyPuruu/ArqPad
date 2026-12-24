import SwiftUI

// L'aspetto comune di attività e tabelle, su Mac e iPad: schede delle viste, icone della barra, titoli dei gruppi, "Nuovo".

/// Scheda di una vista: solo testo; quella attiva ha il fondo della selezione, come le righe della barra laterale.
struct ViewTabLabel: View {
    let name: String
    let symbol: String
    let isActive: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(Look.detail)
            Text(name).font(Look.detail.weight(isActive ? .semibold : .regular)).lineLimit(1)
        }
        .foregroundStyle(isActive ? .primary : .secondary)
        .padding(.horizontal, 11)
        .frame(height: Look.target)
        .background(isActive ? Look.selection : .clear, in: .capsule)
        .contentShape(.capsule)
    }
}

/// Icona della barra di una tabella. Se il filtro o l'ordinamento è in uso ha il fondo della selezione.
struct ToolbarIcon: View {
    let symbol: String
    var isActive = false

    var body: some View {
        Image(systemName: symbol)
            .font(Look.body.weight(.medium))
            .foregroundStyle(isActive ? .primary : .secondary)
            .frame(width: Look.target, height: Look.target)
            .background(isActive ? Look.selection : .clear, in: .circle)
            .contentShape(.circle)
    }
}

/// "Nuovo" e la freccia dei modelli in una sola capsula, il comando principale della tabella.
struct NewRowCapsule<Templates: View>: View {
    let add: () -> Void
    @ViewBuilder let templates: Templates

    var body: some View {
        HStack(spacing: 0) {
            Button(action: add) {
                Text("Nuovo").font(Look.body.weight(.semibold))
                    .padding(.leading, 15).padding(.trailing, 9)
                    .frame(height: Look.target).contentShape(.rect)
            }
            Rectangle().fill(Look.onAccent.opacity(0.22)).frame(width: 1, height: Look.target * 0.5)
            templates
        }
        .buttonStyle(.plain)
        .foregroundStyle(Look.onAccent)
        .background(Look.accent, in: .capsule)
        .fixedSize()
    }
}

struct NewRowChevron: View {
    var body: some View {
        Image(systemName: "chevron.down").font(Look.detail.weight(.semibold)).imageScale(.small)
            .foregroundStyle(Look.onAccent)
            .frame(width: Look.target, height: Look.target).contentShape(.rect)
    }
}

/// Titolo di un gruppo: pallino del suo colore, nome e numero di pagine.
struct GroupTitle: View {
    let title: String
    let color: Color?
    let count: Int

    var body: some View {
        HStack(spacing: 7) {
            if let color { Circle().fill(color).frame(width: 8, height: 8) }
            Text(title).font(Look.body.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
            Text("\(count)").font(Look.detail).foregroundStyle(.secondary).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// Mese e anno del calendario.
struct MonthTitle: View {
    let month: Date

    var body: some View {
        let locale = Locale(identifier: "it_IT")
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(month.formatted(.dateTime.month(.wide).locale(locale)).capitalized).font(Look.section)
            Text(month.formatted(.dateTime.year().locale(locale))).font(Look.section.weight(.regular)).foregroundStyle(.secondary)
        }
        .lineLimit(1).fixedSize()
    }
}

/// Numero del giorno: oggi ha il cerchio dell'accento.
struct DayNumber: View {
    let day: Date
    let inMonth: Bool

    var body: some View {
        let today = Calendar.current.isDateInToday(day)
        Text("\(Calendar.current.component(.day, from: day))")
            .font(Look.detail.weight(today ? .bold : .regular)).monospacedDigit()
            .foregroundStyle(today ? AnyShapeStyle(Look.onAccent) : inMonth ? AnyShapeStyle(.primary) : AnyShapeStyle(.tertiary))
            .frame(width: Look.target * 0.8, height: Look.target * 0.8)
            .background(today ? Look.accent : .clear, in: .circle)
    }
}

extension PropertyType {
    /// Etichette colorate: nelle schede stanno insieme su una riga.
    var isLabel: Bool { [.select, .multiSelect, .status].contains(self) }
}

/// Colonne della bacheca: si stringono quanto basta per vederle tutte, poi scorrono di lato.
func boardColumnWidth(available: CGFloat, count: Int, spacing: CGFloat) -> CGFloat {
    guard available > 0, count > 0 else { return 240 }
    return min(300, max(180, (available - spacing * CGFloat(count - 1)) / CGFloat(count)))
}
