#if os(macOS)
import AppKit
import SwiftUI

// MARK: - Colori delle opzioni (etichette)

enum OptionColor {
    static let ids = ["default", "gray", "brown", "orange", "yellow", "green", "blue", "purple", "pink", "red"]

    static func name(_ id: String) -> String {
        id == "default" ? "Predefinito" : (TextColorOption.all.first { $0.id == id }?.label ?? id)
    }

    static func background(_ id: String?) -> Color {
        let c: PlatformColor = TextColorOption.all.first { $0.id == id }?.highlight ?? .quaternarySystemFill
        return Color(c)
    }

    static func dot(_ id: String?) -> Color {
        if let option = TextColorOption.all.first(where: { $0.id == id }) { return Color(option.text) }
        return Theme.secondaryText
    }

    static let text = Color(nsColor: .labelColor)
}

struct OptionChip: View {
    let option: SelectOption
    var isStatus = false
    var size: CGFloat = 13

    var body: some View {
        HStack(spacing: 5) {
            if isStatus {
                Circle().fill(OptionColor.dot(option.color)).frame(width: 7, height: 7)
            }
            Text(option.name.isEmpty ? " " : option.name)
                .lineLimit(1)
        }
        .font(.system(size: size))
        .foregroundStyle(OptionColor.text)
        .padding(.horizontal, 7)
        .frame(height: size + 7)
        .background(RoundedRectangle(cornerRadius: isStatus ? 10 : 6, style: .continuous).fill(OptionColor.background(option.color)))
    }
}

// MARK: - Valore in sola lettura (celle, schede, elenco)

struct CellValueView: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    var wrap = false
    var size: CGFloat = 14
    /// Nelle schede e negli elenchi i valori scritti sono in grigio: risalta il titolo.
    var quiet = false

    var body: some View {
        let resolver = controller.resolver
        let value = resolver.value(row, property)
        content(value, resolver: resolver)
    }

    @ViewBuilder
    private func content(_ value: CellValue, resolver: DatabaseResolver) -> some View {
        switch value {
        case .options(let options):
            FlowChips(options: options, isStatus: property.type == .status, wrap: wrap, size: size - 1)
        case .bool(let b) where property.type == .checkbox:
            CheckboxCell(isOn: b) {
                controller.setValue(PropertyValue(bool: !b), row: row, property: property.id)
            }
        case .pages(let ids):
            HStack(spacing: 6) {
                ForEach(ids, id: \.self) { id in
                    if let page = controller.workspace.page(with: id) {
                        HStack(spacing: 3) {
                            IconView(page.icon).font(.system(size: size - 2))
                            Text(page.displayTitle).underline(color: Theme.divider).lineLimit(1)
                        }
                        .font(.system(size: size))
                        .foregroundStyle(Theme.text)
                    }
                }
            }
        case .list(let items) where property.type == .files:
            HStack(spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    let s = resolver.display(item, nil)
                    Text(URL(string: s)?.lastPathComponent ?? s)
                        .font(.system(size: size - 1))
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.chip))
                }
            }
        default:
            let text = resolver.display(value, property)
            Text(text)
                .font(.system(size: size))
                .foregroundStyle(quiet ? Theme.secondaryText : Theme.text)
                .underline(isLink && !text.isEmpty, color: Theme.tertiaryText)
                .lineLimit(wrap ? nil : 1)
                .multilineTextAlignment(property.type == .number ? .trailing : .leading)
                .frame(maxWidth: .infinity, alignment: property.type == .number ? .trailing : .leading)
        }
    }

    private var isLink: Bool { [.url, .email, .phone].contains(property.type) }
}

struct FlowChips: View {
    let options: [SelectOption]
    var isStatus = false
    var wrap = false
    var size: CGFloat = 13

    var body: some View {
        if wrap {
            WrapLayout(spacing: 4) {
                ForEach(options) { OptionChip(option: $0, isStatus: isStatus, size: size) }
            }
        } else {
            HStack(spacing: 4) {
                ForEach(options) { OptionChip(option: $0, isStatus: isStatus, size: size) }
            }
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
    }
}

struct CheckboxCell: View {
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isOn ? Theme.accent : .clear)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isOn ? Theme.accent : Theme.secondaryText, lineWidth: 1.5)
                if isOn {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                }
            }
            .frame(width: 16, height: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Disposizione che va a capo (per le etichette).
struct WrapLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += line + spacing; line = 0 }
            x += size.width + spacing
            maxX = max(maxX, x)
            line = max(line, size.height)
        }
        return CGSize(width: min(width, maxX), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}

