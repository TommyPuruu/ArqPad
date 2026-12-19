#if os(macOS)
import AppKit
import SwiftUI

// MARK: - Contenitore: barra + vista attiva

struct DatabaseView: View {
    let database: Page
    let workspace: Workspace
    var inline = true
    @State private var controller: DatabaseController

    init(database: Page, workspace: Workspace, inline: Bool = true) {
        self.database = database
        self.workspace = workspace
        self.inline = inline
        _controller = State(initialValue: DatabaseController(database: database, workspace: workspace))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DatabaseToolbar(controller: controller)
                .padding(.bottom, 4)
            Divider().opacity(0.6)
            Group {
                switch controller.activeView.layout {
                case .table: TableLayoutView(controller: controller)
                case .board: BoardLayoutView(controller: controller)
                case .list: ListLayoutView(controller: controller)
                case .gallery: GalleryLayoutView(controller: controller)
                case .calendar: CalendarLayoutView(controller: controller)
                case .timeline, .chart: ChartLayoutView(controller: controller)
                case .form: FormLayoutView(controller: controller)
                }
            }
            .padding(.top, 4)
        }
        .id(controller.activeView.id)
        .onChange(of: workspace.linkTarget, initial: true) { _, target in
            guard let target, target.pageID == database.id, let viewID = target.viewID,
                  controller.schema.views.contains(where: { $0.id == viewID }) else { return }
            controller.activeViewID = viewID
        }
    }
}

// MARK: - Barra: viste, cerca, filtra, ordina, nuovo

struct DatabaseToolbar: View {
    @Bindable var controller: DatabaseController
    @State private var showFilter = false
    @State private var showSort = false
    @State private var showAddView = false

    var body: some View {
        let schema = controller.schema
        HStack(spacing: 2) {
            ForEach(schema.views) { view in
                ViewTab(view: view, isActive: view.id == controller.activeView.id, controller: controller)
            }
            Button { showAddView = true } label: {
                Image(systemName: "plus").frame(width: 16, height: 16)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).tint(nil)
            .help("Aggiungi una vista")
            .popover(isPresented: $showAddView, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Aggiungi una vista").font(.system(size: 12)).foregroundStyle(Theme.tertiaryText).padding(8)
                    ForEach(ViewLayout.allCases) { layout in
                        Button { controller.addView(layout); showAddView = false } label: {
                            Label(layout.name, systemImage: layout.symbol)
                                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading).padding(.horizontal, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).hoverBackground()
                    }
                }
                .font(.system(size: 14)).frame(width: 200).padding(.bottom, 6)
            }
            Spacer(minLength: 8)
            if controller.isSearching {
                TextField("Cerca…", text: $controller.search)
                    .textFieldStyle(.plain).font(.system(size: 13)).frame(width: 150)
                    .padding(.horizontal, 12).frame(height: 28)
                    .glassEffect(.regular, in: .capsule)
                    .onExitCommand { controller.search = ""; controller.isSearching = false }
            }
            let hasFilter = !controller.activeView.filters.isEmpty || !controller.activeView.filterGroups.isEmpty
            let hasSort = !controller.activeView.sorts.isEmpty
            iconButton("line.3.horizontal.decrease", active: hasFilter, help: "Filtro") { showFilter = true }
                .popover(isPresented: $showFilter, arrowEdge: .bottom) { FilterPanel(controller: controller) }
            iconButton("arrow.up.arrow.down", active: hasSort, help: "Ordina") { showSort = true }
                .popover(isPresented: $showSort, arrowEdge: .bottom) { SortPanel(controller: controller) }
            iconButton("magnifyingglass", active: controller.isSearching, help: "Cerca") {
                controller.isSearching.toggle()
                if !controller.isSearching { controller.search = "" }
            }
            iconButton("slider.horizontal.3", active: false, help: "Impostazioni vista") { controller.showSettings = true }
                .popover(isPresented: $controller.showSettings, arrowEdge: .bottom) { ViewSettingsPanel(controller: controller) }
            NewRowButton(controller: controller)
        }
        .padding(.vertical, 2)
        .frame(minHeight: 32)
    }

    private func iconButton(_ symbol: String, active: Bool, help: String, action: @escaping () -> Void) -> some View {
        // Vetro di sistema; nel colore del tema quando il filtro o l'ordinamento è attivo.
        Button(action: action) {
            // Riquadro fisso: tutti i cerchi della stessa misura, qualunque sia il simbolo.
            Image(systemName: symbol).frame(width: 16, height: 16)
        }
        .buttonStyle(.glass).buttonBorderShape(.circle).tint(active ? Theme.accent : nil).help(help)
    }
}

struct NewRowButton: View {
    let controller: DatabaseController
    var body: some View {
        if controller.schema.isLocked {
            Image(systemName: "lock.fill").font(.system(size: 11)).foregroundStyle(Theme.tertiaryText).padding(.leading, 4).help("Database bloccato")
        } else {
            content
        }
    }

    @ViewBuilder private var content: some View {
        // Come il pulsante diviso di Notion: "Nuovo" aggiunge subito una riga, la freccia apre i modelli.
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 4) {
                Button { controller.addRow(open: controller.activeView.layout != .table) } label: {
                    Label("Nuovo", systemImage: "plus")
                }
                .buttonStyle(.glassProminent).buttonBorderShape(.capsule).tint(Theme.accent)
                NativeMenuButton { templateEntries } label: {
                    Image(systemName: "chevron.down").frame(width: 14, height: 14)
                }
                .buttonStyle(.glassProminent).buttonBorderShape(.circle).tint(Theme.accent)
                .help("Modelli")
            }
        }
        .fixedSize()
        .padding(.leading, 4)
    }

    private var templateEntries: [MenuEntry] {
        let templates = controller.database.databaseTemplates
        var entries: [MenuEntry] = [.item("Pagina vuota", symbol: "doc") { controller.addRow(template: nil) }]
        if !templates.isEmpty { entries.append(.separator) }
        for t in templates {
            let repeating = controller.recurrence(of: t)
            let isDefault = controller.schema.defaultTemplateID == t.id
            let repeats: [(String, String)] = [("", "Mai"), ("daily", "Ogni giorno"), ("weekly", "Ogni settimana"), ("monthly", "Ogni mese")]
            entries.append(.submenu((t.title.isEmpty ? "Senza titolo" : t.title) + (repeating == nil ? "" : " · si ripete"),
                                    symbol: repeating == nil ? "doc" : "repeat", [
                .item("Nuova pagina da questo modello", symbol: "plus") { controller.addRow(template: t) },
                .item("Modifica il modello", symbol: "pencil") { controller.workspace.openRow(t, mode: "center") },
                .item("Predefinito", checked: isDefault) { controller.setDefaultTemplate(isDefault ? nil : t.id) },
                .submenu("Ripeti", symbol: "repeat", repeats.map { key, name in
                    .item(name, checked: (repeating ?? "") == key) { controller.setRecurrence(key.isEmpty ? nil : key, for: t) }
                }),
            ]))
        }
        entries += [.separator, .item("Nuovo modello…", symbol: "doc.badge.plus") { controller.addTemplate() }]
        return entries
    }
}

