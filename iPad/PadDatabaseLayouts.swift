import Charts
import EventKit
import SwiftUI
import UIKit

// MARK: - Scheda (bacheca, galleria)

struct PadRowCard: View {
    @Environment(\.databaseIsInline) private var isInline
    let controller: DatabaseController
    let row: Page
    var showCover = false

    var body: some View {
        let view = controller.activeView
        let props = controller.resolver.visibleProperties(view).filter { $0.type != .title && $0.id != view.groupBy }
        VStack(alignment: .leading, spacing: 0) {
            if showCover { PadCardCover(row: row) }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if !row.icon.isEmpty { PadIcon(icon: row.icon) }
                    Text(row.title.isEmpty ? "Senza titolo" : row.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(row.title.isEmpty ? .tertiary : .primary)
                        .lineLimit(3)
                }
                // Prima i valori scritti, poi le etichette tutte insieme.
                let filled = props.filter { !controller.resolver.value(row, $0).isEmpty }
                // Dentro una pagina restano una sotto l'altra come sempre: la scheda non cambia altezza.
                ForEach(isInline ? filled : filled.filter { !$0.type.isLabel }) { property in
                    PadCellValue(row: row, property: property, controller: controller, wrap: true, size: isInline ? 14 : 15, quiet: true)
                }
                let labels = isInline ? [] : filled.filter(\.type.isLabel)
                if !labels.isEmpty {
                    PadWrapLayout(spacing: 5) {
                        ForEach(labels) { PadCellValue(row: row, property: $0, controller: controller, wrap: true, size: 15) }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
        .clipShape(.rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(.separator), lineWidth: 0.5))
        .contentShape(.rect(cornerRadius: 14))
        .onTapGesture { controller.open(row) }
        .draggable(row.id.uuidString)
        .contextMenu { PadRowMenu(controller: controller, row: row) }
    }
}

/// Copertina della scheda: copertina della pagina, prima immagine o inizio del testo, come sul Mac.
struct PadCardCover: View {
    let row: Page
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(row.sortedBlocks.map(\.text).first { !$0.isEmpty } ?? "")
                    .font(.caption).foregroundStyle(.tertiary).lineLimit(5)
                    .padding(10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Color(.quaternarySystemFill))
            }
        }
        .frame(height: 120)
        .frame(maxWidth: .infinity)
        .clipped()
        .task(id: row.id) {
            let data = row.coverData ?? row.sortedBlocks.first(where: { $0.kind == .image && $0.fileData != nil })?.fileData
            guard let data else { return }
            let key = ("cover-" + row.id.uuidString) as NSString
            if let cached = PadImageCache.shared.object(forKey: key) { image = cached; return }
            let small = await Task.detached(priority: .utility) { PadImageCache.downsample(data, maxPixel: 700) }.value
            if let small { PadImageCache.shared.setObject(small, forKey: key) }
            image = small
        }
    }
}

// MARK: - Bacheca

struct PadBoardLayout: View {
    let controller: DatabaseController
    @Environment(\.databaseIsInline) private var isInline
    @State private var available: CGFloat = 0

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let property = resolver.schema.property(view.groupBy)
        let subProperty = resolver.schema.property(view.subGroupBy)
        if let all = resolver.groups(controller.rows, by: view.groupBy, view: view) {
            let groups = all.filter { !view.hiddenGroups.contains($0.id) && !(view.hideEmptyGroups && $0.rows.isEmpty) }
            let width = isInline ? 264 : boardColumnWidth(available: available, count: groups.count, spacing: 16)
            ScrollView(.horizontal) {
                if let subProperty, let subgroups = resolver.groups(controller.rows, by: subProperty.id, view: view) {
                    // Sottogruppi come sul Mac: una fascia per ogni valore, con le colonne dentro.
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(subgroups.filter { !(view.hideEmptyGroups && $0.rows.isEmpty) }) { sub in
                            PadBoardSwimlane(controller: controller, sub: sub, subProperty: subProperty, property: property, width: width)
                        }
                    }
                    .padding(.vertical, 8)
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(groups) { group in
                            PadBoardColumn(controller: controller, group: group, property: property, width: width)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
        } else {
            PadLayoutHint(text: "Scegli una proprietà per raggruppare la bacheca.", controller: controller)
        }
    }
}

/// Fascia di un sottogruppo nella bacheca: si chiude e si apre col tocco sul titolo.
struct PadBoardSwimlane: View {
    let controller: DatabaseController
    let sub: DatabaseResolver.Group
    let subProperty: PropertyDef
    let property: PropertyDef?
    let width: CGFloat
    @State private var collapsed = false