// MARK: - Editor di un valore (popover)

struct ValueEditor: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    var dismiss: () -> Void = {}

    var body: some View {
        Group {
            switch property.type {
            case .select, .multiSelect, .status:
                OptionPicker(row: row, property: property, controller: controller, dismiss: dismiss)
            case .date:
                DateValueEditor(row: row, property: property, controller: controller)
            case .relation:
                RelationEditor(row: row, property: property, controller: controller)
            case .files:
                FilesEditor(row: row, property: property, controller: controller)
            case .formula, .rollup, .createdTime, .lastEditedTime, .uniqueID, .createdBy, .lastEditedBy:
                VStack(alignment: .leading, spacing: 6) {
                    CellValueView(row: row, property: property, controller: controller, wrap: true)
                    Text(property.type == .formula ? "Il valore è calcolato dalla formula." : "Il valore è calcolato automaticamente.")
                        .font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
                }
                .padding(12)
                .frame(width: 260, alignment: .leading)
            default:
                TextValueEditor(row: row, property: property, controller: controller, dismiss: dismiss)
            }
        }
    }
}

struct TextValueEditor: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    var dismiss: () -> Void = {}
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField(placeholder, text: $text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .lineLimit(1...12)
                .focused($focused)
                .onSubmit { commit(); dismiss() }
            if [.url, .email, .phone].contains(property.type), !text.isEmpty, let url = link {
                Button { SafeOpen.open(url) } label: {
                    Label(property.type == .url ? "Apri link" : property.type == .email ? "Scrivi email" : "Chiama", systemImage: "arrow.up.right")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.secondaryText)
            }
        }
        .padding(10)
        .frame(width: 280, alignment: .leading)
        .onAppear {
            text = property.type == .number ? (controller.stored(row, property.id).number.map { DatabaseResolver.format($0, property: nil) } ?? "")
                : property.type == .title ? row.title : (controller.stored(row, property.id).text ?? "")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true }
        }
        .onDisappear { commit() }
    }

    private var placeholder: String {
        switch property.type {
        case .number: "Inserisci un numero"
        case .url: "Inserisci un URL"
        case .email: "Inserisci un'email"
        case .phone: "Inserisci un numero di telefono"
        case .person: "Inserisci un nome"
        case .place: "Inserisci un indirizzo"
        default: "Vuoto"
        }
    }

    private var link: URL? {
        switch property.type {
        case .url: URL(string: text.contains("://") ? text : "https://" + text)
        case .email: URL(string: "mailto:" + text)
        case .phone: URL(string: "tel:" + text.filter { !$0.isWhitespace })
        default: nil
        }
    }

    private func commit() {
        switch property.type {
        case .number:
            let n = Double(text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
                ?? Double(text.trimmingCharacters(in: .whitespaces))
            if controller.stored(row, property.id).number != n {
                controller.setValue(n.map { PropertyValue(number: $0) }, row: row, property: property.id)
            }
        default:
            let current = property.type == .title ? row.title : (controller.stored(row, property.id).text ?? "")
            if current != text { controller.setValue(PropertyValue(text: text), row: row, property: property.id) }
        }
    }
}

// MARK: Seleziona / Selezione multipla / Stato