struct ViewTab: View {
    let view: DBView
    let isActive: Bool
    let controller: DatabaseController
    @State private var menu = false
    @State private var rename = ""
    @State private var renaming = false

    var body: some View {
        Button {
            if isActive { menu = true } else { controller.activeViewID = view.id }
        } label: {
            Label(view.name, systemImage: view.layout.symbol)
                .lineLimit(1)
                .fontWeight(isActive ? .semibold : .regular)
                .foregroundStyle(isActive ? Theme.text : Theme.secondaryText)
        }
        // Scheda della vista: vetro di sistema; quella attiva in grassetto.
        .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
        .popover(isPresented: $menu, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    SettingsIcon(symbol: view.layout.symbol, color: .systemBlue).scaleEffect(1.3).frame(width: 30)
                    TextField("Nome vista", text: $rename)
                        .textFieldStyle(.plain).font(.system(size: 15, weight: .bold))
                        .onSubmit { commit(); menu = false }
                }
                PanelGroup {
                    Menu {
                        ForEach(ViewLayout.allCases) { layout in
                            Button { controller.setLayout(layout); menu = false } label: { Label(layout.name, systemImage: layout.symbol) }
                        }
                    } label: { PanelRowLabel(symbol: "rectangle.3.group", color: .systemBlue, title: "Visualizza come", value: view.layout.name, chevron: true) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).hoverBackground(cornerRadius: 10)
                    PanelDivider()
                    menuButton("Impostazioni vista", "slider.horizontal.3", .systemGray) { menu = false; controller.showSettings = true }
                    PanelDivider()
                    menuButton("Copia link alla vista", "link", .systemTeal) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("quaderno://page/\(controller.database.id.uuidString)?view=\(view.id)", forType: .string)
                        menu = false
                    }
                }
                PanelGroup {
                    menuButton("Duplica vista", "plus.square.on.square", .systemGray) { controller.duplicateView(view.id); menu = false }
                    if controller.schema.views.count > 1 {
                        PanelDivider()
                        menuButton("Elimina vista", "trash", .systemRed, destructive: true) { menu = false; controller.deleteView(view.id) }
                    }
                }
            }
            .font(.system(size: 13)).padding(14).frame(width: 290)
            .onAppear { rename = view.name }
            .onDisappear(perform: commit)
        }
    }

    private func commit() {
        let clean = rename.trimmingCharacters(in: .whitespaces)
        if !clean.isEmpty && clean != view.name { controller.updateView(view.id) { $0.name = clean } }
    }

    private func menuButton(_ title: String, _ symbol: String, _ color: NSColor, destructive: Bool = false,
                            _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            PanelRowLabel(symbol: symbol, color: color, title: title, destructive: destructive)
        }.buttonStyle(.plain).hoverBackground(cornerRadius: 10)
    }
}

// MARK: - Filtri e ordinamenti

struct FilterPanel: View {
    let controller: DatabaseController
    /// Dentro "Impostazioni vista" il titolo è già nell'intestazione e il pannello non ha larghezza propria.
    var embedded = false

    var body: some View {
        let view = controller.activeView
        let total = view.filters.count + view.filterGroups.count
        VStack(alignment: .leading, spacing: 8) {
            if !embedded { Text("Filtri").font(.system(size: 15, weight: .bold)) }
            if total == 0 {
                Text("Mostra solo le righe che rispettano delle condizioni.").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
            }
            ForEach(Array(view.filters.enumerated()), id: \.element.id) { index, filter in
                FilterRow(controller: controller, filter: filter) { change in
                    controller.updateView { v in if v.filters.indices.contains(index) { change(&v.filters[index]) } }
                } remove: {
                    controller.updateView { v in if v.filters.indices.contains(index) { v.filters.remove(at: index) } }
                }
            }
            ForEach(Array(view.filterGroups.enumerated()), id: \.element.id) { gIndex, group in
                FilterGroupCard(controller: controller, group: group, index: gIndex)
            }
            HStack {
                Menu {
                    ForEach(controller.schema.properties) { p in
                        Button { addFilter(p) } label: { Label(p.name, systemImage: p.type.symbol) }
                    }
                } label: { Label("Aggiungi filtro", systemImage: "plus.circle.fill") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .foregroundStyle(Theme.accent)
                Button { controller.updateView { $0.filterGroups.append(FilterGroup()) } } label: {
                    Label("Aggiungi gruppo", systemImage: "square.stack.3d.up")
                }
                .buttonStyle(.plain).foregroundStyle(Theme.accent)
                .help("Un gruppo di condizioni con il suo E/O")
                Spacer()
                if total > 1 {
                    Picker("", selection: Binding(get: { view.filterAny }, set: { v in controller.updateView { $0.filterAny = v } })) {
                        Text("Tutti (E)").tag(false)
                        Text("Qualsiasi (O)").tag(true)
                    }.labelsHidden().fixedSize()
                }
            }
            if total > 0 {
                Button("Elimina filtri", role: .destructive) { controller.updateView { $0.filters = []; $0.filterGroups = [] } }
                    .buttonStyle(.plain).foregroundStyle(.red)
            }
        }
        .font(.system(size: 13)).padding(embedded ? 0 : 16).frame(width: embedded ? nil : 500)
    }

    private func addFilter(_ p: PropertyDef) {
        let op = FilterOp.available(for: p.type).first ?? .contains
        controller.updateView { $0.filters.append(ViewFilter(propertyID: p.id, op: op)) }
    }
}

/// Gruppo di filtri: le sue condizioni si combinano con il suo E/O.
struct FilterGroupCard: View {
    let controller: DatabaseController
    let group: FilterGroup
    let index: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "square.stack.3d.up").foregroundStyle(Theme.secondaryText)
                Text("Gruppo").font(.system(size: 12, weight: .semibold))
                Picker("", selection: Binding(get: { group.any }, set: { v in update { $0.any = v } })) {
                    Text("Tutte (E)").tag(false)
                    Text("Almeno una (O)").tag(true)
                }.labelsHidden().fixedSize().controlSize(.small)
                Spacer()
                Button { controller.updateView { v in if v.filterGroups.indices.contains(index) { v.filterGroups.remove(at: index) } } } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain).foregroundStyle(.red).help("Elimina il gruppo")
            }
            ForEach(Array(group.filters.enumerated()), id: \.element.id) { fIndex, filter in
                FilterRow(controller: controller, filter: filter) { change in
                    update { g in if g.filters.indices.contains(fIndex) { change(&g.filters[fIndex]) } }
                } remove: {
                    update { g in if g.filters.indices.contains(fIndex) { g.filters.remove(at: fIndex) } }
                }
            }
            Menu {
                ForEach(controller.schema.properties) { p in
                    Button { update { $0.filters.append(ViewFilter(propertyID: p.id, op: FilterOp.available(for: p.type).first ?? .contains)) } } label: {
                        Label(p.name, systemImage: p.type.symbol)
                    }
                }
            } label: { Label("Condizione nel gruppo", systemImage: "plus") }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .font(.system(size: 12)).foregroundStyle(Theme.accent)
        }
        .padding(10)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.divider, lineWidth: 1))
    }

    private func update(_ change: @escaping (inout FilterGroup) -> Void) {
        controller.updateView { v in if v.filterGroups.indices.contains(index) { change(&v.filterGroups[index]) } }
    }
}

