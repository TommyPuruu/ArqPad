import SwiftUI

// MARK: - Filtri

struct PadFilterPanel: View {
    let controller: DatabaseController
    var embedded = false

    var body: some View {
        if embedded {
            content.navigationTitle("Filtra")
        } else {
            NavigationStack {
                content
                    .navigationTitle("Filtri")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .frame(width: 460, height: 480)
        }
    }

    private var content: some View {
        let view = controller.activeView
        let total = view.filters.count + view.filterGroups.count
        return Form {
            if total == 0 {
                Text("Mostra solo le righe che rispettano delle condizioni.").foregroundStyle(.secondary)
            }
            if !view.filters.isEmpty {
                Section {
                    ForEach(Array(view.filters.enumerated()), id: \.element.id) { index, filter in
                        PadFilterRow(controller: controller, filter: filter) { change in
                            controller.updateView { v in if v.filters.indices.contains(index) { change(&v.filters[index]) } }
                        }
                    }
                    .onDelete { offsets in controller.updateView { $0.filters.remove(atOffsets: offsets) } }
                }
            }
            ForEach(Array(view.filterGroups.enumerated()), id: \.element.id) { groupIndex, group in
                Section {
                    Picker("Gruppo", selection: Binding(get: { group.any }, set: { value in updateGroup(groupIndex) { $0.any = value } })) {
                        Text("Tutte (E)").tag(false)
                        Text("Almeno una (O)").tag(true)
                    }
                    ForEach(Array(group.filters.enumerated()), id: \.element.id) { index, filter in
                        PadFilterRow(controller: controller, filter: filter) { change in
                            updateGroup(groupIndex) { g in if g.filters.indices.contains(index) { change(&g.filters[index]) } }
                        }
                    }
                    .onDelete { offsets in updateGroup(groupIndex) { $0.filters.remove(atOffsets: offsets) } }
                    propertyMenu("Condizione nel gruppo") { property in
                        updateGroup(groupIndex) { $0.filters.append(ViewFilter(propertyID: property.id, op: FilterOp.available(for: property.type).first ?? .contains)) }
                    }
                    Button("Elimina il gruppo", role: .destructive) {
                        controller.updateView { v in if v.filterGroups.indices.contains(groupIndex) { v.filterGroups.remove(at: groupIndex) } }
                    }
                }
            }
            Section {
                propertyMenu("Aggiungi filtro") { property in
                    controller.updateView { $0.filters.append(ViewFilter(propertyID: property.id, op: FilterOp.available(for: property.type).first ?? .contains)) }
                }
                Button { controller.updateView { $0.filterGroups.append(FilterGroup()) } } label: {
                    Label("Aggiungi gruppo", systemImage: "square.stack.3d.up")
                }
                if total > 1 {
                    Picker("Combina", selection: Binding(get: { view.filterAny }, set: { value in controller.updateView { $0.filterAny = value } })) {
                        Text("Tutti (E)").tag(false)
                        Text("Qualsiasi (O)").tag(true)
                    }
                }
                if total > 0 {
                    Button("Elimina filtri", role: .destructive) { controller.updateView { $0.filters = []; $0.filterGroups = [] } }
                }
            }
        }
    }

    private func propertyMenu(_ title: String, add: @escaping (PropertyDef) -> Void) -> some View {
        Menu {
            ForEach(controller.schema.properties) { property in
                Button { add(property) } label: { Label(property.name, systemImage: property.type.symbol) }
            }
        } label: {
            Label(title, systemImage: "plus.circle.fill")
        }
    }

    private func updateGroup(_ index: Int, _ change: @escaping (inout FilterGroup) -> Void) {
        controller.updateView { v in if v.filterGroups.indices.contains(index) { change(&v.filterGroups[index]) } }
    }
}

struct PadFilterRow: View {
    let controller: DatabaseController
    let filter: ViewFilter
    let update: (@escaping (inout ViewFilter) -> Void) -> Void