struct OptionPicker: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    var dismiss: () -> Void = {}
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    private var current: PropertyDef { controller.schema.property(property.id) ?? property }
    private var selected: [String] {
        if case .options(let o) = controller.resolver.value(row, current) { return o.map(\.id) }
        return []
    }
    private var matches: [SelectOption] {
        current.options.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    private var canCreate: Bool {
        !query.trimmingCharacters(in: .whitespaces).isEmpty && !current.options.contains { $0.name.lowercased() == query.lowercased() }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                ForEach(current.options.filter { selected.contains($0.id) }) { option in
                    HStack(spacing: 2) {
                        OptionChip(option: option, isStatus: current.type == .status)
                        if current.type != .status {
                            Button { controller.toggleOption(option.id, row: row, property: current) } label: {
                                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.secondaryText)
                        }
                    }
                }
                TextField(selected.isEmpty ? "Cerca un'opzione…" : "", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .focused($focused)
                    .onSubmit(submit)
                    .onKeyPress(.downArrow) { highlighted = min(highlighted + 1, matches.count - (canCreate ? 0 : 1)); return .handled }
                    .onKeyPress(.upArrow) { highlighted = max(0, highlighted - 1); return .handled }
            }
            .padding(8)
            .background(Theme.chip)
            Text(current.type == .status ? "" : "Seleziona un'opzione o creane una")
                .font(.system(size: 12))
                .foregroundStyle(Theme.tertiaryText)
                .padding(.horizontal, 10)
                .padding(.top, current.type == .status ? 0 : 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if current.type == .status {
                        ForEach(StatusGroup.allCases, id: \.self) { group in
                            let items = matches.filter { ($0.group ?? "todo") == group.rawValue }
                            Text(group.name).font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
                                .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 2)
                            ForEach(items) { optionRow($0) }
                        }
                    } else {
                        ForEach(matches) { optionRow($0) }
                    }
                    if canCreate {
                        Button(action: create) {
                            HStack(spacing: 6) {
                                Text("Crea").foregroundStyle(Theme.secondaryText)
                                OptionChip(option: SelectOption(name: query, color: "default"))
                                Spacer()
                            }
                            .font(.system(size: 14))
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(highlighted == matches.count ? Theme.hover : .clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.bottom, 6)
            }
            .frame(maxHeight: 320)
        }
        .frame(width: 300)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
        .onChange(of: query) { _, _ in highlighted = 0 }
    }

    private func optionRow(_ option: SelectOption) -> some View {
        let index = matches.firstIndex(of: option) ?? -1
        return HStack(spacing: 6) {
            Image(systemName: "line.3.horizontal").font(.system(size: 10)).foregroundStyle(Theme.tertiaryText)
            OptionChip(option: option, isStatus: current.type == .status)
            Spacer()
            if selected.contains(option.id) {
                Image(systemName: "checkmark").font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
            }
            OptionMenuButton(option: option, property: current, controller: controller)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(index == highlighted ? Theme.hover : .clear)
        .contentShape(Rectangle())
        .onTapGesture {
            controller.toggleOption(option.id, row: row, property: current)
            if current.type != .multiSelect { dismiss() }
        }
        .onHover { if $0 { highlighted = index } }
    }

    private func submit() {
        if highlighted < matches.count {
            controller.toggleOption(matches[highlighted].id, row: row, property: current)
            query = ""
            if current.type != .multiSelect { dismiss() }
        } else if canCreate {
            create()
        }
    }

    private func create() {
        let option = controller.addOption(query.trimmingCharacters(in: .whitespaces), to: current.id)
        controller.toggleOption(option.id, row: row, property: controller.schema.property(current.id) ?? current)
        query = ""
        if current.type != .multiSelect { dismiss() }
    }
}

/// Pulsante "…" accanto a un'opzione: rinomina, colore, elimina.
struct OptionMenuButton: View {
    let option: SelectOption
    let property: PropertyDef
    let controller: DatabaseController
    @State private var show = false

    var body: some View {
        Button { show = true } label: {
            Image(systemName: "ellipsis").font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                .frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverBackground()
        .popover(isPresented: $show, arrowEdge: .trailing) {
            OptionEditor(option: option, property: property, controller: controller) { show = false }
        }
    }
}

struct OptionEditor: View {
    let option: SelectOption
    let property: PropertyDef
    let controller: DatabaseController
    let dismiss: () -> Void
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Nome", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { save(); dismiss() }
                .padding(.bottom, 6)
            Button(role: .destructive) {
                controller.deleteOption(option.id, in: property.id)
                dismiss()
            } label: {
                Label("Elimina", systemImage: "trash").frame(maxWidth: .infinity, alignment: .leading).frame(height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverBackground()
            if property.type == .status {
                Text("Gruppo").font(.system(size: 12)).foregroundStyle(Theme.tertiaryText).padding(.top, 6)
                ForEach(StatusGroup.allCases, id: \.self) { group in
                    Button {
                        controller.updateOption(option.id, in: property.id) { $0.group = group.rawValue }
                    } label: {
                        HStack {
                            Text(group.name)
                            Spacer()
                            if (option.group ?? "todo") == group.rawValue { Image(systemName: "checkmark") }
                        }
                        .frame(height: 26).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hoverBackground()
                }
            }
            Text("Colori").font(.system(size: 12)).foregroundStyle(Theme.tertiaryText).padding(.top, 6)
            ForEach(OptionColor.ids, id: \.self) { color in
                Button {
                    controller.updateOption(option.id, in: property.id) { $0.color = color }
                } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(OptionColor.background(color)).frame(width: 18, height: 18)
                        Text(OptionColor.name(color))
                        Spacer()
                        if option.color == color { Image(systemName: "checkmark").font(.system(size: 11)) }
                    }
                    .frame(height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverBackground()
            }
        }
        .font(.system(size: 14))
        .foregroundStyle(Theme.text)
        .padding(10)
        .frame(width: 220)
        .onAppear { name = option.name }
        .onDisappear(perform: save)
    }

    private func save() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        if !clean.isEmpty && clean != option.name {
            controller.updateOption(option.id, in: property.id) { $0.name = clean }
        }
    }
}

// MARK: Data

struct DateValueEditor: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController

    private var value: PropertyValue { controller.stored(row, property.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                dateField(value.date) { set(date: $0) }
                if value.end != nil {
                    Image(systemName: "arrow.right").foregroundStyle(Theme.tertiaryText)
                    dateField(value.end) { new in var v = value; v.end = new; save(v) }
                }
            }
            MonthPicker(selection: Binding(get: { value.date ?? Date() }, set: { set(date: $0) }),
                        showsTime: value.includeTime == true)
            Divider()
            Toggle("Data di fine", isOn: Binding(get: { value.end != nil }, set: { on in
                var v = value
                if v.date == nil { v.date = Calendar.current.startOfDay(for: Date()) }
                v.end = on ? Calendar.current.date(byAdding: .day, value: 1, to: v.date!) : nil
                save(v)
            }))
            Toggle("Includi ora", isOn: Binding(get: { value.includeTime == true }, set: { on in
                var v = value
                v.includeTime = on
                if v.date == nil { v.date = Date() }
                save(v)
            }))
            Picker("Formato", selection: Binding(get: { property.dateFormat }, set: { f in controller.updateProperty(property.id) { $0.dateFormat = f } })) {
                Text("Data completa").tag("full")
                Text("Relativa").tag("relative")
                Text("Giorno/Mese/Anno").tag("short")
                Text("Mese/Giorno/Anno").tag("us")
                Text("Anno/Mese/Giorno").tag("iso")
            }
            Button("Cancella") { save(PropertyValue()) }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.secondaryText)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.system(size: 13))
        .padding(12)
        .frame(width: 260)
    }

    private func dateField(_ date: Date?, set: @escaping (Date) -> Void) -> some View {
        Text(date.map { DatabaseResolver.format($0, time: value.includeTime == true) } ?? "Vuoto")
            .font(.system(size: 13))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.chip))
    }

    private func set(date: Date) {
        var v = value
        let oldStart = v.date
        v.date = date
        if let end = v.end, let oldStart {
            // Mantiene la durata spostando anche la fine.
            v.end = date.addingTimeInterval(end.timeIntervalSince(oldStart))
        }
        save(v)
    }

    private func save(_ v: PropertyValue) {
        controller.setValue(v.date == nil ? nil : v, row: row, property: property.id)
    }
}

