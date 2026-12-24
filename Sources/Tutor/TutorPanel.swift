#if os(macOS)
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Pannello del tutor, a destra della pagina aperta: così può parlare di "questa pagina".
struct TutorPanel: View {
    @Environment(Workspace.self) private var workspace
    @Bindable var tutor: TutorController
    var scope: TutorScope = .general
    var showsClose = true
    @AppStorage("tutorAgent") private var agent = TutorAgent.claude.rawValue
    @AppStorage("tutorModel") private var model = TutorModel.standard.rawValue
    @AppStorage("tutorEffort") private var effort = TutorEffort.standard.rawValue
    @AppStorage("tutorMethod") private var method = TutorMethod.explain.rawValue
    @FocusState private var inputFocused: Bool
    @State private var pickingPage = false

    private var suggestions: [(String, String)] {
        switch scope {
        case .subject:
            [("calendar", "Fammi un piano di studio fino all'esame"),
             ("questionmark.bubble", "Interrogami sugli argomenti che ho già studiato"),
             ("exclamationmark.bubble", "Rispiegami gli argomenti che non ho capito"),
             ("list.bullet.rectangle", "Fammi un riassunto di tutta la materia")]
        case .page:
            [("text.book.closed", "Spiegami questa pagina"),
             ("questionmark.bubble", "Fammi un quiz su questa pagina"),
             ("list.bullet.rectangle", "Riassumi questa pagina in punti chiave")]
        case .general:
            [("calendar", "Cosa dovrei studiare oggi?"),
             ("chart.bar", "A che punto sono con le materie?"),
             ("magnifyingglass", "Cerca nei miei appunti un argomento")]
        }
    }

    private var welcomeText: String {
        switch scope {
        case .subject(let name): "Conosco gli argomenti di \(name) e il loro stato: chiedimi spiegazioni, quiz o un piano per l'esame."
        case .page(let title): "Questa chat è solo per «\(title)»: chiedimi qualcosa su questa pagina."
        case .general: "Questa è la chat generale: conosco tutte le tue materie e posso leggere tutti gli appunti."
        }
    }

