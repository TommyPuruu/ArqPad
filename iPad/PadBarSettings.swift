import SwiftUI

/// Uno strumento che può stare nella barra di scrittura.
struct PadBarTool: Codable, Identifiable, Hashable {
    var id: String
    var enabled: Bool

    var title: String {
        switch id {
        case "formato": "Formato"
        case "attivita": "Elenco di attività"
        case "tabella": "Tabella"
        case "allega": "Allega"
        case "puntato": "Elenco puntato"
        case "numerato": "Elenco numerato"
        case "titolo": "Titolo"
        case "disegno": "Disegno"
        case "immagine": "Immagine"
        case "registrazione": "Registrazione"
        case "equazione": "Equazione"
        case "codice": "Codice"
        case "citazione": "Citazione"
        case "divisore": "Divisore"
        default: "Esporta in PDF"
        }
    }

    var symbol: String {
        switch id {
        case "formato": "textformat.alt"
        case "attivita": "checklist"
        case "tabella": "tablecells"
        case "allega": "paperclip"
        case "puntato": "list.bullet"
        case "numerato": "list.number"
        case "titolo": "textformat.size"
        case "disegno": "scribble"
        case "immagine": "photo"
        case "registrazione": "waveform"
        case "equazione": "function"
        case "codice": "chevron.left.forwardslash.chevron.right"
        case "citazione": "text.quote"
        case "divisore": "minus"
        default: "doc.richtext"
        }
    }

    /// Il blocco che inserisce (nil per i menu e il PDF).
    var kind: BlockKind? {
        switch id {
        case "attivita": .todo
        case "tabella": .table
        case "puntato": .bullet
        case "numerato": .numbered
        case "titolo": .heading1
        case "disegno": .drawing
        case "immagine": .image
        case "registrazione": .recording
        case "equazione": .equation
        case "codice": .code
        case "citazione": .quote
        case "divisore": .divider
        default: nil
        }
    }

    static let defaults: [PadBarTool] = [
        .init(id: "formato", enabled: true), .init(id: "attivita", enabled: true),
        .init(id: "tabella", enabled: true), .init(id: "allega", enabled: true),
        .init(id: "registrazione", enabled: true),
        .init(id: "puntato", enabled: false), .init(id: "numerato", enabled: false),
        .init(id: "titolo", enabled: false), .init(id: "disegno", enabled: false),
        .init(id: "immagine", enabled: false),
        .init(id: "equazione", enabled: false), .init(id: "codice", enabled: false),
        .init(id: "citazione", enabled: false), .init(id: "divisore", enabled: false),
        .init(id: "pdf", enabled: false)
    ]
}

/// Strumenti della barra in basso: quali e in che ordine. Si salvano sull'iPad.
@Observable
final class PadBarSettings {
    static let shared = PadBarSettings()
    private static let key = "barTools"

    var tools: [PadBarTool] {
        didSet { if let data = try? JSONEncoder().encode(tools) { UserDefaults.standard.set(data, forKey: Self.key) } }
    }

    var enabledTools: [PadBarTool] { tools.filter(\.enabled) }

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([PadBarTool].self, from: data) {
            let known = saved.filter { s in PadBarTool.defaults.contains { $0.id == s.id } }
            tools = known + PadBarTool.defaults.filter { d in !known.contains { $0.id == d.id } }
        } else {
            tools = PadBarTool.defaults
        }
    }

    func reset() { tools = PadBarTool.defaults }
}

/// Menu "…" → Personalizza barra strumenti: come la personalizzazione di Pages, ma in un elenco.
struct PadBarSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PadBarSettingsList()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { PadDoneButton { dismiss() } }
                }
        }
    }
}

/// Il contenuto, nel suo foglio o dentro le Impostazioni.
struct PadBarSettingsList: View {
    @Bindable private var settings = PadBarSettings.shared

    var body: some View {
        List {
            Section {
                ForEach($settings.tools) { $tool in
                    Toggle(isOn: $tool.enabled) {
                        Label(tool.title, systemImage: tool.symbol)
                    }
                    .frame(minHeight: 44)
                }
                .onMove { settings.tools.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                Text("Strumenti della barra in basso")
            } footer: {
                Text("Accendi gli strumenti che vuoi nella barra della pagina e trascinali per cambiare l'ordine. Se sono troppi per lo spazio, la barra scorre di lato.")
            }
            Section {
                Button("Ripristina la barra predefinita", role: .destructive) { settings.reset() }
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Barra strumenti")
        .navigationBarTitleDisplayMode(.inline)
    }
}
