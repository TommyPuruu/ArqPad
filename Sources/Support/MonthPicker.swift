#if os(macOS)
import SwiftUI

/// Selettore della data nello stile di Calendario e Promemoria di Apple:
/// mese con frecce, giorno scelto nel cerchio dell'accento, oggi in rosso, ora in un campo compatto.
struct MonthPicker: View {
    @Binding var selection: Date
    var showsTime = false
    var showsShortcuts = true

    @State private var month: Date = Date()
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "it_IT")
        c.firstWeekday = 2
        return c
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if showsShortcuts {
                HStack(spacing: 6) {
                    shortcut("Oggi", 0)
                    shortcut("Domani", 1)
                    shortcut("Tra una settimana", 7)
                }
            }
            HStack(spacing: 4) {
                Text(month.formatted(.dateTime.month(.wide).locale(Locale(identifier: "it_IT"))).capitalized)
                    .font(.system(size: 15, weight: .bold))
                Text(month.formatted(.dateTime.year()))
                    .font(.system(size: 15, weight: .regular)).foregroundStyle(Theme.secondaryText)
                Spacer()
                arrow("chevron.left") { shift(-1) }
                arrow("chevron.right") { shift(1) }
            }
            .padding(.horizontal, 2)
            let symbols = weekdaySymbols
            Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                GridRow {
                    ForEach(symbols.indices, id: \.self) { i in
                        Text(symbols[i]).font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.tertiaryText).frame(width: 32)
                    }
                }
                ForEach(weeks, id: \.self) { week in
                    GridRow {
                        ForEach(week, id: \.self) { day in dayCell(day) }
                    }
                }
            }
            if showsTime {
                Divider()
                HStack {
                    Image(systemName: "clock").foregroundStyle(.white)
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.blue))
                    Text("Ora").font(.system(size: 13))
                    Spacer()
                    DatePicker("", selection: $selection, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.field).labelsHidden().fixedSize()
                }
            }
        }
        .environment(\.locale, Locale(identifier: "it_IT"))
        .onAppear { month = startOfMonth(selection) }
    }

    private var weekdaySymbols: [String] {
        let s = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(s[first...] + s[..<first]).map { $0.uppercased() }
    }

    private var weeks: [[Date]] {
        let start = startOfMonth(month)
        let weekday = calendar.component(.weekday, from: start)
        let offset = (weekday - calendar.firstWeekday + 7) % 7
        let first = calendar.date(byAdding: .day, value: -offset, to: start)!
        return (0..<6).map { w in (0..<7).map { d in calendar.date(byAdding: .day, value: w * 7 + d, to: first)! } }
    }

    private func dayCell(_ day: Date) -> some View {
        let selected = calendar.isDate(day, inSameDayAs: selection)
        let today = calendar.isDateInToday(day)
        let inMonth = calendar.isDate(day, equalTo: month, toGranularity: .month)
        return Button { pick(day) } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.system(size: 13, weight: selected || today ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : today ? Color.red : inMonth ? Theme.text : Theme.tertiaryText)
                .frame(width: 30, height: 30)
                .background(Circle().fill(selected ? (today ? Color.red : Color.accentColor) : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(width: 32, height: 30)
    }

    private func arrow(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.accent).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hoverBackground(cornerRadius: 6)
    }

    private func shortcut(_ title: String, _ days: Int) -> some View {
        Button {
            let target = calendar.date(byAdding: .day, value: days, to: Date())!
            pick(target)
            month = startOfMonth(target)
        } label: {
            Text(title)
        }
        .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.small)
    }

    /// Cambia il giorno e tiene l'ora già scelta.
    private func pick(_ day: Date) {
        let time = calendar.dateComponents([.hour, .minute], from: selection)
        var parts = calendar.dateComponents([.year, .month, .day], from: day)
        parts.hour = time.hour; parts.minute = time.minute
        selection = calendar.date(from: parts) ?? day
        if !calendar.isDate(day, equalTo: month, toGranularity: .month) { month = startOfMonth(day) }
    }

    private func shift(_ months: Int) {
        month = calendar.date(byAdding: .month, value: months, to: month) ?? month
    }

    private func startOfMonth(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }
}
#endif
