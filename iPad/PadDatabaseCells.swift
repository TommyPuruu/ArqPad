import SwiftUI
import UIKit

// MARK: - Colori delle opzioni (come sul Mac)

enum PadOptionColor {
    static let ids = ["default", "gray", "brown", "orange", "yellow", "green", "blue", "purple", "pink", "red"]

    static func name(_ id: String) -> String {
        id == "default" ? "Predefinito" : (TextColorOption.all.first { $0.id == id }?.label ?? id)
    }

    static func background(_ id: String?) -> Color {
        TextColorOption.all.first { $0.id == id }?.highlight ?? Color(.quaternarySystemFill)
    }

    static func dot(_ id: String?) -> Color {
        TextColorOption.all.first { $0.id == id }.map { Color($0.text) } ?? .secondary
    }
}

struct PadOptionChip: View {
    let option: SelectOption
    var isStatus = false
    var size: CGFloat = 15

    var body: some View {
        HStack(spacing: 5) {
            if isStatus { Circle().fill(PadOptionColor.dot(option.color)).frame(width: 8, height: 8) }
            Text(option.name.isEmpty ? " " : option.name).lineLimit(1)
        }
        .font(.system(size: size))
        .foregroundStyle(.primary)
        .padding(.horizontal, 7)
        .frame(height: size + 9)
        .background(PadOptionColor.background(option.color), in: .rect(cornerRadius: isStatus ? 12 : 7))
    }
}

/// Disposizione che va a capo (etichette nelle schede).
struct PadWrapLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            x += size.width + spacing
            widest = max(widest, x - spacing)
            line = max(line, size.height)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}

struct PadCheckbox: View {
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: isOn ? "checkmark.square.fill" : "square")
                .font(.system(size: 22))
                .foregroundStyle(isOn ? Look.accent : .secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Valore in sola lettura

struct PadCellValue: View {
    @Environment(PadStore.self) private var store
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    var wrap = false
    var size: CGFloat = 16
    /// Nelle schede e negli elenchi i valori scritti sono in grigio: risalta il titolo.
    var quiet = false

    var body: some View {
        let resolver = controller.resolver
        let value = resolver.value(row, property)
        switch value {
        case .options(let options):
            if wrap {
                PadWrapLayout { ForEach(options) { PadOptionChip(option: $0, isStatus: property.type == .status, size: size - 1) } }
            } else {
                HStack(spacing: 4) { ForEach(options) { PadOptionChip(option: $0, isStatus: property.type == .status, size: size - 1) } }
                    .fixedSize().frame(maxWidth: .infinity, alignment: .leading).clipped()
            }
        case .bool(let on) where property.type == .checkbox:
            PadCheckbox(isOn: on) { controller.setValue(PropertyValue(bool: !on), row: row, property: property.id) }
                .padding(.leading, -12)
        case .pages(let ids):
            HStack(spacing: 8) {
                ForEach(ids, id: \.self) { id in
                    if let page = store.page(with: id) {
                        HStack(spacing: 4) {
                            PadIcon(icon: page.icon).font(.system(size: size - 2))
                            Text(page.displayTitle).underline(color: .secondary.opacity(0.4)).lineLimit(1)
                        }
                        .font(.system(size: size))
                    }
                }
            }
        case .list(let items) where property.type == .files:
            HStack(spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    let text = resolver.display(item, nil)
                    Text(URL(string: text)?.lastPathComponent ?? text)
                        .font(.system(size: size - 1)).lineLimit(1)
                        .padding(.horizontal, 6)
                        .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 6))
                }
            }
        default:
            let text = resolver.display(value, property)
            let isLink = [.url, .email, .phone].contains(property.type)
            Text(text)
                .font(.system(size: size))
                .foregroundStyle(quiet ? .secondary : .primary)
                .underline(isLink && !text.isEmpty, color: .secondary)
                .lineLimit(wrap ? nil : 1)
                .multilineTextAlignment(property.type == .number ? .trailing : .leading)
                .frame(maxWidth: .infinity, alignment: property.type == .number ? .trailing : .leading)
        }
    }
}

