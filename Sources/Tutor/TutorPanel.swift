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
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if tutor.messages.isEmpty { welcome }
                        ForEach(tutor.messages) { message in
                            TutorBubble(message: message, running: tutor.isRunning && message.id == tutor.messages.last?.id)
                                .id(message.id)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 12).padding(.vertical, 12)
                }
                .onChange(of: tutor.messages.count) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: lastTextLength) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
                .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            }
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
            // Immagine del profilo: il simbolo dell'intelligenza artificiale scelta.
            AgentAvatar(agent: TutorAgent(rawValue: agent) ?? .claude)
            VStack(alignment: .leading, spacing: 0) {
                Text("Tutor").font(.system(size: 13, weight: .semibold))
                Text(scopeTitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .layoutPriority(1)
            Spacer(minLength: 4)
            NativeMenuButton {
                let claude = agent == TutorAgent.claude.rawValue
                return [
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
                HStack(spacing: 4) {
                    Text(modelSummary).lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
                }
                .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.small)
            .fixedSize()
            .help("Agente, modello e quanto ragiona prima di rispondere")
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .frame(height: 46)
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
        VStack(alignment: .leading, spacing: 8) {
            Text(welcomeText)
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(suggestions, id: \.1) { symbol, text in
                Button { tutor.send(text) } label: {
                    Label(text, systemImage: symbol)
                }
                .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.small)
                .buttonStyle(.plain)
            }
            Text("Scrivi /help per vedere i comandi.").font(.system(size: 11)).foregroundStyle(.tertiary)
        }
        .padding(.top, 2)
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
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary.opacity(0.5)))
        .padding(.horizontal, 12).padding(.bottom, 6)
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
            if !tutor.attachments.isEmpty { attachmentStrip }
            HStack(alignment: .bottom, spacing: 8) {
                attachMenu
                HStack(alignment: .bottom, spacing: 4) {
                    TextField("Messaggio", text: $tutor.draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .lineLimit(1...8)
                        .focused($inputFocused)
                        .onSubmit(send)
                        .padding(.vertical, 6)
                    if tutor.isRunning {
                        Button { tutor.stop() } label: {
                            Image(systemName: "stop.circle.fill").font(.system(size: 20)).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain).help("Ferma")
                        .padding(.bottom, 3)
                    } else {
                        Button(action: send) {
                            Image(systemName: "arrow.up.circle.fill").font(.system(size: 20))
                                .foregroundStyle(canSend ? TutorBubble.sent : Color.secondary.opacity(0.35))
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSend)
                        .help("Invia (Invio)")
                        .padding(.bottom, 3)
                    }
                }
                .padding(.leading, 11).padding(.trailing, 4)
                .frame(minHeight: 28)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 12)
        .onAppear { inputFocused = true }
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
            Image(systemName: "plus").frame(width: 14, height: 14)
        }
        .buttonStyle(.glass).buttonBorderShape(.circle).tint(nil).fixedSize()
        .padding(.bottom, 1)
        .help("Allega pagine, righe, blocchi o file")
    }

    private var attachmentStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(tutor.attachments) { attachment in
                    HStack(spacing: 4) {
                        Image(systemName: attachment.symbol).font(.system(size: 10))
                        Text(attachment.title).font(.system(size: 11)).lineLimit(1).frame(maxWidth: 160)
                        Button { tutor.attachments.removeAll { $0.id == attachment.id } } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 11))
                        }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("Togli l'allegato")
                    }
                    .padding(.leading, 8).padding(.trailing, 5).frame(height: 22)
                    .background(Capsule().fill(.quaternary))
                }
            }
        }
        .scrollIndicators(.never)
        .padding(.leading, 34)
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
                        Text("/" + command.rawValue).font(.system(size: 12, weight: .semibold))
                        Text(command.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 10).frame(height: 26)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color(nsColor: .separatorColor)))
        .padding(.leading, 34)
    }

    private func attachFile() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        let common: [UTType] = [.pdf, .plainText, .text, .rtf, .rtfd, .html, .commaSeparatedText]
        let others: [UTType] = ["md", "markdown", "docx", "doc", "odt", "tex"].compactMap { UTType(filenameExtension: $0) }
        panel.allowedContentTypes = common + others
        panel.prompt = "Allega"
        panel.message = "Scegli i file da allegare: PDF, testo, Markdown, Word o RTF"
        guard panel.runModal() == .OK else { return }
        var unreadable: [String] = []
        for url in panel.urls {
            if let attachment = TutorAttachment.file(at: url) { tutor.attach(attachment) } else { unreadable.append(url.lastPathComponent) }
        }
        if !unreadable.isEmpty { workspace.showToast("Non riesco a leggere il testo di \(unreadable.joined(separator: ", "))") }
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