struct FilterRow: View {
    let controller: DatabaseController
    let filter: ViewFilter
    let update: (@escaping (inout ViewFilter) -> Void) -> Void
    let remove: () -> Void

    var body: some View {
        let schema = controller.schema
        let property = schema.property(filter.propertyID)
        HStack(spacing: 6) {
            Menu(property?.name ?? "?") {
                ForEach(schema.properties) { p in
                    Button(p.name) {
                        update { f in
                            f.propertyID = p.id
                            f.op = FilterOp.available(for: p.type).first ?? .contains
                            f.value = ""
                        }
                    }
                }
            }.menuStyle(.button).fixedSize()
            Menu(filter.op.name) {
                ForEach(FilterOp.available(for: property?.type ?? .text), id: \.self) { op in
                    Button(op.name) { update { $0.op = op } }
                }
            }.menuStyle(.button).fixedSize()
            if filter.op.needsValue {
                if let property, property.type.hasOptions {
                    Menu(property.options.first { $0.id == filter.value || $0.name == filter.value }?.name ?? "Scegli…") {
                        ForEach(property.options) { o in Button(o.name) { update { $0.value = o.id } } }
                    }.menuStyle(.button).fixedSize()
                } else {
                    TextField(property?.type == .date ? "oggi, domani, 25/12/2026" : "Valore", text: Binding(
                        get: { filter.value },
                        set: { s in update { $0.value = s } }))
                        .textFieldStyle(.roundedBorder)
                }
            }
            Spacer(minLength: 0)
            Button { remove() } label: { Image(systemName: "minus.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.red).help("Rimuovi filtro")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
    }
}

struct SortPanel: View {
    let controller: DatabaseController
    var embedded = false

    var body: some View {
        let view = controller.activeView
        VStack(alignment: .leading, spacing: 8) {
            if !embedded { Text("Ordina").font(.system(size: 15, weight: .bold)) }
            if view.sorts.isEmpty { Text("Scegli in che ordine mostrare le righe.").font(.system(size: 12)).foregroundStyle(Theme.secondaryText) }
            ForEach(Array(view.sorts.enumerated()), id: \.element.id) { index, sort in
                HStack {
                    Menu(controller.schema.property(sort.propertyID)?.name ?? "?") {
                        ForEach(controller.schema.properties) { p in
                            Button(p.name) { controller.updateView { $0.sorts[index].propertyID = p.id } }
                        }
                    }.menuStyle(.button).fixedSize()
                    Picker("", selection: Binding(get: { sort.ascending }, set: { a in controller.updateView { $0.sorts[index].ascending = a } })) {
                        Text("Crescente").tag(true)
                        Text("Decrescente").tag(false)
                    }.labelsHidden().fixedSize()
                    Spacer()
                    Button { controller.updateView { $0.sorts.remove(at: index) } } label: { Image(systemName: "minus.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.red).help("Rimuovi ordinamento")
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
            }
            Menu {
                ForEach(controller.schema.properties) { p in
                    Button { controller.updateView { $0.sorts.append(ViewSort(propertyID: p.id)) } } label: { Label(p.name, systemImage: p.type.symbol) }
                }
            } label: { Label("Aggiungi ordinamento", systemImage: "plus.circle.fill") }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.accent)
        }
        .font(.system(size: 13)).padding(embedded ? 0 : 16).frame(width: embedded ? nil : 360)
    }
}

/// Colore condizionale come in Notion: regole "se la proprietà ... allora colora la riga".
struct ColorRulesSection: View {
    let controller: DatabaseController

    var body: some View {
        let view = controller.activeView
        VStack(alignment: .leading, spacing: 6) {
            if view.colorRules.isEmpty {
                Text("Colora le righe che rispettano una condizione.").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
            }
            ForEach(Array(view.colorRules.enumerated()), id: \.element.id) { index, rule in
                HStack(spacing: 4) {
                    Menu(controller.schema.property(rule.propertyID)?.name ?? "?") {
                        ForEach(controller.schema.properties) { p in
                            Button(p.name) { controller.updateView { $0.colorRules[index].propertyID = p.id } }
                        }
                    }.menuStyle(.button).fixedSize()
                    Menu(rule.op.name) {
                        ForEach(FilterOp.available(for: controller.schema.property(rule.propertyID)?.type ?? .text), id: \.self) { op in
                            Button(op.name) { controller.updateView { $0.colorRules[index].op = op } }
                        }
                    }.menuStyle(.button).fixedSize()
                    if rule.op.needsValue {
                        TextField("Valore", text: Binding(get: { rule.value }, set: { s in controller.updateView { $0.colorRules[index].value = s } }))
                            .textFieldStyle(.roundedBorder)
                    }
                    Menu {
                        ForEach(OptionColor.ids, id: \.self) { c in Button(OptionColor.name(c)) { controller.updateView { $0.colorRules[index].color = c } } }
                    } label: { Circle().fill(OptionColor.background(rule.color)).frame(width: 18, height: 18) }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    Button { controller.updateView { $0.colorRules.remove(at: index) } } label: { Image(systemName: "minus.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.red).help("Rimuovi regola")
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
            }
            Menu {
                ForEach(controller.schema.properties) { p in
                    Button { controller.updateView { $0.colorRules.append(ColorRule(propertyID: p.id, op: FilterOp.available(for: p.type).first ?? .contains)) } } label: { Label(p.name, systemImage: p.type.symbol) }
                }
            } label: { Label("Aggiungi regola", systemImage: "plus.circle.fill") }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.accent)
        }
    }
}

// MARK: - Impostazioni della vista

/// Pannello "Impostazioni vista" come in Notion: elenco con sottopagine.
struct ViewSettingsPanel: View {
    let controller: DatabaseController
    @State private var page: String?
    @State private var name = ""
    /// La vista che si sta modificando: se nel frattempo cambia la vista attiva, il nome resta a questa.
    @State private var viewID: String?

    var body: some View {
        let view = controller.activeView
        VStack(alignment: .leading, spacing: 0) {
            if let page {
                PanelBackHeader(back: "Impostazioni vista", title: title(of: page)) { self.page = nil }
                ScrollView { subpage(page).padding(.horizontal, 14).padding(.bottom, 14) }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            SettingsIcon(symbol: view.layout.symbol, color: .systemBlue).scaleEffect(1.3).frame(width: 30)
                            TextField("Nome vista", text: $name)
                                .textFieldStyle(.plain)
                                .font(.system(size: 15, weight: .bold))
                                .onSubmit(commitName)
                        }
                        .padding(.top, 2)
                        PanelGroup {
                            nav("layout", "rectangle.3.group", .systemBlue, "Layout", view.layout.name)
                            PanelDivider()
                            nav("properties", "eye", .systemGray, "Proprietà visibili", "\(controller.resolver.visibleProperties(view).count)")
                            PanelDivider()
                            nav("filter", "line.3.horizontal.decrease", .systemIndigo, "Filtra", view.filters.count + view.filterGroups.count == 0 ? "" : "\(view.filters.count + view.filterGroups.count)")
                            PanelDivider()
                            nav("sort", "arrow.up.arrow.down", .systemOrange, "Ordina", view.sorts.isEmpty ? "" : "\(view.sorts.count)")
                            PanelDivider()
                            nav("group", "square.grid.3x1.below.line.grid.1x2", .systemGreen, "Gruppo", controller.schema.property(view.groupBy ?? "")?.name ?? "")
                            PanelDivider()
                            nav("color", "paintbrush.fill", .systemPink, "Colore condizionale", view.colorRules.isEmpty ? "" : "\(view.colorRules.count)")
                        }
                        PanelGroup {
                            action("link", .systemTeal, "Copia link alla vista") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString("quaderno://page/\(controller.database.id.uuidString)?view=\(view.id)", forType: .string)
                            }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Origine dati").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondaryText).padding(.leading, 4)
                            PanelGroup {
                                nav("editProperties", "list.bullet.rectangle", .systemPurple, "Modifica proprietà", "\(controller.schema.properties.count)")
                                PanelDivider()
                                HStack(spacing: 10) {
                                    SettingsIcon(symbol: "lock.fill", color: .systemGray)
                                    Text("Blocca database")
                                    Spacer()
                                    Toggle("", isOn: Binding(get: { controller.schema.isLocked }, set: { w in controller.updateSchema { $0.isLocked = w } }))
                                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                                }
                                .padding(.horizontal, 9).frame(height: 36)
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
        .font(.system(size: 13))
        .frame(width: 320, height: 470)
        .onAppear { name = view.name; viewID = view.id }
        .onDisappear(perform: commitName)
    }

    private func commitName() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        guard let viewID, let original = controller.schema.views.first(where: { $0.id == viewID }) else { return }
        if !clean.isEmpty && clean != original.name { controller.updateView(viewID) { $0.name = clean } }
    }

    private func title(of page: String) -> String {
        switch page {
        case "layout": "Layout"
        case "properties": "Proprietà visibili"
        case "filter": "Filtra"
        case "sort": "Ordina"
        case "group": "Gruppo"
        case "color": "Colore condizionale"
        default: "Modifica proprietà"
        }
    }

    private func nav(_ id: String, _ symbol: String, _ color: NSColor, _ title: String, _ value: String) -> some View {
        Button { page = id } label: {
            PanelRowLabel(symbol: symbol, color: color, title: title, value: value, chevron: true)
        }
        .buttonStyle(.plain).hoverBackground(cornerRadius: 10)
    }

    private func action(_ symbol: String, _ color: NSColor, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { PanelRowLabel(symbol: symbol, color: color, title: title) }
            .buttonStyle(.plain).hoverBackground(cornerRadius: 10)
    }

    @ViewBuilder
    private func subpage(_ page: String) -> some View {
        let view = controller.activeView
        let schema = controller.schema
        VStack(alignment: .leading, spacing: 10) {
            switch page {
            case "layout":
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(ViewLayout.allCases) { layout in
                        Button { controller.setLayout(layout) } label: {
                            VStack(spacing: 4) {
                                Image(systemName: layout.symbol).font(.system(size: 16))
                                Text(layout.name).font(.system(size: 12))
                            }
                            .foregroundStyle(view.layout == layout ? Theme.text : Theme.secondaryText)
                            .frame(maxWidth: .infinity).frame(height: 60)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(view.layout == layout ? Theme.accent.opacity(0.3) : Color(nsColor: .quaternarySystemFill)))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(view.layout == layout ? Theme.accent : .clear, lineWidth: 1.5))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                if view.layout == .calendar || view.layout == .timeline {
                    Picker("Mostra per data", selection: Binding(get: { view.dateProperty ?? "" }, set: { g in controller.updateView { $0.dateProperty = g.isEmpty ? nil : g } })) {
                        ForEach(schema.properties.filter { $0.type == .date || $0.type == .createdTime || $0.type == .lastEditedTime }) { Text($0.name).tag($0.id) }
                    }
                }
                if view.layout == .chart {
                    Picker("Tipo di grafico", selection: Binding(get: { view.chartType }, set: { t in controller.updateView { $0.chartType = t } })) {
                        Text("Barre").tag("bar"); Text("Righe").tag("line"); Text("Torta").tag("donut")
                    }
                }
                Picker("Apri le pagine in", selection: Binding(get: { view.openIn }, set: { m in controller.updateView { $0.openIn = m } })) {
                    Text("Anteprima laterale").tag("side"); Text("Anteprima centrale").tag("center"); Text("Pagina intera").tag("full")
                }
                Toggle("Mostra linee verticali", isOn: Binding(get: { view.verticalLines }, set: { w in controller.updateView { $0.verticalLines = w } }))
                Toggle("Testo a capo in tutte le colonne", isOn: Binding(get: { view.wrapCells }, set: { w in controller.updateView { $0.wrapCells = w } }))
                if view.layout == .table {
                    Toggle("Blocca la colonna del titolo", isOn: Binding(get: { view.freezeTitle }, set: { w in
                        controller.updateView { $0.freezeTitle = w }
                        if !w { controller.tableScrollX = 0 }
                    }))
                }
            case "properties":
                let ordered = controller.resolver.orderedProperties(view)
                PanelGroup {
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { index, p in
                        if index > 0 { PanelDivider(inset: 36) }
                        HStack(spacing: 10) {
                            Image(systemName: p.type.symbol).frame(width: 18).foregroundStyle(Theme.secondaryText)
                            Text(p.name)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { p.type == .title || !view.hiddenProperties.contains(p.id) },
                                set: { show in
                                    controller.updateView { v in
                                        v.hiddenProperties.removeAll { $0 == p.id }
                                        if !show { v.hiddenProperties.append(p.id) }
                                    }
                                }))
                                .labelsHidden().disabled(p.type == .title)
                        }
                        .padding(.horizontal, 9).frame(height: 34)
                    }
                }
            case "filter":
                FilterPanel(controller: controller, embedded: true)
            case "sort":
                SortPanel(controller: controller, embedded: true)
            case "group":
                Picker("Raggruppa per", selection: Binding(get: { view.groupBy ?? "" }, set: { g in controller.updateView { $0.groupBy = g.isEmpty ? nil : g } })) {
                    Text("Nessuno").tag("")
                    ForEach(schema.properties.filter { $0.type != .title }) { Text($0.name).tag($0.id) }
                }
                if view.groupBy != nil, view.layout == .board {
                    Picker("Sottogruppi per", selection: Binding(get: { view.subGroupBy ?? "" }, set: { g in controller.updateView { $0.subGroupBy = g.isEmpty ? nil : g } })) {
                        Text("Nessuno").tag("")
                        ForEach(schema.properties.filter { $0.type != .title && $0.id != view.groupBy }) { Text($0.name).tag($0.id) }
                    }
                }
                if view.groupBy != nil {
                    Toggle("Nascondi gruppi vuoti", isOn: Binding(get: { view.hideEmptyGroups }, set: { w in controller.updateView { $0.hideEmptyGroups = w } }))
                }
            case "color":
                ColorRulesSection(controller: controller)
            default:
                PanelGroup {
                    ForEach(Array(schema.properties.enumerated()), id: \.element.id) { index, p in
                        if index > 0 { PanelDivider(inset: 36) }
                        HStack(spacing: 10) {
                            Image(systemName: p.type.symbol).frame(width: 18).foregroundStyle(Theme.secondaryText)
                            Text(p.name)
                            Spacer()
                            Text(p.type.name).foregroundStyle(Theme.secondaryText)
                        }
                        .padding(.horizontal, 9).frame(height: 34)
                    }
                }
                Menu {
                    ForEach(PropertyType.creatable) { t in
                        Button { controller.addProperty(type: t) } label: { Label(t.name, systemImage: t.symbol) }
                    }
                } label: { Label("Nuova proprietà", systemImage: "plus.circle.fill") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().foregroundStyle(Theme.accent)
            }
        }
        .font(.system(size: 13)).toggleStyle(.switch).controlSize(.small)
    }
}

// MARK: - Vista Tabella

struct TableLayoutView: View {
    let controller: DatabaseController

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        let props = resolver.visibleProperties(view)
        let allRows = controller.rows
        let groups = resolver.groups(allRows, by: view.groupBy, view: view)
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                TableHeader(controller: controller, props: props)
                if let groups {
                    ForEach(groups) { group in
                        GroupHeader(group: group, controller: controller, property: resolver.schema.property(view.groupBy))
                        if !controller.collapsedGroups.contains(group.id) {
                            ForEach(group.rows, id: \.id) { row in TableRow(controller: controller, row: row, props: props) }
                            addRowButton(assign: group.assign, groupProperty: view.groupBy)
                        }
                    }
                } else {
                    ForEach(allRows, id: \.id) { row in TableRow(controller: controller, row: row, props: props) }
                    addRowButton(assign: nil, groupProperty: nil)
                }
                TableFooter(controller: controller, props: props, rows: allRows)
            }
            .padding(.bottom, 8)
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, x in
            if controller.activeView.freezeTitle { controller.tableScrollX = max(0, x) }
        }
        // Come in Notion la tabella occupa tutta la larghezza: l'ultima colonna assorbe lo spazio libero.
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { controller.tableAvailableWidth = $0 }
    }

    private func addRowButton(assign: PropertyValue?, groupProperty: String?) -> some View {
        Button {
            var values: [String: PropertyValue] = [:]
            if let assign, let groupProperty { values[groupProperty] = assign }
            controller.addRow(values: values)
        } label: {
            HStack(spacing: 6) { Image(systemName: "plus"); Text("Nuova pagina") }
                .font(.system(size: 14)).foregroundStyle(Theme.tertiaryText)
                .padding(.leading, 8).frame(width: tableWidth, height: 33, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hoverBackground(cornerRadius: 0)
        .opacity(controller.schema.isLocked ? 0 : 1).allowsHitTesting(!controller.schema.isLocked)
        .overlay(alignment: .top) { Rectangle().fill(Theme.divider).frame(height: 1) }
    }

    private var tableWidth: CGFloat {
        let props = controller.resolver.visibleProperties(controller.activeView)
        return max(controller.tableAvailableWidth, props.reduce(0) { $0 + columnWidth(controller.activeView, $1) } + 60)
    }
}

func columnWidth(_ view: DBView, _ property: PropertyDef) -> CGFloat {
    CGFloat(view.columnWidths[property.id] ?? (property.type == .title ? 260 : 170))
}

extension DatabaseController {
    /// Larghezza mostrata: quella salvata, più lo spazio libero se è l'ultima colonna.
    func displayWidth(_ property: PropertyDef, _ props: [PropertyDef]) -> CGFloat {
        let base = columnWidth(activeView, property)
        guard property.id == props.last?.id else { return base }
        let used = props.reduce(0) { $0 + columnWidth(activeView, $1) } + 60
        return base + max(0, tableAvailableWidth - used)
    }
}

struct GroupHeader: View {
    let group: DatabaseResolver.Group
    let controller: DatabaseController
    let property: PropertyDef?

    var body: some View {
        let collapsed = controller.collapsedGroups.contains(group.id)
        HStack(spacing: 6) {
            Button {
                if collapsed { controller.collapsedGroups.remove(group.id) } else { controller.collapsedGroups.insert(group.id) }
            } label: {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(collapsed ? 0 : 90)).frame(width: 18, height: 18).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Theme.secondaryText)
            if let color = group.color, property?.type.hasOptions == true {
                OptionChip(option: SelectOption(name: group.title, color: color), isStatus: property?.type == .status)
            } else {
                Text(group.title).font(.system(size: 14, weight: .medium))
            }
            Text("\(group.rows.count)").font(.system(size: 13)).foregroundStyle(Theme.tertiaryText)
            Spacer()
        }
        .padding(.top, 10).padding(.bottom, 4)
    }
}

struct TableHeader: View {
    let controller: DatabaseController
    let props: [PropertyDef]
    @State private var showAdd = false

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: 28)
            ForEach(props) { p in
                HeaderCell(controller: controller, property: p, width: controller.displayWidth(p, props))
                    .frozenColumn(p.type == .title && controller.activeView.freezeTitle, offset: controller.tableScrollX)
            }
            Button { showAdd = true } label: {
                Image(systemName: "plus").font(.system(size: 12)).foregroundStyle(Theme.tertiaryText)
                    .frame(width: 32, height: 33).contentShape(Rectangle())
            }
            .buttonStyle(.plain).hoverBackground(cornerRadius: 0)
            .opacity(controller.schema.isLocked ? 0 : 1).allowsHitTesting(!controller.schema.isLocked)
            .popover(isPresented: $showAdd, arrowEdge: .bottom) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Tipo di proprietà").font(.system(size: 12)).foregroundStyle(Theme.tertiaryText).padding(8)
                        ForEach(PropertyType.creatable) { t in
                            Button { controller.addProperty(type: t, after: props.last?.id); showAdd = false } label: {
                                Label(t.name, systemImage: t.symbol).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                                    .padding(.horizontal, 8).contentShape(Rectangle())
                            }.buttonStyle(.plain).hoverBackground()
                        }
                    }.font(.system(size: 14))
                }.frame(width: 240, height: 380)
            }
        }
        .frame(height: 30)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.divider.opacity(0.6)).frame(height: 0.5) }
    }
}

