import Foundation

// MARK: - Schema del database (come in Notion: proprietà + viste)
//
// Un database è una pagina con `databaseData` (lo schema). Ogni riga è una sottopagina
// con i valori delle proprietà in `propertiesData`. Tutto è codificato in JSON così
// il modello SwiftData resta semplice e compatibile con iCloud.

nonisolated enum PropertyType: String, Codable, CaseIterable, Identifiable {
    case title, text, number, select, multiSelect, status, date, person, files, checkbox, url, email, phone
    case formula, relation, rollup, createdTime, lastEditedTime, uniqueID
    case place, createdBy, lastEditedBy

    var id: String { rawValue }

    var name: String {
        switch self {
        case .title: "Titolo"
        case .text: "Testo"
        case .number: "Numero"
        case .select: "Seleziona"
        case .multiSelect: "Selezione multipla"
        case .status: "Stato"
        case .date: "Data"
        case .person: "Persona"
        case .files: "File e contenuti multimediali"
        case .checkbox: "Casella di controllo"
        case .url: "URL"
        case .email: "Email"
        case .phone: "Telefono"
        case .formula: "Formula"
        case .relation: "Relazione"
        case .rollup: "Rollup"
        case .createdTime: "Ora di creazione"
        case .lastEditedTime: "Ora dell'ultima modifica"
        case .uniqueID: "ID"
        case .place: "Luogo"
        case .createdBy: "Creato da"
        case .lastEditedBy: "Ultima modifica di"
        }
    }

    var symbol: String {
        switch self {
        case .title: "textformat"
        case .text: "text.alignleft"
        case .number: "number"
        case .select: "chevron.down.circle"
        case .multiSelect: "list.bullet"
        case .status: "circle.lefthalf.filled"
        case .date: "calendar"
        case .person: "person"
        case .files: "paperclip"
        case .checkbox: "checkmark.square"
        case .url: "link"
        case .email: "at"
        case .phone: "phone"
        case .formula: "function"
        case .relation: "arrow.up.right"
        case .rollup: "magnifyingglass"
        case .createdTime: "clock"
        case .lastEditedTime: "clock.arrow.circlepath"
        case .uniqueID: "number.square"
        case .place: "mappin.and.ellipse"
        case .createdBy: "person.crop.circle"
        case .lastEditedBy: "person.crop.circle.badge.clock"
        }
    }

    /// Tipi che si possono scegliere per una nuova proprietà (il titolo è unico).
    static var creatable: [PropertyType] {
        [.text, .number, .select, .multiSelect, .status, .date, .person, .files, .checkbox, .url, .email, .phone,
         .formula, .relation, .rollup, .place, .createdTime, .createdBy, .lastEditedTime, .lastEditedBy, .uniqueID]
    }

    var isComputed: Bool { [.formula, .rollup, .createdTime, .lastEditedTime, .uniqueID, .createdBy, .lastEditedBy].contains(self) }
    var hasOptions: Bool { [.select, .multiSelect, .status].contains(self) }
}

nonisolated struct SelectOption: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var color: String = "default"
    /// Solo per "Stato": todo, inProgress, complete.
    var group: String?
}

nonisolated enum StatusGroup: String, CaseIterable {
    case todo, inProgress, complete

    var name: String {
        switch self {
        case .todo: "Da fare"
        case .inProgress: "In corso"
        case .complete: "Completato"
        }
    }
}

nonisolated struct PropertyDef: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var type: PropertyType
    var options: [SelectOption] = []
    /// number, comma, percent, euro, dollar, pound, yen, bar, ring
    var numberFormat: String = "number"
    var decimals: Int?
    var formula: String = ""
    var relationDatabaseID: UUID?
    var rollupRelationID: String?
    var rollupPropertyID: String?
    var rollupFunction: String = "countAll"
    var idPrefix: String = ""
    var dateFormat: String = "full"
    var wrap: Bool = false

    static func defaultStatusOptions() -> [SelectOption] {
        [
            SelectOption(name: "Non iniziato", color: "default", group: StatusGroup.todo.rawValue),
            SelectOption(name: "In corso", color: "blue", group: StatusGroup.inProgress.rawValue),
            SelectOption(name: "Fatto", color: "green", group: StatusGroup.complete.rawValue),
        ]
    }
}



