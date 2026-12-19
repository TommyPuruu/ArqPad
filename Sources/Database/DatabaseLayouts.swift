#if os(macOS)
import AppKit
import SwiftUI
import EventKit
import UniformTypeIdentifiers
import Charts

extension UTType {
    static let quadernoRow = UTType(exportedAs: "com.personal.quaderno.row", conformingTo: .text)
}

/// Scheda di una pagina: titolo e proprietà visibili (bacheca, galleria, calendario).
struct RowCard: View {
    let controller: DatabaseController
    let row: Page
    var showCover = false
    var compact = false

    var body: some View {
        let view = controller.activeView
        let props = controller.resolver.visibleProperties(view).filter { $0.type != .title && $0.id != view.groupBy }
        VStack(alignment: .leading, spacing: 0) {
            if showCover { cover }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    if !row.icon.isEmpty { IconView(row.icon).font(.system(size: 14)) }
                    Text(row.title.isEmpty ? "Senza titolo" : row.title)
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(row.title.isEmpty ? Theme.tertiaryText : Theme.text)
                        .lineLimit(compact ? 1 : 3)
                }
                if !compact {
                    ForEach(props) { p in
                        if !controller.resolver.value(row, p).isEmpty {
                            CellValueView(row: row, property: p, controller: controller, wrap: true, size: 12)
                        }
                    }
                }
            }
            .padding(compact ? 6 : 10).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.divider, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture { controller.open(row) }
        .onDrag {
            controller.draggingRowID = row.id
            return NSItemProvider(object: row.id.uuidString as NSString)
        }
        .contextMenu {
            Button("Apri") { controller.open(row) }
            Button("Duplica") { controller.duplicateRow(row) }
            Button("Elimina", role: .destructive) { controller.deleteRow(row) }
        }
    }

    @ViewBuilder private var cover: some View {
        let text = row.sortedBlocks.map(\.text).first { !$0.isEmpty } ?? ""
        if CoverFill.hasCover(row) {
            CoverFill(page: row).frame(height: 110)
        } else if let block = row.sortedBlocks.first(where: { $0.kind == .image && $0.fileData != nil }),
                  let data = block.fileData, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFill().frame(height: 110).clipped()
        } else {
            Text(text).font(.system(size: 11)).foregroundStyle(Theme.tertiaryText).lineLimit(5)
                .padding(10).frame(maxWidth: .infinity, minHeight: 110, maxHeight: 110, alignment: .topLeading)
                .background(Color(nsColor: .quaternarySystemFill))
        }
    }
}

// MARK: - Bacheca

struct BoardLayoutView: View {
    let controller: DatabaseController

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let groups = resolver.groups(controller.rows, by: view.groupBy, view: view) ?? []
        let subProperty = resolver.schema.property(view.subGroupBy)
        ScrollView(.horizontal) {
            if let subProperty, let subgroups = resolver.groups(controller.rows, by: subProperty.id, view: view) {
                // Sottogruppi come in Notion: una fascia per ogni valore, con le colonne dentro.
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(subgroups) { sub in
                        BoardSwimlane(controller: controller, sub: sub, subProperty: subProperty)
                    }
                }
                .padding(.vertical, 8)
            } else {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(groups.filter { !view.hiddenGroups.contains($0.id) }) { group in
                        BoardColumn(controller: controller, group: group, property: resolver.schema.property(view.groupBy))
                    }
                }
                .padding(.vertical, 8)
            }
        }
    }
}

