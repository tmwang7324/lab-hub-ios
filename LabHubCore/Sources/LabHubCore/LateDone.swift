// The late-done rule (ADR 0008). The vault's `log_block.py` makes the real call; the phone only
// predicts it, with the same minute rule, for its "Marked done (late)" label.

import Foundation

public enum LateDone {
    /// A Done is late when the tap's minute, in the plan's time zone, is after the block's end minute.
    /// A 9:00 end: 9:00:59 is on time, 9:01:00 is late. Seconds never count.
    public static func isLateDone(tappedAt: Date, end: Date, timeZone: TimeZone) -> Bool {
        // `[Int]` isn't `Comparable`, so compare the keys lexicographically: end before tap means late.
        minute(of: end, in: timeZone).lexicographicallyPrecedes(minute(of: tappedAt, in: timeZone))
    }

    /// The wall-clock minute as a sortable (year, month, day, hour, minute) key.
    private static func minute(of instant: Date, in timeZone: TimeZone) -> [Int] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: instant)
        return [c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0]
    }
}
