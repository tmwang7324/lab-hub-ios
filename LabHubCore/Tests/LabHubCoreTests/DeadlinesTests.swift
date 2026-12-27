import Foundation
import Testing
@testable import LabHubCore

// Ticket #55 (spec #54, seam 1): feed bytes plus an instant give the deadlines section. The fixture was
// built at 06:00 on Fri Nov 20 2026 in New York, so day 14 of the window is Dec 4.

@Suite("DeadlineList")
struct DeadlinesTests {
    private let fixture = "feed-deadlines-2026-11-20"

    private func section(at instant: Date, data: Data? = nil) throws -> DeadlineSection {
        let bytes = try data ?? Fixture.data(fixture)
        return try #require(DeadlineList.section(feedData: bytes, at: instant, log: LabHubLog(sinks: [])))
    }

    private func feed(deadlines: Any) throws -> Data {
        try Fixture.mutated(fixture) { $0["deadlines"] = deadlines }
    }

    private func item(_ due: String, _ text: String, _ priority: String) -> [String: Any] {
        ["due": due, "text": text, "priority": priority]
    }

    @Test("overdue deadlines come first, oldest first, flagged overdue")
    func overdueFirstOldestFirst() throws {
        let result = try section(at: ny("2026-11-20 10:00"))
        #expect(result.overdue.map(\.text) == ["Deadline 3", "Deadline 2"])
        #expect(result.overdue.map(\.dateLabel) == ["Tue Nov 10", "Thu Nov 19"])
        #expect(result.overdue.allSatisfy { $0.isOverdue })
        #expect(result.upcoming.allSatisfy { !$0.isOverdue })
        #expect(!result.isStale)
    }

    @Test("day 0 and day 14 are in the window; day 15 is only counted")
    func windowIncludesDay0AndDay14_day15CountsLater() throws {
        let result = try section(at: ny("2026-11-20 10:00"))
        #expect(result.upcoming.first?.text == "Deadline 4")  // due today
        #expect(result.upcoming.last?.text == "Deadline 7")   // due Dec 4
        #expect(!result.upcoming.contains { $0.text == "Deadline 8" })  // due Dec 5
        #expect(result.laterCount == 2)  // Dec 5 and Jan 15
    }