/// Fascia di un sottogruppo nella bacheca.
struct BoardSwimlane: View {
    let controller: DatabaseController
    let sub: DatabaseResolver.Group
    let subProperty: PropertyDef
    @State private var collapsed = false

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let columns = resolver.groups(sub.rows, by: view.groupBy, view: view) ?? []
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.easeOut(duration: 0.15)) { collapsed.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                        .rotationEffect(.degrees(collapsed ? 0 : 90)).foregroundStyle(Theme.tertiaryText)
                    if let color = sub.color {
                        OptionChip(option: SelectOption(name: sub.title, color: color), isStatus: subProperty.type == .status)
                    } else {
                        Text(sub.title).font(.system(size: 14, weight: .semibold))
                    }
                    Text("\(sub.rows.count)").font(.system(size: 13)).foregroundStyle(Theme.tertiaryText)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !collapsed {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(columns.filter { !view.hiddenGroups.contains($0.id) }) { group in
                        BoardColumn(controller: controller, group: group, property: resolver.schema.property(view.groupBy),
                                    extra: sub.assign.map { (subProperty, $0) })
                    }
                }
            }
            Divider()
        }
    }
}

struct BoardColumn: View {
    let controller: DatabaseController
    let group: DatabaseResolver.Group
    let property: PropertyDef?
    /// Valore del sottogruppo da dare alle pagine nuove o trascinate qui.
    var extra: (PropertyDef, PropertyValue)? = nil
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let color = group.color {
                    OptionChip(option: SelectOption(name: group.title, color: color), isStatus: property?.type == .status)
                } else {
                    Text(group.title).font(.system(size: 14, weight: .medium))
                }
                Text("\(group.rows.count)").font(.system(size: 13)).foregroundStyle(Theme.tertiaryText)
                Spacer()
                Button { add() } label: { Image(systemName: "plus").font(.system(size: 12)) }
                    .buttonStyle(.plain).foregroundStyle(Theme.secondaryText)
            }
            ForEach(group.rows, id: \.id) { row in RowCard(controller: controller, row: row) }
            Button(action: add) {
                HStack { Image(systemName: "plus"); Text("Nuovo") }
                    .font(.system(size: 14)).foregroundStyle(Theme.tertiaryText)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).hoverBackground()
        }
        .padding(6).frame(width: 260)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(targeted ? Theme.hover : .clear))
        .onDrop(of: [.text], isTargeted: $targeted) { _ in
            guard let id = controller.draggingRowID, let row = controller.workspace.page(with: id),
                  let property, let assign = group.assign else { return false }
            var value = assign
            // Nelle selezioni multiple si sostituisce solo il gruppo, non tutte le etichette.
            if property.type == .multiSelect, let option = assign.options?.first {
                var v = controller.stored(row, property.id)
                v.options = (v.options ?? []) + ([option].filter { !(v.options ?? []).contains($0) })
                value = v
            }
            controller.setValue(value, row: row, property: property.id)
            if let (p, v) = extra { controller.setValue(v, row: row, property: p.id) }
            controller.draggingRowID = nil
            return true
        }
    }

    private func add() {
        var values: [String: PropertyValue] = [:]
        if let property, let assign = group.assign { values[property.id] = assign }
        if let (p, v) = extra { values[p.id] = v }
        controller.addRow(values: values, open: true)
    }
}

// MARK: - Elenco

struct ListLayoutView: View {
    let controller: DatabaseController

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let rows = controller.rows
        let props = resolver.visibleProperties(view).filter { $0.type != .title }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { Divider().opacity(0.6).padding(.leading, 34) }
                HStack(spacing: 8) {
                    IconView(row.icon).font(.system(size: 14)).frame(width: 18)
                    Text(row.title.isEmpty ? "Senza titolo" : row.title).font(.system(size: 14, weight: .medium))
                        .foregroundStyle(row.title.isEmpty ? Theme.tertiaryText : Theme.text).lineLimit(1)
                    Spacer(minLength: 12)
                    ForEach(props) { p in
                        if !resolver.value(row, p).isEmpty { CellValueView(row: row, property: p, controller: controller, size: 12).fixedSize() }
                    }
                }
                .padding(.horizontal, 8).frame(minHeight: 38).contentShape(Rectangle())
                .hoverBackground(cornerRadius: 8)
                .onTapGesture { controller.open(row) }
                .contextMenu {
                    Button("Duplica") { controller.duplicateRow(row) }
                    Button("Elimina", role: .destructive) { controller.deleteRow(row) }
                }
            }
            Button { controller.addRow(open: true) } label: {
                HStack { Image(systemName: "plus"); Text("Nuovo") }.font(.system(size: 14)).foregroundStyle(Theme.tertiaryText)
                    .padding(.horizontal, 8).frame(minHeight: 32)
            }.buttonStyle(.plain)
        }
    }
}