struct HeaderCell: View {
    let controller: DatabaseController
    let property: PropertyDef
    let width: CGFloat
    @State private var menu = false
    @State private var startWidth: CGFloat?

    var body: some View {
        Button { menu = true } label: {
            HStack(spacing: 6) {
                Image(systemName: property.type.symbol).font(.system(size: 11))
                Text(property.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if controller.activeView.sorts.contains(where: { $0.propertyID == property.id }) {
                    Image(systemName: "arrow.up.arrow.down").font(.system(size: 9))
                }
            }
            .foregroundStyle(Theme.secondaryText).padding(.horizontal, 8)
            .frame(width: width, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain).hoverBackground(cornerRadius: 6)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.clear).frame(width: 6).contentShape(Rectangle())
                .pointerStyle(.columnResize)
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { value in
                    let base = startWidth ?? width
                    startWidth = base
                    controller.updateView { $0.columnWidths[property.id] = Double(max(80, base + value.translation.width)) }
                }.onEnded { _ in startWidth = nil })
        }
        .popover(isPresented: $menu, arrowEdge: .bottom) { PropertyMenu(controller: controller, property: property) { menu = false } }
    }
}

// MARK: Menu di una proprietà

struct PropertyMenu: View {
    let controller: DatabaseController
    let property: PropertyDef
    let dismiss: () -> Void
    @State private var name = ""
    @State private var page = "main"

