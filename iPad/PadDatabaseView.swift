import SwiftUI

// MARK: - Contenitore: barra + vista attiva (come DatabaseView del Mac)

extension EnvironmentValues {
    @Entry var databaseIsInline = false
}

struct PadDatabaseView: View {
    let database: Page
    /// Dentro una pagina l'altezza non deve cambiare: sotto ci possono essere dei disegni.
    let isInline: Bool
    @State private var controller: DatabaseController

    init(database: Page, store: PadStore, isInline: Bool = false) {
        self.database = database
        self.isInline = isInline
        _controller = State(initialValue: DatabaseController(database: database, workspace: store))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PadDatabaseToolbar(controller: controller, isInline: isInline)
                .padding(.bottom, 6)
                // I pulsanti da 44 punti non devono alzare la barra di prima, alta 36.
                .padding(.vertical, isInline ? -4 : 0)
            Divider()
            Group {
                switch controller.activeView.layout {
                case .table: PadTableLayout(controller: controller)
                case .board: PadBoardLayout(controller: controller)
                case .list: PadListLayout(controller: controller)
                case .gallery: PadGalleryLayout(controller: controller)
                case .calendar: PadCalendarLayout(controller: controller)
                case .timeline: PadTimelineLayout(controller: controller)
                case .chart: PadChartLayout(controller: controller)
                case .form: PadFormLayout(controller: controller)
                }
            }
            .padding(.top, 6)
        }
        .environment(\.databaseIsInline, isInline)
        .id(controller.activeView.id)
        .onAppear { controller.runRecurring() }
    }
}

/// Database dentro una pagina: titolo modificabile e freccia per aprirlo a pagina intera.
struct PadInlineDatabase: View {
    @Environment(PadStore.self) private var store
    @Bindable var database: Page

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if !database.icon.isEmpty { PadIcon(icon: database.icon).font(.title3) }
                TextField("Database senza titolo", text: Binding(get: { database.title }, set: { database.title = $0; store.touch(database) }))
                    .font(.title2.bold())
                    .fixedSize()
                Button { store.open(database) } label: {
                    Image(systemName: "arrow.up.right").frame(width: 32, height: 32)
                }
                .buttonStyle(.glass).buttonBorderShape(.circle)
                Spacer()
            }
            PadDatabaseView(database: database, store: store, isInline: true)
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Barra: viste, filtra, ordina, cerca, impostazioni, nuovo