// MARK: - Galleria

struct GalleryLayoutView: View {
    let controller: DatabaseController

    var body: some View {
        let size: CGFloat = controller.activeView.cardSize == "small" ? 180 : (controller.activeView.cardSize == "large" ? 320 : 240)
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: size), spacing: 12, alignment: .top)], spacing: 12) {
                ForEach(controller.rows, id: \.id) { row in RowCard(controller: controller, row: row, showCover: true) }
                Button { controller.addRow(open: true) } label: {
                    Label("Nuovo", systemImage: "plus").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 160)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Theme.divider, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            .padding(.vertical, 8)
        }
    }
}

// MARK: - Calendario

/// Vista mese come in Calendario di Apple, con gli eventi di Calendario accanto alle pagine.
struct CalendarLayoutView: View {
    let controller: DatabaseController
    @AppStorage private var showApple: Bool
    @AppStorage private var syncApple: Bool
    @State private var apple = AppleCalendar.shared

    init(controller: DatabaseController) {
        self.controller = controller
        let id = controller.database.id.uuidString
        _showApple = AppStorage(wrappedValue: false, "calendarShowApple." + id)
        _syncApple = AppStorage(wrappedValue: false, "calendarSyncApple." + id)
    }

    private var cal: Calendar { var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; c.locale = Locale(identifier: "it_IT"); return c }

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let month = controller.calendarMonth
        let days = gridDays(month)
        let dateProp = resolver.schema.property(view.dateProperty)
        let rows = controller.rows
        let events = showApple && apple.canRead ? apple.events(from: days.first!, to: cal.date(byAdding: .day, value: 1, to: days.last!)!) : []
        VStack(spacing: 0) {
            // Come in Calendario: mese in grande a sinistra, frecce e "Oggi" in una capsula a destra.
            HStack(alignment: .center) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(month.formatted(.dateTime.month(.wide).locale(Locale(identifier: "it_IT"))).capitalized)
                        .font(.system(size: 24, weight: .bold))
                    Text(month.formatted(.dateTime.year()))
                        .font(.system(size: 24, weight: .regular)).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                NativeMenuButton {
                    [
                        .item("Mostra eventi di Calendario", symbol: "calendar", checked: showApple) { toggleShow() },
                        .item("Copia le pagine in Calendario", symbol: "arrow.triangle.2.circlepath", checked: syncApple) { toggleSync() },
                        .separator,
                        .item("Apri Calendario", symbol: "arrow.up.forward.app") { apple.openCalendarApp(at: month) },
                    ]
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: showApple || syncApple ? "calendar.badge.checkmark" : "calendar")
                        Text("Calendario di Apple")
                    }
                }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).fixedSize()
                .help("Mostra gli eventi di Calendario e copia lì le pagine con una data")
                ControlGroup {
                    Button { shift(-1) } label: { Image(systemName: "chevron.left") }.help("Mese precedente")
                    Button("Oggi") { controller.calendarMonth = cal.date(from: cal.dateComponents([.year, .month], from: Date()))! }
                    Button { shift(1) } label: { Image(systemName: "chevron.right") }.help("Mese successivo")
                }
                .fixedSize()
            }
            .padding(.vertical, 12)
            if showApple && !apple.canRead {
                HStack(spacing: 8) {
                    Image(systemName: "lock.fill").foregroundStyle(Theme.secondaryText)
                    Text(apple.status == .notDetermined ? "ArqPad deve poter leggere Calendario." : "L'accesso a Calendario è disattivato. Puoi attivarlo in Impostazioni di Sistema → Privacy e sicurezza → Calendari.")
                        .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                    Spacer()
                    if apple.status == .notDetermined {
                        Button("Consenti…") { Task { _ = await apple.requestAccess() } }.buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                    } else {
                        Button("Apri Impostazioni") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                        }.buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
                .padding(.bottom, 8)
            }
            HStack(spacing: 0) {
                ForEach(["lun", "mar", "mer", "gio", "ven", "sab", "dom"], id: \.self) { d in
                    Text(d.uppercased()).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 10)
                }
            }
            .padding(.bottom, 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                ForEach(days, id: \.self) { day in
                    let items = rows.filter { row in
                        guard let p = dateProp, case .date(let d, let end, _) = resolver.value(row, p) else { return false }
                        let start = cal.startOfDay(for: d)
                        let last = cal.startOfDay(for: end ?? d)
                        return cal.startOfDay(for: day) >= start && cal.startOfDay(for: day) <= last
                    }
                    let dayEvents = events.filter { e in
                        let start = cal.startOfDay(for: e.startDate)
                        let last = cal.startOfDay(for: e.isAllDay ? e.endDate : e.endDate.addingTimeInterval(-1))
                        return cal.startOfDay(for: day) >= start && cal.startOfDay(for: day) <= max(start, last)
                    }
                    DayCell(day: day, inMonth: cal.isDate(day, equalTo: month, toGranularity: .month), items: items, events: dayEvents, controller: controller, dateProperty: dateProp)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.divider, lineWidth: 0.5))
        }
        .task(id: syncSignature(rows, dateProp)) {
            guard syncApple, apple.canRead else { return }
            apple.sync(syncItems(rows, dateProp), scope: Set(controller.rows.map(\.id)))
        }
    }

    private func toggleShow() {
        showApple.toggle()
        if showApple { Task { _ = await apple.requestAccess() } }
    }

    private func toggleSync() {
        syncApple.toggle()
        let rows = controller.rows
        let prop = controller.resolver.schema.property(controller.activeView.dateProperty)
        if syncApple {
            Task {
                if await apple.requestAccess() { apple.sync(syncItems(rows, prop), scope: Set(rows.map(\.id))) }
            }
        } else if apple.canRead {
            // Toglie da Calendario gli eventi copiati da questo database.
            apple.sync([], scope: Set(rows.map(\.id)))
        }
    }

    private func syncItems(_ rows: [Page], _ prop: PropertyDef?) -> [AppleCalendar.Item] {
        guard let prop else { return [] }
        return rows.compactMap { row in
            guard case .date(let start, let end, let time) = controller.resolver.value(row, prop) else { return nil }
            return AppleCalendar.Item(id: row.id, title: row.title, start: start, end: end, allDay: !time)
        }
    }

    private func syncSignature(_ rows: [Page], _ prop: PropertyDef?) -> String {
        guard syncApple else { return "off" }
        return syncItems(rows, prop).map { "\($0.id)\($0.title)\($0.start.timeIntervalSince1970)\($0.end?.timeIntervalSince1970 ?? 0)" }.joined()
    }

    private func shift(_ n: Int) { controller.calendarMonth = cal.date(byAdding: .month, value: n, to: controller.calendarMonth)! }

    private func gridDays(_ month: Date) -> [Date] {
        let first = cal.date(from: cal.dateComponents([.year, .month], from: month))!
        let weekday = (cal.component(.weekday, from: first) + 5) % 7
        let start = cal.date(byAdding: .day, value: -weekday, to: first)!
        let count = cal.range(of: .day, in: .month, for: first)!.count
        let weeks = Int(ceil(Double(weekday + count) / 7))
        return (0..<(weeks * 7)).map { cal.date(byAdding: .day, value: $0, to: start)! }
    }
}

