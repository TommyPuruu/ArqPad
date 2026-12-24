import PencilKit
import SwiftUI

// Audio collegato agli appunti: mentre si registra si ricorda che cosa si stava scrivendo, e poi da una frase o da un
// tratto di penna si riascolta quel momento. I tratti hanno già la loro ora; per il testo si segnano i momenti in cui cambia.

/// Quando è avvenuta la registrazione e quando è stato scritto ogni blocco. Sta in `tableData` del blocco Registrazione.
nonisolated struct RecordingTimeline: Codable, Equatable, Sendable {
    /// Secondo della registrazione → ora vera. Più di uno se la registrazione si è fermata per un po'.
    struct Anchor: Codable, Equatable, Sendable { var date: Date; var time: Double }
    /// In questo secondo si è scritto a questo punto del blocco.
    struct Mark: Codable, Equatable, Sendable { var time: Double; var at: Int }

    var anchors: [Anchor] = []
    var marks: [UUID: [Mark]] = [:]
    var duration = 0.0

    /// Il secondo in cui è successa una cosa a quest'ora; nil se non si stava registrando.
    func time(of date: Date) -> Double? {
        guard let i = anchors.lastIndex(where: { $0.date <= date }) else {
            // Un tratto iniziato appena prima di premere "Registra" conta come l'inizio.
            guard let first = anchors.first, first.date.timeIntervalSince(date) < 2 else { return nil }
            return first.time
        }
        let t = anchors[i].time + date.timeIntervalSince(anchors[i].date)
        let end = i + 1 < anchors.count ? anchors[i + 1].time : duration
        // Durante una pausa vale il punto in cui l'audio si è fermato; dopo la fine non vale più niente.
        return i + 1 < anchors.count ? min(t, end) : t <= end + 1 ? min(t, end) : nil
    }

    /// Il momento in cui si è scritto un blocco, vicino al cursore se si sa dov'è.
    func time(of block: UUID, caret: Int? = nil) -> Double? {
        guard let list = marks[block], let first = list.first else { return nil }
        guard let caret else { return first.time }
        return (list.filter { $0.at <= caret }.max { ($0.at, $0.time) < ($1.at, $1.time) } ?? first).time
    }

    /// Il blocco che si stava scrivendo in questo secondo (al massimo mezzo minuto prima).
    func block(at time: Double) -> UUID? {
        var best: (id: UUID, time: Double)?
        for (id, list) in marks {
            for mark in list where mark.time <= time + 0.5 && mark.time > time - 30 && mark.time > best?.time ?? -1 { best = (id, mark.time) }
        }
        return best?.id
    }

    mutating func anchor(_ date: Date, _ time: Double) {
        if let last = anchors.last, abs(date.timeIntervalSince(last.date) - (time - last.time)) < 0.75 { return }
        anchors.append(Anchor(date: date, time: time))
    }

    /// Un segno nuovo solo dopo una pausa o se si scrive altrove: non uno per lettera.
    mutating func mark(_ block: UUID, at: Int, time: Double) {
        if let last = marks[block]?.last, time - last.time < 5, abs(at - last.at) < 60 { return }
        marks[block, default: []].append(Mark(time: time, at: at))
    }
}

/// Confronta i testi della pagina una volta al secondo mentre si registra.
struct WritingWatcher {
    private var known: [UUID: String]

    init(_ page: Page?) {
        known = Dictionary((page?.blocks ?? []).map { ($0.id, $0.text) }, uniquingKeysWith: { a, _ in a })
    }

    /// Blocchi cambiati dall'ultima volta, con il punto in cui comincia la differenza.
    mutating func changes(_ page: Page?, except recording: UUID) -> [(UUID, Int)] {
        var out: [(UUID, Int)] = []
        for block in page?.blocks ?? [] where block.id != recording {
            let old = known[block.id], new = block.text
            guard old != new else { continue }
            known[block.id] = new
            // Un blocco nuovo ancora vuoto non è un appunto.
            guard !new.isEmpty else { continue }
            out.append((block.id, zip((old ?? "").utf16, new.utf16).prefix { $0 == $1 }.count))
        }
        return out
    }
}

