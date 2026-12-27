// The deadlines section of the app screen: overdue, the next 14 days, and a count of the rest.
// See CONTEXT.md, Deadlines. It decodes `deadlines` from the raw feed bytes by itself, so a bad value
// there can never make the feed unreadable.

import Foundation

/// One deadline as the screen shows it.
public struct DeadlineRow: Equatable, Sendable, Identifiable {
    public enum Priority: String, Sendable {
        case high, med, low
    }

    public let id: String
    /// "Today", "Tomorrow" or a short weekday date such as "Sun Jan 3".
    public let dateLabel: String
    public let text: String
    public let priority: Priority
    public let isOverdue: Bool

    public init(id: String, dateLabel: String, text: String, priority: Priority, isOverdue: Bool) {
        self.id = id
        self.dateLabel = dateLabel
        self.text = text
        self.priority = priority
        self.isOverdue = isOverdue
    }
}

public struct DeadlineSection: Equatable, Sendable {
    /// Due before today in New York, oldest first.
    public let overdue: [DeadlineRow]
    /// The deadlines window: today through 14 days from today.
    public let upcoming: [DeadlineRow]
    /// How many deadlines are due after the window.
    public let laterCount: Int
    public let isStale: Bool

    public init(overdue: [DeadlineRow], upcoming: [DeadlineRow], laterCount: Int, isStale: Bool) {
        self.overdue = overdue
        self.upcoming = upcoming
        self.laterCount = laterCount
        self.isStale = isStale
    }
}

public enum DeadlineList {
    private static let windowDays = 14

    /// The section at `instant`, or `nil` when there is no feed that decodes. A missing or malformed
    /// `deadlines` value gives an empty section. Logs counts only, never deadline text.
    public static func section(feedData: Data?, at instant: Date, log: LabHubLog = .shared) -> DeadlineSection? {
        guard let feedData, let feed = try? Feed.decode(feedData, log: LabHubLog(sinks: [])) else { return nil }

        let today = NewYorkDate.string(of: instant)
        let tomorrow = NewYorkDate.string(of: instant, addingDays: 1)
        let lastDay = NewYorkDate.string(of: instant, addingDays: windowDays)

        // By date, then High, Med, Low, then file order.
        let items = decode(feedData, log: log).sorted {
            ($0.due, rank($0.priority), $0.position) < ($1.due, rank($1.priority), $1.position)
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = NewYorkDate.calendar
        formatter.timeZone = NewYorkDate.calendar.timeZone
        formatter.dateFormat = "EEE MMM d"

        func row(_ item: Item) -> DeadlineRow {
            let label = switch item.due {
            case today: "Today"
            case tomorrow: "Tomorrow"
            default: formatter.string(from: item.date)
            }
            return DeadlineRow(id: "deadline-\(item.position)", dateLabel: label, text: item.text,
                               priority: item.priority, isOverdue: item.due < today)
        }

        return DeadlineSection(overdue: items.filter { $0.due < today }.map(row),
                               upcoming: items.filter { $0.due >= today && $0.due <= lastDay }.map(row),
                               laterCount: items.filter { $0.due > lastDay }.count,
                               isStale: feed.isStale(at: instant))
    }

    private static func rank(_ priority: DeadlineRow.Priority) -> Int {
        switch priority {
        case .high: 0
        case .med: 1
        case .low: 2
        }
    }

    /// The readable entries of the feed's `deadlines`, each with its place in the file.
    private static func decode(_ data: Data, log: LabHubLog) -> [Item] {
        let entries: [Entry]
        do {
            entries = try JSONDecoder().decode(Payload.self, from: data).deadlines ?? []
        } catch {
            // The error itself is not logged: it can quote the value.
            log.warning(.feed, "deadlines value in the feed is not a list; showing none")
            return []
        }
        let items = entries.enumerated().compactMap { position, entry -> Item? in
            guard let due = entry.due, let text = entry.text, let date = NewYorkDate.instant(of: due) else { return nil }
            return Item(position: position, due: due, date: date, text: text,
                        priority: entry.priority.flatMap(DeadlineRow.Priority.init(rawValue:)) ?? .low)
        }
        log.info(.feed, "deadlines: \(items.count) decoded, \(entries.count - items.count) dropped")
        return items
    }

    private struct Item {
        let position: Int
        let due: String
        let date: Date
        let text: String
        let priority: DeadlineRow.Priority
    }

    private struct Payload: Decodable {
        let deadlines: [Entry]?
    }

    /// One element of `deadlines`. Decoding it never fails, so one bad entry can't lose the others.
    private struct Entry: Decodable {
        let due: String?
        let text: String?
        let priority: String?

        private enum CodingKeys: String, CodingKey {
            case due, text, priority
        }

        init(from decoder: any Decoder) {
            let c = try? decoder.container(keyedBy: CodingKeys.self)
            due = try? c?.decode(String.self, forKey: .due)
            text = try? c?.decode(String.self, forKey: .text)
            priority = try? c?.decode(String.self, forKey: .priority)
        }
    }
}