struct DayCell: View {
    let day: Date
    let inMonth: Bool
    let items: [Page]
    var events: [EKEvent] = []
    let controller: DatabaseController
    let dateProperty: PropertyDef?
    @State private var hovering = false
    @State private var targeted = false

    private let limit = 4

    var body: some View {
        let isToday = Calendar.current.isDateInToday(day)
        let total = items.count + events.count
        let shownItems = Array(items.prefix(limit))
        let shownEvents = Array(events.prefix(max(0, limit - shownItems.count)))
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                if hovering {
                    Button { add() } label: { Image(systemName: "plus").font(.system(size: 10, weight: .semibold)) }
                        .buttonStyle(.plain).foregroundStyle(Theme.secondaryText).help("Nuova pagina in questo giorno")
                }
                Spacer()
                Text("\(Calendar.current.component(.day, from: day))")
                    .font(.system(size: 12, weight: isToday ? .bold : .medium))
                    .foregroundStyle(isToday ? .white : (inMonth ? Theme.text : Theme.tertiaryText))
                    .frame(width: 22, height: 22).background(Circle().fill(isToday ? Color.red : .clear))
            }
            ForEach(shownItems, id: \.id) { row in CalendarPageChip(controller: controller, row: row, dateProperty: dateProperty) }
            ForEach(shownEvents, id: \.eventIdentifier) { event in AppleEventChip(event: event) }
            if total > limit {
                Text("+\(total - limit) altri").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.tertiaryText).padding(.leading, 5)
            }
            Spacer(minLength: 0)
        }
        .padding(4).frame(minHeight: 108, alignment: .topLeading)
        .background(targeted ? Theme.accent.opacity(0.2) : (inMonth ? .clear : Color(nsColor: .quaternarySystemFill).opacity(0.5)))
        .overlay(Rectangle().stroke(Theme.divider.opacity(0.7), lineWidth: 0.5))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { add() }
        .onDrop(of: [.text], isTargeted: $targeted) { _ in
            guard let id = controller.draggingRowID, let row = controller.workspace.page(with: id), let p = dateProperty else { return false }
            var v = controller.stored(row, p.id)
            // Tiene l'ora già scelta e sposta anche la fine.
            let cal = Calendar.current
            var target = day
            if let old = v.date {
                let t = cal.dateComponents([.hour, .minute], from: old)
                target = cal.date(bySettingHour: t.hour ?? 0, minute: t.minute ?? 0, second: 0, of: day) ?? day
                if let end = v.end { v.end = target.addingTimeInterval(end.timeIntervalSince(old)) }
            }
            v.date = target
            controller.setValue(v, row: row, property: p.id)
            controller.draggingRowID = nil
            return true
        }
    }

    private func add() {
        guard let p = dateProperty else { return }
        controller.addRow(values: [p.id: PropertyValue(date: day)], open: true)
    }
}