    var body: some View {
        let view = controller.activeView
        let columns = controller.resolver.groups(sub.rows, by: view.groupBy, view: view) ?? []
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.snappy(duration: 0.2)) { collapsed.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right").font(.footnote.weight(.bold))
                        .rotationEffect(.degrees(collapsed ? 0 : 90)).foregroundStyle(.tertiary)
                    GroupTitle(title: sub.title, color: sub.color.map { PadOptionColor.dot($0) }, count: sub.rows.count)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !collapsed {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(columns.filter { !view.hiddenGroups.contains($0.id) && !(view.hideEmptyGroups && $0.rows.isEmpty) }) { group in
                        PadBoardColumn(controller: controller, group: group, property: property, width: width,
                                       extra: sub.assign.map { (subProperty, $0) })
                    }
                }
            }
            Divider()
        }
    }
}

struct PadBoardColumn: View {
    let controller: DatabaseController
    let group: DatabaseResolver.Group
    let property: PropertyDef?
    let width: CGFloat
    /// Valore del sottogruppo da dare alle pagine nuove o trascinate qui.
    var extra: (PropertyDef, PropertyValue)? = nil
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                GroupTitle(title: group.title, color: group.color.map { PadOptionColor.dot($0) }, count: group.rows.count)
                Spacer()
            }
            .frame(minHeight: 32)
            ForEach(group.rows, id: \.id) { row in PadRowCard(controller: controller, row: row) }
            if !controller.schema.isLocked {
                Button(action: add) {
                    Label("Nuovo", systemImage: "plus")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .frame(width: width)
        .background { RoundedRectangle(cornerRadius: 16).fill(targeted ? Look.selection : .clear).padding(-7) }
        // Si trascina una scheda in un'altra colonna, come sul Mac.
        .dropDestination(for: String.self) { items, _ in
            guard let text = items.first, let id = UUID(uuidString: text),
                  let row = controller.workspace.page(with: id), let property, let assign = group.assign else { return false }
            var value = assign
            if property.type == .multiSelect, let option = assign.options?.first {
                var current = controller.stored(row, property.id)
                current.options = (current.options ?? []) + [option].filter { !(current.options ?? []).contains($0) }
                value = current
            }
            controller.setValue(value, row: row, property: property.id)
            if let (p, v) = extra { controller.setValue(v, row: row, property: p.id) }
            return true
        } isTargeted: { targeted = $0 }
    }

    private func add() {
        var values: [String: PropertyValue] = [:]
        if let property, let assign = group.assign { values[property.id] = assign }
        if let (p, v) = extra { values[p.id] = v }
        controller.addRow(values: values, open: true)
    }
}

// MARK: - Elenco