// MARK: - Cella toccabile

/// Mostra il valore; al tocco apre l'editor adatto in un riquadro, come il clic sul Mac.
struct PadEditableCell: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    var wrap = false
    var placeholder = ""
    var minHeight: CGFloat = 44
    @State private var editing = false

    var body: some View {
        let empty = controller.resolver.value(row, property).isEmpty
        ZStack(alignment: .leading) {
            if property.type == .checkbox {
                PadCellValue(row: row, property: property, controller: controller)
            } else if empty && !placeholder.isEmpty {
                Text(placeholder).font(.system(size: 16)).foregroundStyle(.tertiary)
            } else {
                PadCellValue(row: row, property: property, controller: controller, wrap: wrap)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !controller.schema.isLocked, property.type != .checkbox else { return }
            editing = true
        }
        .popover(isPresented: $editing) {
            PadValueEditor(row: row, property: property, controller: controller) { editing = false }
        }
    }
}

// MARK: - Editor dei valori

struct PadValueEditor: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    var dismiss: () -> Void = {}

    var body: some View {
        switch property.type {
        case .select, .multiSelect, .status:
            PadOptionPicker(row: row, property: property, controller: controller, dismiss: dismiss)
        case .date:
            PadDateEditor(row: row, property: property, controller: controller)
        case .relation:
            PadRelationEditor(row: row, property: property, controller: controller)
        case .files:
            PadFilesEditor(row: row, property: property, controller: controller)
        case .formula, .rollup, .createdTime, .lastEditedTime, .uniqueID, .createdBy, .lastEditedBy:
            VStack(alignment: .leading, spacing: 8) {
                PadCellValue(row: row, property: property, controller: controller, wrap: true)
                Text(property.type == .formula ? "Il valore è calcolato dalla formula." : "Il valore è calcolato automaticamente.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(16).frame(width: 300, alignment: .leading)
        default:
            PadTextValueEditor(row: row, property: property, controller: controller, dismiss: dismiss)
        }
    }
}

struct PadTextValueEditor: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    var dismiss: () -> Void = {}
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(1...10)
                .keyboardType(keyboard)
                .textInputAutocapitalization([.url, .email].contains(property.type) ? .never : .sentences)
                .focused($focused)
                .onSubmit { commit(); dismiss() }
                .padding(12)
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))
            if let url = link, !text.isEmpty {
                Button {
                    openURL(url)
                } label: {
                    Label(property.type == .url ? "Apri link" : property.type == .email ? "Scrivi email" : "Chiama", systemImage: "arrow.up.right")
                }
                .buttonStyle(.glass)
            }
        }
        .padding(16)
        .frame(width: 340, alignment: .leading)
        .onAppear {
            let stored = controller.stored(row, property.id)
            text = property.type == .number ? (stored.number.map { DatabaseResolver.format($0, property: nil) } ?? "")
                : property.type == .title ? row.title : (stored.text ?? "")
            focused = true
        }
        .onDisappear(perform: commit)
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

    private var keyboard: UIKeyboardType {
        switch property.type {
        case .number: .decimalPad
        case .url: .URL
        case .email: .emailAddress
        case .phone: .phonePad
        default: .default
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
            let clean = text.trimmingCharacters(in: .whitespaces)
            let number = Double(clean.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")) ?? Double(clean)
            if controller.stored(row, property.id).number != number {
                controller.setValue(number.map { PropertyValue(number: $0) }, row: row, property: property.id)
            }
        default:
            let current = property.type == .title ? row.title : (controller.stored(row, property.id).text ?? "")
            if current != text { controller.setValue(PropertyValue(text: text), row: row, property: property.id) }
        }
    }
}

// MARK: Opzioni

