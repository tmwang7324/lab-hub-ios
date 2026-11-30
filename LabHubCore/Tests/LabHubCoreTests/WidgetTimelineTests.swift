import Foundation
import Testing
@testable import LabHubCore

// Ticket #16: the widget schedule. A feed and an instant give every moment the lock screen should
// change and what it shows then, so the widget switches blocks on time with no network.
// Entries are (date, Moment) pairs, sorted by date, with no two at the same instant.

/// The instant a feed generated at `generatedAt` turns stale: just after `Feed.staleAfter`, because
/// `Feed.isStale` counts "more than 26 hours" and exactly 26 hours is still fresh.
private func staleInstant(generatedAt: Date) -> Date {
    generatedAt.addingTimeInterval(Feed.staleAfter + 1)
}

@Suite("WidgetTimeline: entries")
struct WidgetTimelineEntriesTests {
    @Test("entries are now, every future block start and end, and the instant the feed turns stale, each with its Moment")
    func nowEveryBoundaryAndStaleInstant() throws {
        // Nov 20 (generated 06:00): block 1 09:30-10:30, block 2 10:40-11:10, block 3 11:20-11:40.
        let data = try Fixture.data("feed-2026-11-20")
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-20 10:00"))
        let stale = staleInstant(generatedAt: ny("2026-11-20 06:00"))

        #expect(entries.map(\.date) == [
            ny("2026-11-20 10:00"),
            ny("2026-11-20 10:30"), ny("2026-11-20 10:40"),
            ny("2026-11-20 11:10"), ny("2026-11-20 11:20"),
            ny("2026-11-20 11:40"),
            stale,
        ])
        #expect(entries.map(\.moment) == [
            .inBlock(text: "Task 1", blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"), end: ny("2026-11-20 10:30")),
            .waiting(text: "Task 2", blockID: "2026-11-20#2", start: ny("2026-11-20 10:40"), end: ny("2026-11-20 11:10")),
            .inBlock(text: "Task 2", blockID: "2026-11-20#2", start: ny("2026-11-20 10:40"), end: ny("2026-11-20 11:10")),
            .waiting(text: "Task 3", blockID: "2026-11-20#3", start: ny("2026-11-20 11:20"), end: ny("2026-11-20 11:40")),
            .inBlock(text: "Task 3", blockID: "2026-11-20#3", start: ny("2026-11-20 11:20"), end: ny("2026-11-20 11:40")),
            .nothingLeft,
            .cantRefresh,
        ])
    }

    @Test("blocks that already ended add no entries")
    func pastBlocksAreSkipped() throws {
        // Nov 20 at 11:15: blocks 1 and 2 are over; only block 3's start and end are still to come.
        let data = try Fixture.data("feed-2026-11-20")
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-20 11:15"))
        #expect(entries.map(\.date) == [
            ny("2026-11-20 11:15"), ny("2026-11-20 11:20"), ny("2026-11-20 11:40"),
            staleInstant(generatedAt: ny("2026-11-20 06:00")),
        ])
    }

    @Test("an entry at the instant itself is not repeated when a block starts exactly now")
    func boundaryAtNowIsNotDuplicated() throws {
        let data = try Fixture.data("feed-2026-11-20")
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-20 09:30"))
        #expect(entries.first?.date == ny("2026-11-20 09:30"))
        #expect(entries.filter { $0.date == ny("2026-11-20 09:30") }.count == 1)
    }

    @Test("the entry at the stale instant is stale; the one before it is not")
    func staleInstantEntry() throws {
        // Nov 20 generated 06:00. At 07:00 on Nov 21 every block is over and the feed is still fresh
        // (25 h old), so the lock screen says nothing is left until the feed turns stale at 26 h.
        let data = try Fixture.data("feed-2026-11-20")
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-21 07:00"))
        #expect(entries.map(\.moment) == [.nothingLeft, .cantRefresh])
        #expect(entries.last?.date == ny("2026-11-21 08:00").addingTimeInterval(1))
    }

    @Test("a feed that is already stale gives no stale-instant entry")
    func alreadyStale() throws {
        let data = try Fixture.data("feed-2026-11-20")
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-22 12:00"))
        #expect(entries.map(\.date) == [ny("2026-11-22 12:00")])
        #expect(entries.map(\.moment) == [.cantRefresh])
    }

    @Test("a block that is current when the feed turns stale shows marked stale from the stale instant")
    func staleAfterBlockEntries() throws {
        // A block that ends after the feed turns stale: its end is after the stale instant, so the
        // stale entry sits between block boundaries and shows the same block marked stale.
        let data = try Fixture.mutatedBlocks("feed-2026-11-20") { blocks in
            blocks[0]["start"] = "2026-11-21T07:00:00-05:00"
            blocks[0]["end"] = "2026-11-21T09:00:00-05:00"
        }
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-21 06:00"))
        let stale = staleInstant(generatedAt: ny("2026-11-20 06:00"))
        let atStale = try #require(entries.first { $0.date == stale })
        #expect(atStale.moment == .inBlock(text: "Task 1", blockID: "2026-11-20#1",
                                           start: ny("2026-11-21 07:00"), end: ny("2026-11-21 09:00"), isStale: true))
    }
}