struct PadListLayout: View {
    let controller: DatabaseController

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let props = resolver.visibleProperties(view).filter { $0.type != .title }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(controller.rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { Divider().padding(.leading, 40) }
                Button { controller.open(row) } label: {
                    HStack(spacing: 10) {
                        PadIcon(icon: row.icon).frame(width: 24)
                        Text(row.title.isEmpty ? "Senza titolo" : row.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(row.title.isEmpty ? .tertiary : .primary)
                            .lineLimit(1)
                        Spacer(minLength: 12)
                        ForEach(props) { property in
                            if !resolver.value(row, property).isEmpty {
                                PadCellValue(row: row, property: property, controller: controller, size: 15, quiet: !property.type.isLabel).fixedSize()
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { PadRowMenu(controller: controller, row: row) }
            }
            PadAddRowLine(controller: controller)
        }
    }
}

struct PadAddRowLine: View {
    let controller: DatabaseController

    var body: some View {
        if !controller.schema.isLocked {
            Button { controller.addRow(open: true) } label: {
                Label("Nuovo", systemImage: "plus")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Galleria

struct PadGalleryLayout: View {
    let controller: DatabaseController

    var body: some View {
        let size: CGFloat = controller.activeView.cardSize == "small" ? 180 : (controller.activeView.cardSize == "large" ? 320 : 240)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size), spacing: 14, alignment: .top)], spacing: 14) {
            ForEach(controller.rows, id: \.id) { row in PadRowCard(controller: controller, row: row, showCover: true) }
            if !controller.schema.isLocked {
                Button { controller.addRow(open: true) } label: {
                    Label("Nuovo", systemImage: "plus")
                        .font(.body.weight(.medium)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 170)
                        .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(.separator), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Calendario

/// Mese come in Calendario: nome grande, frecce e "Oggi"; le pagine sono strisce colorate nei giorni.
struct PadCalendarLayout: View {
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

    private var cal: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.locale = Locale(identifier: "it_IT")
        return calendar
    }

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let month = controller.calendarMonth
        let days = gridDays(month)
        let dateProperty = resolver.schema.property(view.dateProperty)
        let rows = controller.rows
        let events = showApple && apple.canRead ? apple.events(from: days.first!, to: cal.date(byAdding: .day, value: 1, to: days.last!)!) : []
        VStack(spacing: 0) {
            HStack {
                MonthTitle(month: month)
                Spacer()
                Menu {
                    Toggle(isOn: Binding(get: { showApple }, set: { _ in toggleShow() })) {
                        Label("Mostra eventi di Calendario", systemImage: "calendar")
                    }
                    Toggle(isOn: Binding(get: { syncApple }, set: { _ in toggleSync() })) {
                        Label("Copia le pagine in Calendario", systemImage: "arrow.triangle.2.circlepath")
                    }
                    Divider()
                    Button { apple.openCalendarApp(at: month) } label: { Label("Apri Calendario", systemImage: "arrow.up.forward.app") }
                } label: {
                    // Se non c'è posto per il nome resta l'icona: il mese non va mai a capo.
                    let symbol = showApple || syncApple ? "calendar.badge.checkmark" : "calendar"
                    ViewThatFits(in: .horizontal) {
                        ViewTabLabel(name: "Calendario di Apple", symbol: symbol, isActive: showApple || syncApple).fixedSize()
                        ToolbarIcon(symbol: symbol, isActive: showApple || syncApple)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Calendario di Apple")
                ControlGroup {
                    Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    Button("Oggi") { controller.calendarMonth = cal.date(from: cal.dateComponents([.year, .month], from: Date()))! }
                    Button { shift(1) } label: { Image(systemName: "chevron.right") }
                }
                .controlSize(.large)
                .fixedSize()
            }
            .padding(.vertical, 12)
            .padding(.bottom, 3)
            if (showApple || syncApple) && !apple.canRead {
                HStack(spacing: 10) {
                    Image(systemName: "lock.fill").foregroundStyle(.secondary)
                    Text(apple.status == .notDetermined ? "ArqPad deve poter leggere Calendario." : "L'accesso a Calendario è disattivato. Puoi attivarlo in Impostazioni → App → ArqPad → Calendari.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    if apple.status == .notDetermined {
                        Button("Consenti…") { Task { _ = await apple.requestAccess() } }.buttonStyle(.glass)
                    } else {
                        Button("Apri Impostazioni") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }.buttonStyle(.glass)
                    }
                }
                .padding(12)
                .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 14))
                .padding(.bottom, 8)
            }
            if dateProperty == nil {
                PadLayoutHint(text: "Scegli la proprietà data del calendario.", controller: controller)
            }
            HStack(spacing: 0) {
                ForEach(["lun", "mar", "mer", "gio", "ven", "sab", "dom"], id: \.self) { day in
                    Text(day).font(Look.sideHeader).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 10)
                }
            }
            .padding(.bottom, 6)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                ForEach(days, id: \.self) { day in
                    let items = rows.filter { row in
                        guard let property = dateProperty, case .date(let date, let end, _) = resolver.value(row, property) else { return false }
                        let start = cal.startOfDay(for: date)
                        let last = cal.startOfDay(for: end ?? date)
                        return cal.startOfDay(for: day) >= start && cal.startOfDay(for: day) <= last
                    }
                    let dayEvents = events.filter { event in
                        let start = cal.startOfDay(for: event.startDate)
                        let last = cal.startOfDay(for: event.isAllDay ? event.endDate : event.endDate.addingTimeInterval(-1))
                        return cal.startOfDay(for: day) >= start && cal.startOfDay(for: day) <= max(start, last)
                    }
                    PadDayCell(day: day, inMonth: cal.isDate(day, equalTo: month, toGranularity: .month),
                               items: items, events: dayEvents, controller: controller, dateProperty: dateProperty)
                }
            }
            .clipShape(.rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(.separator), lineWidth: 0.5))
        }
        // Scorrendo di lato si cambia mese.
        .gesture(DragGesture(minimumDistance: 40).onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) * 2 else { return }
            withAnimation(.snappy) { shift(value.translation.width < 0 ? 1 : -1) }
        })
        // Copia in Calendario solo quando cambia qualcosa nelle pagine con una data.
        .task(id: syncSignature(rows, dateProperty)) {
            guard syncApple, apple.canRead else { return }
            apple.sync(syncItems(rows, dateProperty), scope: Set(rows.map(\.id)))
        }
    }

