import SwiftUI
import UIKit

/// Registrazione come sul Mac (stile Note): si registra, si ascolta con la forma d'onda
/// e la trascrizione si accende parola per parola mentre suona.
struct PadRecordingBlock: View {
    @Environment(PadStore.self) private var store
    @Bindable var block: Block
    let locked: Bool
    @State private var session: RecordingSession
    @State private var showTranscript = true

    init(block: Block, locked: Bool) {
        self.block = block
        self.locked = locked
        _session = State(initialValue: RecordingSession.of(block))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if session.isRecording {
                recordingBar
            } else if let data = block.fileData {
                playerBar(data)
                transcriptSection
            } else if !locked {
                startBar
            }
            if let error = session.error {
                Text(error).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(Color(.quaternarySystemFill), in: .rect(cornerRadius: 16))
        .padding(.vertical, 4)
        .onAppear {
            guard let data = block.fileData else { return }
            session.load(data)
            // Audio importato: si trascrive la prima volta che compare, come sul Mac.
            if !locked, block.transcriptEnabled, block.transcriptData == nil, block.transcriptLanguage.isEmpty { transcribe() }
        }
    }

    // MARK: Intestazione

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                TextField("Registrazione", text: $block.text)
                    .font(.headline)
                    .disabled(locked)
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if block.fileData != nil, block.transcriptEnabled, !locked { languageMenu }
            if !locked { optionsMenu }
        }
    }

    private var subtitle: String {
        var parts = [block.updatedAt.formatted(date: .abbreviated, time: .shortened)]
        if session.isRecording { parts.append("In registrazione") }
        else if block.fileData != nil { parts.append(Self.time(session.duration)) }
        return parts.joined(separator: " · ")
    }

    // MARK: Registrazione

    private var startBar: some View {
        HStack(spacing: 14) {
            Button { Task { await session.startRecording() } } label: {
                Label("Registra", systemImage: "record.circle")
            }
            .buttonStyle(.glassProminent)
            .tint(.red)
            .controlSize(.large)
            Text(block.transcriptEnabled ? "La trascrizione partirà al termine, con la lingua riconosciuta in automatico." : "Trascrizione disattivata.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var recordingBar: some View {
        HStack(spacing: 14) {
            Button(action: finishRecording) {
                Image(systemName: "stop.fill").font(.title3).foregroundStyle(.red).frame(width: 30, height: 30)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .accessibilityLabel("Ferma la registrazione")
            Waveform(values: session.levels, progress: 1, tint: .red, alignTrailing: true)
                .frame(height: 36)
            Text(Self.time(session.elapsed))
                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
        }
    }

    // MARK: Ascolto

    private func playerBar(_ data: Data) -> some View {
        HStack(spacing: 12) {
            Button { session.togglePlay(data) } label: {
                Image(systemName: session.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .accessibilityLabel(session.isPlaying ? "Pausa" : "Riproduci")
            Button { session.skip(-15) } label: { Image(systemName: "gobackward.15").frame(width: 40, height: 44) }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Indietro di 15 secondi")
            Button { session.skip(15) } label: { Image(systemName: "goforward.15").frame(width: 40, height: 44) }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Avanti di 15 secondi")
            GeometryReader { geo in
                Waveform(values: session.waveform, progress: session.duration > 0 ? session.currentTime / session.duration : 0,
                         tint: .primary, alignTrailing: false)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                        let x = min(max(0, value.location.x / max(geo.size.width, 1)), 1)
                        session.seek(to: x * session.duration)
                    })
            }
            .frame(height: 36)
            Text("\(Self.time(session.currentTime)) / \(Self.time(session.duration))")
                .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    // MARK: Trascrizione

    @ViewBuilder
    private var transcriptSection: some View {
        if block.transcriptEnabled {
            Divider()
            if let status = session.status {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(status).font(.subheadline).foregroundStyle(.secondary)
                }
            } else if !block.transcript.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Button { withAnimation(.snappy) { showTranscript.toggle() } } label: {
                        HStack(spacing: 4) {
                            Text("Trascrizione").font(.subheadline.weight(.medium))
                            Image(systemName: showTranscript ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.secondary)
                        .frame(minHeight: 32)
                    }
                    .buttonStyle(.plain)
                    if showTranscript {
                        Text(transcriptAttributed)
                            .environment(\.openURL, OpenURLAction { url in
                                guard url.scheme == "arqpad-audio", let time = Double(url.absoluteString.dropFirst(13)), let data = block.fileData else { return .systemAction }
                                session.play(data, from: time)
                                return .handled
                            })
                            .lineSpacing(4)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .transaction { $0.animation = nil }
                    }
                }
            } else if block.transcriptData == nil, !locked {
                Button("Trascrivi la registrazione") { transcribe() }.buttonStyle(.glass)
            }
        }
    }

    /// Le parole già dette in colore pieno, quella in corso evidenziata, le successive in grigio.
    private var transcriptAttributed: AttributedString {
        let words = block.transcript
        let t = session.currentTime
        let listening = session.isPlaying || t > 0.01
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
        for (i, word) in words.enumerated() {
            var piece = AttributedString(word.text)
            if !listening || i < current {
                piece.foregroundColor = .primary
            } else if i == current {
                piece.foregroundColor = .primary
                piece.backgroundColor = Color.accentColor.opacity(0.22)
            } else {
                piece.foregroundColor = Color(.tertiaryLabel)
            }
            // Toccando una parola si riascolta da lì.
            piece.link = URL(string: "arqpad-audio:\(word.start)")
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

    private var languageMenu: some View {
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
            Label(languageLabel, systemImage: "globe")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(minHeight: 44)
        }
    }

    private var optionsMenu: some View {
        Menu {
            Toggle("Trascrizione", isOn: Binding(get: { block.transcriptEnabled }, set: { on in
                block.transcriptEnabled = on
                if on, block.fileData != nil, block.transcript.isEmpty { transcribe() }
            }))
            if block.fileData != nil {
                Divider()
                Button { transcribe() } label: { Label("Trascrivi di nuovo", systemImage: "arrow.clockwise") }
                    .disabled(!block.transcriptEnabled)
                Button { UIPasteboard.general.string = block.transcriptText } label: { Label("Copia la trascrizione", systemImage: "doc.on.doc") }
                    .disabled(block.transcript.isEmpty)
                Button(action: insertAsText) { Label("Inserisci la trascrizione come testo", systemImage: "text.alignleft") }
                    .disabled(block.transcript.isEmpty)
                if let url = block.padFileURL() {
                    ShareLink(item: url) { Label("Condividi l'audio", systemImage: "square.and.arrow.up") }
                }
                Divider()
                Button(role: .destructive) {
                    session.reset()
                    block.fileData = nil
                    block.transcript = []
                    block.timeline = nil
                    store.save()
                } label: { Label("Registra di nuovo", systemImage: "record.circle") }
            }
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
        }
    }

    // MARK: Azioni

    private func finishRecording() {
        guard let url = session.stopRecording(), let data = try? Data(contentsOf: url) else { return }
        block.fileData = data
        block.timeline = session.timeline
        if block.text.isEmpty { block.text = "Registrazione del \(Date().formatted(date: .abbreviated, time: .shortened))" }
        block.fileName = nil
        block.transcript = []
        block.updatedAt = Date()
        block.page.map(store.touch)
        store.save()
        session.reset()
        session.load(data)
        if block.transcriptEnabled { transcribe(url: url) } else { try? FileManager.default.removeItem(at: url) }
    }

    private func transcribe(url existing: URL? = nil) {
        guard let data = block.fileData, session.status == nil else { return }
        let url: URL
        if let existing { url = existing } else {
            url = FileManager.default.temporaryDirectory.appendingPathComponent("trascrizione-\(block.id.uuidString).m4a")
            try? data.write(to: url, options: .completeFileProtection)
        }
        session.error = nil
        session.status = "Preparazione…"
        let chosen = block.language
        Task {
            defer {
                session.status = nil
                // L'audio temporaneo non resta sul disco.
                try? FileManager.default.removeItem(at: url)
            }
            guard await Transcriber.authorize() else {
                session.error = Transcriber.speechDeniedMessage
                return
            }
            var language = chosen
            if language.isEmpty {
                session.status = "Riconoscimento della lingua…"
                language = await Transcriber.detectLanguage(url) ?? Transcriber.defaultLocale()
            }
            block.transcriptLanguage = language
            session.status = "Trascrizione in \(Transcriber.displayName(language).lowercased())…"
            do {
                let words = try await Transcriber.transcribe(url, locale: language)
                block.transcript = words
                if words.isEmpty { session.error = "Nella registrazione non è stato riconosciuto alcun parlato." }
            } catch {
                session.error = "Trascrizione non riuscita: \(error.localizedDescription)"
            }
            store.save()
        }
    }

    private func insertAsText() {
        let text = block.transcriptText
        guard !text.isEmpty else { return }
        let new = store.insertBlock(after: block, text: text)
        new.indent = block.indent
        store.save()
    }

    static func time(_ t: Double) -> String {
        guard t.isFinite else { return "0:00" }
        let s = Int(t.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
