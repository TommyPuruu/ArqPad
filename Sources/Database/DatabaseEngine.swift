import Foundation

// MARK: - Valore "calcolato" di una cella

/// Valore di una cella pronto da confrontare, filtrare e mostrare.
enum CellValue: Equatable {
    case empty
    case text(String)
    case number(Double)
    case bool(Bool)
    case date(Date, end: Date?, time: Bool)
    case options([SelectOption])
    case pages([UUID])
    case list([CellValue])

    var isEmpty: Bool {
        switch self {
        case .empty: true
        case .text(let s): s.isEmpty
        case .bool(let b): !b
        case .options(let o): o.isEmpty
        case .pages(let p): p.isEmpty
        case .list(let l): l.isEmpty
        default: false
        }
    }

    var number: Double? {
        switch self {
        case .number(let n): n
        case .bool(let b): b ? 1 : 0
        case .text(let s): Double(s.replacingOccurrences(of: ",", with: "."))
        default: nil
        }
    }

    var date: Date? {
        if case .date(let d, _, _) = self { return d }
        return nil
    }
}

/// Tutto ciò che serve per calcolare i valori di un database.
struct DatabaseResolver {
    let database: Page
    let schema: DatabaseSchema
    let lookup: (UUID) -> Page?

    init(database: Page, schema: DatabaseSchema? = nil, lookup: @escaping (UUID) -> Page?) {
        self.database = database
        self.schema = schema ?? database.schema ?? .starter()
        self.lookup = lookup
    }

    // MARK: Valori

    func value(_ row: Page, _ property: PropertyDef, depth: Int = 0) -> CellValue {
        let stored = row.propertyValues[property.id]
        switch property.type {
        case .title:
            return .text(row.title)
        case .text, .url, .email, .phone, .person, .place:
            return .text(stored?.text ?? "")
        case .createdBy, .lastEditedBy:
            return .text("Io")
        case .number:
            return stored?.number.map(CellValue.number) ?? .empty
        case .checkbox:
            return .bool(stored?.bool ?? false)
        case .date:
            guard let date = stored?.date else { return .empty }
            return .date(date, end: stored?.end, time: stored?.includeTime ?? false)
        case .select, .status, .multiSelect:
            let ids = stored?.options ?? []
            let options = ids.compactMap { id in property.options.first { $0.id == id } }
            if property.type == .status && options.isEmpty, let first = property.options.first {
                return .options([first])
            }
            return .options(options)
        case .files:
            return .list((stored?.files ?? []).map { .text($0) })
        case .relation:
            let pages = (stored?.pages ?? []).filter { id in lookup(id).map { !$0.isEffectivelyTrashed } ?? false }
            return .pages(pages)
        case .createdTime:
            return .date(row.createdAt, end: nil, time: true)
        case .lastEditedTime:
            return .date(row.updatedAt, end: nil, time: true)
        case .uniqueID:
            return row.rowNumber > 0 ? .text(property.idPrefix.isEmpty ? "\(row.rowNumber)" : "\(property.idPrefix)-\(row.rowNumber)") : .empty
        case .formula:
            guard depth < 6, !property.formula.trimmingCharacters(in: .whitespaces).isEmpty else { return .empty }
            let result = FormulaEngine(resolver: self, row: row, depth: depth + 1).evaluate(property.formula)
            return (try? result.get()) ?? .empty
        case .rollup:
            return rollup(row, property, depth: depth)
        }
    }

    func value(_ row: Page, propertyID: String) -> CellValue {
        guard let property = schema.property(propertyID) else { return .empty }
        return value(row, property)
    }

    private func rollup(_ row: Page, _ property: PropertyDef, depth: Int) -> CellValue {
        guard depth < 6,
              let relation = schema.property(property.rollupRelationID),
              relation.type == .relation,
              let targetDBID = relation.relationDatabaseID,
              let targetDB = lookup(targetDBID),
              case .pages(let ids) = value(row, relation)
        else { return .empty }
        let target = DatabaseResolver(database: targetDB, lookup: lookup)
        let pages = ids.compactMap(lookup)
        let values: [CellValue] = if let targetProp = target.schema.property(property.rollupPropertyID) {
            pages.map { target.value($0, targetProp, depth: depth + 1) }
        } else {
            pages.map { .text($0.displayTitle) }
        }
        return Calculation.compute(property.rollupFunction, values: values) ?? .list(values)
    }

    // MARK: Testo