    private func toggleShow() {
        showApple.toggle()
        if showApple { Task { _ = await apple.requestAccess() } }
    }

    private func toggleSync() {
        syncApple.toggle()
        let rows = controller.rows
        let property = controller.resolver.schema.property(controller.activeView.dateProperty)
        if syncApple {
            Task {
                if await apple.requestAccess() { apple.sync(syncItems(rows, property), scope: Set(rows.map(\.id))) }
            }
        } else if apple.canRead {
            // Toglie da Calendario gli eventi copiati da questo database.
            apple.sync([], scope: Set(rows.map(\.id)))
        }
    }

    private func syncItems(_ rows: [Page], _ property: PropertyDef?) -> [AppleCalendar.Item] {
        guard let property else { return [] }
        return rows.compactMap { row in
            guard case .date(let start, let end, let time) = controller.resolver.value(row, property) else { return nil }
            return AppleCalendar.Item(id: row.id, title: row.title, start: start, end: end, allDay: !time)
        }
    }

    private func syncSignature(_ rows: [Page], _ property: PropertyDef?) -> String {
        guard syncApple else { return "off" }
        return syncItems(rows, property).map { "\($0.id)\($0.title)\($0.start.timeIntervalSince1970)\($0.end?.timeIntervalSince1970 ?? 0)" }.joined()
    }

    private func shift(_ months: Int) {
        controller.calendarMonth = cal.date(byAdding: .month, value: months, to: controller.calendarMonth)!
    }

    private func gridDays(_ month: Date) -> [Date] {
        let first = cal.date(from: cal.dateComponents([.year, .month], from: month))!
        let weekday = (cal.component(.weekday, from: first) + 5) % 7
        let start = cal.date(byAdding: .day, value: -weekday, to: first)!
        let count = cal.range(of: .day, in: .month, for: first)!.count
        let weeks = Int(ceil(Double(weekday + count) / 7))
        return (0..<(weeks * 7)).map { cal.date(byAdding: .day, value: $0, to: start)! }
    }
}

struct PadDayCell: View {
    let day: Date
    let inMonth: Bool
    let items: [Page]
    var events: [EKEvent] = []
    let controller: DatabaseController
    let dateProperty: PropertyDef?
    @State private var targeted = false