/// Pagina del database nella griglia: una riga colorata con icona e titolo, come un evento di Calendario.
struct CalendarPageChip: View {
    let controller: DatabaseController
    let row: Page
    let dateProperty: PropertyDef?

    var body: some View {
        let time: String? = {
            guard let p = dateProperty, case .date(let d, _, true) = controller.resolver.value(row, p) else { return nil }
            return d.formatted(date: .omitted, time: .shortened)
        }()
        HStack(spacing: 4) {
            Text(row.title.isEmpty ? "Senza titolo" : row.title)
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.text).lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            if let time { Text(time).font(.system(size: 10)).foregroundStyle(Theme.secondaryText).lineLimit(1).layoutPriority(-1) }
        }
        .padding(.leading, 7).padding(.trailing, 4).padding(.vertical, 2).frame(minHeight: 18)
        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Theme.accent.opacity(0.22)))
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1).fill(Theme.accent).frame(width: 2).padding(.vertical, 2) }
        .contentShape(Rectangle())
        .help(row.title)
        .onTapGesture { controller.open(row) }
        .onDrag {
            controller.draggingRowID = row.id
            return NSItemProvider(object: row.id.uuidString as NSString)
        }
        .contextMenu {
            Button("Apri") { controller.open(row) }
            Button("Duplica") { controller.duplicateRow(row) }
            Button("Elimina", role: .destructive) { controller.deleteRow(row) }
        }
    }
}

// MARK: - Timeline e grafico

