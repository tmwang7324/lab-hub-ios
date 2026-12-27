// "Today" for plans and deadlines is today in New York, whatever time zone the phone is in.

import Foundation

enum NewYorkDate {
    /// A Gregorian calendar in New York.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        return calendar
    }

    /// The New York date `days` calendar days after `instant`, as `YYYY-MM-DD`, so dates compare as text.
    static func string(of instant: Date, addingDays days: Int = 0) -> String {
        let calendar = Self.calendar
        let shifted = calendar.date(byAdding: .day, value: days, to: instant) ?? instant
        let c = calendar.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Noon in New York on a `YYYY-MM-DD` date; `nil` unless the text is exactly a real date in that shape.
    static func instant(of day: String) -> Date? {
        let parts = day.split(separator: "-", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)),
              // The round trip rejects other shapes and dates that roll over, such as Feb 30.
              string(of: date) == day
        else { return nil }
        return date
    }
}
