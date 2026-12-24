#if os(macOS)
import AVFoundation
import NaturalLanguage
import Speech
import SwiftUI

// MARK: - Vista del blocco

/// Registrazione nello stile di Note: sobria, con forma d'onda e testo che si accende mentre si ascolta.
struct RecordingBlockView: View {
    @Bindable var block: Block
    let editor: EditorController
    @State private var session: RecordingSession
    @State private var showTranscript = true

    init(block: Block, editor: EditorController) {
        self.block = block
        self.editor = editor
        _session = State(initialValue: RecordingSession.of(block))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if session.isRecording {
                recordingBar
            } else if let data = block.fileData {
                playerBar(data)
                transcriptSection
            } else {
                startBar
            }
            if let error = session.error {
                Text(error)
                    .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(nsColor: .quaternarySystemFill)))
        .padding(.vertical, 4)
        .onAppear {
            guard let data = block.fileData else { return }
            session.load(data)
            // Audio importato: si trascrive la prima volta che compare.
            if block.transcriptEnabled, block.transcriptData == nil, block.transcriptLanguage.isEmpty { transcribe() }
        }
    }

    // Titolo, data e durata, lingua, opzioni
    private var header: some View {
        // Se lo spazio manca, della lingua resta solo il simbolo: il titolo si legge sempre.
        ViewThatFits(in: .horizontal) {
            headerRow(showsLanguage: true)
            headerRow(showsLanguage: false)
        }
    }

    private func headerRow(showsLanguage: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("Registrazione", text: $block.text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
            }
            .frame(minWidth: 100, idealWidth: 190, maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 8)
            if block.fileData != nil, block.transcriptEnabled { languageMenu(showsName: showsLanguage) }
            optionsMenu
        }
    }

    private var subtitle: String {
        var parts = [block.updatedAt.formatted(date: .abbreviated, time: .shortened)]
        if session.isRecording { parts.append("In registrazione") }
        else if block.fileData != nil { parts.append(Self.time(session.duration)) }
        return parts.joined(separator: " · ")
    }

    // Prima della registrazione
    private var startBar: some View {
        HStack(spacing: 12) {
            Button { Task { await session.startRecording() } } label: {
                Label("Registra", systemImage: "record.circle")
            }
            .buttonStyle(.glassProminent).tint(.red)
            Text(block.transcriptEnabled ? "La trascrizione partirà al termine, con la lingua riconosciuta in automatico." : "Trascrizione disattivata.")
                .font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
        }
    }

    // Durante la registrazione
    private var recordingBar: some View {
        HStack(spacing: 12) {
            Button { finishRecording() } label: {
                Image(systemName: "stop.fill").foregroundStyle(.red)
            }
            .buttonStyle(.glass).buttonBorderShape(.circle).tint(nil).controlSize(.large).help("Ferma la registrazione")
            Waveform(values: session.levels, progress: 1, tint: .red, alignTrailing: true)
                .frame(height: 30)
            Text(Self.time(session.elapsed))
                .font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.secondaryText)
                .frame(width: 44, alignment: .trailing)
        }
    }

    // Lettore
    private func playerBar(_ data: Data) -> some View {
        HStack(spacing: 10) {
            Button { session.togglePlay(data) } label: {
                ZStack {
                    Circle().fill(Theme.text).frame(width: 34, height: 34)
                    Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.background)
                        .offset(x: session.isPlaying ? 0 : 1)
                }
            }
            .buttonStyle(.plain)
            .help(session.isPlaying ? "Pausa" : "Riproduci")
            Button { session.skip(-15) } label: { Image(systemName: "gobackward.15") }
                .buttonStyle(.plain).foregroundStyle(Theme.secondaryText).help("Indietro di 15 secondi")
            Button { session.skip(15) } label: { Image(systemName: "goforward.15") }
                .buttonStyle(.plain).foregroundStyle(Theme.secondaryText).help("Avanti di 15 secondi")
            GeometryReader { geo in
                Waveform(values: session.waveform, progress: session.duration > 0 ? session.currentTime / session.duration : 0, tint: Theme.text, alignTrailing: false)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        let x = min(max(0, value.location.x / max(geo.size.width, 1)), 1)
                        session.seek(to: x * session.duration)
                    })
            }
            .frame(height: 30)
            Text("\(Self.time(session.currentTime)) / \(Self.time(session.duration))")
                .font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.secondaryText)
                .fixedSize()
        }
        .font(.system(size: 14))
    }

    // Trascrizione
    @ViewBuilder
    private var transcriptSection: some View {
        if block.transcriptEnabled {
            Divider()
            if let status = session.status {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(status).font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                }
            } else if !block.transcript.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Button { showTranscript.toggle() } label: {
                        HStack(spacing: 4) {
                            Text("Trascrizione").font(.system(size: 12, weight: .medium))
                            Image(systemName: showTranscript ? "chevron.up" : "chevron.down").font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundStyle(Theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    if showTranscript {
                        Text(transcriptAttributed)
                            .environment(\.openURL, OpenURLAction { url in
                                guard url.scheme == "arqpad-audio", let time = Double(url.absoluteString.dropFirst(13)), let data = block.fileData else { return .systemAction }
                                session.play(data, from: time)
                                return .handled
                            })
                            .font(.system(size: 15))
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .transaction { $0.animation = nil }
                    }
                }
            } else if block.transcriptData == nil {
                Button("Trascrivi la registrazione") { transcribe() }.controlSize(.small)
            }
        }
    }

    /// Durante l'ascolto: le parole già dette in colore pieno, quella in corso appena evidenziata,
    /// le successive in grigio. Nessun cambio di peso o dimensione, così il testo non si muove.
    private var transcriptAttributed: AttributedString {
        let words = block.transcript
        let t = session.currentTime
        let listening = session.isPlaying || t > 0.01
        // Parola in corso: l'ultima iniziata (con un piccolo anticipo per compensare la latenza).
        let now = t + 0.08
        var current = -1
        if listening {
            var lo = 0, hi = words.count - 1
            while lo <= hi {
                let mid = (lo + hi) / 2
                if words[mid].start <= now { current = mid; lo = mid + 1 } else { hi = mid - 1 }
            }
        }
        var result = AttributedString()
        for (i, w) in words.enumerated() {
            var piece = AttributedString(w.text)
            if !listening || i < current {
                piece.foregroundColor = Theme.text
            } else if i == current {
                piece.foregroundColor = Theme.text
                piece.backgroundColor = Theme.accent.opacity(0.22)
            } else {
                piece.foregroundColor = Theme.tertiaryText
            }
            // Toccando una parola si riascolta da lì.
            piece.link = URL(string: "arqpad-audio:\(w.start)")
            if i > 0 { result += AttributedString(" ") }
            result += piece
        }
        return result
    }

    private var languageLabel: String {
        let id = block.language.isEmpty ? block.transcriptLanguage : block.language
        guard !id.isEmpty else { return "Lingua automatica" }
        return Transcriber.displayName(id) + (block.language.isEmpty ? " · automatica" : "")
    }

    private func languageMenu(showsName: Bool) -> some View {
        Menu {
            Toggle("Riconosci automaticamente", isOn: Binding(get: { block.language.isEmpty }, set: { _ in
                block.language = ""
                transcribe()
            }))
            Divider()
            ForEach(Transcriber.menuLanguages, id: \.self) { code in
                Toggle(Transcriber.displayName(code), isOn: Binding(get: { block.language == code }, set: { _ in
                    block.language = code
                    transcribe()
                }))
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "globe").font(.system(size: 11))
                if showsName { Text(languageLabel).font(.system(size: 12)) }
            }
            .foregroundStyle(Theme.secondaryText)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Lingua: \(languageLabel)")
        .help("Lingua della trascrizione: se è sbagliata, scegline un'altra e la trascrizione viene rifatta")
    }

    private var optionsMenu: some View {
        Menu {
            Toggle("Trascrizione", isOn: Binding(get: { block.transcriptEnabled }, set: { on in
                block.transcriptEnabled = on
                if on, block.fileData != nil, block.transcript.isEmpty { transcribe() }
            }))
            if block.fileData != nil {
                Divider()
                Button("Trascrivi di nuovo") { transcribe() }.disabled(!block.transcriptEnabled)
                Button("Copia la trascrizione") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(block.transcriptText, forType: .string)
                }
                .disabled(block.transcript.isEmpty)
                Button("Inserisci la trascrizione come testo") { insertAsText() }
                    .disabled(block.transcript.isEmpty)
                Button("Salva l'audio…") { saveAudio() }
                Divider()
                Button("Registra di nuovo", role: .destructive) {
                    session.reset()
                    block.fileData = nil
                    block.transcript = []
                    block.timeline = nil
                }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13)).foregroundStyle(Theme.secondaryText)
                .frame(width: 24, height: 22).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    // Azioni

    private func finishRecording() {
        guard let url = session.stopRecording(), let data = try? Data(contentsOf: url) else { return }
        block.fileData = data
        block.timeline = session.timeline
        if block.text.isEmpty { block.text = "Registrazione del \(Date().formatted(date: .abbreviated, time: .shortened))" }
        block.fileName = nil
        block.transcript = []
        block.updatedAt = Date()
        session.reset()
        session.load(data)
        if block.transcriptEnabled { transcribe(url: url) }
    }

    private func transcribe(url existing: URL? = nil) {
        guard let data = block.fileData, session.status == nil else { return }
        let url: URL
        if let existing { url = existing } else {
            url = FileManager.default.temporaryDirectory.appendingPathComponent("trascrizione-\(block.id.uuidString).m4a")
            try? data.write(to: url)
        }
        session.error = nil
        session.status = "Preparazione…"
        let chosen = block.language
        Task {
            defer { session.status = nil }
            guard await Transcriber.authorize() else {
                session.error = Transcriber.speechDeniedMessage
                return
            }
            var lang = chosen
            if lang.isEmpty {
                session.status = "Riconoscimento della lingua…"
                lang = await Transcriber.detectLanguage(url) ?? Transcriber.defaultLocale()
            }
            block.transcriptLanguage = lang
            session.status = "Trascrizione in \(Transcriber.displayName(lang).lowercased())…"
            do {
                let words = try await Transcriber.transcribe(url, locale: lang)
                block.transcript = words
                if words.isEmpty { session.error = "Nella registrazione non è stato riconosciuto alcun parlato." }
            } catch {
                session.error = "Trascrizione non riuscita: \(error.localizedDescription)"
            }
        }
    }

    private func insertAsText() {
        let text = block.transcriptText
        guard !text.isEmpty else { return }
        let new = editor.insertBlock(after: block, kind: .text, indent: block.indent)
        new.text = text
    }

    private func saveAudio() {
        guard let data = block.fileData else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (block.text.isEmpty ? "Registrazione" : block.text) + ".m4a"
        panel.allowedContentTypes = [.mpeg4Audio]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url)
    }

    static func time(_ t: Double) -> String {
        guard t.isFinite else { return "0:00" }
        let s = Int(t.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Barre verticali sottili, colorate fino al punto di ascolto.
#endif