struct ChartLayoutView: View {
    let controller: DatabaseController

    var body: some View {
        if controller.activeView.layout == .timeline { TimelineBody(controller: controller) } else { ChartBody(controller: controller) }
    }
}

struct ChartBody: View {
    let controller: DatabaseController

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let groups = resolver.groups(controller.rows, by: view.groupBy, view: view) ?? []
        let data = groups.map { (title: $0.title, count: $0.rows.count, color: $0.color) }
        VStack(alignment: .leading) {
            if data.isEmpty {
                Text("Scegli una proprietà per raggruppare il grafico (Impostazioni vista).")
                    .font(.system(size: 13)).foregroundStyle(Theme.tertiaryText).padding()
            } else {
                Chart {
                    ForEach(data, id: \.title) { item in
                        switch view.chartType {
                        case "donut": SectorMark(angle: .value("Pagine", item.count), innerRadius: .ratio(0.55)).foregroundStyle(by: .value("Gruppo", item.title))
                        case "line": LineMark(x: .value("Gruppo", item.title), y: .value("Pagine", item.count)).symbol(.circle)
                        default: BarMark(x: .value("Gruppo", item.title), y: .value("Pagine", item.count)).foregroundStyle(OptionColor.dot(item.color))
                        }
                    }
                }
                .frame(height: 280).padding(8)
            }
        }
    }
}

