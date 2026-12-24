import AVFoundation
import NaturalLanguage
import Speech
import SwiftUI

// Registrazione e trascrizione, uguali su Mac e iPad.

// MARK: - Modello della trascrizione


// MARK: - Riconoscimento vocale

nonisolated enum Transcriber {
    static func authorize() async -> Bool {
        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in cont.resume(returning: status == .authorized) }
        }
    }

    #if os(macOS)
    static let microphoneDeniedMessage = "ArqPad non ha il permesso di usare il microfono. Attivalo in Impostazioni di Sistema › Privacy e sicurezza › Microfono."
    static let speechDeniedMessage = "ArqPad non ha il permesso di trascrivere. Attivalo in Impostazioni di Sistema › Privacy e sicurezza › Riconoscimento vocale."
    #else
    static let microphoneDeniedMessage = "ArqPad non ha il permesso di usare il microfono. Attivalo in Impostazioni › ArqPad."
    static let speechDeniedMessage = "ArqPad non ha il permesso di trascrivere. Attivalo in Impostazioni › ArqPad."
    #endif

    static func microphoneAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
        default: return false
        }
    }

    /// Lingue offerte nel menu (solo quelle che il Mac sa trascrivere).
    static let menuLanguages = ["it-IT", "en-US", "en-GB", "es-ES", "fr-FR", "de-DE", "pt-PT", "pt-BR", "nl-NL", "ru-RU", "zh-CN", "ja-JP", "ar-SA"]

    static func displayName(_ id: String) -> String {
        Locale(identifier: "it").localizedString(forIdentifier: id)?.capitalized ?? id
    }

    /// Lingue del Mac da provare per il riconoscimento automatico (al massimo 4).
    static func candidateLocales() -> [Locale] {
        let supported = SFSpeechRecognizer.supportedLocales()
        func match(_ id: String) -> Locale? {
            let loc = Locale(identifier: id)
            let lang = loc.language.languageCode?.identifier
            let norm = id.replacingOccurrences(of: "_", with: "-")
            return supported.first { $0.identifier.replacingOccurrences(of: "_", with: "-") == norm }
                ?? supported.first { $0.language.languageCode?.identifier == lang && $0.region == loc.region }
                ?? supported.first { $0.language.languageCode?.identifier == lang }
        }
        var out: [Locale] = []
        for id in Locale.preferredLanguages + ["it-IT", "en-US"] {
            if let m = match(id), !out.contains(where: { $0.identifier == m.identifier }) { out.append(m) }
        }
        return Array(out.prefix(4))
    }

    static func defaultLocale() -> String {
        candidateLocales().first?.identifier.replacingOccurrences(of: "_", with: "-") ?? "it-IT"
    }

    /// Riconosce la lingua: trascrive i primi secondi con ogni lingua candidata
    /// e tiene quella con la sicurezza più alta (confermata dall'analisi del testo).
    static func detectLanguage(_ url: URL) async -> String? {
        let candidates = candidateLocales()
        guard candidates.count > 1 else { return candidates.first?.identifier }
        var best: (id: String, score: Double)?
        for locale in candidates {
            guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable,
                  let sample = await quickRecognize(url, recognizer: recognizer, seconds: 20) else { continue }
            let text = sample.text
            guard !text.isEmpty else { continue }
            let nl = NLLanguageRecognizer()
            nl.processString(text)
            let code = locale.language.languageCode?.identifier ?? ""
            let textProbability = nl.languageHypotheses(withMaximum: 5)[NLLanguage(rawValue: code)] ?? 0
            let score = sample.confidence + textProbability
            if score > (best?.score ?? -1) { best = (locale.identifier.replacingOccurrences(of: "_", with: "-"), score) }
        }
        return best?.id
    }

    /// Prima parte dell'audio, per il riconoscimento della lingua.
    private static func quickRecognize(_ url: URL, recognizer: SFSpeechRecognizer, seconds: Double) async -> (text: String, confidence: Double)? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = false
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        let format = file.processingFormat
        let maxFrames = AVAudioFramePosition(seconds * format.sampleRate)
        var read: AVAudioFramePosition = 0
        while read < min(maxFrames, file.length) {
            let count = AVAudioFrameCount(min(8192, min(maxFrames, file.length) - read))
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
                  (try? file.read(into: buffer, frameCount: count)) != nil, buffer.frameLength > 0 else { break }
            request.append(buffer)
            read += AVAudioFramePosition(buffer.frameLength)
        }
        request.endAudio()
        return await withCheckedContinuation { cont in
            let done = OnceFlag()
            recognizer.recognitionTask(with: request) { result, error in
                if error != nil { if done.claim() { cont.resume(returning: nil) }; return }
                guard let result, result.isFinal else { return }
                let segments = result.bestTranscription.segments
                let confidence = segments.isEmpty ? 0 : Double(segments.map(\.confidence).reduce(0, +)) / Double(segments.count)
                if done.claim() { cont.resume(returning: (result.bestTranscription.formattedString, confidence)) }
            }
        }
    }

    /// Trascrizione completa con il momento esatto di ogni parola.
    static func transcribe(_ url: URL, locale: String) async throws -> [TranscriptWord] {
        if #available(macOS 26, *), let words = try? await transcribeWithAnalyzer(url, locale: locale) {
            return words
        }
        return try await transcribeLegacy(url, locale: locale)
    }

    /// Motore nuovo di Apple (lo stesso di Note): preciso anche sugli audio lunghi.
    @available(macOS 26, *)
    private static func transcribeWithAnalyzer(_ url: URL, locale: String) async throws -> [TranscriptWord]? {
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: locale)) else { return nil }
        let transcriber = SpeechTranscriber(locale: supported, preset: .timeIndexedTranscriptionWithAlternatives)
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await install.downloadAndInstall()
        }
        let file = try AVAudioFile(forReading: url)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        async let collected = collect(transcriber)
        if let end = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: end)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await collected
    }

    @available(macOS 26, *)
    private static func collect(_ transcriber: SpeechTranscriber) async throws -> [TranscriptWord] {
        var words: [TranscriptWord] = []
        for try await result in transcriber.results where result.isFinal {
            for run in result.text.runs {
                guard let range = run.audioTimeRange else { continue }
                let text = String(result.text[run.range].characters)
                words += split(text, start: range.start.seconds, duration: range.duration.seconds)
            }
        }
        return words.sorted { $0.start < $1.start }
    }

    /// Un pezzo con più parole si divide in parti proporzionali alla lunghezza delle parole.
    static func split(_ text: String, start: Double, duration: Double) -> [TranscriptWord] {
        let parts = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !parts.isEmpty, start.isFinite else { return [] }
        let total = Double(parts.map(\.count).reduce(0, +))
        var t = start
        return parts.map { part in
            let d = duration.isFinite && total > 0 ? duration * Double(part.count) / total : 0
            defer { t += d }
            return TranscriptWord(text: part, start: t, duration: d)
        }
    }

    /// Motore precedente, per i Mac senza il nuovo.
    private static func transcribeLegacy(_ url: URL, locale: String) async throws -> [TranscriptWord] {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)) ?? SFSpeechRecognizer() else {
            throw NSError(domain: "Quaderno", code: 1, userInfo: [NSLocalizedDescriptionKey: "Lingua non supportata per la trascrizione."])
        }
        guard recognizer.isAvailable else {
            throw NSError(domain: "Quaderno", code: 2, userInfo: [NSLocalizedDescriptionKey: "Il riconoscimento vocale non è disponibile in questo momento."])
        }
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        return try await withCheckedThrowingContinuation { cont in
            let collector = TranscriptCollector(cont)
            collector.task = recognizer.recognitionTask(with: request, delegate: collector)
        }
    }
}