@Suite("WidgetTimeline: boundaries")
struct WidgetTimelineBoundaryTests {
    @Test("back-to-back blocks give one entry at the shared boundary")
    func backToBack() throws {
        // Nov 23: block 1 ends 11:50 and block 2 starts 11:50.
        let data = try Fixture.data("feed-2026-11-23")
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-23 10:00"))

        let atBoundary = entries.filter { $0.date == ny("2026-11-23 11:50") }
        #expect(atBoundary.count == 1)
        #expect(atBoundary.first?.moment == .inBlock(text: "Task 2", blockID: "2026-11-23#2",
                                                     start: ny("2026-11-23 11:50"), end: ny("2026-11-23 12:20")))
        #expect(Set(entries.map(\.date)).count == entries.count, "no two entries share an instant")
    }

    @Test("a work block into a break shares one entry too")
    func workIntoBreak() throws {
        // Nov 10: block 3 (work) ends 13:15 and block 4 (break) starts 13:15.
        let data = try Fixture.data("feed-2026-11-10")
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-10 12:45"))
        let atBoundary = entries.filter { $0.date == ny("2026-11-10 13:15") }
        #expect(atBoundary.count == 1)
        #expect(atBoundary.first?.moment == .inBreak(text: "Break 4", blockID: "2026-11-10#4",
                                                     start: ny("2026-11-10 13:15"), end: ny("2026-11-10 13:55")))
    }

    @Test("a block that runs past midnight gives entries on both sides of it")
    func pastMidnight() throws {
        // Nov 10, block 11 runs 23:30 to 00:30 the next day; the next block is on Nov 11 at 13:00.
        let data = try Fixture.data("feed-2026-11-10")
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-10 23:45"))

        #expect(entries.first?.moment == .inBlock(text: "Task 11", blockID: "2026-11-10#11",
                                                  start: ny("2026-11-10 23:30"), end: ny("2026-11-11 00:30")))
        let afterMidnight = try #require(entries.first { $0.date == ny("2026-11-11 00:30") })
        #expect(afterMidnight.moment == .waiting(text: "Task 1", blockID: "2026-11-11#1",
                                                 start: ny("2026-11-11 13:00"), end: ny("2026-11-11 14:00")))
        // The last block of the feed also crosses midnight: its end is an entry on Nov 12.
        #expect(entries.contains { $0.date == ny("2026-11-12 00:10") })
        #expect(entries.map(\.date) == entries.map(\.date).sorted(), "entries are in time order")
    }

    @Test("a block whose end is not after its start adds no entry")
    func emptyBlockIsSkipped() throws {
        let data = try Fixture.mutatedBlocks("feed-2026-11-20") { blocks in
            blocks[1]["start"] = blocks[1]["end"]
        }
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-20 10:00"))
        // Block 2 now starts and ends at 11:10, so it can never be current and 10:40 is not a boundary.
        #expect(!entries.contains { $0.date == ny("2026-11-20 10:40") })
        #expect(!entries.contains { $0.date == ny("2026-11-20 11:10") })
    }

    @Test("a private block's entries carry Busy and never the task")
    func privateBlock() throws {
        let data = try Fixture.withPrivateBlock("feed-2026-11-20", id: "2026-11-20#2")
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-20 10:00"))
        let atStart = try #require(entries.first { $0.date == ny("2026-11-20 10:40") })
        #expect(atStart.moment == .inBlock(text: "Busy", blockID: "2026-11-20#2",
                                           start: ny("2026-11-20 10:40"), end: ny("2026-11-20 11:10")))
        let atBoundary = try #require(entries.first { $0.date == ny("2026-11-20 10:30") })
        #expect(atBoundary.moment == .waiting(text: "Busy", blockID: "2026-11-20#2",
                                              start: ny("2026-11-20 10:40"), end: ny("2026-11-20 11:10")))
    }
}

@Suite("WidgetTimeline: no feed")
struct WidgetTimelineNoFeedTests {
    @Test("no feed gives one Can't refresh entry at the instant")
    func noFeed() {
        let entries = WidgetTimeline.entries(feedData: nil, at: ny("2026-11-20 10:00"))
        #expect(entries == [WidgetScheduleEntry(date: ny("2026-11-20 10:00"), moment: .cantRefresh)])
    }

    @Test("feed bytes that cannot be decoded also give one Can't refresh entry, never a throw")
    func undecodableFeed() {
        let recorder = LogRecorder()
        let entries = WidgetTimeline.entries(feedData: Data("not json".utf8), at: ny("2026-11-20 10:00"), log: recorder.log)
        #expect(entries == [WidgetScheduleEntry(date: ny("2026-11-20 10:00"), moment: .cantRefresh)])
        #expect(!recorder.messages(.warning, .widget).isEmpty, "the fallback is logged under widget")
    }
}