    @Test("the window sorts by date, then High, Med, Low, then file order")
    func sameDateSortsHighMedLowThenFileOrder() throws {
        let result = try section(at: ny("2026-11-20 10:00"))
        #expect(result.upcoming.map(\.text) == [
            "Deadline 4", "Deadline 5", "Deadline 6", "Deadline 10", "Deadline 9", "Deadline 1", "Deadline 7",
        ])
        #expect(result.upcoming.map(\.priority) == [.med, .high, .high, .high, .med, .low, .low])
        #expect(Set((result.overdue + result.upcoming).map(\.id)).count == 9)
    }

    @Test("rows are labelled Today, Tomorrow or a short weekday date")
    func labelsTodayTomorrowAndWeekdayDate() throws {
        let result = try section(at: ny("2026-11-20 10:00"))
        #expect(result.upcoming.map(\.dateLabel) == [
            "Today", "Tomorrow", "Wed Nov 25", "Wed Nov 25", "Wed Nov 25", "Wed Nov 25", "Fri Dec 4",
        ])
    }

    @Test("labels, overdue and the window move at midnight New York")
    func labelsFlipAtMidnightNewYork() throws {
        let midnight = ny("2026-11-21 00:00")

        let before = try section(at: midnight - 1)
        #expect(before.upcoming.prefix(2).map(\.dateLabel) == ["Today", "Tomorrow"])
        #expect(before.overdue.count == 2)
        #expect(before.laterCount == 2)

        let after = try section(at: midnight + 1)
        #expect(after.overdue.map(\.text) == ["Deadline 3", "Deadline 2", "Deadline 4"])
        #expect(after.overdue.last?.dateLabel == "Fri Nov 20")
        #expect(after.upcoming.first?.text == "Deadline 5")
        #expect(after.upcoming.first?.dateLabel == "Today")
        #expect(after.upcoming.last?.text == "Deadline 8")  // Dec 5 is now day 14
        #expect(after.laterCount == 1)
    }

    @Test("a stale feed still shows its deadlines, marked stale")
    func staleFeedStillShowsDeadlinesMarkedStale() throws {
        let result = try section(at: ny("2026-11-22 10:00"))  // 52 hours after the build
        #expect(result.isStale)
        #expect(!result.overdue.isEmpty && !result.upcoming.isEmpty)
    }

    @Test("no feed bytes, or bytes that are not a feed, give no section")
    func noFeedBytesGivesNil() {
        let quiet = LabHubLog(sinks: [])
        #expect(DeadlineList.section(feedData: nil, at: ny("2026-11-20 10:00"), log: quiet) == nil)
        #expect(DeadlineList.section(feedData: Data("nope".utf8), at: ny("2026-11-20 10:00"), log: quiet) == nil)
    }

    @Test("a feed with no deadlines key gives an empty section")
    func feedWithoutDeadlinesKeyGivesEmptySection() throws {
        let result = try section(at: ny("2026-11-20 10:00"), data: Fixture.data("feed-2026-11-20"))
        #expect(result == DeadlineSection(overdue: [], upcoming: [], laterCount: 0, isStale: false))
    }

    @Test("a deadlines value of the wrong type empties the section and leaves the feed readable")
    func malformedDeadlinesValueGivesEmptySectionAndFeedStillReadable() throws {
        let instant = ny("2026-11-20 10:00")
        let good = try Fixture.data(fixture)
        let quiet = LabHubLog(sinks: [])
        let values: [Any] = ["soon", 3, ["due": "2026-11-20"], NSNull()]
        for value in values {
            let data = try feed(deadlines: value)
            let result = try section(at: instant, data: data)
            #expect(result == DeadlineSection(overdue: [], upcoming: [], laterCount: 0, isStale: false))
            let moment = try Moment.resolve(feedData: data, at: instant, log: quiet)
            let goodMoment = try Moment.resolve(feedData: good, at: instant, log: quiet)
            #expect(moment == goodMoment)
            let rows = try DayTimeline.rows(feedData: data, at: instant, log: quiet)
            let goodRows = try DayTimeline.rows(feedData: good, at: instant, log: quiet)
            #expect(rows == goodRows)
        }
    }

    @Test("a bad entry is dropped and the others kept; an unknown or missing priority is Low")
    func badEntryDroppedOthersKept() throws {
        let entries: [Any] = [
            item("2026-11-20", "Deadline 1", "high"),
            item("2026-02-30", "Deadline 2", "high"),
            item("soon", "Deadline 3", "high"),
            ["due": "2026-11-20", "priority": "high"],
            ["text": "Deadline 4", "priority": "high"],
            7,
            item("2026-11-20", "Deadline 5", "urgent"),
            ["due": "2026-11-20", "text": "Deadline 6"],
        ]
        let result = try section(at: ny("2026-11-20 10:00"), data: feed(deadlines: entries))
        #expect(result.upcoming.map(\.text) == ["Deadline 1", "Deadline 5", "Deadline 6"])
        #expect(result.upcoming.map(\.priority) == [.high, .low, .low])
        #expect(result.overdue.isEmpty && result.laterCount == 0)
    }

    @Test("with nothing overdue or in the window, later deadlines are still counted")
    func emptyWindowStillCountsLater() throws {
        let result = try section(at: ny("2026-10-01 10:00"))
        #expect(result.overdue.isEmpty && result.upcoming.isEmpty)
        #expect(result.laterCount == 11)
    }

    @Test("logs counts under feed, never deadline text")
    func logsCountsNotText() throws {
        let recorder = LogRecorder()
        _ = try DeadlineList.section(feedData: Fixture.data(fixture), at: ny("2026-11-20 10:00"), log: recorder.log)
        _ = try DeadlineList.section(feedData: feed(deadlines: "Deadline 99"), at: ny("2026-11-20 10:00"),
                                     log: recorder.log)

        let lines = recorder.messages(nil, .feed)
        #expect(lines.contains { $0.contains("deadlines: 11 decoded, 1 dropped") })
        #expect(recorder.messages(.warning, .feed).contains { $0.contains("deadlines") })
        #expect(recorder.entries.allSatisfy { !$0.message.contains("Deadline ") })
    }
}
