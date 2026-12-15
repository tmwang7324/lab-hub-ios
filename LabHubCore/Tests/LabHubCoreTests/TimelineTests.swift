import Foundation
import Testing
@testable import LabHubCore

// Ticket #26: the timeline of the day. Feed bytes plus an instant give one row per block of the plan,
// with the block the Moment names as current. Rows carry display text, so the private rule holds.

@Suite("DayTimeline")
struct TimelineTests {
    private func rows(_ fixture: String, at instant: String) throws -> [TimelineRow] {
        try DayTimeline.rows(feedData: Fixture.data(fixture), at: ny(instant))
    }

    @Test("lists every block of the plan in order, and only that plan")
    func listsEveryBlockInOrder() throws {
        // Nov 20: the feed also holds Nov 19's plan, which is not today's.
        let result = try rows("feed-2026-11-20", at: "2026-11-20 10:00")
        #expect(result.map(\.blockID) == ["2026-11-20#1", "2026-11-20#2", "2026-11-20#3"])
        #expect(result.map(\.text) == ["Task 1", "Task 2", "Task 3"])
        #expect(result[0].start == ny("2026-11-20 09:30") && result[0].end == ny("2026-11-20 10:30"))
    }

    @Test("marks the block the Moment names as current")
    func marksTheCurrentBlock() throws {
        let result = try rows("feed-2026-11-20", at: "2026-11-20 10:45")  // block 2 runs 10:40 to 11:10
        #expect(result.filter(\.isCurrent).map(\.blockID) == ["2026-11-20#2"])
    }

    @Test("marks none in a gap before a block, in a break, or when nothing is left")
    func marksNoneOutsideAWorkBlock() throws {
        #expect(try rows("feed-2026-11-20", at: "2026-11-20 10:35").allSatisfy { !$0.isCurrent })  // waiting
        #expect(try rows("feed-2026-11-10", at: "2026-11-10 13:30").allSatisfy { !$0.isCurrent })  // block 4 is a break
        let late = try rows("feed-2026-11-20", at: "2026-11-20 23:00")                              // nothing left
        #expect(late.count == 3 && late.allSatisfy { !$0.isCurrent })
    }

    @Test("a private block shows Busy and never its task")
    func privateBlockShowsBusy() throws {
        let data = try Fixture.withPrivateBlock("feed-2026-11-20", id: "2026-11-20#2")
        let result = try DayTimeline.rows(feedData: data, at: ny("2026-11-20 10:00"))
        #expect(result.map(\.text) == ["Task 1", "Busy", "Task 3"])
    }

    @Test("carries each block's status and whether it is a break")
    func carriesStatusAndKind() throws {
        let result = try rows("feed-2026-11-10", at: "2026-11-10 13:30")
        #expect(result.prefix(4).map(\.status) == [.failed, .skipped, .done, .skipped])
        #expect(result.map(\.isBreak).enumerated().filter { $0.element }.map(\.offset) == [3])
    }

    @Test("a plan that runs past midnight stays the plan until the next one starts")
    func pastMidnight() throws {
        // Nov 10 block 11 runs 23:30 to 00:30; at 00:10 on Nov 11 it is still current.
        let result = try rows("feed-2026-11-10", at: "2026-11-11 00:10")
        #expect(result.last?.blockID == "2026-11-10#11" && result.last?.isCurrent == true)
        #expect(result.first?.blockID == "2026-11-10#1")
    }

    @Test("after today's last block it still shows today, though tomorrow's plan is in the feed")
    func tomorrowInTheFeed() throws {
        let data = try Fixture.mutatedDays("feed-2026-11-20") { days in
            var tomorrow = days[days.count - 1]
            tomorrow["date"] = "2026-11-21"
            var block = (tomorrow["blocks"] as! [[String: Any]])[0]
            block["row"] = 1
            block["start"] = "2026-11-21T09:30:00-05:00"
            block["end"] = "2026-11-21T10:30:00-05:00"
            tomorrow["blocks"] = [block]
            days.append(tomorrow)
        }
        // 23:00 on Nov 20: nothing is current, and the next block is tomorrow's.
        let result = try DayTimeline.rows(feedData: data, at: ny("2026-11-20 23:00"))
        #expect(result.map(\.blockID) == ["2026-11-20#1", "2026-11-20#2", "2026-11-20#3"])
        #expect(result.allSatisfy { !$0.isCurrent })
        // Early on Nov 21 the plan dated that day is on.
        let morning = try DayTimeline.rows(feedData: data, at: ny("2026-11-21 06:00"))
        #expect(morning.map(\.blockID) == ["2026-11-21#1"])
    }

    @Test("no plan for the day gives no rows")
    func noPlan() throws {
        #expect(try rows("feed-2026-11-20", at: "2026-12-25 10:00").isEmpty)
    }