    private let limit = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Spacer()
                DayNumber(day: day, inMonth: inMonth)
            }
            ForEach(items.prefix(limit), id: \.id) { row in
                PadCalendarChip(controller: controller, row: row, dateProperty: dateProperty)
            }
            ForEach(events.prefix(max(0, limit - items.count)), id: \.eventIdentifier) { event in
                PadAppleEventChip(event: event)
            }
            if items.count + events.count > limit {
                Text("+\(items.count + events.count - limit) altri").font(.caption2.weight(.medium)).foregroundStyle(.tertiary).padding(.leading, 5)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(minHeight: 112, alignment: .topLeading)
        .background(targeted ? Look.accent.opacity(0.2) : (inMonth ? .clear : Color(.quaternarySystemFill).opacity(0.5)))
        .overlay(Rectangle().stroke(Color(.separator).opacity(0.7), lineWidth: 0.5))
        .contentShape(Rectangle())
        // Doppio tocco su un giorno: nuova pagina in quella data, come il doppio clic sul Mac.
        .onTapGesture(count: 2) {
            guard let property = dateProperty, !controller.schema.isLocked else { return }
            controller.addRow(values: [property.id: PropertyValue(date: day)], open: true)
        }
        .dropDestination(for: String.self) { items, _ in
            guard let text = items.first, let id = UUID(uuidString: text), let row = controller.workspace.page(with: id),
                  let property = dateProperty else { return false }
            var value = controller.stored(row, property.id)
            var target = day
            if let old = value.date {
                let time = Calendar.current.dateComponents([.hour, .minute], from: old)
                target = Calendar.current.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day) ?? day
                if let end = value.end { value.end = target.addingTimeInterval(end.timeIntervalSince(old)) }
            }
            value.date = target
            controller.setValue(value, row: row, property: property.id)
            return true
        } isTargeted: { targeted = $0 }
    }
}

struct PadCalendarChip: View {
    let controller: DatabaseController
    let row: Page
    let dateProperty: PropertyDef?

    var body: some View {
        Text(row.title.isEmpty ? "Senza titolo" : row.title)
            .font(.caption.weight(.medium))
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 7).padding(.trailing, 4).padding(.vertical, 3)
            .background(Look.accent.opacity(0.22), in: .rect(cornerRadius: 5))
            .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 1).fill(Look.accent).frame(width: 2).padding(.vertical, 2) }
            .contentShape(Rectangle())
            .onTapGesture { controller.open(row) }
            .draggable(row.id.uuidString)
            .contextMenu { PadRowMenu(controller: controller, row: row) }
    }
}

/// Evento di Calendario nel mese: pallino del colore del calendario, titolo e ora; col tocco i dettagli.
struct PadAppleEventChip: View {
    let event: EKEvent
    @State private var showing = false

    var body: some View {
        let color = Color(cgColor: event.calendar.cgColor)
        Button { showing = true } label: {
            HStack(spacing: 4) {
                if !event.isAllDay { Circle().fill(color).frame(width: 7, height: 7) }
                Text(event.title ?? "").font(.caption.weight(event.isAllDay ? .medium : .regular))
                    .foregroundStyle(event.isAllDay ? color : .primary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5).padding(.vertical, 3)
            .background(event.isAllDay ? color.opacity(0.2) : .clear, in: .rect(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title ?? "").font(.headline)
                        Text(event.calendar.title).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Label(when, systemImage: "clock").font(.subheadline)
                if let place = event.location, !place.isEmpty {
                    Label(place, systemImage: "mappin.and.ellipse").font(.subheadline).lineLimit(2)
                }
                if let notes = event.notes, !notes.isEmpty {
                    Text(notes).font(.subheadline).foregroundStyle(.secondary).lineLimit(4)
                }
                Button("Apri in Calendario") { AppleCalendar.shared.openCalendarApp(at: event.startDate); showing = false }
                    .buttonStyle(.glass).controlSize(.large)
            }
            .padding(16).frame(width: 300, alignment: .leading)
            .presentationCompactAdaptation(.popover)
        }
    }

    private var when: String {
        let day = event.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "it_IT")))
        if event.isAllDay { return day + ", tutto il giorno" }
        return day + ", " + event.startDate.formatted(date: .omitted, time: .shortened) + " – " + event.endDate.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - Linea temporale