    private var current: PropertyDef { controller.schema.property(property.id) ?? property }

    var body: some View {
        Group {
            switch page {
            case "type": typePicker
            case "edit":
                VStack(alignment: .leading, spacing: 0) {
                    PanelBackHeader(back: current.name, title: "Opzioni") { page = "main" }
                    PropertyEditor(controller: controller, property: current)
                }
            default: main
            }
        }
        .font(.system(size: 13)).frame(width: 290)
        .onAppear { name = property.name }
        .onDisappear(perform: saveName)
    }

    private var main: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SettingsIcon(symbol: current.type.symbol, color: .systemBlue).scaleEffect(1.3).frame(width: 30)
                TextField("Nome", text: $name)
                    .textFieldStyle(.plain).font(.system(size: 15, weight: .bold))
                    .onSubmit { saveName(); dismiss() }
            }
            if current.type != .title || needsEdit {
                PanelGroup {
                    if current.type != .title {
                        rowButton("Tipo", current.type.symbol, .systemBlue, value: current.type.name, chevron: true) { page = "type" }
                    }
                    if needsEdit {
                        if current.type != .title { PanelDivider() }
                        rowButton("Opzioni", "slider.horizontal.3", .systemPurple, chevron: true) { page = "edit" }
                    }
                }
            }
            PanelGroup {
                rowButton("Ordina crescente", "arrow.up", .systemOrange) { sort(true) }
                PanelDivider()
                rowButton("Ordina decrescente", "arrow.down", .systemOrange) { sort(false) }
                PanelDivider()
                rowButton("Filtra", "line.3.horizontal.decrease", .systemIndigo) {
                    controller.updateView { $0.filters.append(ViewFilter(propertyID: property.id, op: FilterOp.available(for: current.type).first ?? .contains)) }
                    dismiss()
                }
                PanelDivider()
                Menu {
                    ForEach(Calculation.options(for: current.type), id: \.id) { o in
                        Button(o.name) { controller.updateView { $0.calculations[property.id] = o.id == "none" ? nil : o.id } }
                    }
                } label: { PanelRowLabel(symbol: "sum", color: .systemGreen, title: "Calcola", chevron: true) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).hoverBackground(cornerRadius: 10)
            }
            if current.type != .title {
                PanelGroup {
                    rowButton("Nascondi nella vista", "eye.slash", .systemGray) {
                        controller.updateView { $0.hiddenProperties.append(property.id) }; dismiss()
                    }
                    PanelDivider()
                    rowButton("Duplica", "plus.square.on.square", .systemGray) { controller.duplicateProperty(property.id); dismiss() }
                    PanelDivider()
                    rowButton("Elimina proprietà", "trash", .systemRed, destructive: true) { controller.deleteProperty(property.id); dismiss() }
                }
            }
        }
        .padding(14)
    }

    private var needsEdit: Bool {
        [.number, .select, .multiSelect, .status, .formula, .relation, .rollup, .uniqueID, .date].contains(current.type)
    }

    private var typePicker: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelBackHeader(back: current.name, title: "Tipo") { page = "main" }
            ScrollView {
                PanelGroup {
                    ForEach(Array(PropertyType.creatable.enumerated()), id: \.element) { index, t in
                        if index > 0 { PanelDivider(inset: 36) }
                        Button { controller.changeType(property.id, to: t); page = "main" } label: {
                            HStack(spacing: 10) {
                                Image(systemName: t.symbol).frame(width: 18).foregroundStyle(Theme.secondaryText)
                                Text(t.name)
                                Spacer()
                                if t == current.type { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.accent) }
                            }
                            .padding(.horizontal, 9).frame(height: 32).contentShape(Rectangle())
                        }.buttonStyle(.plain).hoverBackground(cornerRadius: 10)
                    }
                }
                .padding(.horizontal, 14).padding(.bottom, 14)
            }
        }
        .frame(height: 440)
    }

    private func rowButton(_ title: String, _ symbol: String, _ color: NSColor, value: String = "", chevron: Bool = false,
                           destructive: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            PanelRowLabel(symbol: symbol, color: color, title: title, value: value, chevron: chevron, destructive: destructive)
        }
        .buttonStyle(.plain).hoverBackground(cornerRadius: 10)
    }

    private func sort(_ ascending: Bool) {
        controller.updateView { $0.sorts = [ViewSort(propertyID: property.id, ascending: ascending)] }
        dismiss()
    }

    private func saveName() {
        let clean = name.trimmingCharacters(in: .whitespaces)
        if !clean.isEmpty && clean != property.name && current.type != .title || (current.type == .title && !clean.isEmpty && clean != property.name) {
            controller.updateProperty(property.id) { $0.name = clean }
        }
    }
}

