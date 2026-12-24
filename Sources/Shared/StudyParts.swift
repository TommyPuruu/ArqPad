import SwiftUI

// Pezzi comuni a Dashboard e pagina della materia: testi, riga "Ripassa", filtro per stato e riga di un argomento.

/// I testi dello studio, scritti allo stesso modo ovunque.
enum StudyText {
    static var italian: Locale { Locale(identifier: "it_IT") }

    static var today: String {
        let text = Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(italian))
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "15 gennaio"; con l'anno solo se manca quasi un anno o più, o se è passato da tanto.
    static func day(_ date: Date) -> String {
        let style = Date.FormatStyle.dateTime.day().month(.wide).locale(italian)
        return date.formatted(abs(date.timeIntervalSinceNow) > 300 * 86_400 ? style.year() : style)
    }

    static func distance(_ days: Int) -> String {
        switch days {
        case ..<0: "passato"
        case 0: "oggi"
        case 1: "domani"
        default: "tra \(days) giorni"
        }
    }

    static func when(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return date.formatted(.dateTime.hour().minute().locale(italian)) }
        if Calendar.current.isDateInYesterday(date) { return "Ieri" }
        return day(date)
    }

    /// "2 argomenti su 4": quanti sono studiati o padroneggiati.
    static func studied(_ topics: [Page]) -> String {
        let done = topics.filter { $0.topicStatus == .studied || $0.topicStatus == .mastered }.count
        return switch topics.count {
        case 0: "Nessun argomento"
        case 1: done == 1 ? "1 argomento, studiato" : "1 argomento"
        default: "\(done) \(done == 1 ? "argomento" : "argomenti") su \(topics.count)"
        }
    }

    /// Ogni CFU vale 25 ore; quelle fatte seguono l'avanzamento.
    static func hours(_ subject: Subject, progress: Double) -> String? {
        guard subject.cfu > 0 else { return nil }
        let total = subject.cfu * 25
        return "\(subject.cfu) CFU, \(Int((Double(total) * progress).rounded())) di \(total) ore"
    }

    /// "1 carta", "3 carte".
    nonisolated static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
}

/// Freccia che ruota quando la riga è aperta.
struct DisclosureArrow: View {
    let open: Bool

    var body: some View {
        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            .rotationEffect(.degrees(open ? 90 : 0)).frame(width: 16)
            .accessibilityHidden(true)
    }
}

/// "Ripassa 4 carte": verbo in grigio, cosa in evidenza.
struct LeadText: View {
    let verb: String
    let what: String

    var body: some View {
        Text("\(Text(verb).foregroundStyle(.secondary)) \(Text(what).fontWeight(.semibold))")
            .font(Look.lead).lineLimit(1)
    }
}

/// Le carte da ripassare oggi. Con più mazzi, un tocco sulla riga li mostra tutti; "Inizia" apre il primo.
struct ReviewLead<DeckRow: View>: View {
    let decks: [StudyItem]
    let open: (StudyItem) -> Void
    @ViewBuilder let deckRow: (StudyItem) -> DeckRow
    @State private var showsDecks = false

    var body: some View {
        if let first = decks.first {
            HStack(spacing: 12) {
                Button {
                    if decks.count == 1 { open(first) } else { withAnimation(.smooth(duration: 0.25)) { showsDecks.toggle() } }
                } label: {
                    HStack(spacing: 8) {
                        LeadText(verb: "Ripassa", what: StudyText.count(decks.reduce(0) { $0 + $1.dueCards }, "carta", "carte"))
                        if decks.count > 1 { DisclosureArrow(open: showsDecks) }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 52).contentShape(.rect)
                }
                .buttonStyle(.plain)
                Button("Inizia") { open(first) }.buttonStyle(MainActionStyle())
                    .accessibilityHint("Apre il primo mazzo da ripassare")
            }
            if showsDecks, decks.count > 1 {
                VStack(spacing: 0) { ForEach(decks) { deckRow($0) } }.padding(.bottom, 12)
            }
        }
    }
}

/// Filtro per stato: un'icona sola, piena quando è attivo.
struct StatusFilterMenu: View {
    @Binding var filter: TopicStatus?
    let count: (TopicStatus) -> Int

    var body: some View {
        Menu {
            Picker("Stato", selection: $filter.animation(.smooth(duration: 0.25))) {
                Text("Tutti gli argomenti").tag(TopicStatus?.none)
                ForEach(TopicStatus.ordered) { status in
                    Label("\(status.title) (\(count(status)))", systemImage: status.symbol).tag(Optional(status))
                }
            }
            .pickerStyle(.inline).labelsHidden()
        } label: {
            // Attivo: dice quale stato si vede e prende l'accento, così non ci si chiede dove sono finiti gli altri.
            if let filter {
                Label(filter.title, systemImage: "line.3.horizontal.decrease")
                    .font(Look.detail.weight(.semibold)).foregroundStyle(Look.onAccent)
                    .padding(.horizontal, 12).frame(height: Look.target - 4)
                    .background(Look.accent, in: .capsule)
                    .frame(minHeight: Look.target).contentShape(.rect)
            } else {
                QuietIcon(symbol: "line.3.horizontal.decrease")
            }
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Filtra gli argomenti per stato")
        .accessibilityLabel("Filtra per stato")
        .accessibilityValue(filter?.title ?? "Tutti gli argomenti")
    }
}

/// Un argomento: segno dello stato, titolo e, se serve, dove si trova. Un tocco apre la pagina.
struct StudyTopicRow: View {
    let page: Page
    var detail = ""
    let open: () -> Void
    let setStatus: (TopicStatus) -> Void
    /// Mostra "Spiegamelo" nella riga e non solo nel menu.
    var showsExplain = false
    var explain: (() -> Void)?
    /// Altre richieste al tutor sull'argomento.
    var quiz: (() -> Void)?
    var summarize: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            TopicMark(page: page) { status in withAnimation(.smooth(duration: 0.2)) { setStatus(status) } }
            Button(action: open) {
                HStack(spacing: 12) {
                    Text(page.displayTitle).font(Look.body).lineLimit(1).layoutPriority(1)
                    Spacer(minLength: 0)
                    if !detail.isEmpty {
                        Text(detail).font(Look.detail).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                    }
                }
                .frame(minHeight: Look.target).contentShape(.rect)
            }
            .buttonStyle(.plain)
            if showsExplain, let explain {
                Button("Spiegamelo", action: explain)
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil).controlSize(.small)
            }
        }
        .rowHover()
        .contextMenu {
            Button("Apri la pagina", systemImage: "arrow.up.forward.square", action: open)
            if let explain { Button("Spiegamelo", systemImage: "sparkles", action: explain) }
            if let quiz { Button("Interrogami su questo argomento", systemImage: "questionmark.bubble", action: quiz) }
            if let summarize { Button("Riassumilo in punti chiave", systemImage: "list.bullet", action: summarize) }
        }
    }
}