    @Test("a feed that can't be decoded throws")
    func undecodable() {
        #expect(throws: (any Error).self) { try DayTimeline.rows(feedData: Data("nope".utf8), at: ny("2026-11-20 10:00")) }
    }
}

// Ticket #51 (spec #50, seam 3): the late-done rule and which rows can be marked.

@Suite("LateDone")
struct LateDoneTests {
    private func instant(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    @Test("a Done in the end minute is on time; the next minute is late (9:00 end)")
    func minuteBoundary() {
        let end = ny("2026-11-20 09:00")
        let zone = TimeZone(identifier: "America/New_York")!
        #expect(!LateDone.isLateDone(tappedAt: end - 1, end: end, timeZone: zone))    // 8:59:59
        #expect(!LateDone.isLateDone(tappedAt: end, end: end, timeZone: zone))        // 9:00:00
        #expect(!LateDone.isLateDone(tappedAt: end + 40, end: end, timeZone: zone))   // 9:00:40
        #expect(!LateDone.isLateDone(tappedAt: end + 59, end: end, timeZone: zone))   // 9:00:59
        #expect(LateDone.isLateDone(tappedAt: end + 60, end: end, timeZone: zone))    // 9:01:00
        #expect(LateDone.isLateDone(tappedAt: end + 3600, end: end, timeZone: zone))
    }

    @Test("the boundary holds in a plan time zone that is not UTC and not a whole hour from it")
    func minuteBoundaryInAnotherZone() {
        let kolkata = TimeZone(identifier: "Asia/Kolkata")!  // UTC+5:30
        let end = instant("2026-11-20T09:00:00+05:30")
        #expect(!LateDone.isLateDone(tappedAt: instant("2026-11-20T09:00:59+05:30"), end: end, timeZone: kolkata))
        #expect(LateDone.isLateDone(tappedAt: instant("2026-11-20T09:01:00+05:30"), end: end, timeZone: kolkata))
    }

    @Test("an end with seconds counts by its minute: a 9:00:30 end still gives until 9:00:59")
    func endWithSeconds() {
        let zone = TimeZone(identifier: "America/New_York")!
        let end = ny("2026-11-20 09:00") + 30
        #expect(!LateDone.isLateDone(tappedAt: ny("2026-11-20 09:00") + 59, end: end, timeZone: zone))
        #expect(LateDone.isLateDone(tappedAt: ny("2026-11-20 09:01"), end: end, timeZone: zone))
    }

    @Test("a tap on another day than the end is judged by the whole date, not the clock time")
    func nextDayIsLate() {
        let zone = TimeZone(identifier: "America/New_York")!
        #expect(LateDone.isLateDone(tappedAt: ny("2026-11-21 08:00"), end: ny("2026-11-20 09:00"), timeZone: zone))
        #expect(!LateDone.isLateDone(tappedAt: ny("2026-11-19 10:00"), end: ny("2026-11-20 09:00"), timeZone: zone))
    }
}

@Suite("TimelineRow can mark")
struct TimelineCanMarkTests {
    private func row(_ status: String, kind: String = "work") throws -> TimelineRow {
        let data = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#1") { block in
            block["status"] = status
            block["kind"] = kind
        }
        return try #require(DayTimeline.rows(feedData: data, at: ny("2026-11-20 10:00")).first)
    }

    @Test("a planned or missed work block can be marked", arguments: ["planned", "missed"])
    func plannedAndMissed(status: String) throws {
        #expect(try row(status).canMark)
    }

    @Test("a done, skipped or failed work block can't: its status is final", arguments: ["done", "skipped", "failed"])
    func answered(status: String) throws {
        #expect(try !row(status).canMark)
    }

    @Test("only a skipped work block can be marked Done after the fact", arguments: ["planned", "missed", "done", "skipped", "failed"])
    func doneAfterSkip(status: String) throws {
        #expect(try row(status).canMarkDoneAfterSkip == (status == "skipped"))
        #expect(try !row(status, kind: "break").canMarkDoneAfterSkip)
    }

    @Test("a break can never be marked, whatever its status", arguments: ["planned", "missed", "done", "skipped", "failed"])
    func breaks(status: String) throws {
        let result = try row(status, kind: "break")
        #expect(result.isBreak)
        #expect(!result.canMark)
    }

    @Test("a block the feed gives no status is planned, so it can be marked")
    func noStatus() throws {
        let data = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#1") { $0["status"] = nil }
        let first = try #require(DayTimeline.rows(feedData: data, at: ny("2026-11-20 10:00")).first)
        #expect(first.canMark)
    }

    @Test("a past, current and future work block can all be marked")
    func anyTime() throws {
        // At 10:45, block 1 (09:30-10:30) is past, block 2 is current, block 3 is still ahead.
        let rows = try DayTimeline.rows(feedData: Fixture.data("feed-2026-11-20"), at: ny("2026-11-20 10:45"))
        #expect(rows.map(\.canMark) == [true, true, true])
    }
}