/// Fa riprendere una continuazione una volta sola.
nonisolated final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

/// Raccoglie tutti i risultati finali: un audio lungo arriva diviso in più pezzi.
nonisolated final class TranscriptCollector: NSObject, SFSpeechRecognitionTaskDelegate, @unchecked Sendable {
    private var cont: CheckedContinuation<[TranscriptWord], Error>?
    private var words: [TranscriptWord] = []
    private let lock = NSLock()
    var task: SFSpeechRecognitionTask?
    /// Il task tiene il delegato in modo debole: si conserva qui finché non finisce.
    private static let liveLock = NSLock()
    nonisolated(unsafe) private static var live: Set<TranscriptCollector> = []

    init(_ cont: CheckedContinuation<[TranscriptWord], Error>) {
        self.cont = cont
        super.init()
        Self.liveLock.lock(); Self.live.insert(self); Self.liveLock.unlock()
    }

    func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishRecognition result: SFSpeechRecognitionResult) {
        lock.lock(); defer { lock.unlock() }
        for seg in result.bestTranscription.segments {
            for word in Transcriber.split(seg.substring, start: seg.timestamp, duration: seg.duration) {
                // Pezzi successivi possono ripetere parole già ricevute.
                if let last = words.last, word.start < last.start - 0.01 || (abs(word.start - last.start) < 0.01 && last.text == word.text) { continue }
                words.append(word)
            }
        }
    }

    func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishSuccessfully successfully: Bool) {
        lock.lock(); defer { lock.unlock() }
        guard let cont else { return }
        self.cont = nil
        if successfully || !words.isEmpty {
            cont.resume(returning: words)
        } else {
            let error = task.error ?? NSError(domain: "Quaderno", code: 3, userInfo: [NSLocalizedDescriptionKey: "Nessun parlato riconosciuto."])
            if (error as NSError).code == 1110 { cont.resume(returning: []) } else { cont.resume(throwing: error) }
        }
        self.task = nil
        Self.liveLock.lock(); Self.live.remove(self); Self.liveLock.unlock()
    }
}