// MARK: Relazione

struct RelationEditor: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    @State private var query = ""
    @FocusState private var focused: Bool

    private var target: Page? { property.relationDatabaseID.flatMap { controller.workspace.page(with: $0) } }
    private var linked: [UUID] { controller.stored(row, property.id).pages ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Cerca una pagina in \(target?.displayTitle ?? "database")…", text: $query)
                .textFieldStyle(.plain)
                .focused($focused)
                .padding(8)
                .background(Theme.chip)
                .onSubmit {
                    if let first = candidates.first { toggle(first.id) }
                    else if !query.isEmpty { create() }
                }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(candidates, id: \.id) { page in
                        Button { toggle(page.id) } label: {
                            HStack(spacing: 6) {
                                IconView(page.icon)
                                Text(page.displayTitle).lineLimit(1)
                                Spacer()
                                Image(systemName: linked.contains(page.id) ? "minus" : "plus")
                                    .font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                            }
                            .padding(.horizontal, 10).frame(height: 30).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverBackground()
                    }
                    if !query.isEmpty, target != nil {
                        Button(action: create) {
                            Label("Crea \"\(query)\"", systemImage: "plus")
                                .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hoverBackground()
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: 320)
        }
        .font(.system(size: 14))
        .foregroundStyle(Theme.text)
        .frame(width: 320)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true } }
    }

    private var candidates: [Page] {
        let rows = target?.databaseRows ?? []
        let filtered = rows.filter { query.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(query) }
        return filtered.filter { linked.contains($0.id) } + filtered.filter { !linked.contains($0.id) }
    }

    private func toggle(_ id: UUID) {
        var v = controller.stored(row, property.id)
        var pages = v.pages ?? []
        if let i = pages.firstIndex(of: id) { pages.remove(at: i) } else { pages.append(id) }
        v.pages = pages
        controller.setValue(v, row: row, property: property.id)
    }

    private func create() {
        guard let target else { return }
        let other = DatabaseController(database: target, workspace: controller.workspace)
        let page = other.addRow(title: query)
        query = ""
        toggle(page.id)
    }
}