struct PadDatabaseToolbar: View {
    @Bindable var controller: DatabaseController
    var isInline = false
    @State private var showFilter = false
    @State private var showSort = false
    @State private var showViewMenu: String?
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Accanto alla barra laterale, in verticale, le viste vanno su una riga loro: si vedono tutte.
            if !isInline, width > 0, width < 560 {
                tabs
                HStack(spacing: 2) { tools }
            } else {
                HStack(spacing: 2) {
                    tabs
                    Spacer(minLength: 4)
                    tools
                }
            }
            if controller.isSearching {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Cerca…", text: $controller.search)
                        .submitLabel(.search)
                    if !controller.search.isEmpty {
                        Button { controller.search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Color(.tertiarySystemFill), in: .capsule)
                .frame(maxWidth: 360)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var tabs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                ForEach(controller.schema.views) { item in
                    PadViewTab(view: item, isActive: item.id == controller.activeView.id, controller: controller)
                }
                Menu {
                    Section("Aggiungi una vista") {
                        ForEach(ViewLayout.allCases) { layout in
                            Button { controller.addView(layout) } label: { Label(layout.name, systemImage: layout.symbol) }
                        }
                    }
                } label: {
                    ToolbarIcon(symbol: "plus")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Aggiungi una vista")
                .disabled(controller.schema.isLocked)
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private var tools: some View {
        let view = controller.activeView
        let hasFilter = !view.filters.isEmpty || !view.filterGroups.isEmpty
        iconButton("line.3.horizontal.decrease", "Filtro", active: hasFilter) { showFilter = true }
            .popover(isPresented: $showFilter) { PadFilterPanel(controller: controller) }
        iconButton("arrow.up.arrow.down", "Ordina", active: !view.sorts.isEmpty) { showSort = true }
            .popover(isPresented: $showSort) { PadSortPanel(controller: controller) }
        iconButton("magnifyingglass", "Cerca", active: controller.isSearching) {
            controller.isSearching.toggle()
            if !controller.isSearching { controller.search = "" }
        }
        iconButton("slider.horizontal.3", "Impostazioni vista", active: false) { controller.showSettings = true }
            .popover(isPresented: $controller.showSettings) { PadViewSettings(controller: controller) }
        PadNewRowButton(controller: controller)
    }

    private func iconButton(_ symbol: String, _ name: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { ToolbarIcon(symbol: symbol, isActive: active) }
            .buttonStyle(.plain).accessibilityLabel(name)
    }
}

/// "Nuovo" con la freccia dei modelli, come il pulsante diviso del Mac.
struct PadNewRowButton: View {
    let controller: DatabaseController

    var body: some View {
        if controller.schema.isLocked {
            Image(systemName: "lock.fill").foregroundStyle(.tertiary).frame(width: 30)
        } else {
            NewRowCapsule { controller.addRow(open: controller.activeView.layout != .table) } templates: {
                    Menu {
                        Button { controller.addRow(template: nil, open: true) } label: { Label("Pagina vuota", systemImage: "doc") }
                        let templates = controller.database.databaseTemplates
                        if !templates.isEmpty {
                            Section("Modelli") {
                                ForEach(templates, id: \.id) { template in
                                    Menu(template.title.isEmpty ? "Senza titolo" : template.title) {
                                        Button { controller.addRow(template: template, open: true) } label: {
                                            Label("Nuova pagina da questo modello", systemImage: "plus")
                                        }
                                        Button { controller.workspace.openRow(template, mode: "center") } label: {
                                            Label("Modifica il modello", systemImage: "pencil")
                                        }
                                        let isDefault = controller.schema.defaultTemplateID == template.id
                                        Toggle("Predefinito", isOn: Binding(get: { isDefault }, set: { _ in
                                            controller.setDefaultTemplate(isDefault ? nil : template.id)
                                        }))
                                        Picker("Ripeti", selection: Binding(
                                            get: { controller.recurrence(of: template) ?? "" },
                                            set: { controller.setRecurrence($0.isEmpty ? nil : $0, for: template) }
                                        )) {
                                            Text("Mai").tag("")
                                            Text("Ogni giorno").tag("daily")
                                            Text("Ogni settimana").tag("weekly")
                                            Text("Ogni mese").tag("monthly")
                                        }
                                    }
                                }
                            }
                        }
                        Divider()
                        Button { controller.addTemplate() } label: { Label("Nuovo modello…", systemImage: "doc.badge.plus") }
                    } label: {
                        NewRowChevron()
                    }
                    .accessibilityLabel("Modelli")
            }
            .padding(.leading, 6)
        }
    }
}

/// Scheda di una vista: tocco per sceglierla; sulla scheda attiva si aprono nome, layout e altre azioni.
struct PadViewTab: View {
    let view: DBView
    let isActive: Bool
    let controller: DatabaseController
    @State private var editing = false

    var body: some View {
        Button {
            if isActive { editing = true } else { controller.activeViewID = view.id }
        } label: {
            ViewTabLabel(name: view.name, symbol: view.layout.symbol, isActive: isActive)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .popover(isPresented: $editing) {
            PadViewMenu(view: view, controller: controller) { editing = false }
        }
    }
}

struct PadViewMenu: View {
    let view: DBView
    let controller: DatabaseController
    var done: () -> Void
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nome vista", text: $name).font(.headline).onSubmit(commit)
                Section {
                    Picker(selection: Binding(get: { view.layout }, set: { controller.setLayout($0) })) {
                        ForEach(ViewLayout.allCases) { layout in Label(layout.name, systemImage: layout.symbol).tag(layout) }
                    } label: {
                        Label("Visualizza come", systemImage: "rectangle.3.group")
                    }
                    Button {
                        done()
                        controller.showSettings = true
                    } label: {
                        Label("Impostazioni vista", systemImage: "slider.horizontal.3")
                    }
                    Button {
                        UIPasteboard.general.string = "quaderno://page/\(controller.database.id.uuidString)?view=\(view.id)"
                        done()
                    } label: {
                        Label("Copia link alla vista", systemImage: "link")
                    }
                }
                Section {
                    Button { controller.duplicateView(view.id); done() } label: {
                        Label("Duplica vista", systemImage: "plus.square.on.square")
                    }
                    if controller.schema.views.count > 1 {
                        Button(role: .destructive) { done(); controller.deleteView(view.id) } label: {
                            Label("Elimina vista", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("Vista")
            .navigationBarTitleDisplayMode(.inline)
        }
        .frame(width: 360, height: 420)
        .onAppear { name = view.name }
        .onDisappear(perform: commit)
    }

    private func commit() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        if !clean.isEmpty, clean != view.name { controller.updateView(view.id) { $0.name = clean } }
    }
}

// MARK: - Tabella

struct PadTableLayout: View {
    let controller: DatabaseController
    @State private var availableWidth: CGFloat = 0

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let props = resolver.visibleProperties(view)
        let rows = controller.rows
        let groups = resolver.groups(rows, by: view.groupBy, view: view)
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                PadTableHeader(controller: controller, props: props, width: width(_:props:))
                if let groups {
                    ForEach(groups.filter { !view.hiddenGroups.contains($0.id) && !(view.hideEmptyGroups && $0.rows.isEmpty) }) { group in
                        PadGroupHeader(group: group, controller: controller, property: resolver.schema.property(view.groupBy))
                        if !controller.collapsedGroups.contains(group.id) {
                            ForEach(group.rows, id: \.id) { row in
                                PadTableRow(controller: controller, row: row, props: props, width: width(_:props:))
                            }
                            addRow(assign: group.assign, property: view.groupBy, props: props)
                        }
                    }
                } else {
                    ForEach(rows, id: \.id) { row in
                        PadTableRow(controller: controller, row: row, props: props, width: width(_:props:))
                    }
                    addRow(assign: nil, property: nil, props: props)
                }
                PadTableFooter(controller: controller, props: props, rows: rows, width: width(_:props:))
            }
            .padding(.bottom, 8)
        }
        .scrollIndicators(.visible)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
    }

    /// Come sul Mac: larghezza salvata; l'ultima colonna assorbe lo spazio libero.
    private func width(_ property: PropertyDef, props: [PropertyDef]) -> CGFloat {
        let view = controller.activeView
        let base = CGFloat(view.columnWidths[property.id] ?? (property.type == .title ? 260 : 180))
        guard property.id == props.last?.id else { return base }
        let used = props.reduce(0) { $0 + CGFloat(view.columnWidths[$1.id] ?? ($1.type == .title ? 260 : 180)) } + 44
        return base + max(0, availableWidth - used)
    }

    private func addRow(assign: PropertyValue?, property: String?, props: [PropertyDef]) -> some View {
        Button {
            var values: [String: PropertyValue] = [:]
            if let assign, let property { values[property] = assign }
            controller.addRow(values: values)
        } label: {
            Label("Nuova pagina", systemImage: "plus")
                .foregroundStyle(.secondary)
                .padding(.leading, 10)
                .frame(width: props.reduce(0) { $0 + width($1, props: props) } + 44, height: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(controller.schema.isLocked ? 0 : 1)
        .allowsHitTesting(!controller.schema.isLocked)
    }
}

struct PadGroupHeader: View {
    let group: DatabaseResolver.Group
    let controller: DatabaseController
    let property: PropertyDef?

    var body: some View {
        let collapsed = controller.collapsedGroups.contains(group.id)
        Button {
            withAnimation(.snappy) {
                if collapsed { controller.collapsedGroups.remove(group.id) } else { controller.collapsedGroups.insert(group.id) }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right").font(.footnote.weight(.bold))
                    .rotationEffect(.degrees(collapsed ? 0 : 90)).foregroundStyle(.secondary)
                GroupTitle(title: group.title, color: property?.type.hasOptions == true ? group.color.map { PadOptionColor.dot($0) } : nil,
                           count: group.rows.count)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
    }
}

struct PadTableHeader: View {
    let controller: DatabaseController
    let props: [PropertyDef]
    let width: (PropertyDef, [PropertyDef]) -> CGFloat

    var body: some View {
        HStack(spacing: 0) {
            ForEach(props) { property in
                PadHeaderCell(controller: controller, property: property, width: width(property, props))
            }
            Menu {
                Section("Tipo di proprietà") {
                    ForEach(PropertyType.creatable) { type in
                        Button { controller.addProperty(type: type, after: props.last?.id) } label: { Label(type.name, systemImage: type.symbol) }
                    }
                }
            } label: {
                Image(systemName: "plus").foregroundStyle(.secondary).frame(width: 44, height: 40).contentShape(Rectangle())
            }
            .opacity(controller.schema.isLocked ? 0 : 1)
            .allowsHitTesting(!controller.schema.isLocked)
        }
        .frame(height: 40)
        .overlay(alignment: .bottom) { Divider() }
    }
}

struct PadHeaderCell: View {
    let controller: DatabaseController
    let property: PropertyDef
    let width: CGFloat
    @State private var editing = false
    @State private var startWidth: CGFloat?

    var body: some View {
        Button { editing = true } label: {
            HStack(spacing: 6) {
                Text(property.name).font(Look.sideHeader).lineLimit(1)
                Spacer(minLength: 0)
                if controller.activeView.sorts.contains(where: { $0.propertyID == property.id }) {
                    Image(systemName: "arrow.up.arrow.down").font(.caption2)
                }
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(width: width, height: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Bordo trascinabile per allargare la colonna, come sul Mac.
        .overlay(alignment: .trailing) {
            Rectangle().fill(.clear).frame(width: 16).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2).onChanged { value in
                    let base = startWidth ?? width
                    startWidth = base
                    controller.updateView { $0.columnWidths[property.id] = Double(max(100, base + value.translation.width)) }
                }.onEnded { _ in startWidth = nil })
                .offset(x: 8)
        }
        .popover(isPresented: $editing) {
            PadPropertyMenu(controller: controller, property: property) { editing = false }
        }
    }
}

struct PadTableRow: View {
    let controller: DatabaseController
    let row: Page
    let props: [PropertyDef]
    let width: (PropertyDef, [PropertyDef]) -> CGFloat

    var body: some View {
        let view = controller.activeView
        HStack(spacing: 0) {
            ForEach(props) { property in
                Group {
                    if property.type == .title {
                        PadTitleCell(controller: controller, row: row)
                    } else {
                        PadEditableCell(row: row, property: property, controller: controller, wrap: view.wrapCells)
                    }
                }
                .frame(width: width(property, props), alignment: .leading)
                .overlay(alignment: .trailing) {
                    if view.verticalLines { Rectangle().fill(Color(.separator).opacity(0.5)).frame(width: 0.5) }
                }
            }
            Color.clear.frame(width: 44)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Color(.separator)).frame(height: 0.5) }
        .background(controller.resolver.rowColor(row, view: view).map { PadOptionColor.background($0).opacity(0.55) } ?? .clear)
        .contextMenu { PadRowMenu(controller: controller, row: row) }
    }
}

/// Titolo della riga: si scrive direttamente; il pulsante a destra apre la pagina (l'"APRI" del Mac).
struct PadTitleCell: View {
    let controller: DatabaseController
    @Bindable var row: Page

    var body: some View {
        HStack(spacing: 6) {
            if !row.icon.isEmpty { PadIcon(icon: row.icon) }
            TextField("Senza titolo", text: Binding(get: { row.title }, set: { row.title = $0; row.touch() }))
                .font(.body.weight(.medium))
                .disabled(controller.schema.isLocked)
            Button { controller.open(row) } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 10)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

struct PadRowMenu: View {
    let controller: DatabaseController
    let row: Page

    var body: some View {
        Button { controller.open(row) } label: { Label("Apri", systemImage: "arrow.up.left.and.arrow.down.right") }
        Button { controller.duplicateRow(row) } label: { Label("Duplica", systemImage: "plus.square.on.square") }
        Button(role: .destructive) { controller.deleteRow(row) } label: { Label("Elimina", systemImage: "trash") }
    }
}

struct PadTableFooter: View {
    let controller: DatabaseController
    let props: [PropertyDef]
    let rows: [Page]
    let width: (PropertyDef, [PropertyDef]) -> CGFloat

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        HStack(spacing: 0) {
            ForEach(props) { property in
                let calc = view.calculations[property.id]
                Menu {
                    ForEach(Calculation.options(for: property.type), id: \.id) { option in
                        Button(option.name) { controller.updateView { $0.calculations[property.id] = option.id == "none" ? nil : option.id } }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Spacer(minLength: 0)
                        if let calc, let value = Calculation.compute(calc, values: rows.map { resolver.value($0, property) }) {
                            Text(Calculation.shortLabel(calc)).foregroundStyle(Color(.secondaryLabel))
                            Text(resolver.display(value, property)).foregroundStyle(Color(.label))
                        } else {
                            Text("Calcola").foregroundStyle(Color(.tertiaryLabel))
                        }
                    }
                    .font(.footnote)
                    .padding(.horizontal, 10)
                    .frame(width: width(property, props), height: 40)
                    .contentShape(Rectangle())
                }
            }
        }
    }
}
