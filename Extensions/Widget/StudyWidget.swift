import SwiftUI
import WidgetKit

// Widget "Studio": il prossimo esame e le carte da ripassare oggi. Si aggiorna a mezzanotte e quando ArqPad cambia qualcosa.

struct StudyEntry: TimelineEntry {
    let date: Date
    let summary: ShareBox.Summary
}

struct StudyProvider: TimelineProvider {
    static var sample: ShareBox.Summary {
        let a = ShareBox.Subject(id: UUID(), name: "Analisi", color: "blue", exam: Date().addingTimeInterval(12 * 86_400))
        let b = ShareBox.Subject(id: UUID(), name: "Fisica", color: "orange", exam: Date().addingTimeInterval(30 * 86_400))
        return ShareBox.Summary(subjects: [a, b], due: [.init(subject: a.id, day: .distantPast, count: 14), .init(subject: b.id, day: .distantPast, count: 6)])
    }

    func placeholder(in context: Context) -> StudyEntry { StudyEntry(date: .now, summary: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (StudyEntry) -> Void) {
        let summary = ShareBox.read()
        completion(StudyEntry(date: .now, summary: context.isPreview && summary.subjects.isEmpty ? Self.sample : summary))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StudyEntry>) -> Void) {
        let summary = ShareBox.read(), start = Calendar.current.startOfDay(for: .now)
        // Una scheda per giorno, già pronte: il widget resta giusto anche se ArqPad non si apre per una settimana.
        let days = (1...7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
        completion(Timeline(entries: ([.now] + days).map { StudyEntry(date: $0, summary: summary) }, policy: .atEnd))
    }
}

/// Stesse grandezze su Mac e iPad; sull'iPad seguono la dimensione del testo.
private enum WidgetFont {
    static let number = Font.system(size: 40, weight: .bold)
    #if os(macOS)
    static let unit = Font.system(size: 15)
    static let name = Font.system(size: 15, weight: .semibold)
    static let detail = Font.system(size: 13)
    #else
    static let unit = Font.subheadline
    static let name = Font.subheadline.weight(.semibold)
    static let detail = Font.footnote
    #endif
}

struct StudyWidgetView: View {
    let entry: StudyEntry
    @Environment(\.widgetFamily) private var family

    private var exams: [ShareBox.Subject] { entry.summary.nextExams(from: entry.date) }
    private var cards: Int { entry.summary.cards(on: entry.date) }

    var body: some View {
        content
            .containerBackground(.background, for: .widget)
            .widgetURL(URL(string: exams.first.map { "quaderno://materia/\($0.id.uuidString)" } ?? "quaderno://studio"))
    }

    @ViewBuilder
    private var content: some View {
        #if os(iOS)
        switch family {
        case .accessoryInline: Label(line, systemImage: ShareLook.subject)
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        default: home
        }
        #else
        home
        #endif
    }

    private var line: String {
        guard let first = exams.first else { return cards > 0 ? "\(cards) carte da ripassare" : "Nessun esame" }
        return "\(first.name) \(when(first))"
    }

    private func when(_ subject: ShareBox.Subject) -> String {
        switch subject.days(from: entry.date) ?? 0 {
        case 0: "oggi"
        case 1: "domani"
        case let n: "tra \(n) giorni"
        }
    }