/// Opzioni specifiche di ogni tipo: formato numero, formula, relazione, rollup, opzioni.
struct PropertyEditor: View {
    let controller: DatabaseController
    let property: PropertyDef
    @State private var formula = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                switch property.type {
                case .number:
                    Picker("Formato", selection: Binding(get: { property.numberFormat }, set: { f in controller.updateProperty(property.id) { $0.numberFormat = f } })) {
                        Text("Numero").tag("number"); Text("Con separatori").tag("comma"); Text("Percentuale").tag("percent")
                        Text("Euro").tag("euro"); Text("Dollaro").tag("dollar"); Text("Sterlina").tag("pound"); Text("Yen").tag("yen")
                    }
                    Picker("Decimali", selection: Binding(get: { property.decimals ?? -1 }, set: { d in controller.updateProperty(property.id) { $0.decimals = d < 0 ? nil : d } })) {
                        Text("Automatici").tag(-1)
                        ForEach(0..<5) { Text("\($0)").tag($0) }
                    }
                case .select, .multiSelect, .status:
                    PanelGroup {
                        ForEach(Array(property.options.enumerated()), id: \.element.id) { index, o in
                            if index > 0 { PanelDivider(inset: 10) }
                            HStack { OptionChip(option: o, isStatus: property.type == .status); Spacer(); OptionMenuButton(option: o, property: property, controller: controller) }
                                .padding(.horizontal, 10).frame(height: 34)
                        }
                    }
                    Button { controller.addOption("Nuova opzione", to: property.id) } label: { Label("Aggiungi opzione", systemImage: "plus.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(Theme.accent)
                case .formula:
                    TextEditor(text: $formula).font(.system(size: 13, design: .monospaced)).frame(height: 90)
                        .scrollContentBackground(.hidden).padding(6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
                        .onChange(of: formula) { _, f in controller.updateProperty(property.id) { $0.formula = f } }
                    if let row = controller.database.databaseRows.first {
                        let result = FormulaEngine(resolver: controller.resolver, row: row).evaluate(formula)
                        switch result {
                        case .success(let v): Text("= " + controller.resolver.display(v, nil)).foregroundStyle(Theme.secondaryText)
                        case .failure(let e): Text(e.description).foregroundStyle(.red)
                        }
                    }
                    DisclosureGroup("Funzioni") {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(FormulaEngine.functionHelp, id: \.0) { f in
                                Text(f.0).font(.system(size: 11, design: .monospaced))
                                Text(f.1).font(.system(size: 11)).foregroundStyle(Theme.tertiaryText)
                            }
                        }
                    }.font(.system(size: 12))
                case .relation:
                    Picker("Database", selection: Binding(get: { property.relationDatabaseID ?? controller.database.id }, set: { id in controller.updateProperty(property.id) { $0.relationDatabaseID = id } })) {
                        ForEach(controller.allDatabases(), id: \.id) { Text($0.displayTitle).tag($0.id) }
                    }
                case .rollup:
                    let relations = controller.schema.properties.filter { $0.type == .relation }
                    Picker("Relazione", selection: Binding(get: { property.rollupRelationID ?? "" }, set: { r in controller.updateProperty(property.id) { $0.rollupRelationID = r.isEmpty ? nil : r } })) {
                        Text("Scegli…").tag("")
                        ForEach(relations) { Text($0.name).tag($0.id) }
                    }
                    if let rel = relations.first(where: { $0.id == property.rollupRelationID }),
                       let target = rel.relationDatabaseID.flatMap({ controller.workspace.page(with: $0) }),
                       let schema = target.schema {
                        Picker("Proprietà", selection: Binding(get: { property.rollupPropertyID ?? "" }, set: { r in controller.updateProperty(property.id) { $0.rollupPropertyID = r.isEmpty ? nil : r } })) {
                            Text("Scegli…").tag("")
                            ForEach(schema.properties) { Text($0.name).tag($0.id) }
                        }
                    }
                    Picker("Calcola", selection: Binding(get: { property.rollupFunction }, set: { r in controller.updateProperty(property.id) { $0.rollupFunction = r } })) {
                        ForEach(Calculation.rollupOptions(), id: \.id) { Text($0.name).tag($0.id) }
                    }
                case .uniqueID:
                    TextField("Prefisso (es. TASK)", text: Binding(get: { property.idPrefix }, set: { p in controller.updateProperty(property.id) { $0.idPrefix = p } }))
                        .textFieldStyle(.roundedBorder)
                case .date:
                    Picker("Formato data", selection: Binding(get: { property.dateFormat }, set: { f in controller.updateProperty(property.id) { $0.dateFormat = f } })) {
                        Text("Completa").tag("full"); Text("Relativa").tag("relative"); Text("GG/MM/AAAA").tag("short")
                        Text("MM/GG/AAAA").tag("us"); Text("AAAA/MM/GG").tag("iso")
                    }
                default: EmptyView()
                }
            }
            .padding(.horizontal, 14).padding(.bottom, 14)
        }
        .frame(height: 360)
        .onAppear { formula = property.formula }
    }
}

