import Foundation
import Testing
@testable import LabHubCore

// Ticket #55: the one New York date rule, shared by the timeline and the deadline list.

@Suite("NewYorkDate")
struct NewYorkDateTests {
    private func utc(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    @Test("the date turns at New York midnight, in winter and in summer")
    func turnsAtNewYorkMidnight() {
        #expect(NewYorkDate.string(of: utc("2026-11-20T04:59:59Z")) == "2026-11-19")
        #expect(NewYorkDate.string(of: utc("2026-11-20T05:00:00Z")) == "2026-11-20")
        #expect(NewYorkDate.string(of: utc("2026-07-01T03:59:59Z")) == "2026-06-30")
        #expect(NewYorkDate.string(of: utc("2026-07-01T04:00:00Z")) == "2026-07-01")
    }

    @Test("adding days counts calendar days, across a month end and a clock change")
    func addsCalendarDays() {
        #expect(NewYorkDate.string(of: ny("2026-11-20 10:00"), addingDays: 14) == "2026-12-04")
        // Nov 1 2026 is 25 hours long in New York.
        #expect(NewYorkDate.string(of: ny("2026-10-31 23:30"), addingDays: 1) == "2026-11-01")
        #expect(NewYorkDate.string(of: ny("2026-11-01 00:30"), addingDays: 1) == "2026-11-02")
    }

    @Test("a YYYY-MM-DD text gives an instant on that New York date")
    func parsesADay() throws {
        let instant = try #require(NewYorkDate.instant(of: "2027-01-03"))
        #expect(instant == ny("2027-01-03 12:00"))
    }

    @Test("text that is not a real YYYY-MM-DD date gives nil", arguments: [
        "", "soon", "2026-02-30", "2026-13-01", "2026-1-3", "2026-11-20T00:00:00Z", "26-11-20",
    ])
    func rejectsBadText(text: String) {
        #expect(NewYorkDate.instant(of: text) == nil)
    }
}