nonisolated enum FilterOp: String, Codable, CaseIterable {
    case contains, notContains, equals, notEquals, startsWith, endsWith
    case greater, less, greaterOrEqual, lessOrEqual
    case before, after, onOrBefore, onOrAfter
    case isEmpty, isNotEmpty, checked, unchecked

    var name: String {
        switch self {
        case .contains: "contiene"
        case .notContains: "non contiene"
        case .equals: "è"
        case .notEquals: "non è"
        case .startsWith: "inizia con"
        case .endsWith: "termina con"
        case .greater: ">"
        case .less: "<"
        case .greaterOrEqual: "≥"
        case .lessOrEqual: "≤"
        case .before: "è prima del"
        case .after: "è dopo il"
        case .onOrBefore: "è entro il"
        case .onOrAfter: "è dal"
        case .isEmpty: "è vuoto"
        case .isNotEmpty: "non è vuoto"
        case .checked: "è selezionata"
        case .unchecked: "non è selezionata"
        }
    }

    var needsValue: Bool { ![.isEmpty, .isNotEmpty, .checked, .unchecked].contains(self) }

    static func available(for type: PropertyType) -> [FilterOp] {
        switch type {
        case .number: [.equals, .notEquals, .greater, .less, .greaterOrEqual, .lessOrEqual, .isEmpty, .isNotEmpty]
        case .select, .status: [.equals, .notEquals, .isEmpty, .isNotEmpty]
        case .multiSelect, .relation: [.contains, .notContains, .isEmpty, .isNotEmpty]
        case .checkbox: [.checked, .unchecked]
        case .date, .createdTime, .lastEditedTime: [.equals, .before, .after, .onOrBefore, .onOrAfter, .isEmpty, .isNotEmpty]
        default: [.contains, .notContains, .equals, .notEquals, .startsWith, .endsWith, .isEmpty, .isNotEmpty]
        }
    }
}

nonisolated struct ViewFilter: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var propertyID: String
    var op: FilterOp
    var value: String = ""
}

/// Gruppo di condizioni con il suo E/O, come i "gruppi di filtri" di Notion.
nonisolated struct FilterGroup: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var any: Bool = true
    var filters: [ViewFilter] = []
}

/// Modello ricorrente: crea da solo una pagina dal modello ogni giorno, settimana o mese.
nonisolated struct RecurringRule: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var templateID: UUID
    /// "daily", "weekly", "monthly"
    var frequency: String = "weekly"
    /// Prossima data in cui creare la pagina.
    var next: Date
}

nonisolated struct ViewSort: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var propertyID: String
    var ascending: Bool = true
}

nonisolated struct ColorRule: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var propertyID: String
    var op: FilterOp
    var value: String = ""
    var color: String = "blue"
}

nonisolated struct DBView: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var layout: ViewLayout
    var hiddenProperties: [String] = []
    var propertyOrder: [String] = []
    var filters: [ViewFilter] = []
    /// true = basta una condizione (O), false = tutte (E).
    var filterAny: Bool = false
    var filterGroups: [FilterGroup] = []
    var sorts: [ViewSort] = []
    var groupBy: String?
    /// Sottogruppi dentro ogni colonna della bacheca.
    var subGroupBy: String?
    /// Tabella: la colonna del titolo resta ferma scorrendo di lato.
    var freezeTitle: Bool = false
    var hiddenGroups: [String] = []
    var hideEmptyGroups: Bool = false
    var calculations: [String: String] = [:]
    var columnWidths: [String: Double] = [:]
    var dateProperty: String?
    var endDateProperty: String?
    var galleryCover: String = "content"
    var cardSize: String = "medium"
    var wrapCells: Bool = false
    var openIn: String = "side"
    var chartType: String = "bar"
    var chartColorful: Bool = true
    var calendarWeek: Bool = false
    var timelineScale: String = "week"
    var showPageIcon: Bool = true
    /// Colore condizionale: le righe che soddisfano la regola prendono lo sfondo scelto.
    var colorRules: [ColorRule] = []
    var verticalLines: Bool = true

    init(name: String, layout: ViewLayout) {
        self.name = name
        self.layout = layout
        if layout == .gallery || layout == .calendar { openIn = "center" }
    }
}

nonisolated struct DatabaseSchema: Codable, Equatable {
    var properties: [PropertyDef]
    var views: [DBView]
    var nextRowNumber: Int = 1
    var defaultTemplateID: UUID?
    var isLocked: Bool = false
    var recurring: [RecurringRule] = []

    var titleProperty: PropertyDef { properties.first { $0.type == .title } ?? PropertyDef(name: "Nome", type: .title) }

    func property(_ id: String?) -> PropertyDef? {
        guard let id else { return nil }
        return properties.first { $0.id == id }
    }

    static func starter(layout: ViewLayout = .table) -> DatabaseSchema {
        var properties = [PropertyDef(id: "title", name: "Nome", type: .title)]
        switch layout {
        case .board:
            var status = PropertyDef(name: "Stato", type: .status)
            status.options = PropertyDef.defaultStatusOptions()
            properties.append(status)
        case .calendar, .timeline:
            properties.append(PropertyDef(name: "Data", type: .date))
        default:
            properties.append(PropertyDef(name: "Etichette", type: .multiSelect))
        }
        var view = DBView(name: layout.name, layout: layout)
        if layout == .board { view.groupBy = properties[1].id }
        if layout == .calendar || layout == .timeline { view.dateProperty = properties[1].id }
        if layout == .chart {
            var select = PropertyDef(name: "Categoria", type: .select)
            select.options = [SelectOption(name: "A", color: "blue"), SelectOption(name: "B", color: "green")]
            properties.append(select)
            view.groupBy = select.id
        }
        return DatabaseSchema(properties: properties, views: [view])
    }
}