struct PadOptionPicker: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    var dismiss: () -> Void = {}
    @State private var query = ""
    @State private var editingOption: SelectOption?

    private var current: PropertyDef { controller.schema.property(property.id) ?? property }
    private var selected: [String] {
        if case .options(let options) = controller.resolver.value(row, current) { return options.map(\.id) }
        return []
    }
    private var matches: [SelectOption] {
        current.options.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
    }
    private var canCreate: Bool {
        let clean = query.trimmingCharacters(in: .whitespaces)
        return !clean.isEmpty && !current.options.contains { $0.name.lowercased() == clean.lowercased() }
    }

    var body: some View {
        NavigationStack {
            List {
                if current.type == .status {
                    ForEach(StatusGroup.allCases, id: \.self) { group in
                        let items = matches.filter { ($0.group ?? "todo") == group.rawValue }
                        if !items.isEmpty {
                            Section(group.name) { ForEach(items) { row($0) } }
                        }
                    }
                } else {
                    Section {
                        ForEach(matches) { row($0) }
                    } header: {
                        Text("Seleziona un'opzione o creane una")
                    }
                }
                if canCreate {
                    Button(action: create) {
                        HStack(spacing: 8) {
                            Text("Crea").foregroundStyle(.secondary)
                            PadOptionChip(option: SelectOption(name: query.trimmingCharacters(in: .whitespaces)))
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Cerca un'opzione…")
            .onSubmit(of: .search) {
                if let first = matches.first { pick(first) } else if canCreate { create() }
            }
            .navigationTitle(current.name)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $editingOption) { option in
                PadOptionEditor(option: option, property: current, controller: controller) { editingOption = nil }
            }
        }
        .frame(width: 360, height: 460)
    }

    private func row(_ option: SelectOption) -> some View {
        HStack {
            Button { pick(option) } label: {
                HStack {
                    PadOptionChip(option: option, isStatus: current.type == .status)
                    Spacer()
                    if selected.contains(option.id) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { editingOption = option } label: {
                Image(systemName: "ellipsis.circle").foregroundStyle(.secondary).frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
        .frame(minHeight: 36)
    }

    private func pick(_ option: SelectOption) {
        controller.toggleOption(option.id, row: row, property: current)
        query = ""
        if current.type != .multiSelect { dismiss() }
    }

    private func create() {
        let option = controller.addOption(query.trimmingCharacters(in: .whitespaces), to: current.id)
        controller.toggleOption(option.id, row: row, property: controller.schema.property(current.id) ?? current)
        query = ""
        if current.type != .multiSelect { dismiss() }
    }
}


/// Rinomina, colore ed eliminazione di un'opzione.
struct PadOptionEditor: View {
    let option: SelectOption
    let property: PropertyDef
    let controller: DatabaseController
    var done: () -> Void
    @State private var name = ""

    var body: some View {
        Form {
            TextField("Nome", text: $name)
                .onSubmit(save)
            Section("Colore") {
                ForEach(PadOptionColor.ids, id: \.self) { id in
                    Button {
                        controller.updateOption(option.id, in: property.id) { $0.color = id }
                    } label: {
                        HStack {
                            RoundedRectangle(cornerRadius: 5).fill(PadOptionColor.background(id)).frame(width: 24, height: 24)
                            Text(PadOptionColor.name(id)).foregroundStyle(.primary)
                            Spacer()
                            if currentColor == id { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                }
            }
            Section {
                Button("Elimina opzione", role: .destructive) {
                    controller.deleteOption(option.id, in: property.id)
                    done()
                }
            }
        }
        .navigationTitle("Opzione")
        .onAppear { name = option.name }
        .onDisappear(perform: save)
    }

    private var currentColor: String {
        controller.schema.property(property.id)?.options.first { $0.id == option.id }?.color ?? option.color
    }

    private func save() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        if !clean.isEmpty, clean != option.name { controller.updateOption(option.id, in: property.id) { $0.name = clean } }
    }
}

// MARK: Data

struct PadDateEditor: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController

    private var value: PropertyValue { controller.stored(row, property.id) }

    var body: some View {
        Form {
            DatePicker("Data", selection: Binding(get: { value.date ?? Date() }, set: set(date:)),
                       displayedComponents: value.includeTime == true ? [.date, .hourAndMinute] : [.date])
                .datePickerStyle(.graphical)
            if value.end != nil {
                DatePicker("Fine", selection: Binding(get: { value.end ?? Date() }, set: { new in var v = value; v.end = new; save(v) }),
                           displayedComponents: value.includeTime == true ? [.date, .hourAndMinute] : [.date])
            }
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
            Button("Cancella", role: .destructive) { save(PropertyValue()) }
        }
        .frame(width: 380, height: 640)
    }

    private func set(date: Date) {
        var v = value
        let oldStart = v.date
        v.date = date
        if let end = v.end, let oldStart { v.end = date.addingTimeInterval(end.timeIntervalSince(oldStart)) }
        save(v)
    }

    private func save(_ v: PropertyValue) {
        controller.setValue(v.date == nil ? nil : v, row: row, property: property.id)
    }
}

// MARK: Relazione

struct PadRelationEditor: View {
    @Environment(PadStore.self) private var store
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    @State private var query = ""

    private var target: Page? { property.relationDatabaseID.flatMap { store.page(with: $0) } }
    private var linked: [UUID] { controller.stored(row, property.id).pages ?? [] }
    private var candidates: [Page] {
        let rows = (target?.databaseRows ?? []).filter { query.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(query) }
        return rows.filter { linked.contains($0.id) } + rows.filter { !linked.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(candidates, id: \.id) { page in
                    Button { toggle(page.id) } label: {
                        HStack {
                            PadIcon(icon: page.icon)
                            Text(page.displayTitle).foregroundStyle(.primary)
                            Spacer()
                            if linked.contains(page.id) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                }
                if !query.isEmpty, target != nil {
                    Button { create() } label: { Label("Crea \"\(query)\"", systemImage: "plus") }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Cerca in \(target?.displayTitle ?? "database")…")
            .navigationTitle(property.name)
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(width: 360, height: 460)
    }

    private func toggle(_ id: UUID) {
        var v = controller.stored(row, property.id)
        var pages = v.pages ?? []
        if let index = pages.firstIndex(of: id) { pages.remove(at: index) } else { pages.append(id) }
        v.pages = pages
        controller.setValue(v, row: row, property: property.id)
    }

    private func create() {
        guard let target else { return }
        let other = DatabaseController(database: target, workspace: store)
        let page = other.addRow(title: query)
        query = ""
        toggle(page.id)
    }
}

// MARK: File

struct PadFilesEditor: View {
    let row: Page
    let property: PropertyDef
    let controller: DatabaseController
    @State private var link = ""
    @Environment(\.openURL) private var openURL

    private var files: [String] { controller.stored(row, property.id).files ?? [] }

    var body: some View {
        Form {
            Section {
                ForEach(Array(files.enumerated()), id: \.offset) { _, file in
                    Button {
                        if let url = URL(string: file) { openURL(url) }
                    } label: {
                        Label(URL(string: file)?.lastPathComponent ?? file, systemImage: "doc").lineLimit(1)
                    }
                }
                .onDelete { offsets in
                    save(files.enumerated().filter { !offsets.contains($0.offset) }.map(\.element))
                }
            }
            Section {
                TextField("Incolla un link…", text: $link)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .onSubmit {
                        let clean = link.trimmingCharacters(in: .whitespaces)
                        guard !clean.isEmpty else { return }
                        save(files + [clean.contains("://") ? clean : "https://" + clean])
                        link = ""
                    }
            }
        }
        .frame(width: 360, height: 360)
    }

    private func save(_ list: [String]) {
        controller.setValue(list.isEmpty ? nil : PropertyValue(files: list), row: row, property: property.id)
    }
}