// MARK: File

struct FilesEditor: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    @State private var link = ""

    private var files: [String] { controller.stored(row, property.id).files ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(files.enumerated()), id: \.offset) { index, file in
                HStack {
                    Image(systemName: "doc")
                    Button(URL(string: file)?.lastPathComponent ?? file) {
                        if let url = URL(string: file) { SafeOpen.open(url) }
                    }
                    .buttonStyle(.plain)
                    .lineLimit(1)
                    Spacer()
                    Button { save(files.enumerated().filter { $0.offset != index }.map(\.element)) } label: {
                        Image(systemName: "trash").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.secondaryText)
                }
            }
            HStack {
                TextField("Incolla un link…", text: $link)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        let clean = link.trimmingCharacters(in: .whitespaces)
                        guard !clean.isEmpty else { return }
                        save(files + [clean.contains("://") ? clean : "https://" + clean])
                        link = ""
                    }
                Button("Scegli…") {
                    let panel = NSOpenPanel()
                    panel.allowsMultipleSelection = true
                    if panel.runModal() == .OK { save(files + panel.urls.map(\.absoluteString)) }
                }
            }
        }
        .font(.system(size: 13))
        .padding(10)
        .frame(width: 300)
    }

    private func save(_ list: [String]) {
        controller.setValue(list.isEmpty ? nil : PropertyValue(files: list), row: row, property: property.id)
    }
}

// MARK: - Cella cliccabile (tabella, proprietà della pagina)

/// Mostra il valore e, al clic, apre l'editor adatto.
struct EditableCell: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    var wrap = false
    var placeholder = ""
    var minHeight: CGFloat = 33
    @State private var editing = false

    var body: some View {
        ZStack(alignment: .leading) {
            if property.type == .checkbox {
                CellValueView(row: row, property: property, controller: controller)
            } else {
                let empty = controller.resolver.value(row, property).isEmpty
                if empty && !placeholder.isEmpty {
                    Text(placeholder).font(.system(size: 14)).foregroundStyle(Theme.tertiaryText)
                } else {
                    CellValueView(row: row, property: property, controller: controller, wrap: wrap)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            if property.type == .checkbox {
                let on = controller.resolver.value(row, property) == .bool(true)
                controller.setValue(PropertyValue(bool: !on), row: row, property: property.id)
            } else {
                editing = true
            }
        }
        .popover(isPresented: $editing, arrowEdge: .bottom) {
            ValueEditor(row: row, property: property, controller: controller) { editing = false }
        }
    }
}
#endif