    @ViewBuilder
    private var home: some View {
        if entry.summary.subjects.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Image(systemName: ShareLook.subject).font(.title2.weight(.semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("Nessuna materia").font(WidgetFont.name)
                Text("Aggiungila in ArqPad").font(WidgetFont.detail).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else if family == .systemSmall {
            first(showsReview: true)
        } else {
            HStack(alignment: .top, spacing: 16) {
                first(showsReview: !rows.isEmpty)
                Divider()
                if rows.isEmpty {
                    // Una sola materia: a destra il ripasso, in grande.
                    VStack(alignment: .leading, spacing: 1) {
                        number("\(cards)", cards == 1 ? "carta" : "carte")
                        Text(cards == 0 ? "Ripasso finito" : "Da ripassare oggi").font(WidgetFont.name)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    VStack(alignment: .leading, spacing: 9) { ForEach(rows.prefix(3)) { row($0) } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    private func first(showsReview: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            next
            Spacer(minLength: 0)
            if showsReview { review }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func number(_ value: String, _ unit: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(value).font(WidgetFont.number).minimumScaleFactor(0.6).contentTransition(.numericText())
            if let unit { Text(unit).font(WidgetFont.unit).foregroundStyle(.secondary) }
        }
        .lineLimit(1)
    }

    /// A destra: gli altri esami, poi le materie con carte da ripassare.
    private var rows: [ShareBox.Subject] {
        let others = Array(exams.dropFirst()), known = Set(exams.map(\.id))
        return others + entry.summary.subjects.filter { !known.contains($0.id) && entry.summary.cards(on: entry.date, subject: $0.id) > 0 }
    }

    private func row(_ subject: ShareBox.Subject) -> some View {
        Link(destination: URL(string: "quaderno://materia/\(subject.id.uuidString)")!) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: ShareLook.subject).font(WidgetFont.detail.weight(.semibold)).foregroundStyle(subject.tint)
                VStack(alignment: .leading, spacing: 0) {
                    Text(subject.name).font(WidgetFont.name)
                    let due = entry.summary.cards(on: entry.date, subject: subject.id)
                    Text([subject.days(from: entry.date).flatMap { $0 >= 0 ? when(subject) : nil }, due > 0 ? "\(due) \(due == 1 ? "carta" : "carte")" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(WidgetFont.detail).foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
        }
        // Senza, sul Mac il collegamento diventa azzurro.
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var next: some View {
        if let first = exams.first {
            let days = first.days(from: entry.date) ?? 0
            number(days == 0 ? "Oggi" : "\(days)", days == 0 ? nil : days == 1 ? "giorno" : "giorni")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 24)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: ShareLook.subject).font(.body.weight(.semibold)).foregroundStyle(first.tint).padding(.top, 8)
                }
            Text(first.name).font(WidgetFont.name).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if let exam = first.exam { Text(exam.formatted(.dateTime.day().month(.wide))).font(WidgetFont.detail).foregroundStyle(.secondary).lineLimit(1) }
        } else {
            Image(systemName: ShareLook.subject).font(.title2.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 6)
            Text("Nessun esame").font(WidgetFont.name)
            Text("Scegli la data in ArqPad").font(WidgetFont.detail).foregroundStyle(.secondary)
        }
    }

    private var review: some View {
        HStack(spacing: 5) {
            Image(systemName: cards == 0 ? "checkmark.circle" : "rectangle.on.rectangle.angled").foregroundStyle(.secondary)
            Text(cards == 0 ? "Ripasso finito" : cards == 1 ? "1 carta oggi" : "\(cards) carte oggi").minimumScaleFactor(0.8)
        }
        .font(WidgetFont.detail.weight(.medium)).lineLimit(1)
    }

    #if os(iOS)
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: -2) {
                if let days = exams.first?.days(from: entry.date) {
                    Text("\(days)").font(.title2.weight(.semibold))
                    Text(days == 1 ? "giorno" : "giorni").font(.system(size: 11, weight: .medium))
                } else {
                    Text("\(cards)").font(.title2.weight(.semibold))
                    Text(cards == 1 ? "carta" : "carte").font(.system(size: 11, weight: .medium))
                }
            }
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let first = exams.first {
                Text(first.name).font(.headline).lineLimit(1)
                Text(when(first))
            } else { Text("Studio").font(.headline) }
            Text(cards == 0 ? "Ripasso finito" : cards == 1 ? "1 carta oggi" : "\(cards) carte oggi").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    #endif
}

struct StudyWidget: Widget {
    private var families: [WidgetFamily] {
        #if os(iOS)
        [.systemSmall, .systemMedium, .accessoryInline, .accessoryCircular, .accessoryRectangular]
        #else
        [.systemSmall, .systemMedium]
        #endif
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "studio", provider: StudyProvider()) { StudyWidgetView(entry: $0) }
            .configurationDisplayName("Esame e ripasso")
            .description("Il prossimo esame e le carte da ripassare oggi.")
            .supportedFamilies(families)
    }
}

@main
struct ArqPadWidgets: WidgetBundle {
    var body: some Widget { StudyWidget() }
}