/// Fumetti come in Messaggi: i tuoi a destra in blu, quelli del tutor a sinistra in grigio.
private struct TutorBubble: View {
    let message: TutorMessage
    let running: Bool

    static let sent = Color(nsColor: .systemBlue)
    static let received = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.23, green: 0.23, blue: 0.24, alpha: 1)
            : NSColor(srgbRed: 0.91, green: 0.91, blue: 0.92, alpha: 1)
    })

    var body: some View {
        if message.role == .user {
            VStack(alignment: .trailing, spacing: 4) {
                if let attachments = message.attachments, !attachments.isEmpty {
                    ForEach(attachments) { attachment in
                        Label(attachment.title, systemImage: attachment.symbol)
                            .font(.system(size: 11)).lineLimit(1)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9).frame(height: 22)
                            .background(Capsule().strokeBorder(Color(nsColor: .separatorColor)))
                    }
                }
                let text = message.parts.compactMap { if case .text(_, let t) = $0 { t } else { nil } }.joined()
                if !text.isEmpty {
                    Text(text)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .padding(.leading, 12).padding(.trailing, 12 + MessageBubble.tail).padding(.vertical, 7)
                        .background(MessageBubble(fromMe: true).fill(Self.sent))
                }
            }
            .padding(.leading, 40)
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(message.parts) { part in
                    switch part {
                    case .tool(_, let label):
                        Label(label, systemImage: "doc.text.magnifyingglass")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                            .padding(.leading, 10)
                    case .text(_, let text):
                        StudyMarkdown(text: text, size: 13)
                            .padding(.leading, 12 + MessageBubble.tail).padding(.trailing, 12).padding(.vertical, 7)
                            .background(MessageBubble(fromMe: false).fill(Self.received))
                    }
                }
                if running { TypingIndicator() }
                if let error = message.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12)).foregroundStyle(.orange)
                        .textSelection(.enabled)
                        .padding(.leading, 10)
                }
            }
            .padding(.trailing, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Fumetto di Messaggi: rettangolo arrotondato con la codina in basso dalla parte di chi scrive.
/// Il corpo lascia `tail` punti di spazio dal lato della codina.
nonisolated private struct MessageBubble: Shape {
    static let tail: CGFloat = 5
    let fromMe: Bool

    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        let t = Self.tail
        let r = min(16, h / 2, (w - t) / 2)
        // Disegnato per il lato destro; per il tutor si specchia.
        var p = Path()
        p.move(to: CGPoint(x: r, y: 0))
        p.addLine(to: CGPoint(x: w - t - r, y: 0))
        p.addArc(tangent1End: CGPoint(x: w - t, y: 0), tangent2End: CGPoint(x: w - t, y: r), radius: r)
        p.addLine(to: CGPoint(x: w - t, y: h - min(r, 10)))
        // Codina: scende verso l'angolo in basso a destra e torna sotto il fumetto.
        p.addCurve(to: CGPoint(x: w, y: h),
                   control1: CGPoint(x: w - t, y: h - 3),
                   control2: CGPoint(x: w - 1, y: h))
        p.addCurve(to: CGPoint(x: w - t - 9, y: h - 2.5),
                   control1: CGPoint(x: w - 5, y: h + 0.5),
                   control2: CGPoint(x: w - t - 5, y: h - 0.5))
        p.addCurve(to: CGPoint(x: w - t - r, y: h),
                   control1: CGPoint(x: w - t - 11, y: h - 0.5),
                   control2: CGPoint(x: w - t - r + 4, y: h))
        p.addLine(to: CGPoint(x: r, y: h))
        p.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: 0, y: h - r), radius: r)
        p.addLine(to: CGPoint(x: 0, y: r))
        p.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: r, y: 0), radius: r)
        p.closeSubpath()
        var transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)
        if !fromMe { transform = transform.translatedBy(x: w, y: 0).scaledBy(x: -1, y: 1) }
        return p.applying(transform)
    }
}

/// I tre puntini di "sta scrivendo".
private struct TypingIndicator: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.25)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate * 4) % 3
            HStack(spacing: 4) {
                ForEach(0..<3) { i in
                    Circle().fill(Theme.secondaryText.opacity(i == step ? 0.9 : 0.35)).frame(width: 7, height: 7)
                }
            }
            .padding(.leading, 12 + MessageBubble.tail).padding(.trailing, 12).frame(height: 30)
            .background(MessageBubble(fromMe: false).fill(TutorBubble.received))
        }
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