@Suite("WidgetTimeline: cap")
struct WidgetTimelineCapTests {
    /// A Nov 20 feed whose last plan holds `count` ten-minute blocks, ten minutes apart, from 00:00.
    private func feedWithManyBlocks(_ count: Int) throws -> Data {
        try Fixture.mutatedBlocks("feed-2026-11-20") { blocks in
            let template = blocks[0]
            func time(_ minutes: Int) -> String {
                String(format: "2026-11-20T%02d:%02d:00-05:00", minutes / 60, minutes % 60)
            }
            blocks = (0..<count).map { index in
                var block = template
                block["row"] = index + 1
                block["start"] = time(index * 20)
                block["end"] = time(index * 20 + 10)
                return block
            }
        }
    }

    @Test("the list is capped at 60 entries by default: the now entry stays, then the oldest of the rest go first")
    func defaultCapDropsOldest() throws {
        // Yesterday's blocks (Nov 19) are over by 23:00; 40 blocks today give 80 boundaries.
        let data = try feedWithManyBlocks(40)
        let now = ny("2026-11-19 23:00")
        let uncapped = WidgetTimeline.entries(feedData: data, at: now, limit: .max)
        let capped = WidgetTimeline.entries(feedData: data, at: now)

        #expect(WidgetTimeline.maxEntries == 60)
        #expect(uncapped.count == 82, "now + 80 boundaries + the stale instant")
        #expect(capped.count == 60)
        #expect(capped == [uncapped[0]] + uncapped.suffix(59), "now is pinned; the 22 oldest after it are dropped; the newest, including the stale instant, stay")
        #expect(capped.first?.date == now)
        #expect(capped.last?.moment == .cantRefresh)
    }

    @Test("a small cap keeps the now entry and the newest of the rest")
    func smallCap() throws {
        let data = try Fixture.data("feed-2026-11-20")
        let now = ny("2026-11-20 10:00")
        let uncapped = WidgetTimeline.entries(feedData: data, at: now, limit: .max)
        let capped = WidgetTimeline.entries(feedData: data, at: now, limit: 3)
        #expect(uncapped.count == 7)
        #expect(capped.count == 3)
        #expect(capped == [uncapped[0]] + uncapped.suffix(2))
    }

    @Test("the now entry is never dropped, whatever the cap")
    func capKeepsNow() throws {
        let data = try Fixture.data("feed-2026-11-20")
        let now = ny("2026-11-20 10:00")
        let uncapped = WidgetTimeline.entries(feedData: data, at: now, limit: .max)
        for limit in [0, 1, 2, 3, 6, 7] {
            let capped = WidgetTimeline.entries(feedData: data, at: now, limit: limit)
            #expect(capped.first == uncapped.first, "limit \(limit) dropped the now entry")
            #expect(capped.first?.date == now)
            #expect(capped.count == min(max(limit, 1), uncapped.count))
        }
    }

    @Test("the real fixtures fit under the default cap untouched")
    func fixturesFit() throws {
        let data = try Fixture.data("feed-2026-11-10")
        let entries = WidgetTimeline.entries(feedData: data, at: ny("2026-11-09 17:00"))
        #expect(entries.count < WidgetTimeline.maxEntries)
        #expect(entries.first?.date == ny("2026-11-09 17:00"))
    }

    @Test("a cap below one still keeps the now entry, never an empty list")
    func capBelowOne() throws {
        let data = try Fixture.data("feed-2026-11-20")
        let now = ny("2026-11-20 10:00")
        let entries = WidgetTimeline.entries(feedData: data, at: now, limit: 0)
        #expect(entries.count == 1)
        #expect(entries.first?.date == now)
    }

    @Test("dropping entries is logged as a warning under widget")
    func capIsLogged() throws {
        let recorder = LogRecorder()
        _ = WidgetTimeline.entries(feedData: try Fixture.data("feed-2026-11-20"), at: ny("2026-11-20 10:00"),
                                   limit: 3, log: recorder.log)
        let line = try #require(recorder.messages(.warning, .widget).first)
        #expect(line.contains("4"), "says how many were dropped")
    }
}

@Suite("WidgetTimeline: diagnostics")
struct WidgetTimelineDiagnosticsTests {
    @Test("a build logs under widget with counts and block ids, never plan text")
    func logsWithoutPlanText() throws {
        let recorder = LogRecorder()
        let data = try Fixture.withPrivateBlock("feed-2026-11-20", id: "2026-11-20#2")
        _ = WidgetTimeline.entries(feedData: data, at: ny("2026-11-20 10:00"), log: recorder.log)

        let widgetLines = recorder.messages(nil, .widget)
        #expect(!widgetLines.isEmpty)
        for line in recorder.entries.map(\.message) {
            #expect(!line.contains("Task"), "plan text leaked into the log: \(line)")
        }
        #expect(widgetLines.contains { $0.contains("7 entries") })
    }
}
