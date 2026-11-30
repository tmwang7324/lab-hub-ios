// The widget schedule: every instant the lock screen should change, and what it shows then.

import Foundation

/// One step of the widget schedule: from `date` on, the lock screen shows `moment`.
public struct WidgetScheduleEntry: Equatable, Sendable {
    public let date: Date
    public let moment: Moment

    public init(date: Date, moment: Moment) {
        self.date = date
        self.moment = moment
    }
}

/// Plans the widget's timeline from the cached feed, so the lock screen switches blocks on time with
/// no network. Pure: a feed and an instant go in, entries come out, so the widget extension only has to
/// map each entry to a WidgetKit timeline entry.
public enum WidgetTimeline {
    /// The most entries one schedule holds. WidgetKit does not need more, and a full day of blocks
    /// stays well under it.
    public static let maxEntries = 60

    /// The schedule for `now`: an entry at `now`, one at every block start and end still to come, and
    /// one at the instant the feed turns stale, each with the Moment `Moment.resolve` gives there.
    ///
    /// - Entries are sorted by date, and two boundaries at the same instant (back-to-back blocks) give
    ///   one entry.
    /// - Staleness counts from the feed's `generated_at`, the same notion as `Feed.isStale(at:)`, not
    ///   from when the phone fetched it. The feed turns stale just after 26 hours (`Feed.staleAfter`),
    ///   so that entry sits one second after `generated_at + 26 h`, where `isStale` is true.
    /// - No feed, or bytes that can't be decoded, give one Can't refresh entry at `now`.
    /// - When there are more than `limit` entries, the entry at `now` is pinned (it is what the lock
    ///   screen shows right now) and the oldest of the rest are dropped first, so the newest stay,
    ///   including the stale instant. A `limit` below one counts as one: just the `now` entry.
    ///
    /// - Parameter limit: the most entries to return; defaults to `maxEntries`.
    ///
    /// Logs to `log` under `widget` (counts, never plan text).
    public static func entries(feedData: Data?, at now: Date, limit: Int = WidgetTimeline.maxEntries,
                               log: LabHubLog = .shared) -> [WidgetScheduleEntry] {
        guard let feedData else {
            log.warning(.widget, "no cached feed: one Can't refresh entry at \(now.formatted(.iso8601))")
            return [WidgetScheduleEntry(date: now, moment: .cantRefresh)]
        }
        let feed: Feed
        do {
            feed = try Feed.decode(feedData, log: log)
        } catch {
            log.warning(.widget, "cached feed can't be decoded: one Can't refresh entry at \(now.formatted(.iso8601))")
            return [WidgetScheduleEntry(date: now, moment: .cantRefresh)]
        }

        var instants: Set<Date> = [now]
        for block in feed.plans.flatMap(\.blocks) where block.start < block.end {
            // A block whose end is not after its start can never be current, so it changes nothing.
            if block.start > now { instants.insert(block.start) }
            if block.end > now { instants.insert(block.end) }
        }
        let staleInstant = feed.generatedAt.addingTimeInterval(Feed.staleAfter + 1)
        if staleInstant > now { instants.insert(staleInstant) }

        // Only the entry at `now` logs what Moment.resolve decided; the rest would repeat the same lines.
        let quiet = LabHubLog(sinks: [])
        let all = instants.sorted().map { instant in
            WidgetScheduleEntry(date: instant,
                                moment: Moment.resolve(feed: feed, at: instant, log: instant == now ? log : quiet))
        }

        // `all` is sorted and every other instant is after `now`, so `all[0]` is the entry at `now`:
        // keep it, then the newest `limit - 1` of the rest.
        let limit = max(limit, 1)
        let kept = [all[0]] + all.dropFirst().suffix(limit - 1)
        log.info(.widget, "schedule at \(now.formatted(.iso8601)): \(kept.count) entries, from \(kept.first!.date.formatted(.iso8601)) to \(kept.last!.date.formatted(.iso8601))")
        if all.count > kept.count {
            log.warning(.widget, "schedule has \(all.count) entries but the cap is \(limit): kept the now entry and dropped the \(all.count - kept.count) oldest after it")
        }
        return kept
    }
}