    private var scopeTitle: String {
        switch scope {
        case .subject(let name): name
        case .page(let title): title
        case .general: "Generale"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if tutor.messages.isEmpty { welcome }
                        ForEach(tutor.messages) { message in
                            TutorBubble(message: message, running: tutor.isRunning && message.id == tutor.messages.last?.id)
                                .id(message.id)
                        }
                        if tutor.hasAnswer { TutorFollowUps(tutor: tutor) }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 12)
                }
                .onChange(of: tutor.messages.count) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: lastTextLength) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            }
            // I link alle fonti aprono la pagina qui, senza passare dal sistema.
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "quaderno" else { return .systemAction }
                return workspace.handle(url: url) ? .handled : .discarded
            })
            if let problem = tutor.setupProblem { setupCard(problem) }
            input
        }
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        .sheet(isPresented: $pickingPage) {
            PageAttachPicker { page in
                tutor.attach(TutorAttachment(kind: .page, title: page.displayTitle, content: page.id.uuidString))
                pickingPage = false
                inputFocused = true
            } cancel: { pickingPage = false }
            .environment(workspace)
        }
    }

    private var lastTextLength: Int {
        tutor.messages.last?.parts.reduce(0) { sum, part in
            if case .text(_, let t) = part { sum + t.count } else { sum + 1 }
        } ?? 0
    }

    // MARK: Testata

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Tutor").font(Look.section)
                Text(method.isEmpty ? scopeTitle : "\(scopeTitle) · \(TutorMethod(rawValue: method)?.name ?? "")").font(Look.detail).foregroundStyle(.secondary).lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            NativeMenuButton {
                let claude = agent == TutorAgent.claude.rawValue
                return [
                    .submenu("Metodo", symbol: "graduationcap", TutorMethod.allCases.map { m in
                        .item("\(m.name) — \(m.detail)", checked: method == m.rawValue) { method = m.rawValue }
                    }),
                    .submenu("Agente", symbol: "person.crop.circle", TutorAgent.allCases.map { a in
                        a.available ? .item(a.name, checked: agent == a.rawValue) { agent = a.rawValue } : .note("\(a.name) (presto)")
                    }),
                    .submenu("Modello", symbol: "cpu", TutorModel.allCases.map { m in
                        claude ? .item("\(m.name) — \(m.detail)", checked: model == m.rawValue) { model = m.rawValue } : .note("\(m.name) — \(m.detail)")
                    }),
                    .submenu("Ragionamento", symbol: "brain", TutorEffort.allCases.map { e in
                        claude ? .item(e.name, checked: effort == e.rawValue) { effort = e.rawValue } : .note(e.name)
                    }),
                ]
            } label: {
                HStack(spacing: 6) {
                    // Il simbolo dice già quale intelligenza artificiale risponde.
                    AgentAvatar(agent: TutorAgent(rawValue: agent) ?? .claude, size: 18)
                    Text(modelSummary).font(Look.detail).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                .frame(height: Look.target).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help("Metodo, agente, modello e quanto ragiona prima di rispondere")
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 10)
    }

    private var modelSummary: String {
        let current = TutorAgent(rawValue: agent) ?? .claude
        let agentName = current.name
        // Modello e ragionamento si scelgono solo per Claude.
        if current != .claude { return agentName }
        let m = TutorModel(rawValue: model) ?? .standard
        let e = TutorEffort(rawValue: effort) ?? .standard
        // L'immagine del profilo dice già quale intelligenza artificiale è: qui modello e ragionamento.
        var parts: [String] = []
        if m != .standard { parts.append(m.name) }
        if e != .standard { parts.append(e.name) }
        return parts.isEmpty ? agentName : parts.joined(separator: " · ")
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(welcomeText)
                .font(Look.body).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 12)
            ForEach(suggestions, id: \.1) { symbol, text in
                Button { tutor.send(text) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22)
                        Text(text).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .font(Look.body)
                    .padding(.vertical, 8).frame(minHeight: 38)
                    .contentShape(.rect)
                    .rowHover()
                }
                .buttonStyle(.plain)
            }
            Text("Scrivi /help per vedere i comandi.").font(Look.detail).foregroundStyle(.tertiary).padding(.top, 12)
        }
    }

    private func setupCard(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if agent == TutorAgent.claude.rawValue {
                Text(problem).font(.system(size: 13, weight: .semibold))
                Text("Il tutor usa il tuo abbonamento Claude tramite Claude Code. Installalo dal Terminale, poi scrivi claude e fai l'accesso con il tuo account:")
                    .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                Text("curl -fsSL https://claude.ai/install.sh | bash")
                    .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Theme.chip))
            } else {
                Text(problem).font(.system(size: 12)).textSelection(.enabled)
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 14).padding(.bottom, 6)
    }

    // MARK: Scrittura

    private var commandMatches: [TutorCommand] {
        let text = tutor.draft
        guard text.hasPrefix("/"), !text.contains(" ") else { return [] }
        let typed = text.dropFirst().lowercased()
        return TutorCommand.allCases.filter { typed.isEmpty || $0.rawValue.hasPrefix(typed) }
    }

    private var canSend: Bool {
        !tutor.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !tutor.attachments.isEmpty
    }

    private var input: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !commandMatches.isEmpty { commandList }
            VStack(alignment: .leading, spacing: 4) {
                if !tutor.attachments.isEmpty { attachmentStrip }
                HStack(alignment: .bottom, spacing: 4) {
                    attachMenu
                    TextField("Messaggio", text: $tutor.draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(Look.body)
                        .lineLimit(1...8)
                        .focused($inputFocused)
                        .onSubmit(send)
                        .padding(.vertical, 5)
                    if tutor.isRunning {
                        Button { tutor.stop() } label: { roundIcon("stop.fill", filled: true) }
                            .buttonStyle(.plain).help("Ferma").accessibilityLabel("Ferma")
                    } else {
                        Button(action: send) { roundIcon("arrow.up", filled: canSend) }
                            .buttonStyle(.plain)
                            .disabled(!canSend)
                            .help("Invia (Invio)").accessibilityLabel("Invia")
                    }
                }
            }
            .padding(6)
            .glassEffect(.regular, in: .rect(cornerRadius: 20, style: .continuous))
        }
        .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 14)
        .onAppear { inputFocused = true }
    }

    private func roundIcon(_ symbol: String, filled: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(filled ? AnyShapeStyle(Look.onAccent) : AnyShapeStyle(.tertiary))
            .frame(width: Look.target, height: Look.target)
            .background(filled ? AnyShapeStyle(Look.accent) : AnyShapeStyle(Color.primary.opacity(0.07)), in: .circle)
            .contentShape(.circle)
    }

    private var attachMenu: some View {
        NativeMenuButton {
            var entries: [MenuEntry] = []
            if let page = workspace.currentEditor?.page {
                entries.append(.item("Pagina aperta", symbol: "doc.text") {
                    tutor.attach(TutorAttachment(kind: .page, title: page.displayTitle, content: page.id.uuidString))
                })
            }
            entries += [
                .item("Altra pagina", symbol: "doc.on.doc") { pickingPage = true },
                .item("File dal Mac", symbol: "doc") { attachFile() },
                .item("Cartella dal Mac", symbol: "folder") { tutor.pickFolder(); inputFocused = true },
                .separator,
                .note("Righe e blocchi: dal tasto destro in una pagina"),
            ]
            return entries
        } label: {
            Image(systemName: "plus").font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: Look.target, height: Look.target).contentShape(.rect)
        }
        .buttonStyle(.plain).fixedSize()
        .help("Allega pagine, righe, blocchi o file").accessibilityLabel("Allega")
    }

    private var attachmentStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(tutor.attachments) { attachment in
                    HStack(spacing: 4) {
                        Image(systemName: attachment.symbol).font(.system(size: 11))
                        Text(attachment.title).font(.system(size: 12)).lineLimit(1).frame(maxWidth: 160)
                        Button { tutor.attachments.removeAll { $0.id == attachment.id } } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("Togli l'allegato")
                    }
                    .padding(.leading, 9).padding(.trailing, 6).frame(height: 26)
                    .background(Color.primary.opacity(0.07), in: .capsule)
                }
            }
        }
        .scrollIndicators(.never)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
    }

    private var commandList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(commandMatches) { command in
                Button {
                    tutor.draft = ""
                    tutor.send("/" + command.rawValue)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: command.symbol).frame(width: 16).foregroundStyle(.secondary)
                        Text("/" + command.rawValue).font(Look.detail.weight(.semibold))
                        Text(command.detail).font(Look.detail).lineLimit(1).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12).frame(height: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .glassEffect(.regular, in: .rect(cornerRadius: 16, style: .continuous))
    }

    private func attachFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        let common: [UTType] = [.pdf, .plainText, .text, .rtf, .html, .commaSeparatedText, .image]
        let others: [UTType] = ["md", "markdown", "docx", "doc", "odt", "tex", "pptx", "xlsx"].compactMap { UTType(filenameExtension: $0) }
        panel.allowedContentTypes = common + others
        panel.prompt = "Allega"
        panel.message = "Scegli i file da allegare: PDF, immagini, Word, PowerPoint, Excel o testo"
        guard panel.runModal() == .OK else { return }
        var unreadable: [String] = []
        for url in panel.urls {
            if let attachment = TutorAttachment.file(at: url) { tutor.attach(attachment) } else { unreadable.append(url.lastPathComponent) }
        }
        if !unreadable.isEmpty { workspace.showToast("Non so leggere \(unreadable.joined(separator: ", "))") }
        inputFocused = true
    }

    private func send() {
        let text = tutor.draft
        guard canSend else { return }
        tutor.draft = ""
        tutor.send(text)
    }
}