// MARK: Righe e piè di tabella

struct TableRow: View {
    let controller: DatabaseController
    let row: Page
    let props: [PropertyDef]
    @State private var hovering = false

    var body: some View {
        let view = controller.activeView
        HStack(spacing: 0) {
            // Come in Notion: a sinistra la maniglia, "APRI" dentro la cella del titolo.
            Image(systemName: "circle.grid.2x3.fill").font(.system(size: 9))
                .foregroundStyle(Theme.tertiaryText).frame(width: 28, height: 33).opacity(hovering ? 1 : 0)
            ForEach(props) { p in
                Group {
                    if p.type == .title {
                        TitleCell(controller: controller, row: row, wrap: view.wrapCells)
                            .overlay(alignment: .trailing) {
                                if hovering {
                                    Button { controller.open(row) } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 9, weight: .semibold))
                                            Text("APRI").font(.system(size: 11, weight: .semibold))
                                        }
                                        .foregroundStyle(Theme.secondaryText)
                                        .padding(.horizontal, 6).frame(height: 22)
                                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.background))
                                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.divider))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain).padding(.trailing, 6).help("Apri")
                                }
                            }
                    } else {
                        EditableCell(row: row, property: p, controller: controller, wrap: view.wrapCells)
                    }
                }
                .frame(width: controller.displayWidth(p, props), alignment: .leading)
                .overlay(alignment: .trailing) { if view.verticalLines { Rectangle().fill(Theme.divider).frame(width: 1) } }
                .frozenColumn(p.type == .title && view.freezeTitle, offset: controller.tableScrollX)
            }
            Spacer(minLength: 0).frame(width: 32)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.divider).frame(height: 1) }
        .background(rowBackground)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Apri") { controller.open(row) }
            Button("Duplica") { controller.duplicateRow(row) }
            Button("Elimina", role: .destructive) { controller.deleteRow(row) }
        }
    }
}