// MARK: - Registrazione e riproduzione

/// Stato di una registrazione; resta vivo anche se la vista del blocco viene ricreata.
@Observable
final class RecordingSession {
    private static var sessions: [UUID: RecordingSession] = [:]
    static func of(_ block: Block) -> RecordingSession {
        if let s = sessions[block.id] { s.block = block; return s }
        let s = RecordingSession()
        s.block = block
        sessions[block.id] = s
        return s
    }

    /// Il blocco di questa registrazione, per collegare l'audio a ciò che si scrive nella pagina.
    @ObservationIgnored private weak var block: Block?
    /// Che cosa si è scritto, e quando, durante la registrazione in corso.
    @ObservationIgnored private(set) var timeline = RecordingTimeline()
    @ObservationIgnored private var watcher = WritingWatcher(nil)
    @ObservationIgnored private var lastLook = 0.0

    var isRecording = false
    var isPlaying = false
    /// Testo di avanzamento ("Rilevamento della lingua…", "Trascrizione…"); nil se fermo.
    var status: String?
    var elapsed: Double = 0
    var levels: [Float] = []
    /// Forma d'onda della registrazione salvata (0…1).
    var waveform: [Float] = []
    var currentTime: Double = 0
    var duration: Double = 0
    var error: String?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var fileURL: URL?
    private var loadedData: Data?
    private var loadedKey = ""
    /// Onde e durate già calcolate, per non rileggere l'audio a ogni apertura della pagina.
    private static var analysisCache: [String: (wave: [Float], duration: Double)] = [:]

    // Registrazione

