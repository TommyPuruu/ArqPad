import AppKit
import SwiftUI

/// Impostazioni a schede, come nelle app di Apple: ogni scheda ha poche voci e si vede quasi tutta senza scorrere.
struct SettingsView: View {
    @AppStorage("studentMode") private var studentMode = false
    @AppStorage("settingsTab") private var tab = "generali"

    var body: some View {
        // Senza la modalità studente la scheda Appunti non c'è: si torna alla prima invece di restare su una vuota.
        TabView(selection: Binding(get: { tab == "appunti" && !studentMode ? "generali" : tab }, set: { tab = $0 })) {
            Tab("Generali", systemImage: "gearshape", value: "generali") { SettingsPane { GeneralSettings() } }
            Tab("Pagine", systemImage: "sidebar.left", value: "pagine") { SettingsPane { PagesSettings() } }
            Tab("Studio", systemImage: "graduationcap", value: "studio") {
                SettingsPane {
                    StudentModeSection()
                    TutorSettingsSection()
                }
            }
            if studentMode {
                Tab("Appunti", systemImage: "text.book.closed", value: "appunti") { SettingsPane { NotesPipelineSettings() } }
            }
            Tab("iPad", systemImage: "ipad.landscape", value: "ipad") { SettingsPane { SyncSettingsSection() } }
            Tab("Backup", systemImage: "externaldrive", value: "backup") { SettingsPane { BackupSettingsSection() } }
        }
    }
}

/// Una scheda: modulo raggruppato di sistema, tutte della stessa misura così la finestra non salta passando dall'una all'altra.
private struct SettingsPane<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .frame(minWidth: 520, idealWidth: 600, maxWidth: .infinity, minHeight: 380, idealHeight: 470, maxHeight: .infinity)
            .background(ResizableWindow())
    }
}

/// Spiegazione sotto un gruppo.
struct SettingsNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage(ThemeColor.key) private var themeColor = ThemeColor.multicolor.rawValue
    @AppStorage("workspaceName") private var workspaceName = ""

    var body: some View {
        Section("Aspetto") {
            Picker("Tema", selection: $appearance) {
                Text("Automatico").tag("system")
                Text("Chiaro").tag("light")
                Text("Scuro").tag("dark")
            }
            .pickerStyle(.segmented)
            LabeledContent("Colore") {
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 8) {
                        ForEach(ThemeColor.allCases) { color in
                            ThemeColorSwatch(color: color, selected: themeColor == color.rawValue) { themeColor = color.rawValue }
                        }
                    }
                    Text(ThemeColor(rawValue: themeColor)?.name ?? "").font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        Section {
            TextField("Nome", text: $workspaceName, prompt: Text("ArqPad di \(UserName.first ?? "te")"))
        } header: {
            Text("Spazio di lavoro")
        } footer: {
            SettingsNote("Il nome in fondo alla barra laterale.")
        }
    }
}

private struct PagesSettings: View {
    @AppStorage("folderViewStyle") private var folderViewStyle = "list"
    @AppStorage("showFolderList") private var showFolderList = true
    @AppStorage("sidebarShowFavorites") private var sidebarShowFavorites = true
    @AppStorage("sidebarShowTrash") private var sidebarShowTrash = true
    @AppStorage("sidebarShowTags") private var sidebarShowTags = true
    @AppStorage("sidebarSort") private var sidebarSort = "manual"
    @AppStorage("sidebarLimit") private var sidebarLimit = 0

    var body: some View {
        Section("Barra laterale") {
            Toggle("Preferiti", isOn: $sidebarShowFavorites)
            Toggle("Tag", isOn: $sidebarShowTags)
            Toggle("Eliminati di recente", isOn: $sidebarShowTrash)
            Picker("Ordina le pagine", selection: $sidebarSort) {
                Text("A mano (trascinando)").tag("manual")
                Text("Ultima modifica").tag("edited")
                Text("Nome").tag("title")
            }
            Picker("Mostra in Privato", selection: $sidebarLimit) {
                Text("Tutte le pagine").tag(0)
                Text("5 pagine").tag(5)
                Text("10 pagine").tag(10)
                Text("20 pagine").tag(20)
            }
        }
        Section("Cartelle") {
            Picker("Mostra le pagine come", selection: $folderViewStyle) {
                Label("Elenco", systemImage: "list.bullet").tag("list")
                Label("Galleria", systemImage: "square.grid.2x2").tag("gallery")
            }
            Toggle("Mostra l'elenco accanto alla pagina aperta", isOn: $showFolderList)
        }
    }
}

private struct StudentModeSection: View {
    @AppStorage("studentMode") private var studentMode = false

    var body: some View {
        Section {
            Toggle("Modalità studente", isOn: $studentMode)
        } footer: {
            SettingsNote("Aggiunge la Dashboard, le materie con il loro avanzamento, lo stato degli argomenti e i materiali di studio, come flashcard, quiz ed esercizi. I materiali li prepara il tutor.")
        }
    }
}

/// Pallino del colore, come in Impostazioni di Sistema.
private struct ThemeColorSwatch: View {
    let color: ThemeColor
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if color == .multicolor {
                    Circle().fill(AngularGradient(colors: [.red, .orange, .yellow, .green, .blue, .purple, .pink, .red], center: .center))
                } else {
                    Circle().fill(Color(color.nsColor))
                }
            }
            .frame(width: 20, height: 20)
            .overlay(Circle().strokeBorder(.black.opacity(0.12)))
            .padding(3)
            .overlay(Circle().strokeBorder(selected ? Color(color.nsColor) : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(color.name)
        .accessibilityLabel(color.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Rende ridimensionabile la finestra che la contiene (la finestra Impostazioni di SwiftUI nasce fissa),
/// e la apre senza il cursore già dentro un campo di testo.
private struct ResizableWindow: NSViewRepresentable {
    private static weak var sized: NSWindow?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.styleMask.insert(.resizable)
            window.makeFirstResponder(nil)
            // Il sistema la apre larghissima: alla prima apertura la si stringe, poi resta come la lascia chi la usa.
            guard Self.sized !== window else { return }
            Self.sized = window
            var frame = window.frame
            let size = NSSize(width: 600, height: 560)
            frame.origin.x += (frame.width - size.width) / 2
            frame.origin.y += frame.height - size.height
            frame.size = size
            window.setFrame(frame, display: true)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
