import Foundation
import UserNotifications

// Menzioni in linea (@pagina, @data, promemoria), uguali su Mac e iPad.

/// Una menzione salvata nel testo: "page:<uuid>", "date:<ISO>" o "remind:<ISO>".
enum Mention: Equatable {
    case page(UUID)
    case date(Date)
    case reminder(Date)

    init?(raw: String) {
        let parts = raw.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        switch parts[0] {
        case "page": guard let id = UUID(uuidString: parts[1]) else { return nil }; self = .page(id)
        case "date": guard let d = Self.iso.date(from: parts[1]) else { return nil }; self = .date(d)
        case "remind": guard let d = Self.iso.date(from: parts[1]) else { return nil }; self = .reminder(d)
        default: return nil
        }
    }

    var raw: String {
        switch self {
        case .page(let id): "page:" + id.uuidString
        case .date(let d): "date:" + Self.iso.string(from: d)
        case .reminder(let d): "remind:" + Self.iso.string(from: d)
        }
    }

    nonisolated(unsafe) static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Testo mostrato nella pillola.
    var label: String {
        switch self {
        case .page(let id):
            let info = MentionResolver.pageInfo(id)
            return "↗ " + (info?.title ?? "Pagina eliminata")
        case .date(let d): return "@" + Self.dateLabel(d)
        case .reminder(let d): return "@" + Self.dateLabel(d, withTime: true)
        }
    }

    static func dateLabel(_ date: Date, withTime: Bool = false) -> String {
        let calendar = Calendar.current
        var day: String
        if calendar.isDateInToday(date) { day = "Oggi" }
        else if calendar.isDateInTomorrow(date) { day = "Domani" }
        else if calendar.isDateInYesterday(date) { day = "Ieri" }
        else {
            let f = DateFormatter()
            f.locale = Locale(identifier: "it_IT")
            f.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
            day = f.string(from: date)
        }
        if withTime {
            let t = DateFormatter()
            t.locale = Locale(identifier: "it_IT")
            t.dateFormat = "HH:mm"
            day += " " + t.string(from: date)
        }
        return day
    }
}

/// Permette al motore del testo di trovare titolo e icona delle pagine menzionate.
@MainActor
enum MentionResolver {
    static var pageInfo: (UUID) -> (icon: String, title: String)? = { _ in nil }
    static var openPage: (UUID) -> Void = { _ in }
}

enum Reminders {
    @MainActor
    static func schedule(_ date: Date, pageTitle: String, pageID: UUID) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted, date > Date() else { return }
            let content = UNMutableNotificationContent()
            content.title = "Promemoria"
            content.body = pageTitle
            content.sound = .default
            content.userInfo = ["page": pageID.uuidString]
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            center.add(UNNotificationRequest(identifier: "\(pageID.uuidString)-\(date.timeIntervalSince1970)", content: content, trigger: trigger))
        }
    }
}

// MARK: - Menu delle menzioni

enum MentionTrigger: String {
    case at = "@"
    case brackets = "[["
    case colon = ":"
}

struct MentionState: Equatable {
    var blockID: UUID
    var location: Int
    var trigger: MentionTrigger
    var query: String = ""
    var selection: Int = 0
}

enum MentionItem: Hashable {
    case page(UUID, String, String)
    case newSubpage(String)
    case date(Date, String)
    case reminder(Date, String)
    case emoji(String, String)

    var section: String {
        switch self {
        case .page: "Collega a una pagina"
        case .newSubpage: "Nuova pagina"
        case .date: "Data"
        case .reminder: "Promemoria"
        case .emoji: "Emoji"
        }
    }
}


enum MentionDates {
    /// "oggi", "domani", "ieri", "lunedì prossimo", "25/12", "25 dicembre"…
    static func parse(_ q: String) -> [(Date, String)] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var result: [(Date, String)] = []
        let fixed: [(String, Int)] = [("oggi", 0), ("today", 0), ("domani", 1), ("tomorrow", 1), ("ieri", -1), ("yesterday", -1), ("dopodomani", 2)]
        for (word, offset) in fixed where q.isEmpty ? (offset == 0 || offset == 1) : word.hasPrefix(q) {
            if let d = calendar.date(byAdding: .day, value: offset, to: today), !result.contains(where: { $0.0 == d }) {
                result.append((d, Mention.dateLabel(d)))
            }
        }
        let weekdays = ["domenica", "lunedì", "martedì", "mercoledì", "giovedì", "venerdì", "sabato"]
        let plain = q.replacingOccurrences(of: " prossimo", with: "").replacingOccurrences(of: "ì", with: "i")
        if plain.count >= 3, let index = weekdays.firstIndex(where: { $0.replacingOccurrences(of: "ì", with: "i").hasPrefix(plain) }) {
            var components = DateComponents()
            components.weekday = index + 1
            if let d = calendar.nextDate(after: today, matching: components, matchingPolicy: .nextTime) {
                result.append((d, weekdays[index].capitalized + " " + Mention.dateLabel(d)))
            }
        }
        if q.count >= 3 {
            let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
            if let match = detector?.firstMatch(in: q, range: NSRange(q.startIndex..., in: q)), let d = match.date {
                let day = calendar.startOfDay(for: d)
                if !result.contains(where: { $0.0 == day }) { result.append((day, Mention.dateLabel(day))) }
            } else {
                let f = DateFormatter()
                f.locale = Locale(identifier: "it_IT")
                for format in ["d/M/yyyy", "d/M", "d MMMM yyyy", "d MMMM"] {
                    f.dateFormat = format
                    if var d = f.date(from: q) {
                        if !format.contains("yyyy") {
                            var c = calendar.dateComponents([.month, .day], from: d)
                            c.year = calendar.component(.year, from: today)
                            d = calendar.date(from: c) ?? d
                        }
                        result.append((d, Mention.dateLabel(d)))
                        break
                    }
                }
            }
        }
        return result
    }

}
