// The timeline: every block of today's plan, in order, with the current block marked. See CONTEXT.md.

import Foundation

/// One line of the timeline. `text` is display text, so a private block holds `Moment.busyText` and
/// never its task (the private rule lives in `Moment`, ADR 0003).
public struct TimelineRow: Equatable, Sendable, Identifiable {
    /// The same values the feed gives a block. A block the feed gives no status is `planned`.
    public enum Status: String, Sendable {
        case planned, done, failed, skipped, missed
    }

    public let blockID: String
    public let start: Date
    public let end: Date
    public let text: String
    public let status: Status
    public let isBreak: Bool
    /// `true` only for the work block the Moment names as current: never in a break, while waiting,
    /// or when nothing is left.
    public let isCurrent: Bool

    public var id: String { blockID }

    /// Whether Done and Skip can be offered on this row: a work block still planned or missed. A break,
    /// and a done, skipped or failed block (its status is final), can't be marked.
    public var canMark: Bool {
        switch status {
        case .planned, .missed: !isBreak
        case .done, .failed, .skipped: false
        }
    }

    /// Whether a skipped work block can still be marked Done: you skipped it, then finished it after all.
    /// Done opens the what-happened form; the vault records the tap as done, or failed when it is after the
    /// block's end (ADR 0008). Only Done is offered: a skipped block can't be skipped again.
    public var canMarkDoneAfterSkip: Bool {
        status == .skipped && !isBreak
    }

    public init(blockID: String, start: Date, end: Date, text: String, status: Status, isBreak: Bool, isCurrent: Bool) {
        self.blockID = blockID
        self.start = start
        self.end = end
        self.text = text
        self.status = status
        self.isBreak = isBreak
        self.isCurrent = isCurrent
    }
}

public enum DayTimeline {
    /// The rows for the plan that is on today, in the plan's own order.
    ///
    /// "Today's plan" is, in this order: the plan that holds the block the Moment says is current (so a
    /// plan that runs past midnight stays the plan until the next one starts), else the plan dated today in
    /// New York, else the plan that holds the next block, else nothing. A finished day therefore stays on
    /// screen in the evening even though the feed already holds tomorrow's plan. Throws if the feed can't be
    /// decoded.
    public static func rows(feedData: Data, at instant: Date, log: LabHubLog = .shared) throws -> [TimelineRow] {
        let feed = try Feed.decode(feedData, log: log)
        let moment = Moment.resolve(feed: feed, at: instant, log: log)

        var heldID: String?       // the block the Moment says is current, work or break
        var highlightID: String?  // the one to highlight: a work block only
        var nextID: String?
        switch moment {
        case .inBlock(_, let id, _, _, _): (heldID, highlightID) = (id, id)
        case .inBreak(_, let id, _, _, _): heldID = id
        case .waiting(_, let id, _, _, _): nextID = id
        case .nothingLeft, .cantRefresh: break
        }
        func planHolding(_ id: String?) -> Plan? {
            guard let id else { return nil }
            return feed.plans.first { plan in plan.blocks.contains { $0.id == id } }
        }

        let plan = planHolding(heldID)
            ?? feed.plans.first { $0.date == newYorkDate(of: instant) }
            ?? planHolding(nextID)
        guard let plan else {
            log.info(.moment, "timeline at \(instant): no plan for the day")
            return []
        }
        log.info(.moment, "timeline: \(plan.blocks.count) block(s) from the plan of \(plan.date)")
        return plan.blocks.map { block in
            TimelineRow(blockID: block.id, start: block.start, end: block.end,
                        text: Moment.displayText(for: block), status: status(of: block),
                        isBreak: block.kind == .break, isCurrent: block.id == highlightID)
        }
    }

    /// A block with no status in the feed is planned. Exhaustive, so a new feed status breaks the build here.
    private static func status(of block: Block) -> TimelineRow.Status {
        switch block.status {
        case nil, .planned: .planned
        case .done: .done
        case .failed: .failed
        case .skipped: .skipped
        case .missed: .missed
        }
    }

    private static func newYorkDate(of instant: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let c = calendar.dateComponents([.year, .month, .day], from: instant)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
