#if os(macOS)
import SwiftUI

/// Crea o modifica una materia: nome, colore, esame, CFU e pagine collegate.
struct SubjectEditor: View {
    let subject: Subject?
    let close: () -> Void
    @Environment(Workspace.self) private var workspace

    @State private var name = ""
    @State private var colorID = "blue"
    @State private var hasExam = false
    @State private var examDate = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
    @State private var cfu = 6
    @State private var selected: Set<UUID> = []
    @State private var filter = ""
    @State private var showDate = false

    private let colors = ["blue", "purple", "pink", "red", "orange", "yellow", "green", "brown", "gray"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(subject == nil ? "Nuova materia" : "Modifica materia")
                .font(.system(size: 17, weight: .semibold))
                .padding([.horizontal, .top], 20).padding(.bottom, 12)

            Form {
                TextField("Nome", text: $name, prompt: Text("es. Analisi 1"))
                LabeledContent("Colore") {
                    HStack(spacing: 6) {
                        ForEach(colors, id: \.self) { id in
                            Circle().fill(PageIcon.color(id)).frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(.white, lineWidth: colorID == id ? 2 : 0))
                                .shadow(color: .black.opacity(colorID == id ? 0.3 : 0), radius: 2)
                                .onTapGesture { colorID = id }
                        }
                    }
                }
                Toggle("Data dell'esame", isOn: $hasExam)
                if hasExam {
                    LabeledContent("Esame") {
                        Button(examDate.formatted(date: .long, time: .omitted)) { showDate = true }
                            .popover(isPresented: $showDate) {
                                MonthPicker(selection: $examDate, showsShortcuts: false).padding(12).frame(width: 260)
                            }
                    }
                }
                Stepper("CFU: \(cfu)", value: $cfu, in: 0...30)
            }
            .formStyle(.grouped)
            .frame(height: hasExam ? 250 : 210)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Appunti della materia").font(.system(size: 13, weight: .semibold))
                    Text("\(selected.count) scelti").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                    Spacer()
                    TextField("Filtra", text: $filter).textFieldStyle(.roundedBorder).frame(width: 160)
                }
                Text("Scegli le cartelle o le pagine: ogni pagina al loro interno diventa un argomento.")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(rows, id: \.0.id) { page, depth in
                            pageRow(page, depth: depth)
                        }
                    }
                }
                .frame(height: 220)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.chip.opacity(0.4)))
            }
            .padding(.horizontal, 20)

            HStack {
                Spacer()
                Button("Annulla", action: close).keyboardShortcut(.cancelAction)
                Button(subject == nil ? "Crea" : "Salva", action: save)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.glassProminent)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(20)
        }
        .frame(width: 520)
        .onAppear(perform: load)
    }

    /// Albero dello spazio aperto (cartelle e pagine), filtrabile per titolo.
    private var rows: [(Page, Int)] {
        var out: [(Page, Int)] = []
        func walk(_ list: [Page], _ depth: Int) {
            for page in list where !page.isDatabaseRow && !page.isDatabaseTemplate {
                if filter.isEmpty || page.displayTitle.localizedCaseInsensitiveContains(filter) {
                    out.append((page, filter.isEmpty ? depth : 0))
                }
                walk(page.visibleChildren, depth + 1)
            }
        }
        walk(workspace.rootPages(), 0)
        return out
    }

    private func pageRow(_ page: Page, depth: Int) -> some View {
        let on = selected.contains(page.id)
        let covered = !on && page.ancestors.contains { selected.contains($0.id) }
        return Button {
            if on { selected.remove(page.id) } else { selected.insert(page.id) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: on || covered ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? Theme.accent : covered ? Theme.tertiaryText : Theme.tertiaryText)
                PageGlyph(page: page, size: 13).frame(width: 18)
                Text(page.displayTitle).font(.system(size: 13)).lineLimit(1)
                    .foregroundStyle(covered ? Theme.secondaryText : Theme.text)
                Spacer()
            }
            .padding(.leading, 8 + CGFloat(depth) * 16).padding(.trailing, 8)
            .frame(height: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(covered)
        .help(covered ? "Già inclusa dalla cartella sopra" : "")
    }

    private func load() {
        guard let subject else { return }
        name = subject.name
        colorID = subject.colorID
        hasExam = subject.examDate != nil
        if let date = subject.examDate { examDate = date }
        cfu = subject.cfu
        selected = Set(subject.pageIDs)
    }

    private func save() {
        let target: Subject
        if let subject {
            target = subject
        } else {
            target = Subject(name: "", spaceID: workspace.currentSpaceID)
            target.sortIndex = Double(workspace.subjects().count)
            workspace.context.insert(target)
        }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.colorID = colorID
        target.examDate = hasExam ? examDate : nil
        target.cfu = cfu
        // Toglie le pagine già comprese in una cartella scelta.
        target.pageIDs = selected.compactMap { workspace.page(with: $0) }
            .filter { page in !page.ancestors.contains { selected.contains($0.id) } }
            .sorted { $0.displayTitle.localizedCompare($1.displayTitle) == .orderedAscending }
            .map(\.id)
        workspace.save()
        close()
    }
}
#endif