    func startRecording() async {
        error = nil
        guard await Transcriber.microphoneAllowed() else {
            error = Transcriber.microphoneDeniedMessage
            return
        }
        #if os(iOS)
        // Sull'iPad il microfono si prende solo mentre si registra.
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            self.error = "Impossibile usare il microfono: \(error.localizedDescription)"
            return
        }
        #endif
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("registrazione-\(UUID().uuidString).m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue,
        ]
        do {
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.record() else { error = "Impossibile avviare la registrazione."; return }
            self.recorder = recorder
            fileURL = url
            isRecording = true
            timeline = RecordingTimeline()
            timeline.anchor(Date(), 0)
            watcher = WritingWatcher(block?.page)
            lastLook = 0
            elapsed = 0
            levels = []
            startTimer()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func stopRecording() -> URL? {
        if let recorder { look(recorder.currentTime); timeline.duration = recorder.currentTime }
        recorder?.stop()
        recorder = nil
        isRecording = false
        stopTimer()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        return fileURL
    }

    // Riproduzione

    /// Prepara forma d'onda e durata. Il lettore audio si crea solo alla prima riproduzione.
    func load(_ data: Data) {
        let key = "\(data.count)-\(data.prefix(256).hashValue)-\(data.suffix(256).hashValue)"
        guard loadedKey != key else { return }
        player?.stop()
        player = nil
        loadedKey = key
        loadedData = data
        currentTime = 0
        isPlaying = false
        if let cached = Self.analysisCache[key] {
            waveform = cached.wave
            duration = cached.duration
            return
        }
        waveform = []
        Task.detached(priority: .utility) {
            let result = Self.analyze(data, bars: 140)
            await MainActor.run {
                Self.analysisCache[key] = result
                guard self.loadedKey == key else { return }
                self.waveform = result.wave
                self.duration = result.duration
            }
        }
    }

    private func ensurePlayer() -> AVAudioPlayer? {
        if let player { return player }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        #endif
        guard let data = loadedData, let made = try? AVAudioPlayer(data: data) else { return nil }
        made.prepareToPlay()
        player = made
        if duration == 0 { duration = made.duration }
        return made
    }

    /// Riproduce da un momento preciso.
    func play(_ data: Data, from time: Double) {
        load(data)
        guard ensurePlayer() != nil else { error = "Impossibile riprodurre la registrazione."; return }
        seek(to: time)
        if !isPlaying { togglePlay(data) }
    }

    func togglePlay(_ data: Data) {
        load(data)
        guard let player = ensurePlayer() else { error = "Impossibile riprodurre la registrazione."; return }
        if isPlaying { player.pause(); isPlaying = false; stopTimer(); return }
        if player.currentTime >= player.duration - 0.05 { player.currentTime = 0 }
        player.play()
        isPlaying = true
        startTimer()
    }

    func seek(to time: Double) {
        guard let player = ensurePlayer() else { return }
        player.currentTime = max(0, min(time, duration))
        currentTime = player.currentTime
        if let block { AudioNotes.shared.listen(to: block, at: currentTime) }
    }

    func skip(_ seconds: Double) { seek(to: currentTime + seconds) }

    func reset() {
        if let block { AudioNotes.shared.stop(block.id) }
        player?.stop()
        player = nil
        loadedData = nil
        loadedKey = ""
        isPlaying = false
        currentTime = 0
        duration = 0
        waveform = []
        stopTimer()
    }

    private func startTimer() {
        stopTimer()
        // Durante l'ascolto bastano 15 aggiornamenti al secondo; la tolleranza lascia raggruppare i risvegli.
        let interval = isRecording ? 1.0 / 30 : 1.0 / 15
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = interval * 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    /// Ora vera e testi cambiati, una volta al secondo.
    private func look(_ time: Double) {
        lastLook = time
        timeline.anchor(Date(), time)
        guard let block else { return }
        for (id, at) in watcher.changes(block.page, except: block.id) { timeline.mark(id, at: at, time: time) }
    }

    private func tick() {
        if let recorder, isRecording {
            recorder.updateMeters()
            elapsed = recorder.currentTime
            if elapsed - lastLook >= 1 { look(elapsed) }
            let db = recorder.averagePower(forChannel: 0)
            levels.append(max(0.04, min(1, (db + 50) / 50)))
            if levels.count > 160 { levels.removeFirst(levels.count - 160) }
        }
        if let player {
            currentTime = player.currentTime
            if isPlaying, let block { AudioNotes.shared.listen(to: block, at: currentTime) }
            if isPlaying && !player.isPlaying {
                if let block { AudioNotes.shared.stop(block.id) }
                isPlaying = false
                currentTime = 0
                player.currentTime = 0
                stopTimer()
            }
        }
    }

    /// Ampiezza media dell'audio in `bars` parti, letta a blocchi: la memoria resta piccola
    /// anche con registrazioni di ore.
    nonisolated static func analyze(_ data: Data, bars: Int) -> (wave: [Float], duration: Double) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("onda-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil, let file = try? AVAudioFile(forReading: url), file.length > 0 else { return ([], 0) }
        let total = Int(file.length)
        let duration = Double(total) / file.processingFormat.sampleRate
        let chunk: AVAudioFrameCount = 16_384
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: chunk) else { return ([], duration) }
        let perBar = max(1, total / bars)
        var sums = [Float](repeating: 0, count: bars)
        var counts = [Int](repeating: 0, count: bars)
        var position = 0
        while position < total {
            buffer.frameLength = 0
            guard (try? file.read(into: buffer, frameCount: chunk)) != nil, buffer.frameLength > 0,
                  let channel = buffer.floatChannelData?[0] else { break }
            let frames = Int(buffer.frameLength)
            var i = 0
            while i < frames {
                let bar = min(bars - 1, (position + i) / perBar)
                sums[bar] += channel[i] * channel[i]
                counts[bar] += 1
                i += 8
            }
            position += frames
        }
        let values = zip(sums, counts).map { $1 > 0 ? sqrt($0 / Float($1)) : 0 }
        let peak = values.max() ?? 1
        return (values.map { peak > 0 ? max(0.06, $0 / peak) : 0.06 }, duration)
    }
}


struct Waveform: View {
    let values: [Float]
    let progress: Double
    let tint: Color
    let alignTrailing: Bool

    #if os(macOS)
    private static let rest = Theme.tertiaryText.opacity(0.5)
    #else
    private static let rest = Color(.tertiaryLabel)
    #endif

    var body: some View {
        Canvas { ctx, size in
            let bar: CGFloat = 2
            let gap: CGFloat = 2
            let count = Int(size.width / (bar + gap))
            guard count > 0 else { return }
            let samples: [Float]
            if values.isEmpty {
                samples = Array(repeating: 0.06, count: count)
            } else if alignTrailing {
                samples = Array(values.suffix(count))
            } else {
                samples = (0..<count).map { values[min(values.count - 1, $0 * values.count / count)] }
            }
            let startX = alignTrailing ? size.width - CGFloat(samples.count) * (bar + gap) : 0
            for (i, v) in samples.enumerated() {
                let h = max(2, CGFloat(v) * size.height)
                let x = startX + CGFloat(i) * (bar + gap)
                let rect = CGRect(x: x, y: (size.height - h) / 2, width: bar, height: h)
                let played = alignTrailing || Double(i) / Double(max(samples.count, 1)) < progress
                ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(played ? tint : Self.rest))
            }
        }
    }
}