struct TimelineBody: View {
    let controller: DatabaseController
    private let dayWidth: CGFloat = 34

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let start = controller.timelineStart
        let cal = Calendar.current
        let dateProp = resolver.schema.property(view.dateProperty)
        let days = (0..<42).map { cal.date(byAdding: .day, value: $0, to: start)! }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { controller.timelineStart = cal.date(byAdding: .day, value: -14, to: start)! } label: { Image(systemName: "chevron.left") }.buttonStyle(.plain)
                Button("Oggi") { controller.timelineStart = cal.date(byAdding: .day, value: -7, to: cal.startOfDay(for: Date()))! }.buttonStyle(.plain)
                Button { controller.timelineStart = cal.date(byAdding: .day, value: 14, to: start)! } label: { Image(systemName: "chevron.right") }.buttonStyle(.plain)
            }.font(.system(size: 13)).foregroundStyle(Theme.secondaryText).padding(.vertical, 4)
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(days, id: \.self) { d in
                            Text(d.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "it_IT"))))
                                .font(.system(size: 10)).foregroundStyle(cal.isDateInToday(d) ? Color.red : Theme.tertiaryText)
                                .frame(width: dayWidth, height: 24)
                        }
                    }
                    ForEach(controller.rows, id: \.id) { row in
                        ZStack(alignment: .leading) {
                            Color.clear.frame(width: dayWidth * 42, height: 30)
                            if let p = dateProp, case .date(let s, let e, _) = resolver.value(row, p) {
                                let offset = cal.dateComponents([.day], from: start, to: cal.startOfDay(for: s)).day ?? 0
                                let length = max(1, (cal.dateComponents([.day], from: cal.startOfDay(for: s), to: cal.startOfDay(for: e ?? s)).day ?? 0) + 1)
                                Text(row.displayTitle).font(.system(size: 12)).foregroundStyle(OptionColor.text).lineLimit(1)
                                    .padding(.horizontal, 6).frame(width: CGFloat(length) * dayWidth - 2, height: 24, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(OptionColor.background("blue")))
                                    .offset(x: CGFloat(offset) * dayWidth)
                                    .onTapGesture { controller.open(row) }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Modulo

/// Vista Modulo come in Notion: un campo per ogni proprietà visibile, "Invia" crea una pagina nel database.
struct FormLayoutView: View {
    let controller: DatabaseController
    @State private var title = ""
    @State private var values: [String: PropertyValue] = [:]
    @State private var sent = false

    private var fields: [PropertyDef] {
        controller.resolver.visibleProperties(controller.activeView)
            .filter { !$0.type.isComputed && $0.type != .title && ![.relation, .files, .person].contains($0.type) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if sent {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Risposta inviata").font(.system(size: 14, weight: .semibold))
                        Text("È stata aggiunta una pagina al database.").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                    }
                    Spacer()
                    Button("Compila di nuovo") { sent = false }.buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
            } else {
                field(controller.schema.titleProperty.name, required: true) {
                    TextField("La tua risposta", text: $title).textFieldStyle(.plain)
                }
                ForEach(fields) { p in field(p.name) { input(for: p) } }
                HStack {
                    Spacer()
                    Button("Cancella") { title = ""; values = [:] }.buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
                    Button("Invia") { submit() }
                        .buttonStyle(.glassProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
        .padding(.vertical, 12)
    }

    private func field<Content: View>(_ label: String, required: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                Text(label).font(.system(size: 13, weight: .semibold))
                if required { Text("*").foregroundStyle(.red) }
            }
            content()
                .font(.system(size: 13))
                .padding(.horizontal, 10).frame(minHeight: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
        }
    }

    @ViewBuilder private func input(for p: PropertyDef) -> some View {
        let binding = Binding(get: { values[p.id] ?? PropertyValue() }, set: { values[p.id] = $0 })
        switch p.type {
        case .number:
            TextField("0", text: Binding(get: { binding.wrappedValue.number.map { String($0) } ?? "" },
                                         set: { binding.wrappedValue.number = Double($0.replacingOccurrences(of: ",", with: ".")) }))
                .textFieldStyle(.plain)
        case .checkbox:
            Toggle("Sì", isOn: Binding(get: { binding.wrappedValue.bool ?? false }, set: { binding.wrappedValue.bool = $0 }))
                .toggleStyle(.switch).controlSize(.small).frame(maxWidth: .infinity, alignment: .leading)
        case .select, .status:
            Picker("", selection: Binding(get: { binding.wrappedValue.options?.first ?? "" },
                                          set: { binding.wrappedValue.options = $0.isEmpty ? nil : [$0] })) {
                Text("Scegli…").tag("")
                ForEach(p.options) { Text($0.name).tag($0.id) }
            }
            .labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
        case .multiSelect:
            FormOptionChips(options: p.options, selected: binding.wrappedValue.options ?? []) { id in
                var list = binding.wrappedValue.options ?? []
                if list.contains(id) { list.removeAll { $0 == id } } else { list.append(id) }
                binding.wrappedValue.options = list
            }
            .padding(.vertical, 6)
        case .date:
            DatePicker("", selection: Binding(get: { binding.wrappedValue.date ?? Date() }, set: { binding.wrappedValue.date = $0 }),
                       displayedComponents: .date)
                .labelsHidden().datePickerStyle(.field).frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.locale, Locale(identifier: "it_IT"))
        default:
            TextField(p.type == .url ? "https://…" : p.type == .email ? "nome@esempio.it" : "La tua risposta",
                      text: Binding(get: { binding.wrappedValue.text ?? "" }, set: { binding.wrappedValue.text = $0.isEmpty ? nil : $0 }))
                .textFieldStyle(.plain)
        }
    }

    private func submit() {
        let clean = values.filter { !$0.value.isEmpty }
        controller.addRow(title: title.trimmingCharacters(in: .whitespaces), values: clean)
        title = ""
        values = [:]
        withAnimation { sent = true }
    }
}

/// Opzioni di una selezione multipla come pillole da accendere e spegnere.
struct FormOptionChips: View {
    let options: [SelectOption]
    let selected: [String]
    let toggle: (String) -> Void

    var body: some View {
        SidebarChipFlow(spacing: 6) {
            ForEach(options) { option in
                Button { toggle(option.id) } label: {
                    OptionChip(option: option, isStatus: false)
                        .overlay(alignment: .topTrailing) {
                            if selected.contains(option.id) {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 10)).foregroundStyle(Theme.accent).offset(x: 4, y: -4)
                            }
                        }
                        .opacity(selected.contains(option.id) ? 1 : 0.55)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
#endif