extension Block {
    var timeline: RecordingTimeline? {
        get { kind == .recording ? tableData.flatMap { try? JSONDecoder().decode(RecordingTimeline.self, from: $0) } : nil }
        set { tableData = newValue.flatMap { try? JSONEncoder().encode($0) } }
    }
}

/// Che cosa si sta ascoltando adesso: la pagina accende quello che si scriveva in quel momento.
@Observable
final class AudioNotes {
    static let shared = AudioNotes()

    /// Pagina con una registrazione in ascolto (o in pausa a metà).
    private(set) var pageID: UUID?
    /// Blocco che si stava scrivendo nel punto in ascolto.
    private(set) var blockID: UUID?
    /// Mezzi secondi: cambia due volte al secondo, non a ogni fotogramma.
    private(set) var beat = 0
    @ObservationIgnored private(set) var recording: UUID?
    @ObservationIgnored private var timeline: RecordingTimeline?
    /// Posizione del cursore nel blocco in cui si scrive (iPad).
    @ObservationIgnored var caret: Int?

    var time: Double { Double(beat) / 2 }

    func listen(to block: Block, at time: Double) {
        if recording != block.id || pageID != block.page?.id {
            recording = block.id
            pageID = block.page?.id
            timeline = block.timeline
        }
        let now = Int(time * 2)
        if beat != now { beat = now }
        let writing = timeline?.block(at: time)
        if blockID != writing { blockID = writing }
    }

    func stop(_ block: UUID) {
        guard recording == block else { return }
        recording = nil; pageID = nil; blockID = nil; timeline = nil; beat = 0
    }

    /// La registrazione della pagina che copre un momento degli appunti.
    static func moment(in page: Page, _ find: (RecordingTimeline) -> Double?) -> (block: Block, time: Double)? {
        for block in page.blocks ?? [] where block.kind == .recording && block.tableData != nil && block.fileData != nil {
            if let timeline = block.timeline, let time = find(timeline) { return (block, time) }
        }
        return nil
    }

    /// Ascolta da un paio di secondi prima: chi scrive è sempre un po' in ritardo su chi parla.
    static func play(_ block: Block, at time: Double) {
        guard let data = block.fileData else { return }
        RecordingSession.of(block).play(data, from: max(0, time - 2))
    }
}

/// "Ascolta da qui" per il blocco in cui si trova il cursore.
struct ListenPill: View {
    let page: Page
    let blockID: UUID?
    var caret: () -> Int? = { nil }

    var body: some View {
        if let blockID, let found = AudioNotes.moment(in: page, { $0.time(of: blockID) }) {
            Button {
                let here = AudioNotes.moment(in: page) { $0.time(of: blockID, caret: caret()) } ?? found
                AudioNotes.play(here.block, at: here.time)
            } label: {
                Label("Ascolta da qui", systemImage: "waveform")
                    .font(Look.body.weight(.medium)).lineLimit(1)
                    .padding(.horizontal, 4).frame(minHeight: Look.target - 14)
            }
            .tint(.primary)
            .buttonStyle(.glass)
            .help("Riascolta quello che si diceva mentre scrivevi qui")
        }
    }
}

/// Sfondo del blocco che si stava scrivendo nel punto in ascolto.
struct ListenHighlight: View {
    let block: UUID
    let color: Color

    var body: some View {
        let on = AudioNotes.shared.blockID == block
        RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.opacity(on ? 0.24 : 0))
            .padding(.horizontal, -6)
            .animation(.easeOut(duration: 0.3), value: on)
            .allowsHitTesting(false)
    }
}

/// Sopra l'inchiostro mentre si ascolta: accende i tratti di quel momento, e toccandone uno si salta lì.
struct InkListenLayer: View {
    let page: Page
    let color: Color

    var body: some View {
        if AudioNotes.shared.pageID == page.id, let ink = page.inkData { Strokes(page: page, ink: ink, color: color) }
    }

    private struct Strokes: View {
        let page: Page
        let ink: Data
        let color: Color
        @State private var strokes: [(time: Double, path: Path)] = []
        @State private var touch = Path()