extension TableRow {
    var rowBackground: Color {
        if let color = controller.resolver.rowColor(row, view: controller.activeView) {
            return OptionColor.background(color).opacity(0.55)
        }
        return hovering ? Theme.hover.opacity(0.5) : .clear
    }
}

/// Cella del titolo: si scrive direttamente; "APRI" compare a destra al passaggio del mouse.
struct TitleCell: View {
    let controller: DatabaseController
    let row: Page
    var wrap = false
    @State private var text = ""

    var body: some View {
        HStack(spacing: 5) {
            if !row.icon.isEmpty { IconView(row.icon).font(.system(size: 14)) }
            TextField("Senza titolo", text: Binding(get: { row.title }, set: { row.title = $0; row.touch() }), axis: wrap ? .vertical : .horizontal)
                .textFieldStyle(.plain).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.text)
                .onSubmit { controller.revision += 1 }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 33, alignment: .leading)
    }
}

struct TableFooter: View {
    let controller: DatabaseController
    let props: [PropertyDef]
    let rows: [Page]

    var body: some View {
        let view = controller.activeView
        let resolver = controller.resolver
        HStack(spacing: 0) {
            Color.clear.frame(width: 28)
            ForEach(props) { p in
                let calc = view.calculations[p.id]
                Menu {
                    ForEach(Calculation.options(for: p.type), id: \.id) { o in
                        Button(o.name) { controller.updateView { $0.calculations[p.id] = o.id == "none" ? nil : o.id } }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Spacer(minLength: 0)
                        if let calc, let v = Calculation.compute(calc, values: rows.map { resolver.value($0, p) }) {
                            Text(Calculation.shortLabel(calc)).foregroundStyle(Theme.tertiaryText)
                            Text(resolver.display(v, p)).foregroundStyle(Theme.text)
                        } else {
                            Text("Calcola").foregroundStyle(Theme.tertiaryText.opacity(0.0))
                        }
                    }
                    .font(.system(size: 12)).padding(.horizontal, 8).frame(width: controller.displayWidth(p, props), height: 28).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
    }
}
#endif

#if os(macOS)
// MARK: - Database in linea, proprietà della riga, anteprima

struct InlineDatabaseView: View {
    let database: Page
    let workspace: Workspace
    @State private var titleEditing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                if !database.icon.isEmpty { IconView(database.icon) }
                // Come in Notion il titolo si modifica direttamente; ↗ apre il database a pagina intera.
                TextField("Database senza titolo", text: Binding(get: { database.title }, set: { database.title = $0; database.touch() }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.text)
                    .fixedSize()
                GhostIconButton(systemName: "arrow.up.right", size: 12, help: "Apri come pagina intera") { workspace.open(database) }
                Spacer()
            }
            .padding(.top, 6)
            DatabaseView(database: database, workspace: workspace)
        }
    }
}

/// Proprietà della riga mostrate sotto il titolo della pagina.
struct RowPropertiesView: View {
    @Bindable var row: Page
    let database: Page
    let workspace: Workspace
    @State private var controller: DatabaseController

    init(row: Page, database: Page, workspace: Workspace) {
        self.row = row
        self.database = database
        self.workspace = workspace
        _controller = State(initialValue: DatabaseController(database: database, workspace: workspace))
    }

    var body: some View {
        let schema = controller.schema
        VStack(alignment: .leading, spacing: 2) {
            ForEach(schema.properties.filter { $0.type != .title }) { p in
                HStack(alignment: .top, spacing: 0) {
                    Label(p.name, systemImage: p.type.symbol).font(.system(size: 14)).foregroundStyle(Theme.secondaryText)
                        .lineLimit(1).frame(width: 160, alignment: .leading).frame(minHeight: 33)
                    EditableCell(row: row, property: p, controller: controller, wrap: true, placeholder: "Vuoto", minHeight: 33)
                        .hoverBackground()
                }
            }
            Divider().overlay(Theme.divider).padding(.vertical, 8)
        }
        .padding(.bottom, 4)
    }
}

/// Anteprima centrale di una riga (finestra sopra la pagina).
struct PeekOverlay: View {
    @Environment(Workspace.self) private var workspace

    var body: some View {
        if let peek = workspace.peek, peek.centered, let page = workspace.page(with: peek.pageID), !page.isEffectivelyTrashed {
            ZStack {
                Color.black.opacity(0.3).ignoresSafeArea().onTapGesture { workspace.peek = nil }
                VStack(spacing: 0) {
                    PeekHeader(page: page)
                    AnyPageView(page: page, workspace: workspace).id(page.id)
                }
                .frame(width: 760)
                .frame(maxHeight: .infinity)
                .background(Theme.background)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
                .padding(.vertical, 50)
            }
            .transition(.opacity)
        }
    }
}

/// Anteprima laterale: una colonna a destra che affianca la pagina, ridimensionabile dal bordo sinistro.
struct PeekColumn: View {
    @Environment(Workspace.self) private var workspace
    @AppStorage("peekWidth") private var width: Double = 520
    @State private var startWidth: Double?

    var body: some View {
        if let peek = workspace.peek, !peek.centered, let page = workspace.page(with: peek.pageID), !page.isEffectivelyTrashed {
            HStack(spacing: 0) {
                Divider()
                    .overlay {
                        Color.clear.frame(width: 8).contentShape(Rectangle())
                            .pointerStyle(.columnResize)
                            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global).onChanged { value in
                                let base = startWidth ?? width
                                startWidth = base
                                width = min(900, max(360, base - value.translation.width))
                            }.onEnded { _ in startWidth = nil })
                    }
                VStack(spacing: 0) {
                    PeekHeader(page: page)
                    AnyPageView(page: page, workspace: workspace).id(page.id)
                }
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .background(Theme.background)
            }
            .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }
}

struct PeekHeader: View {
    let page: Page
    @Environment(Workspace.self) private var workspace

    var body: some View {
        HStack(spacing: 8) {
            button("xmark", "Chiudi") { workspace.peek = nil }
            Spacer()
            button("arrow.up.left.and.arrow.down.right", "Apri a pagina intera") {
                workspace.peek = nil
                workspace.open(page)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    private func button(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 16, height: 16)
        }
        .buttonStyle(.glass).buttonBorderShape(.circle).tint(nil)
        .help(help)
    }
}

extension View {
    /// Colonna bloccata: resta ferma a sinistra mentre la tabella scorre di lato.
    @ViewBuilder func frozenColumn(_ frozen: Bool, offset: CGFloat) -> some View {
        if frozen {
            self.background(Theme.background)
                .offset(x: offset)
                .zIndex(1)
                .shadow(color: .black.opacity(offset > 0 ? 0.18 : 0), radius: 4, x: 3)
        } else {
            self
        }
    }
}
#endif