    func display(_ value: CellValue, _ property: PropertyDef?) -> String {
        switch value {
        case .empty: return ""
        case .text(let s): return s
        case .number(let n): return Self.format(n, property: property)
        case .bool(let b): return b ? "✓" : ""
        case .date(let d, let end, let time):
            let start = Self.format(d, time: time, style: property?.dateFormat ?? "full")
            if let end { return start + " → " + Self.format(end, time: time, style: property?.dateFormat ?? "full") }
            return start
        case .options(let o): return o.map(\.name).joined(separator: ", ")
        case .pages(let ids): return ids.compactMap { lookup($0)?.displayTitle }.joined(separator: ", ")
        case .list(let l): return l.map { display($0, nil) }.joined(separator: ", ")
        }
    }

    func displayString(_ row: Page, _ property: PropertyDef) -> String {
        display(value(row, property), property)
    }

    static func format(_ n: Double, property: PropertyDef?) -> String {
        let style = property?.numberFormat ?? "number"
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "it_IT")
        formatter.maximumFractionDigits = property?.decimals ?? (n == n.rounded() ? 0 : 2)
        if let decimals = property?.decimals { formatter.minimumFractionDigits = decimals }
        switch style {
        case "comma":
            formatter.numberStyle = .decimal
        case "percent":
            formatter.numberStyle = .percent
            return formatter.string(from: NSNumber(value: n / 100)).map { $0 } ?? "\(n)%"
        case "euro", "dollar", "pound", "yen":
            formatter.numberStyle = .currency
            formatter.currencyCode = ["euro": "EUR", "dollar": "USD", "pound": "GBP", "yen": "JPY"][style]
        default:
            formatter.numberStyle = .none
            formatter.usesGroupingSeparator = false
        }
        return formatter.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    static func format(_ date: Date, time: Bool, style: String = "full") -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        switch style {
        case "short": f.dateFormat = "dd/MM/yyyy"
        case "us": f.dateFormat = "MM/dd/yyyy"
        case "iso": f.dateFormat = "yyyy/MM/dd"
        case "relative":
            let cal = Calendar.current
            if cal.isDateInToday(date) { return time ? "Oggi " + date.formatted(date: .omitted, time: .shortened) : "Oggi" }
            if cal.isDateInTomorrow(date) { return "Domani" }
            if cal.isDateInYesterday(date) { return "Ieri" }
            f.dateFormat = "d MMMM yyyy"
        default: f.dateFormat = "d MMMM yyyy"
        }
        if time { f.dateFormat += " HH:mm" }
        return f.string(from: date)
    }

    // MARK: Filtri

    func matches(_ row: Page, view: DBView, search: String) -> Bool {
        if !search.isEmpty {
            let q = search.lowercased()
            let hit = schema.properties.contains { displayString(row, $0).lowercased().contains(q) }
            if !hit { return false }
        }
        let filters = view.filters.filter { schema.property($0.propertyID) != nil }
        let groups = view.filterGroups.map { g in (g, g.filters.filter { schema.property($0.propertyID) != nil }) }.filter { !$0.1.isEmpty }
        guard !filters.isEmpty || !groups.isEmpty else { return true }
        var results = filters.map { matches(row, filter: $0) }
        for (group, list) in groups {
            let inner = list.map { matches(row, filter: $0) }
            results.append(group.any ? inner.contains(true) : !inner.contains(false))
        }
        return view.filterAny ? results.contains(true) : !results.contains(false)
    }

    func matches(_ row: Page, filter: ViewFilter) -> Bool {
        guard let property = schema.property(filter.propertyID) else { return true }
        let v = value(row, property)
        let needle = filter.value.lowercased()
        switch filter.op {
        case .isEmpty: return v.isEmpty
        case .isNotEmpty: return !v.isEmpty
        case .checked: return v == .bool(true)
        case .unchecked: return v != .bool(true)
        default: break
        }
        if !filter.op.needsValue { return true }
        if needle.isEmpty { return true }
        switch v {
        case .number(let n):
            guard let target = Double(filter.value.replacingOccurrences(of: ",", with: ".")) else { return true }
            switch filter.op {
            case .equals: return n == target
            case .notEquals: return n != target
            case .greater: return n > target
            case .less: return n < target
            case .greaterOrEqual: return n >= target
            case .lessOrEqual: return n <= target
            default: return true
            }
        case .date(let d, _, _):
            guard let target = Self.parseFilterDate(filter.value) else { return true }
            let cal = Calendar.current
            let day = cal.startOfDay(for: d), t = cal.startOfDay(for: target)
            switch filter.op {
            case .equals: return day == t
            case .before: return day < t
            case .after: return day > t
            case .onOrBefore: return day <= t
            case .onOrAfter: return day >= t
            default: return true
            }
        case .options(let options):
            let names = options.map { $0.name.lowercased() }
            let ids = options.map(\.id)
            let hit = names.contains(needle) || ids.contains(filter.value)
            switch filter.op {
            case .equals, .contains: return hit
            case .notEquals, .notContains: return !hit
            default: return true
            }
        case .empty where filter.op == .notEquals || filter.op == .notContains:
            return true
        case .empty:
            return false
        default:
            let text = display(v, property).lowercased()
            switch filter.op {
            case .contains: return text.contains(needle)
            case .notContains: return !text.contains(needle)
            case .equals: return text == needle
            case .notEquals: return text != needle
            case .startsWith: return text.hasPrefix(needle)
            case .endsWith: return text.hasSuffix(needle)
            default: return true
            }
        }
    }

    static func parseFilterDate(_ s: String) -> Date? {
        switch s.lowercased() {
        case "oggi", "today": return Date()
        case "domani", "tomorrow": return Calendar.current.date(byAdding: .day, value: 1, to: Date())
        case "ieri", "yesterday": return Calendar.current.date(byAdding: .day, value: -1, to: Date())
        default: break
        }
        if let d = ISO8601DateFormatter().date(from: s) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        for format in ["yyyy-MM-dd", "dd/MM/yyyy", "d/M/yyyy", "d/M/yy"] {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    // MARK: Ordinamento

    func sorted(_ rows: [Page], view: DBView) -> [Page] {
        let sorts = view.sorts.filter { schema.property($0.propertyID) != nil }
        guard !sorts.isEmpty else { return rows }
        return rows.enumerated().sorted { a, b in
            for sort in sorts {
                let property = schema.property(sort.propertyID)!
                let c = compare(value(a.element, property), value(b.element, property), property: property)
                if c != .orderedSame {
                    return sort.ascending ? c == .orderedAscending : c == .orderedDescending
                }
            }
            return a.offset < b.offset
        }.map(\.element)
    }

    func compare(_ a: CellValue, _ b: CellValue, property: PropertyDef) -> ComparisonResult {
        // I vuoti vanno sempre in fondo.
        if a.isEmpty && !b.isEmpty && property.type != .checkbox { return .orderedDescending }
        if b.isEmpty && !a.isEmpty && property.type != .checkbox { return .orderedAscending }
        switch (a, b) {
        case (.number(let x), .number(let y)): return x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
        case (.date(let x, _, _), .date(let y, _, _)): return x < y ? .orderedAscending : (x > y ? .orderedDescending : .orderedSame)
        case (.bool(let x), .bool(let y)): return x == y ? .orderedSame : (!x ? .orderedAscending : .orderedDescending)
        case (.options(let x), .options(let y)):
            // Ordine delle opzioni come definito nella proprietà.
            let ix = x.first.flatMap { o in property.options.firstIndex { $0.id == o.id } } ?? Int.max
            let iy = y.first.flatMap { o in property.options.firstIndex { $0.id == o.id } } ?? Int.max
            return ix < iy ? .orderedAscending : (ix > iy ? .orderedDescending : .orderedSame)
        default:
            return display(a, property).localizedStandardCompare(display(b, property))
        }
    }

    // MARK: Gruppi

    struct Group: Identifiable {
        let id: String
        let title: String
        let color: String?
        var rows: [Page]
        /// Valore da impostare quando una scheda viene spostata in questo gruppo.
        let assign: PropertyValue?
    }

    func groups(_ rows: [Page], by propertyID: String?, view: DBView) -> [Group]? {
        guard let property = schema.property(propertyID) else { return nil }
        var result: [Group] = []
        switch property.type {
        case .select, .status, .multiSelect:
            let noneTitle = "Nessun valore in \(property.name)"
            if property.type != .status {
                result.append(Group(id: "__none", title: noneTitle, color: nil, rows: [], assign: PropertyValue(options: [])))
            }
            for option in property.options {
                result.append(Group(id: option.id, title: option.name, color: option.color, rows: [], assign: PropertyValue(options: [option.id])))
            }
            for row in rows {
                guard case .options(let options) = value(row, property) else { continue }
                if options.isEmpty {
                    if let i = result.firstIndex(where: { $0.id == "__none" }) { result[i].rows.append(row) }
                } else {
                    for option in options {
                        if let i = result.firstIndex(where: { $0.id == option.id }) { result[i].rows.append(row) }
                    }
                }
            }
        case .checkbox:
            result = [
                Group(id: "true", title: "Selezionata", color: nil, rows: [], assign: PropertyValue(bool: true)),
                Group(id: "false", title: "Non selezionata", color: nil, rows: [], assign: PropertyValue(bool: false)),
            ]
            for row in rows { result[value(row, property) == .bool(true) ? 0 : 1].rows.append(row) }
        case .date, .createdTime, .lastEditedTime:
            var buckets: [(key: String, title: String, rows: [Page], date: Date?)] = []
            let f = DateFormatter()
            f.locale = Locale(identifier: "it_IT")
            f.dateFormat = "MMMM yyyy"
            for row in rows {
                let v = value(row, property)
                let key: String, title: String
                var start: Date?
                if let d = v.date {
                    let comps = Calendar.current.dateComponents([.year, .month], from: d)
                    key = "\(comps.year!)-\(String(format: "%02d", comps.month!))"
                    title = f.string(from: d).capitalized
                    start = Calendar.current.date(from: comps)
                } else {
                    key = "__none"; title = "Nessuna data"
                }
                if let i = buckets.firstIndex(where: { $0.key == key }) { buckets[i].rows.append(row) }
                else { buckets.append((key, title, [row], start)) }
            }
            buckets.sort { ($0.key == "__none" ? "9999" : $0.key) < ($1.key == "__none" ? "9999" : $1.key) }
            result = buckets.map { Group(id: $0.key, title: $0.title, color: nil, rows: $0.rows, assign: $0.date.map { PropertyValue(date: $0) }) }
        default:
            var buckets: [(String, [Page])] = []
            for row in rows {
                let text = displayString(row, property)
                if let i = buckets.firstIndex(where: { $0.0 == text }) { buckets[i].1.append(row) }
                else { buckets.append((text, [row])) }
            }
            buckets.sort { $0.0.isEmpty ? false : ($1.0.isEmpty ? true : $0.0.localizedStandardCompare($1.0) == .orderedAscending) }
            result = buckets.map { key, rows in
                let assign: PropertyValue? = switch property.type {
                case .text, .url, .email, .phone, .person, .place: PropertyValue(text: key)
                case .number: PropertyValue(number: Double(key))
                default: nil
                }
                return Group(id: "v:" + key, title: key.isEmpty ? "Nessun valore in \(property.name)" : key, color: nil, rows: rows, assign: assign)
            }
        }
        if view.hideEmptyGroups { result.removeAll { $0.rows.isEmpty } }
        return result
    }

    /// Colore di sfondo della riga secondo le regole di colore condizionale della vista.
    func rowColor(_ row: Page, view: DBView) -> String? {
        for rule in view.colorRules {
            if matches(row, filter: ViewFilter(propertyID: rule.propertyID, op: rule.op, value: rule.value)) { return rule.color }
        }
        return nil
    }

    // MARK: Righe visibili

    func rows(for view: DBView, search: String = "") -> [Page] {
        sorted(database.databaseRows.filter { matches($0, view: view, search: search) }, view: view)
    }

    /// Proprietà visibili nell'ordine della vista (il titolo per primo).
    func visibleProperties(_ view: DBView, includeHidden: Bool = false) -> [PropertyDef] {
        orderedProperties(view).filter { includeHidden || $0.type == .title || !view.hiddenProperties.contains($0.id) }
    }

    func orderedProperties(_ view: DBView) -> [PropertyDef] {
        var ordered: [PropertyDef] = []
        for id in view.propertyOrder { if let p = schema.property(id), !ordered.contains(p) { ordered.append(p) } }
        for p in schema.properties where !ordered.contains(p) { ordered.append(p) }
        if let i = ordered.firstIndex(where: { $0.type == .title }), i != 0 {
            ordered.insert(ordered.remove(at: i), at: 0)
        }
        return ordered
    }
}

// MARK: - Calcoli in fondo alle colonne e funzioni dei rollup

enum Calculation {
    static func options(for type: PropertyType) -> [(id: String, name: String)] {
        var list: [(String, String)] = [
            ("none", "Nessuno"), ("countAll", "Conta tutto"), ("countValues", "Conta valori"),
            ("countUnique", "Conta valori unici"), ("countEmpty", "Conta vuoti"), ("countNotEmpty", "Conta non vuoti"),
            ("percentEmpty", "Percentuale vuoti"), ("percentNotEmpty", "Percentuale non vuoti"),
        ]
        switch type {
        case .number, .formula, .rollup:
            list += [("sum", "Somma"), ("average", "Media"), ("median", "Mediana"), ("min", "Min"), ("max", "Max"), ("range", "Intervallo")]
        case .date, .createdTime, .lastEditedTime:
            list += [("earliest", "Data meno recente"), ("latest", "Data più recente"), ("dateRange", "Intervallo di date")]
        case .checkbox:
            list = [("none", "Nessuno"), ("countAll", "Conta tutto"), ("checked", "Selezionate"), ("unchecked", "Non selezionate"),
                    ("percentChecked", "Percentuale selezionate"), ("percentUnchecked", "Percentuale non selezionate")]
        default: break
        }
        return list
    }

    static func rollupOptions() -> [(id: String, name: String)] {
        [("showOriginal", "Mostra originale")] + options(for: .number).filter { $0.id != "none" }
            + [("earliest", "Data meno recente"), ("latest", "Data più recente"), ("checked", "Selezionate"), ("percentChecked", "Percentuale selezionate")]
    }

    static func label(_ id: String) -> String {
        let all = options(for: .number) + options(for: .date) + options(for: .checkbox) + rollupOptions()
        return all.first { $0.id == id }?.name ?? id
    }

    /// Etichetta breve mostrata in fondo alla colonna (es. "Conta 4").
    static func shortLabel(_ id: String) -> String {
        switch id {
        case "countAll", "countValues": "Conta"
        case "countUnique": "Unici"
        case "countEmpty": "Vuoti"
        case "countNotEmpty": "Non vuoti"
        case "percentEmpty": "Vuoti"
        case "percentNotEmpty": "Non vuoti"
        case "sum": "Somma"
        case "average": "Media"
        case "median": "Mediana"
        case "min": "Min"
        case "max": "Max"
        case "range": "Intervallo"
        case "earliest": "Meno recente"
        case "latest": "Più recente"
        case "dateRange": "Intervallo"
        case "checked": "Selezionate"
        case "unchecked": "Non selezionate"
        case "percentChecked", "percentUnchecked": "Selezionate"
        default: ""
        }
    }

    static func compute(_ id: String, values: [CellValue]) -> CellValue? {
        let flat: [CellValue] = values.flatMap { v -> [CellValue] in
            if case .list(let l) = v { return l }
            if case .options(let o) = v, o.count > 1 { return o.map { .options([$0]) } }
            return [v]
        }
        let count = Double(values.count)
        let nonEmpty = values.filter { !$0.isEmpty }
        let numbers = flat.compactMap(\.number)
        let dates = flat.compactMap(\.date)
        func pct(_ n: Double) -> CellValue { .text(count == 0 ? "0%" : String(format: "%.0f%%", n / count * 100)) }
        switch id {
        case "showOriginal": return nil
        case "countAll": return .number(count)
        case "countValues": return .number(Double(flat.filter { !$0.isEmpty }.count))
        case "countUnique": return .number(Double(Set(flat.filter { !$0.isEmpty }.map { "\($0)" }).count))
        case "countEmpty": return .number(count - Double(nonEmpty.count))
        case "countNotEmpty": return .number(Double(nonEmpty.count))
        case "percentEmpty": return pct(count - Double(nonEmpty.count))
        case "percentNotEmpty": return pct(Double(nonEmpty.count))
        case "sum": return .number(numbers.reduce(0, +))
        case "average": return numbers.isEmpty ? .empty : .number(numbers.reduce(0, +) / Double(numbers.count))
        case "median":
            guard !numbers.isEmpty else { return .empty }
            let s = numbers.sorted()
            return .number(s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2)
        case "min": return numbers.min().map(CellValue.number) ?? .empty
        case "max": return numbers.max().map(CellValue.number) ?? .empty
        case "range": return numbers.isEmpty ? .empty : .number(numbers.max()! - numbers.min()!)
        case "earliest": return dates.min().map { .date($0, end: nil, time: false) } ?? .empty
        case "latest": return dates.max().map { .date($0, end: nil, time: false) } ?? .empty
        case "dateRange":
            guard let a = dates.min(), let b = dates.max() else { return .empty }
            let days = Calendar.current.dateComponents([.day], from: a, to: b).day ?? 0
            return .text("\(days) giorni")
        case "checked": return .number(Double(values.filter { $0 == .bool(true) }.count))
        case "unchecked": return .number(Double(values.filter { $0 != .bool(true) }.count))
        case "percentChecked": return pct(Double(values.filter { $0 == .bool(true) }.count))
        case "percentUnchecked": return pct(Double(values.filter { $0 != .bool(true) }.count))
        default: return .empty
        }
    }
}