/// Scegli una pagina da allegare alla chat.
private struct PageAttachPicker: View {
    let choose: (Page) -> Void
    let cancel: () -> Void
    @Environment(Workspace.self) private var workspace
    @Query(filter: #Predicate<Page> { $0.isTrashed == false }, sort: \Page.updatedAt, order: .reverse) private var pages: [Page]
    @State private var search = ""

    private var shown: [Page] {
        let list = pages.filter { !$0.isFolder }
        guard !search.isEmpty else { return Array(list.prefix(200)) }
        return list.filter { $0.displayTitle.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Cerca una pagina", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(12)
            List(shown) { page in
                Button { choose(page) } label: {
                    HStack(spacing: 8) {
                        PageGlyph(page: page, size: 14).frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(page.displayTitle).lineLimit(1)
                            let path = page.pathAncestors.map(\.displayTitle).joined(separator: " › ")
                            if !path.isEmpty { Text(path).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Divider()
            HStack {
                Spacer()
                Button("Annulla", action: cancel).keyboardShortcut(.cancelAction)
            }
            .padding(12)
        }
        .frame(width: 420, height: 460)
        .navigationTitle("Allega una pagina")
    }
}

/// Le tue domande in un riquadro discreto a destra; le risposte come testo, larghe quanto il pannello.
private struct TutorBubble: View {
    let message: TutorMessage
    let running: Bool

    var body: some View {
        if message.role == .user {
            VStack(alignment: .trailing, spacing: 6) {
                if let attachments = message.attachments, !attachments.isEmpty {
                    ForEach(attachments) { attachment in
                        Label(attachment.title, systemImage: attachment.symbol)
                            .font(Look.detail).lineLimit(1)
                            .foregroundStyle(.secondary)
                    }
                }
                let text = message.parts.compactMap { if case .text(_, let t) = $0 { t } else { nil } }.joined()
                if !text.isEmpty {
                    Text(text)
                        .font(Look.body)
                        .textSelection(.enabled)
                        .padding(.horizontal, 13).padding(.vertical, 9)
                        .background(Color.primary.opacity(0.08), in: .rect(cornerRadius: 16, style: .continuous))
                }
            }
            .padding(.leading, 36)
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(message.parts) { part in
                    switch part {
                    case .tool(_, let label):
                        Label(label, systemImage: "doc.text.magnifyingglass")
                            .font(Look.detail).foregroundStyle(.secondary)
                    case .text(_, let text):
                        StudyMarkdown(text: text, size: 14.5, streaming: running && part.id == message.parts.last?.id).lineSpacing(3)
                    }
                }
                if running { TypingIndicator() }
                if let error = message.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(Look.detail).foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// I tre puntini di "sta scrivendo".
private struct TypingIndicator: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate * 4) % 3
            HStack(spacing: 4) {
                ForEach(0..<3) { i in
                    Circle().fill(.secondary).opacity(i == step ? 0.9 : 0.35).frame(width: 7, height: 7)
                }
            }
            .frame(height: 20)
        }
        .accessibilityLabel("Il tutor sta scrivendo")
    }
}

/// Bordo trascinabile tra la pagina e un pannello a destra: si allarga o si stringe il pannello.
struct PanelResizeHandle: View {
    @Binding var width: Double
    var range: ClosedRange<Double> = 300...760
    @State private var startWidth: Double?

    var body: some View {
        Divider()
            .overlay {
                Color.clear
                    .frame(width: 10)
                    .contentShape(Rectangle())
                    .pointerStyle(.columnResize)
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let start = startWidth ?? width
                                startWidth = start
                                width = min(max(start - value.translation.width, range.lowerBound), range.upperBound)
                            }
                            .onEnded { _ in startWidth = nil }
                    )
            }
            .zIndex(1)
    }
}

#endif