    var body: some View {
        let schema = controller.schema
        let property = schema.property(filter.propertyID)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Menu {
                    ForEach(schema.properties) { p in
                        Button { update { f in f.propertyID = p.id; f.op = FilterOp.available(for: p.type).first ?? .contains; f.value = "" } } label: {
                            Label(p.name, systemImage: p.type.symbol)
                        }
                    }
                } label: {
                    Label(property?.name ?? "?", systemImage: property?.type.symbol ?? "questionmark")
                }
                .buttonStyle(.glass)
                Menu(filter.op.name) {
                    ForEach(FilterOp.available(for: property?.type ?? .text), id: \.self) { op in
                        Button(op.name) { update { $0.op = op } }
                    }
                }
                .buttonStyle(.glass)
            }
            if filter.op.needsValue {
                if let property, property.type.hasOptions {
                    Picker("Valore", selection: Binding(get: { filter.value }, set: { value in update { $0.value = value } })) {
                        Text("Scegli…").tag("")
                        ForEach(property.options) { Text($0.name).tag($0.id) }
                    }
                } else {
                    TextField(property?.type == .date ? "oggi, domani, 25/12/2026" : "Valore", text: Binding(
                        get: { filter.value }, set: { value in update { $0.value = value } }))
                }
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Colore condizionale

/// Regole "se la proprietà … allora colora la riga", come sul Mac.
struct PadColorRules: View {
    let controller: DatabaseController

    var body: some View {
        let view = controller.activeView
        Form {
            if view.colorRules.isEmpty {
                Section {
                    Text("Colora le righe della tabella che rispettano una condizione.").foregroundStyle(.secondary)
                }
            }
            ForEach(Array(view.colorRules.enumerated()), id: \.element.id) { index, rule in
                Section {
                    PadFilterRow(controller: controller,
                                 filter: ViewFilter(propertyID: rule.propertyID, op: rule.op, value: rule.value)) { change in
                        controller.updateView { v in
                            guard v.colorRules.indices.contains(index) else { return }
                            var filter = ViewFilter(propertyID: v.colorRules[index].propertyID, op: v.colorRules[index].op, value: v.colorRules[index].value)
                            change(&filter)
                            v.colorRules[index].propertyID = filter.propertyID
                            v.colorRules[index].op = filter.op
                            v.colorRules[index].value = filter.value
                        }
                    }
                    Picker(selection: Binding(get: { rule.color }, set: { color in controller.updateView { v in
                        if v.colorRules.indices.contains(index) { v.colorRules[index].color = color }
                    } })) {
                        ForEach(PadOptionColor.ids.filter { $0 != "default" }, id: \.self) { id in
                            Label {
                                Text(PadOptionColor.name(id))
                            } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(PadOptionColor.dot(id))
                            }
                            .tag(id)
                        }
                    } label: {
                        Label("Colore", systemImage: "paintpalette")
                    }
                    Button(role: .destructive) {
                        controller.updateView { v in if v.colorRules.indices.contains(index) { v.colorRules.remove(at: index) } }
                    } label: { Label("Rimuovi regola", systemImage: "minus.circle") }
                } header: {
                    Text("Regola \(index + 1)")
                }
            }
            Section {
                Menu {
                    ForEach(controller.schema.properties) { p in
                        Button {
                            controller.updateView { $0.colorRules.append(ColorRule(propertyID: p.id, op: FilterOp.available(for: p.type).first ?? .contains)) }
                        } label: { Label(p.name, systemImage: p.type.symbol) }
                    }
                } label: { Label("Aggiungi regola", systemImage: "plus.circle.fill") }
            }
        }
        .navigationTitle("Colore condizionale")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Ordinamento

struct PadSortPanel: View {
    let controller: DatabaseController
    var embedded = false

    var body: some View {
        if embedded {
            content.navigationTitle("Ordina")
        } else {
            NavigationStack {
                content
                    .navigationTitle("Ordina")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .frame(width: 400, height: 400)
        }
    }

    private var content: some View {
        let view = controller.activeView
        return Form {
            if view.sorts.isEmpty {
                Text("Scegli in che ordine mostrare le righe.").foregroundStyle(.secondary)
            }
            Section {
                ForEach(Array(view.sorts.enumerated()), id: \.element.id) { index, sort in
                    HStack {
                        Menu(controller.schema.property(sort.propertyID)?.name ?? "?") {
                            ForEach(controller.schema.properties) { p in
                                Button(p.name) { controller.updateView { $0.sorts[index].propertyID = p.id } }
                            }
                        }
                        .buttonStyle(.glass)
                        Spacer()
                        Picker("Ordine", selection: Binding(get: { sort.ascending }, set: { value in controller.updateView { $0.sorts[index].ascending = value } })) {
                            Text("Crescente").tag(true)
                            Text("Decrescente").tag(false)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .fixedSize()
                    }
                }
                .onDelete { offsets in controller.updateView { $0.sorts.remove(atOffsets: offsets) } }
                .onMove { from, to in controller.updateView { $0.sorts.move(fromOffsets: from, toOffset: to) } }
            }
            Section {
                Menu {
                    ForEach(controller.schema.properties) { p in
                        Button { controller.updateView { $0.sorts.append(ViewSort(propertyID: p.id)) } } label: { Label(p.name, systemImage: p.type.symbol) }
                    }
                } label: {
                    Label("Aggiungi ordinamento", systemImage: "plus.circle.fill")
                }
            }
        }
    }
}

// MARK: - Impostazioni vista

struct PadViewSettings: View {
    let controller: DatabaseController

    var body: some View {
        let view = controller.activeView
        let schema = controller.schema
        let groupable = schema.properties.filter { [.select, .multiSelect, .status, .checkbox, .person, .text, .date, .relation].contains($0.type) }
        let dates = schema.properties.filter { [.date, .createdTime, .lastEditedTime].contains($0.type) }
        NavigationStack {
            Form {
                Section {
                    Picker(selection: Binding(get: { view.layout }, set: { controller.setLayout($0) })) {
                        ForEach(ViewLayout.allCases) { layout in Label(layout.name, systemImage: layout.symbol).tag(layout) }
                    } label: { Label("Layout", systemImage: "rectangle.3.group") }
                    NavigationLink {
                        PadVisibleProperties(controller: controller)
                    } label: {
                        LabeledContent {
                            Text("\(controller.resolver.visibleProperties(view).count)")
                        } label: {
                            Label("Proprietà visibili", systemImage: "eye")
                        }
                    }
                    NavigationLink { PadFilterPanel(controller: controller, embedded: true) } label: {
                        LabeledContent {
                            Text("\(view.filters.count + view.filterGroups.count)")
                        } label: { Label("Filtra", systemImage: "line.3.horizontal.decrease") }
                    }
                    NavigationLink { PadSortPanel(controller: controller, embedded: true) } label: {
                        LabeledContent {
                            Text("\(view.sorts.count)")
                        } label: { Label("Ordina", systemImage: "arrow.up.arrow.down") }
                    }
                    if view.layout == .table {
                        NavigationLink { PadColorRules(controller: controller) } label: {
                            LabeledContent {
                                Text(view.colorRules.isEmpty ? "" : "\(view.colorRules.count)")
                            } label: { Label("Colore condizionale", systemImage: "paintbrush") }
                        }
                    }
                }
                Section {
                    if [.table, .board, .list, .gallery, .chart].contains(view.layout) {
                        Picker(selection: Binding(get: { view.groupBy ?? "" }, set: { id in controller.updateView { $0.groupBy = id.isEmpty ? nil : id } })) {
                            Text("Nessuno").tag("")
                            ForEach(groupable) { Text($0.name).tag($0.id) }
                        } label: { Label("Raggruppa per", systemImage: "square.grid.3x1.below.line.grid.1x2") }
                        if view.layout == .board, view.groupBy != nil {
                            Picker(selection: Binding(get: { view.subGroupBy ?? "" }, set: { id in controller.updateView { $0.subGroupBy = id.isEmpty ? nil : id } })) {
                                Text("Nessuno").tag("")
                                ForEach(groupable.filter { $0.id != view.groupBy }) { Text($0.name).tag($0.id) }
                            } label: { Label("Sottogruppi per", systemImage: "rectangle.split.1x2") }
                        }
                        if view.groupBy != nil {
                            Toggle(isOn: Binding(get: { view.hideEmptyGroups }, set: { value in controller.updateView { $0.hideEmptyGroups = value } })) {
                                Label("Nascondi gruppi vuoti", systemImage: "eye.slash")
                            }
                        }
                    }
                    if [.calendar, .timeline].contains(view.layout) {
                        Picker(selection: Binding(get: { view.dateProperty ?? "" }, set: { id in controller.updateView { $0.dateProperty = id.isEmpty ? nil : id } })) {
                            Text("Nessuno").tag("")
                            ForEach(dates) { Text($0.name).tag($0.id) }
                        } label: { Label("Mostra per data", systemImage: "calendar") }
                    }
                    if view.layout == .gallery {
                        Picker(selection: Binding(get: { view.cardSize }, set: { value in controller.updateView { $0.cardSize = value } })) {
                            Text("Piccole").tag("small")
                            Text("Medie").tag("medium")
                            Text("Grandi").tag("large")
                        } label: { Label("Dimensione schede", systemImage: "square.grid.2x2") }
                    }
                    if view.layout == .chart {
                        Picker(selection: Binding(get: { view.chartType }, set: { value in controller.updateView { $0.chartType = value } })) {
                            Text("Barre").tag("bar")
                            Text("Linee").tag("line")
                            Text("Torta").tag("donut")
                        } label: { Label("Tipo di grafico", systemImage: "chart.bar") }
                    }
                    if view.layout == .table {
                        Toggle(isOn: Binding(get: { view.wrapCells }, set: { value in controller.updateView { $0.wrapCells = value } })) {
                            Label("Testo a capo in tutte le colonne", systemImage: "text.word.spacing")
                        }
                        Toggle(isOn: Binding(get: { view.verticalLines }, set: { value in controller.updateView { $0.verticalLines = value } })) {
                            Label("Mostra linee verticali", systemImage: "squareshape.split.3x3")
                        }
                    }
                    Picker(selection: Binding(get: { view.openIn }, set: { value in controller.updateView { $0.openIn = value } })) {
                        Text("Anteprima").tag("side")
                        Text("Pagina intera").tag("full")
                    } label: { Label("Apri le pagine in", systemImage: "arrow.up.left.and.arrow.down.right") }
                }
                Section {
                    Toggle(isOn: Binding(get: { schema.isLocked }, set: { value in controller.updateSchema { $0.isLocked = value } })) {
                        Label("Blocca database", systemImage: "lock")
                    }
                }
            }
            .navigationTitle("Impostazioni vista")
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(width: 420, height: 560)
    }
}

struct PadVisibleProperties: View {
    let controller: DatabaseController

    var body: some View {
        let view = controller.activeView
        let ordered = controller.resolver.orderedProperties(view)
        List {
            ForEach(ordered) { property in
                let hidden = view.hiddenProperties.contains(property.id)
                Toggle(isOn: Binding(get: { !hidden }, set: { show in
                    controller.updateView { v in
                        if show { v.hiddenProperties.removeAll { $0 == property.id } } else { v.hiddenProperties.append(property.id) }
                    }
                })) {
                    Label(property.name, systemImage: property.type.symbol)
                }
                .disabled(property.type == .title)
            }
            .onMove { from, to in
                controller.updateView { v in
                    var order = ordered.map(\.id)
                    order.move(fromOffsets: from, toOffset: to)
                    v.propertyOrder = order
                }
            }
            Menu {
                ForEach(PropertyType.creatable) { type in
                    Button { controller.addProperty(type: type) } label: { Label(type.name, systemImage: type.symbol) }
                }
            } label: {
                Label("Nuova proprietà", systemImage: "plus.circle.fill")
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Proprietà visibili")
    }
}

// MARK: - Menu di una proprietà

struct PadPropertyMenu: View {
    let controller: DatabaseController
    let property: PropertyDef
    let dismiss: () -> Void
    @State private var name = ""

    private var current: PropertyDef { controller.schema.property(property.id) ?? property }
    private var needsOptions: Bool {
        [.number, .select, .multiSelect, .status, .formula, .relation, .rollup, .uniqueID, .date].contains(current.type)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: current.type.symbol).foregroundStyle(.secondary).frame(width: 24)
                        TextField("Nome", text: $name).font(.headline).onSubmit { saveName(); dismiss() }
                    }
                    if current.type != .title {
                        NavigationLink { PadTypePicker(controller: controller, property: current) } label: {
                            LabeledContent { Text(current.type.name) } label: { Label("Tipo", systemImage: current.type.symbol) }
                        }
                    }
                    if needsOptions {
                        NavigationLink { PadPropertyEditor(controller: controller, property: current) } label: {
                            Label("Opzioni", systemImage: "slider.horizontal.3")
                        }
                    }
                }
                Section {
                    Button { sort(true) } label: { Label("Ordina crescente", systemImage: "arrow.up") }
                    Button { sort(false) } label: { Label("Ordina decrescente", systemImage: "arrow.down") }
                    Button {
                        controller.updateView { $0.filters.append(ViewFilter(propertyID: property.id, op: FilterOp.available(for: current.type).first ?? .contains)) }
                        dismiss()
                    } label: { Label("Filtra", systemImage: "line.3.horizontal.decrease") }
                    Picker(selection: Binding(get: { controller.activeView.calculations[property.id] ?? "none" }, set: { id in
                        controller.updateView { $0.calculations[property.id] = id == "none" ? nil : id }
                    })) {
                        ForEach(Calculation.options(for: current.type), id: \.id) { Text($0.name).tag($0.id) }
                    } label: { Label("Calcola", systemImage: "sum") }
                }
                if current.type != .title {
                    Section {
                        Button {
                            controller.updateView { $0.hiddenProperties.append(property.id) }
                            dismiss()
                        } label: { Label("Nascondi nella vista", systemImage: "eye.slash") }
                        Button { controller.duplicateProperty(property.id); dismiss() } label: {
                            Label("Duplica", systemImage: "plus.square.on.square")
                        }
                        Button(role: .destructive) { controller.deleteProperty(property.id); dismiss() } label: {
                            Label("Elimina proprietà", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("Proprietà")
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(width: 380, height: 540)
        .onAppear { name = property.name }
        .onDisappear(perform: saveName)
    }

    private func sort(_ ascending: Bool) {
        controller.updateView { $0.sorts = [ViewSort(propertyID: property.id, ascending: ascending)] }
        dismiss()
    }

    private func saveName() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        if !clean.isEmpty, clean != property.name { controller.updateProperty(property.id) { $0.name = clean } }
    }
}

struct PadTypePicker: View {
    let controller: DatabaseController
    let property: PropertyDef
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(PropertyType.creatable) { type in
            Button {
                controller.changeType(property.id, to: type)
                dismiss()
            } label: {
                HStack {
                    Label(type.name, systemImage: type.symbol).foregroundStyle(.primary)
                    Spacer()
                    if type == property.type { Image(systemName: "checkmark").foregroundStyle(.tint) }
                }
            }
        }
        .navigationTitle("Tipo")
    }
}

/// Opzioni di ogni tipo: formato numero, etichette, formula, relazione, rollup, prefisso, formato data.
struct PadPropertyEditor: View {
    let controller: DatabaseController
    let property: PropertyDef
    @State private var formula = ""
    @State private var editingOption: SelectOption?

    private var current: PropertyDef { controller.schema.property(property.id) ?? property }

    var body: some View {
        Form {
            switch current.type {
            case .number:
                Picker("Formato", selection: Binding(get: { current.numberFormat }, set: { f in controller.updateProperty(property.id) { $0.numberFormat = f } })) {
                    Text("Numero").tag("number"); Text("Con separatori").tag("comma"); Text("Percentuale").tag("percent")
                    Text("Euro").tag("euro"); Text("Dollaro").tag("dollar"); Text("Sterlina").tag("pound"); Text("Yen").tag("yen")
                }
                Picker("Decimali", selection: Binding(get: { current.decimals ?? -1 }, set: { d in controller.updateProperty(property.id) { $0.decimals = d < 0 ? nil : d } })) {
                    Text("Automatici").tag(-1)
                    ForEach(0..<5) { Text("\($0)").tag($0) }
                }
            case .select, .multiSelect, .status:
                Section {
                    ForEach(current.options) { option in
                        Button { editingOption = option } label: {
                            HStack {
                                PadOptionChip(option: option, isStatus: current.type == .status)
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                            }
                        }
                    }
                    Button { controller.addOption("Nuova opzione", to: property.id) } label: {
                        Label("Aggiungi opzione", systemImage: "plus.circle.fill")
                    }
                }
            case .formula:
                Section {
                    TextEditor(text: $formula)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .frame(minHeight: 110)
                        .onChange(of: formula) { _, value in controller.updateProperty(property.id) { $0.formula = value } }
                    if let row = controller.database.databaseRows.first {
                        switch FormulaEngine(resolver: controller.resolver, row: row).evaluate(formula) {
                        case .success(let value): Text("= " + controller.resolver.display(value, nil)).foregroundStyle(.secondary)
                        case .failure(let error): Text(error.description).foregroundStyle(.red)
                        }
                    }
                }
                Section("Funzioni") {
                    ForEach(FormulaEngine.functionHelp, id: \.0) { help in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(help.0).font(.system(.footnote, design: .monospaced))
                            Text(help.1).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            case .relation:
                Picker("Database", selection: Binding(get: { current.relationDatabaseID ?? controller.database.id },
                                                      set: { id in controller.updateProperty(property.id) { $0.relationDatabaseID = id } })) {
                    ForEach(controller.allDatabases(), id: \.id) { Text($0.displayTitle).tag($0.id) }
                }
            case .rollup:
                let relations = controller.schema.properties.filter { $0.type == .relation }
                Picker("Relazione", selection: Binding(get: { current.rollupRelationID ?? "" }, set: { id in controller.updateProperty(property.id) { $0.rollupRelationID = id.isEmpty ? nil : id } })) {
                    Text("Scegli…").tag("")
                    ForEach(relations) { Text($0.name).tag($0.id) }
                }
                if let relation = relations.first(where: { $0.id == current.rollupRelationID }),
                   let target = relation.relationDatabaseID.flatMap({ controller.workspace.page(with: $0) }),
                   let schema = target.schema {
                    Picker("Proprietà", selection: Binding(get: { current.rollupPropertyID ?? "" }, set: { id in controller.updateProperty(property.id) { $0.rollupPropertyID = id.isEmpty ? nil : id } })) {
                        Text("Scegli…").tag("")
                        ForEach(schema.properties) { Text($0.name).tag($0.id) }
                    }
                }
                Picker("Calcola", selection: Binding(get: { current.rollupFunction }, set: { f in controller.updateProperty(property.id) { $0.rollupFunction = f } })) {
                    ForEach(Calculation.rollupOptions(), id: \.id) { Text($0.name).tag($0.id) }
                }
            case .uniqueID:
                TextField("Prefisso (es. TASK)", text: Binding(get: { current.idPrefix }, set: { p in controller.updateProperty(property.id) { $0.idPrefix = p } }))
            case .date:
                Picker("Formato data", selection: Binding(get: { current.dateFormat }, set: { f in controller.updateProperty(property.id) { $0.dateFormat = f } })) {
                    Text("Completa").tag("full"); Text("Relativa").tag("relative"); Text("GG/MM/AAAA").tag("short")
                    Text("MM/GG/AAAA").tag("us"); Text("AAAA/MM/GG").tag("iso")
                }
            default:
                EmptyView()
            }
        }
        .navigationTitle("Opzioni")
        .navigationDestination(item: $editingOption) { option in
            PadOptionEditor(option: option, property: current, controller: controller) { editingOption = nil }
        }
        .onAppear { formula = current.formula }
    }
}