        var body: some View {
            let now = AudioNotes.shared.time
            // Solo i tratti accesi: niente immagine grande quanto la pagina da ridisegnare.
            Path { path in
                for stroke in strokes where stroke.time > now - 4 && stroke.time <= now + 0.5 { path.addPath(stroke.path) }
            }
            .stroke(color.opacity(0.35), style: StrokeStyle(lineWidth: 12, lineCap: .round, lineJoin: .round))
            .contentShape(touch)
            .onTapGesture { point in
                func distance(_ path: Path) -> CGFloat {
                    var best = CGFloat.infinity
                    path.forEach { element in
                        switch element {
                        case .move(let p), .line(let p): best = min(best, hypot(p.x - point.x, p.y - point.y))
                        default: break
                        }
                    }
                    return best
                }
                guard let near = strokes.min(by: { distance($0.path) < distance($1.path) }),
                      let id = AudioNotes.shared.recording, let block = page.blocks?.first(where: { $0.id == id }) else { return }
                AudioNotes.play(block, at: near.time)
            }
            .accessibilityHidden(true)
            .task(id: "\(AudioNotes.shared.recording?.uuidString ?? "")-\(ink.count)-\(ink.hashValue)") {
                guard let id = AudioNotes.shared.recording, let timeline = page.blocks?.first(where: { $0.id == id })?.timeline else { strokes = []; return }
                let ink = ink
                let found = await Task.detached(priority: .userInitiated) { Self.read(ink, timeline) }.value
                strokes = found.strokes
                touch = found.touch
            }
        }

        nonisolated private static func read(_ ink: Data, _ timeline: RecordingTimeline) -> (strokes: [(time: Double, path: Path)], touch: Path) {
            guard let drawing = try? PKDrawing(data: ink) else { return ([], Path()) }
            var strokes: [(time: Double, path: Path)] = [], touch = Path()
            for stroke in drawing.strokes {
                guard let time = timeline.time(of: stroke.path.creationDate) else { continue }
                var path = Path()
                path.addLines(stroke.path.interpolatedPoints(by: .distance(6)).map { $0.location.applying(stroke.transform) })
                strokes.append((time, path))
                touch.addPath(path.strokedPath(StrokeStyle(lineWidth: 28, lineCap: .round)))
            }
            return (strokes, touch)
        }
    }
}

#if DEBUG
extension AudioNotes {
    /// Prova: una lezione registrata mentre si scrivevano tre frasi e tre tratti, e si riascolta dal secondo `from`.
    static func demo(_ page: Page, audio: Data, from: Double, insert: (Block) -> Void) {
        let start = Date().addingTimeInterval(-3600)
        var timeline = RecordingTimeline(anchors: [.init(date: start, time: 0)], duration: 12)
        let recording = Block(kind: .recording, text: "Lezione di prova", sortIndex: 1)
        recording.fileData = audio
        recording.transcriptLanguage = "it-IT"
        recording.transcript = "Oggi parliamo di limiti e continuità poi vedremo le derivate e infine gli integrali".split(separator: " ").enumerated()
            .map { TranscriptWord(text: String($0.element), start: Double($0.offset), duration: 0.9) }
        insert(recording)
        for (i, text) in ["Limiti e continuità", "Le derivate", "Gli integrali"].enumerated() {
            let block = Block(kind: .bullet, text: text, sortIndex: Double(i + 2))
            insert(block)
            timeline.mark(block.id, at: 0, time: Double(i) * 4 + 1)
        }
        recording.timeline = timeline
        page.inkData = PKDrawing(strokes: (0..<3).map { (n: Int) -> PKStroke in
            let points = (0...30).map { (i: Int) -> PKStrokePoint in
                let x: Double = 60 + Double(n) * 180 + Double(i) * 4, y: Double = 620 + sin(Double(i) / 3) * 18
                return PKStrokePoint(location: CGPoint(x: x, y: y), timeOffset: Double(i) * 0.02,
                              size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
            }
            return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: points, creationDate: start.addingTimeInterval(Double(n) * 4 + 1)))
        }).dataRepresentation()
        Task { try? await Task.sleep(for: .seconds(2)); play(recording, at: from + 2) }
    }
}
#endif
