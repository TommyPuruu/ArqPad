import SwiftUI
import EventKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Collegamento con Calendario di Apple (EventKit): mostra gli eventi nella vista mese
/// e copia in un calendario "Quaderno" le pagine di un database che hanno una data.
@MainActor @Observable
final class AppleCalendar {
    static let shared = AppleCalendar()

    let store = EKEventStore()
    private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)
    /// Cambia ogni volta che Calendario modifica qualcosa, per ridisegnare la vista.
    private(set) var revision = 0

    var canRead: Bool { status == .fullAccess }

    private init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in
            MainActor.assumeIsolated { AppleCalendar.shared.revision += 1 }
        }
    }

    /// Chiede l'accesso: la finestra di macOS la conferma l'utente.
    func requestAccess() async -> Bool {
        if canRead { return true }
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        status = EKEventStore.authorizationStatus(for: .event)
        if granted { store.reset(); revision += 1 }
        return granted
    }

    func events(from start: Date, to end: Date) -> [EKEvent] {
        guard canRead else { return [] }
        _ = revision
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate)
            .filter { $0.calendar.title != Self.calendarName }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
    }

    // MARK: Sincronizzazione delle pagine

    static let calendarName = "Quaderno"
    private var links: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "appleCalendarLinks") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "appleCalendarLinks") }
    }

    private func quadernoCalendar() -> EKCalendar? {
        if let found = store.calendars(for: .event).first(where: { $0.title == Self.calendarName && $0.allowsContentModifications }) { return found }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = Self.calendarName
        calendar.cgColor = PlatformColor.systemYellow.cgColor
        let sources = store.sources
        calendar.source = store.defaultCalendarForNewEvents?.source
            ?? sources.first(where: { $0.sourceType == .calDAV })
            ?? sources.first(where: { $0.sourceType == .local })
        guard calendar.source != nil, (try? store.saveCalendar(calendar, commit: true)) != nil else { return nil }
        return calendar
    }

    struct Item {
        let id: UUID
        let title: String
        let start: Date
        let end: Date?
        let allDay: Bool
    }

    /// Crea o aggiorna un evento per ogni pagina con una data; toglie quelli delle pagine che non ce l'hanno più.
    @discardableResult
    func sync(_ items: [Item], scope: Set<UUID>) -> Int {
        guard canRead, let calendar = quadernoCalendar() else { return 0 }
        var links = self.links
        var written = 0
        let present = Set(items.map(\.id))
        for item in items {
            let key = item.id.uuidString
            let event = links[key].flatMap { store.event(withIdentifier: $0) } ?? EKEvent(eventStore: store)
            if event.calendar == nil { event.calendar = calendar }
            let end = item.end ?? (item.allDay ? item.start : item.start.addingTimeInterval(3600))
            let title = item.title.isEmpty ? "Senza titolo" : item.title
            guard event.title != title || event.startDate != item.start || event.endDate != end || event.isAllDay != item.allDay || event.eventIdentifier == nil else { continue }
            event.title = title
            event.startDate = item.start
            event.endDate = end
            event.isAllDay = item.allDay
            event.url = URL(string: "quaderno://page/\(key)")
            if (try? store.save(event, span: .thisEvent, commit: false)) != nil {
                links[key] = event.eventIdentifier
                written += 1
            }
        }
        for id in scope.subtracting(present) {
            let key = id.uuidString
            if let identifier = links[key], let event = store.event(withIdentifier: identifier) {
                try? store.remove(event, span: .thisEvent, commit: false)
            }
            links[key] = nil
        }
        try? store.commit()
        self.links = links
        return written
    }

    func openCalendarApp(at date: Date? = nil) {
        #if os(macOS)
        if let date {
            // Calendario apre il giorno indicato con lo schema "ical://".
            let seconds = Int(date.timeIntervalSinceReferenceDate)
            if let url = URL(string: "ical://\(seconds)") , NSWorkspace.shared.open(url) { return }
        }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        }
        #else
        // Sull'iPad Calendario apre il giorno con lo schema "calshow:".
        let seconds = Int((date ?? Date()).timeIntervalSinceReferenceDate)
        if let url = URL(string: "calshow:\(seconds)") { UIApplication.shared.open(url) }
        #endif
    }
}

#if os(macOS)
/// Evento di Calendario nella griglia del mese: pallino del colore del calendario, titolo e ora.
struct AppleEventChip: View {
    let event: EKEvent
    @State private var showing = false

    var body: some View {
        let color = Color(cgColor: event.calendar.cgColor)
        Button { showing = true } label: {
            HStack(spacing: 4) {
                if event.isAllDay {
                    Text(event.title ?? "").font(.system(size: 11, weight: .medium)).foregroundStyle(color).lineLimit(1)
                } else {
                    Circle().fill(color).frame(width: 6, height: 6)
                    Text(event.title ?? "").font(.system(size: 11)).foregroundStyle(Theme.text).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(event.startDate.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 10)).foregroundStyle(Theme.tertiaryText).lineLimit(1).layoutPriority(-1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5).frame(height: 18)
            .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(event.isAllDay ? color.opacity(0.2) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(event.title ?? "")
        .popover(isPresented: $showing, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title ?? "").font(.system(size: 15, weight: .bold))
                        Text(event.calendar.title).font(.system(size: 11)).foregroundStyle(Theme.secondaryText)
                    }
                }
                Label(when, systemImage: "clock").font(.system(size: 12))
                if let place = event.location, !place.isEmpty {
                    Label(place, systemImage: "mappin.and.ellipse").font(.system(size: 12)).lineLimit(2)
                }
                if let notes = event.notes, !notes.isEmpty {
                    Text(notes).font(.system(size: 12)).foregroundStyle(Theme.secondaryText).lineLimit(4)
                }
                Button("Apri in Calendario") { AppleCalendar.shared.openCalendarApp(at: event.startDate); showing = false }
                    .buttonStyle(.glass).buttonBorderShape(.capsule).tint(nil)
            }
            .padding(14).frame(width: 260, alignment: .leading)
        }
    }

    private var when: String {
        let day = event.startDate.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "it_IT")))
        if event.isAllDay { return day + ", tutto il giorno" }
        return day + ", " + event.startDate.formatted(date: .omitted, time: .shortened) + " – " + event.endDate.formatted(date: .omitted, time: .shortened)
    }
}
#endif
