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
