import Foundation
import SwiftData
import SwiftUI

/// Stato e operazioni di un database mostrato a schermo (in linea o a pagina intera).
@Observable
final class DatabaseController {
    let database: Page
    let workspace: any DatabaseHost

    var activeViewID: String?
    var search = ""
    var isSearching = false
    /// Cella in modifica (riga, proprietà).
    var editingCell: CellRef?
    var collapsedGroups: Set<String> = []
    /// Mese mostrato nel calendario / inizio della timeline.
    var calendarMonth = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date()))!
    var timelineStart = Calendar.current.date(byAdding: .day, value: -7, to: Calendar.current.startOfDay(for: Date()))!
    var draggingRowID: UUID?
    /// Incrementato a ogni modifica dello schema per aggiornare le viste.
    var revision = 0
    /// Pannello "Impostazioni vista" aperto (anche da "Modifica vista").
    var showSettings = false
    /// Spazio disponibile per la tabella (per allargare l'ultima colonna).
    var tableAvailableWidth: CGFloat = 0
    /// Scorrimento orizzontale della tabella: la colonna bloccata lo compensa.
    var tableScrollX: CGFloat = 0

    struct CellRef: Hashable {
        var row: UUID
        var property: String
    }

    init(database: Page, workspace: any DatabaseHost) {
        self.database = database
        self.workspace = workspace
        activeViewID = database.schema?.views.first?.id
    }

    // MARK: Lettura

    var schema: DatabaseSchema {
        _ = revision
        return database.schema ?? .starter()
    }

    var resolver: DatabaseResolver {
        DatabaseResolver(database: database, schema: schema) { [workspace] id in workspace.page(with: id) }
    }

    var activeView: DBView {
        let views = schema.views
        return views.first { $0.id == activeViewID } ?? views.first ?? DBView(name: "Tabella", layout: .table)
    }

    var rows: [Page] {
        _ = revision
        return resolver.rows(for: activeView, search: search)
    }

    // MARK: Schema

    func updateSchema(_ change: (inout DatabaseSchema) -> Void) {
        var s = schema
        change(&s)
        database.schema = s
        database.touch()
        revision += 1
    }

    func updateView(_ id: String? = nil, _ change: (inout DBView) -> Void) {
        let target = id ?? activeView.id
        updateSchema { s in
            if let i = s.views.firstIndex(where: { $0.id == target }) { change(&s.views[i]) }
        }
    }

    func updateProperty(_ id: String, _ change: (inout PropertyDef) -> Void) {
        updateSchema { s in
            if let i = s.properties.firstIndex(where: { $0.id == id }) { change(&s.properties[i]) }
        }
    }

    @discardableResult
    func addProperty(type: PropertyType = .text, name: String? = nil, after: String? = nil) -> PropertyDef {
        var property = PropertyDef(name: uniqueName(name ?? type.name), type: type)
        if type == .status { property.options = PropertyDef.defaultStatusOptions() }
        if type == .formula { property.formula = "" }
        if type == .relation { property.relationDatabaseID = database.id }
        updateSchema { s in
            s.properties.append(property)
            for i in s.views.indices {
                var order = s.views[i].propertyOrder
                if order.isEmpty { order = s.properties.dropLast().map(\.id) }
                if let after, let index = order.firstIndex(of: after) { order.insert(property.id, at: index + 1) }
                else { order.append(property.id) }
                s.views[i].propertyOrder = order
                // Le nuove proprietà sono visibili solo nella vista attiva (come Notion per bacheca/galleria).
                if s.views[i].id != activeView.id && s.views[i].layout != .table { s.views[i].hiddenProperties.append(property.id) }
            }
        }
        if type == .uniqueID { renumberRows() }
        return property
    }

    func uniqueName(_ base: String) -> String {
        let names = Set(schema.properties.map(\.name))
        if !names.contains(base) { return base }
        var i = 1
        while names.contains("\(base) \(i)") { i += 1 }
        return "\(base) \(i)"
    }

    func deleteProperty(_ id: String) {
        guard schema.property(id)?.type != .title else { return }
        updateSchema { s in
            s.properties.removeAll { $0.id == id }
            for i in s.views.indices {
                s.views[i].propertyOrder.removeAll { $0 == id }
                s.views[i].hiddenProperties.removeAll { $0 == id }
                s.views[i].filters.removeAll { $0.propertyID == id }
                s.views[i].sorts.removeAll { $0.propertyID == id }
                if s.views[i].groupBy == id { s.views[i].groupBy = nil }
                if s.views[i].dateProperty == id { s.views[i].dateProperty = nil }
                s.views[i].calculations[id] = nil
            }
        }
    }

    func duplicateProperty(_ id: String) {
        guard var copy = schema.property(id), copy.type != .title else { return }
        let original = copy.id
        copy.id = UUID().uuidString
        copy.name = uniqueName(copy.name)
        updateSchema { s in
            s.properties.append(copy)
            for i in s.views.indices {
                if s.views[i].propertyOrder.isEmpty { s.views[i].propertyOrder = s.properties.dropLast().map(\.id) }
                if let at = s.views[i].propertyOrder.firstIndex(of: original) { s.views[i].propertyOrder.insert(copy.id, at: at + 1) }
            }
        }
        for row in database.databaseRows {
            var values = row.propertyValues
            values[copy.id] = values[original]
            row.propertyValues = values
        }
    }

    func changeType(_ id: String, to type: PropertyType) {
        guard let old = schema.property(id), old.type != .title, old.type != type else { return }
        // Converte i valori esistenti dove ha senso (testo ↔ numero ↔ selezione).
        let r = resolver
        var newOptions = old.options
        var converted: [UUID: PropertyValue] = [:]
        for row in database.databaseRows {
            let text = r.displayString(row, old)
            var v = PropertyValue()
            switch type {
            case .text, .url, .email, .phone, .person, .place: v.text = text
            case .number: v.number = Double(text.replacingOccurrences(of: ",", with: "."))
            case .checkbox: v.bool = ["true", "sì", "si", "yes", "✓", "1"].contains(text.lowercased())
            case .select, .multiSelect, .status:
                let names = old.type.hasOptions ? text.components(separatedBy: ", ") : [text]
                var ids: [String] = []
                for name in names where !name.isEmpty {
                    if let o = newOptions.first(where: { $0.name == name }) { ids.append(o.id) }
                    else {
                        let o = SelectOption(name: name, color: TextColorOption.all.randomElement()!.id, group: type == .status ? StatusGroup.todo.rawValue : nil)
                        newOptions.append(o); ids.append(o.id)
                    }
                }
                v.options = type == .multiSelect ? ids : Array(ids.prefix(1))
            case .date: v.date = DatabaseResolver.parseFilterDate(text)
            default: break
            }
            converted[row.id] = v
        }
        updateProperty(id) { p in
            p.type = type
            if type.hasOptions {
                p.options = type == .status && newOptions.isEmpty ? PropertyDef.defaultStatusOptions() : newOptions
                if type == .status { for i in p.options.indices where p.options[i].group == nil { p.options[i].group = StatusGroup.todo.rawValue } }
            }
            if type == .relation, p.relationDatabaseID == nil { p.relationDatabaseID = database.id }
        }
        for row in database.databaseRows {
            var values = row.propertyValues
            values[id] = converted[row.id]
            row.propertyValues = values
        }
        if type == .uniqueID { renumberRows() }
    }

    // MARK: Opzioni (seleziona / stato)

    @discardableResult
    func addOption(_ name: String, to propertyID: String, group: StatusGroup? = nil) -> SelectOption {
        let used = Set(schema.property(propertyID)?.options.map(\.color) ?? [])
        let color = (["default"] + TextColorOption.all.map(\.id)).first { !used.contains($0) } ?? TextColorOption.all.randomElement()!.id
        let option = SelectOption(name: name, color: color, group: schema.property(propertyID)?.type == .status ? (group ?? .todo).rawValue : nil)
        updateProperty(propertyID) { $0.options.append(option) }
        return option
    }

    func updateOption(_ optionID: String, in propertyID: String, _ change: (inout SelectOption) -> Void) {
        updateProperty(propertyID) { p in
            if let i = p.options.firstIndex(where: { $0.id == optionID }) { change(&p.options[i]) }
        }
    }

    func deleteOption(_ optionID: String, in propertyID: String) {
        updateProperty(propertyID) { $0.options.removeAll { $0.id == optionID } }
        for row in database.databaseRows {
            var values = row.propertyValues
            values[propertyID]?.options?.removeAll { $0 == optionID }
            row.propertyValues = values
        }
    }

    // MARK: Valori

    func setValue(_ value: PropertyValue?, row: Page, property: String) {
        if schema.property(property)?.type == .title {
            row.title = value?.text ?? ""
        } else {
            var values = row.propertyValues
            values[property] = value
            row.propertyValues = values
        }
        row.touch()
        database.touch()
        revision += 1
    }

    func stored(_ row: Page, _ property: String) -> PropertyValue {
        row.propertyValues[property] ?? PropertyValue()
    }

    func toggleOption(_ optionID: String, row: Page, property: PropertyDef) {
        var v = stored(row, property.id)
        var ids = v.options ?? []
        if property.type == .multiSelect {
            if let i = ids.firstIndex(of: optionID) { ids.remove(at: i) } else { ids.append(optionID) }
        } else {
            ids = ids == [optionID] && property.type != .status ? [] : [optionID]
        }
        v.options = ids
        setValue(v, row: row, property: property.id)
    }

    // MARK: Righe

    @discardableResult
    func addRow(title: String = "", values: [String: PropertyValue] = [:], template: Page? = nil, open: Bool = false, at index: Int? = nil) -> Page {
        let rows = database.databaseRows
        let row = Page(title: title, sortIndex: 0)
        workspace.context.insert(row)
        row.parent = database
        var s = schema
        row.rowNumber = s.nextRowNumber
        s.nextRowNumber += 1
        database.schema = s
        var initial = values
        // I filtri della vista precompilano la riga, come in Notion.
        for filter in activeView.filters where initial[filter.propertyID] == nil {
            guard let p = s.property(filter.propertyID) else { continue }
            switch (p.type, filter.op) {
            case (.select, .equals), (.status, .equals), (.multiSelect, .contains):
                if let o = p.options.first(where: { $0.name.lowercased() == filter.value.lowercased() || $0.id == filter.value }) {
                    initial[p.id] = PropertyValue(options: [o.id])
                }
            case (.checkbox, .checked): initial[p.id] = PropertyValue(bool: true)
            case (.text, .equals), (.text, .contains): initial[p.id] = PropertyValue(text: filter.value)
            default: break
            }
        }
        let templateToUse = template ?? s.defaultTemplateID.flatMap { id in database.databaseTemplates.first { $0.id == id } }
        if let templateToUse {
            row.icon = templateToUse.icon
            row.cover = templateToUse.cover
            if title.isEmpty { row.title = templateToUse.title }
            var merged = templateToUse.propertyValues
            merged.merge(initial) { _, new in new }
            initial = merged
            for block in templateToUse.sortedBlocks {
                let b = Block(kind: block.kind, text: block.text, indent: block.indent, sortIndex: block.sortIndex)
                b.isChecked = block.isChecked
                b.isCollapsed = block.isCollapsed
                b.calloutIcon = block.calloutIcon
                b.language = block.language
                b.formatting = block.formatting
                b.color = block.color
                b.tableData = block.tableData
                b.isToggleHeading = block.isToggleHeading
                workspace.context.insert(b)
                b.page = row
            }
        } else {
            let block = Block(kind: .text, sortIndex: 0)
            workspace.context.insert(block)
            block.page = row
        }
        row.propertyValues = initial
        var ordered = rows
        ordered.insert(row, at: min(index ?? ordered.count, ordered.count))
        for (i, r) in ordered.enumerated() { r.sortIndex = Double(i) }
        database.touch()
        revision += 1
        workspace.save()
        if open { self.open(row) }
        return row
    }

    func duplicateRow(_ row: Page) {
        let copy = addRow(title: row.title, values: row.propertyValues)
        copy.icon = row.icon
        copy.cover = row.cover
        for b in copy.blocks ?? [] { workspace.context.delete(b) }
        for block in row.sortedBlocks {
            let b = Block(kind: block.kind, text: block.text, indent: block.indent, sortIndex: block.sortIndex)
            b.formatting = block.formatting
            b.isChecked = block.isChecked
            b.color = block.color
            b.tableData = block.tableData
            workspace.context.insert(b)
            b.page = copy
        }
        moveRow(copy, before: database.databaseRows.drop { $0.id != row.id }.dropFirst().first)
    }

    func deleteRow(_ row: Page) {
        workspace.trash(row)
        revision += 1
    }

    /// Riordina a mano (solo quando la vista non ha ordinamenti).
    func moveRow(_ row: Page, before target: Page?) {
        var ordered = database.databaseRows.filter { $0.id != row.id }
        let index = target.flatMap { t in ordered.firstIndex { $0.id == t.id } } ?? ordered.count
        ordered.insert(row, at: index)
        for (i, r) in ordered.enumerated() { r.sortIndex = Double(i) }
        revision += 1
    }

    func renumberRows() {
        var s = schema
        for row in database.databaseRows.sorted(by: { $0.createdAt < $1.createdAt }) where row.rowNumber == 0 {
            row.rowNumber = s.nextRowNumber
            s.nextRowNumber += 1
        }
        database.schema = s
        revision += 1
    }

    func open(_ row: Page) {
        let mode = activeView.openIn
        workspace.openRow(row, mode: mode)
    }

    // MARK: Viste

    func addView(_ layout: ViewLayout) {
        var view = DBView(name: layout.name, layout: layout)
        let props = schema.properties
        view.propertyOrder = activeView.propertyOrder
        switch layout {
        case .board, .chart:
            if let p = props.first(where: { $0.type == .status }) ?? props.first(where: { $0.type == .select }) ?? props.first(where: { $0.type == .multiSelect }) {
                view.groupBy = p.id
            } else {
                let p = addProperty(type: .status, name: "Stato")
                view.groupBy = p.id
            }
        case .calendar, .timeline:
            if let p = props.first(where: { $0.type == .date }) { view.dateProperty = p.id }
            else { view.dateProperty = addProperty(type: .date, name: "Data").id }
        default: break
        }
        if layout != .table {
            // Bacheca, galleria ed elenco mostrano poche proprietà, come Notion.
            view.hiddenProperties = schema.properties.filter { $0.type != .title && $0.id != view.groupBy && $0.id != view.dateProperty }.map(\.id)
            if layout == .list { view.hiddenProperties = [] }
        }
        updateSchema { $0.views.append(view) }
        activeViewID = view.id
    }

    func duplicateView(_ id: String) {
        guard var copy = schema.views.first(where: { $0.id == id }) else { return }
        copy.id = UUID().uuidString
        copy.name += " (copia)"
        updateSchema { s in
            let index = (s.views.firstIndex { $0.id == id } ?? s.views.count - 1) + 1
            s.views.insert(copy, at: index)
        }
        activeViewID = copy.id
    }

    func deleteView(_ id: String) {
        guard schema.views.count > 1 else { return }
        updateSchema { $0.views.removeAll { $0.id == id } }
        if activeViewID == id { activeViewID = schema.views.first?.id }
    }

    func setLayout(_ layout: ViewLayout) {
        let current = activeView
        updateView { v in
            if v.name == v.layout.name { v.name = layout.name }
            v.layout = layout
        }
        if (layout == .board || layout == .chart) && current.groupBy == nil {
            let p = schema.properties.first { $0.type.hasOptions } ?? addProperty(type: .status, name: "Stato")
            updateView { $0.groupBy = p.id }
        }
        if (layout == .calendar || layout == .timeline) && current.dateProperty == nil {
            let p = schema.properties.first { $0.type == .date } ?? addProperty(type: .date, name: "Data")
            updateView { $0.dateProperty = p.id }
        }
    }

    // MARK: Modelli

    @discardableResult
    func addTemplate() -> Page {
        let template = Page(title: "", sortIndex: Double(database.databaseTemplates.count))
        template.isDatabaseTemplate = true
        workspace.context.insert(template)
        template.parent = database
        let block = Block(kind: .text, sortIndex: 0)
        workspace.context.insert(block)
        block.page = template
        workspace.save()
        workspace.openRow(template, mode: "center")
        revision += 1
        return template
    }

    func setDefaultTemplate(_ id: UUID?) {
        updateSchema { $0.defaultTemplateID = id }
    }

    // MARK: Modelli ricorrenti

    func recurrence(of template: Page) -> String? {
        schema.recurring.first { $0.templateID == template.id }?.frequency
    }

    /// Imposta la ripetizione di un modello ("daily", "weekly", "monthly" o nil per toglierla).
    /// La prima pagina si crea subito, le altre alla scadenza.
    func setRecurrence(_ frequency: String?, for template: Page) {
        updateSchema { s in
            s.recurring.removeAll { $0.templateID == template.id }
            if let frequency {
                s.recurring.append(RecurringRule(templateID: template.id, frequency: frequency, next: Calendar.current.startOfDay(for: Date())))
            }
        }
        runRecurring()
    }

    /// Crea le pagine dei modelli ricorrenti arrivati a scadenza (al massimo 31 per modello).
    func runRecurring(now: Date = Date()) {
        var s = schema
        guard !s.recurring.isEmpty else { return }
        let cal = Calendar.current
        let dateProperty = s.properties.first { $0.type == .date }
        var changed = false
        for i in s.recurring.indices {
            guard let template = database.databaseTemplates.first(where: { $0.id == s.recurring[i].templateID }) else { continue }
            var count = 0
            while s.recurring[i].next <= now, count < 31 {
                let day = s.recurring[i].next
                var values: [String: PropertyValue] = [:]
                if let dateProperty { values[dateProperty.id] = PropertyValue(date: day) }
                database.schema = s
                _ = addRow(values: values, template: template)
                s = schema
                let component: Calendar.Component = s.recurring[i].frequency == "daily" ? .day : s.recurring[i].frequency == "monthly" ? .month : .weekOfYear
                s.recurring[i].next = cal.date(byAdding: component, value: 1, to: day) ?? now.addingTimeInterval(86400)
                count += 1
                changed = true
            }
        }
        if changed {
            database.schema = s
            workspace.save()
            revision += 1
        }
    }

    // MARK: Database collegati (per le relazioni)

    func allDatabases() -> [Page] {
        workspace.allPages().filter { $0.isDatabase && !$0.isEffectivelyTrashed }
    }
}