struct PadTimelineLayout: View {
    let controller: DatabaseController
    private let dayWidth: CGFloat = 40

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let start = controller.timelineStart
        let cal = Calendar.current
        let dateProperty = resolver.schema.property(view.dateProperty)
        let days = (0..<42).map { cal.date(byAdding: .day, value: $0, to: start)! }
        VStack(alignment: .leading, spacing: 8) {
            ControlGroup {
                Button { controller.timelineStart = cal.date(byAdding: .day, value: -14, to: start)! } label: { Image(systemName: "chevron.left") }
                Button("Oggi") { controller.timelineStart = cal.date(byAdding: .day, value: -7, to: cal.startOfDay(for: Date()))! }
                Button { controller.timelineStart = cal.date(byAdding: .day, value: 14, to: start)! } label: { Image(systemName: "chevron.right") }
            }
            .controlSize(.large)
            .fixedSize()
            if dateProperty == nil {
                PadLayoutHint(text: "Scegli la proprietà data della linea temporale.", controller: controller)
            }
            ScrollView(.horizontal) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 0) {
                        ForEach(days, id: \.self) { day in
                            Text(day.formatted(.dateTime.day().month(.abbreviated).locale(Locale(identifier: "it_IT"))))
                                .font(.caption2.weight(cal.isDateInToday(day) ? .bold : .regular))
                                .foregroundStyle(cal.isDateInToday(day) ? .primary : .secondary)
                                .frame(width: dayWidth, height: 28)
                        }
                    }
                    ForEach(controller.rows, id: \.id) { row in
                        ZStack(alignment: .leading) {
                            Color.clear.frame(width: dayWidth * 42, height: 40)
                            if let property = dateProperty, case .date(let s, let e, _) = resolver.value(row, property) {
                                let offset = cal.dateComponents([.day], from: start, to: cal.startOfDay(for: s)).day ?? 0
                                let length = max(1, (cal.dateComponents([.day], from: cal.startOfDay(for: s), to: cal.startOfDay(for: e ?? s)).day ?? 0) + 1)
                                Text(row.displayTitle)
                                    .font(.subheadline).lineLimit(1)
                                    .padding(.horizontal, 8)
                                    .frame(width: CGFloat(length) * dayWidth - 2, height: 34, alignment: .leading)
                                    .background(PadOptionColor.background("blue"), in: .rect(cornerRadius: 8))
                                    .offset(x: CGFloat(offset) * dayWidth)
                                    .onTapGesture { controller.open(row) }
                                    .contextMenu { PadRowMenu(controller: controller, row: row) }
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Grafico

struct PadChartLayout: View {
    let controller: DatabaseController

    var body: some View {
        let view = controller.activeView
        let groups = controller.resolver.groups(controller.rows, by: view.groupBy, view: view) ?? []
        let data = groups.map { (title: $0.title, count: $0.rows.count, color: $0.color) }
        if data.isEmpty {
            PadLayoutHint(text: "Scegli una proprietà per raggruppare il grafico.", controller: controller)
        } else {
            Chart {
                ForEach(data, id: \.title) { item in
                    switch view.chartType {
                    case "donut":
                        SectorMark(angle: .value("Pagine", item.count), innerRadius: .ratio(0.55))
                            .foregroundStyle(by: .value("Gruppo", item.title))
                    case "line":
                        LineMark(x: .value("Gruppo", item.title), y: .value("Pagine", item.count)).symbol(.circle)
                    default:
                        BarMark(x: .value("Gruppo", item.title), y: .value("Pagine", item.count))
                            .foregroundStyle(view.chartColorful ? PadOptionColor.dot(item.color) : Look.accent)
                    }
                }
            }
            .frame(height: 320)
            .padding(8)
        }
    }
}

// MARK: - Modulo

struct PadFormLayout: View {
    let controller: DatabaseController
    @State private var title = ""
    @State private var values: [String: PropertyValue] = [:]
    @State private var sent = false

    private var fields: [PropertyDef] {
        controller.resolver.visibleProperties(controller.activeView)
            .filter { !$0.type.isComputed && $0.type != .title && ![.relation, .files, .person].contains($0.type) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if sent {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Risposta inviata").font(.headline)
                        Text("È stata aggiunta una pagina al database.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Compila di nuovo") { sent = false }.buttonStyle(.glass)
                }
                .padding(16)
                .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 16))
            } else {
                field(controller.schema.titleProperty.name, required: true) {
                    TextField("La tua risposta", text: $title)
                }
                ForEach(fields) { property in field(property.name) { input(for: property) } }
                HStack {
                    Spacer()
                    Button("Cancella") { title = ""; values = [:] }.buttonStyle(.glass)
                    Button("Invia", action: submit)
                        .buttonStyle(.glassProminent)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .controlSize(.large)
            }
        }
        .frame(maxWidth: 600, alignment: .leading)
        .padding(.vertical, 12)
    }

    private func field<Content: View>(_ label: String, required: Bool = false, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 2) {
                Text(label).font(.subheadline.weight(.semibold))
                if required { Text("*").foregroundStyle(.red) }
            }
            content()
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 12))
        }
    }

    @ViewBuilder private func input(for property: PropertyDef) -> some View {
        let binding = Binding(get: { values[property.id] ?? PropertyValue() }, set: { values[property.id] = $0 })
        switch property.type {
        case .number:
            TextField("0", text: Binding(get: { binding.wrappedValue.number.map { String($0) } ?? "" },
                                         set: { binding.wrappedValue.number = Double($0.replacingOccurrences(of: ",", with: ".")) }))
                .keyboardType(.decimalPad)
        case .checkbox:
            Toggle("Sì", isOn: Binding(get: { binding.wrappedValue.bool ?? false }, set: { binding.wrappedValue.bool = $0 }))
        case .select, .status:
            Picker("Scegli", selection: Binding(get: { binding.wrappedValue.options?.first ?? "" },
                                                set: { binding.wrappedValue.options = $0.isEmpty ? nil : [$0] })) {
                Text("Scegli…").tag("")
                ForEach(property.options) { Text($0.name).tag($0.id) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .multiSelect:
            PadWrapLayout(spacing: 6) {
                ForEach(property.options) { option in
                    let on = (binding.wrappedValue.options ?? []).contains(option.id)
                    Button {
                        var list = binding.wrappedValue.options ?? []
                        if on { list.removeAll { $0 == option.id } } else { list.append(option.id) }
                        binding.wrappedValue.options = list
                    } label: {
                        PadOptionChip(option: option)
                            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(on ? Look.accent : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 8)
        case .date:
            DatePicker("Data", selection: Binding(get: { binding.wrappedValue.date ?? Date() }, set: { binding.wrappedValue.date = $0 }),
                       displayedComponents: .date)
        default:
            TextField(property.type == .url ? "https://…" : property.type == .email ? "nome@esempio.it" : "La tua risposta",
                      text: Binding(get: { binding.wrappedValue.text ?? "" }, set: { binding.wrappedValue.text = $0.isEmpty ? nil : $0 }))
        }
    }

    private func submit() {
        controller.addRow(title: title.trimmingCharacters(in: .whitespaces), values: values.filter { !$0.value.isEmpty })
        title = ""
        values = [:]
        withAnimation { sent = true }
    }
}

/// Messaggio quando la vista ha bisogno di un'impostazione, con il pulsante per aprirla.
struct PadLayoutHint: View {
    let text: String
    let controller: DatabaseController

    var body: some View {
        HStack(spacing: 12) {
            Text(text).foregroundStyle(.secondary)
            Button("Impostazioni vista") { controller.showSettings = true }.buttonStyle(.glass)
        }
        .padding(.vertical, 16)
    }
}