/// Valore di una proprietà per una riga.
nonisolated struct PropertyValue: Codable, Equatable {
    var text: String?
    var number: Double?
    var bool: Bool?
    var date: Date?
    var end: Date?
    var includeTime: Bool?
    var options: [String]?
    var pages: [UUID]?
    var files: [String]?

    var isEmpty: Bool {
        (text ?? "").isEmpty && number == nil && bool != true && date == nil && (options ?? []).isEmpty && (pages ?? []).isEmpty && (files ?? []).isEmpty
    }
}

// MARK: - Accesso dalla pagina

extension Page {
    var isDatabase: Bool { databaseData != nil }

    var schema: DatabaseSchema? {
        get { databaseData.flatMap { try? JSONDecoder().decode(DatabaseSchema.self, from: $0) } }
        set { databaseData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }

    var propertyValues: [String: PropertyValue] {
        get { propertiesData.flatMap { try? JSONDecoder().decode([String: PropertyValue].self, from: $0) } ?? [:] }
        set { propertiesData = try? JSONEncoder().encode(newValue) }
    }

    /// Database a cui appartiene la riga (se è una riga).
    var database: Page? {
        guard let parent, parent.isDatabase else { return nil }
        return parent
    }

    var isDatabaseRow: Bool { database != nil }

    /// Righe del database (non i modelli, non le pagine nel cestino).
    var databaseRows: [Page] {
        (children ?? []).filter { !$0.isTrashed && !$0.isDatabaseTemplate }.sorted { $0.sortIndex < $1.sortIndex }
    }

    var databaseTemplates: [Page] {
        (children ?? []).filter { !$0.isTrashed && $0.isDatabaseTemplate }.sorted { $0.sortIndex < $1.sortIndex }
    }
}

// MARK: - Decodifica tollerante
// Le proprietà aggiunte nelle versioni successive mancano nei database già salvati:
// i campi assenti prendono il valore predefinito invece di far fallire tutta la lettura.

nonisolated extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

nonisolated extension DBView {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DBView(name: "", layout: .table)
        id = c.value(.id, d.id)
        name = try c.decode(String.self, forKey: .name)
        layout = c.value(.layout, ViewLayout.table)
        hiddenProperties = c.value(.hiddenProperties, d.hiddenProperties)
        propertyOrder = c.value(.propertyOrder, d.propertyOrder)
        filters = c.value(.filters, d.filters)
        filterAny = c.value(.filterAny, d.filterAny)
        filterGroups = c.value(.filterGroups, d.filterGroups)
        subGroupBy = c.value(.subGroupBy, nil)
        freezeTitle = c.value(.freezeTitle, d.freezeTitle)
        sorts = c.value(.sorts, d.sorts)
        groupBy = c.value(.groupBy, nil)
        hiddenGroups = c.value(.hiddenGroups, d.hiddenGroups)
        hideEmptyGroups = c.value(.hideEmptyGroups, d.hideEmptyGroups)
        calculations = c.value(.calculations, d.calculations)
        columnWidths = c.value(.columnWidths, d.columnWidths)
        dateProperty = c.value(.dateProperty, nil)
        endDateProperty = c.value(.endDateProperty, nil)
        galleryCover = c.value(.galleryCover, d.galleryCover)
        cardSize = c.value(.cardSize, d.cardSize)
        wrapCells = c.value(.wrapCells, d.wrapCells)
        openIn = c.value(.openIn, d.openIn)
        chartType = c.value(.chartType, d.chartType)
        chartColorful = c.value(.chartColorful, d.chartColorful)
        calendarWeek = c.value(.calendarWeek, d.calendarWeek)
        timelineScale = c.value(.timelineScale, d.timelineScale)
        showPageIcon = c.value(.showPageIcon, d.showPageIcon)
        colorRules = c.value(.colorRules, d.colorRules)
        verticalLines = c.value(.verticalLines, d.verticalLines)
    }
}

nonisolated extension DatabaseSchema {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        properties = try c.decode([PropertyDef].self, forKey: .properties)
        views = try c.decode([DBView].self, forKey: .views)
        nextRowNumber = c.value(.nextRowNumber, 1)
        defaultTemplateID = c.value(.defaultTemplateID, nil)
        isLocked = c.value(.isLocked, false)
        recurring = c.value(.recurring, [])
    }
}

nonisolated extension PropertyDef {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PropertyDef(name: "", type: .text)
        id = c.value(.id, d.id)
        name = try c.decode(String.self, forKey: .name)
        type = c.value(.type, PropertyType.text)
        options = c.value(.options, d.options)
        numberFormat = c.value(.numberFormat, d.numberFormat)
        decimals = c.value(.decimals, nil)
        formula = c.value(.formula, d.formula)
        relationDatabaseID = c.value(.relationDatabaseID, nil)
        rollupRelationID = c.value(.rollupRelationID, nil)
        rollupPropertyID = c.value(.rollupPropertyID, nil)
        rollupFunction = c.value(.rollupFunction, d.rollupFunction)
        idPrefix = c.value(.idPrefix, d.idPrefix)
        dateFormat = c.value(.dateFormat, d.dateFormat)
        wrap = c.value(.wrap, d.wrap)
    }
}
