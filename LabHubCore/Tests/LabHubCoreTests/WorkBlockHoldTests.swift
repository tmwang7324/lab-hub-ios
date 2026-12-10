import Foundation
import Testing
@testable import LabHubCore

// ADR 0006 (#40): observe what a fresh planner displays through the app-core refresh seam.
// Starting each rig without an ActivityKit activity proves the feed can restore a held work block.
private func holdRefresh(feed: Data, at instant: Date) async -> RefreshOutcome {
    let log = LabHubLog(sinks: [])
    let planner = LiveActivityPlanner(controller: FakeLiveActivityController(),
                                      dismissals: FakeDismissalStore(), log: log)
    let cache = FakeFeedStore(cached: CachedFeed(body: feed, fetchedAt: instant, etag: nil))
    let refresher = Refresher(transport: FakeFeedTransport(), store: cache,
                              liveActivity: planner, log: log)
    return await refresher.refresh(trigger: .clockTick, at: instant)
}

@Suite("Live Activity: unanswered work block hold")
struct WorkBlockHoldTests {
    @Test("the ended work block stays through the gap, and the next block takes over at its start")
    func holdsThroughGapUntilNextBlock() async throws {
        let feed = try Fixture.data("feed-2026-11-20")
        for time in ["2026-11-20 10:30", "2026-11-20 10:35"] {
            let outcome = await holdRefresh(feed: feed, at: ny(time))
            let activity = try #require(outcome.liveActivity)
            #expect(activity.content?.blockID == "2026-11-20#1")
            #expect(activity.content?.phase == .block)
            #expect(activity.showsButtons)
            #expect(activity.action == .started)
            if case .waiting(_, let next, _, _, _) = outcome.moment {
                #expect(next == "2026-11-20#2")
            } else { Issue.record("The app Moment should keep its waiting semantics") }
        }
        let next = await holdRefresh(feed: feed, at: ny("2026-11-20 10:40"))
        #expect(next.liveActivity?.content?.blockID == "2026-11-20#2")
        #expect(next.liveActivity?.content?.phase == .block)
    }

    @Test("a long gap has no ten-minute cutoff")
    func noGracePeriod() async throws {
        let feed = try Fixture.mutatedBlocks("feed-2026-11-20") { blocks in
            blocks[1]["start"] = "2026-11-20T13:00:00-05:00"
            blocks[1]["end"] = "2026-11-20T13:30:00-05:00"
            blocks[2]["start"] = "2026-11-20T13:40:00-05:00"
            blocks[2]["end"] = "2026-11-20T14:00:00-05:00"
        }
        let outcome = await holdRefresh(feed: feed, at: ny("2026-11-20 12:00"))
        #expect(outcome.liveActivity?.content?.blockID == "2026-11-20#1")
        #expect(outcome.liveActivity?.showsButtons == true)
        #expect(outcome.liveActivity?.action == .started)
    }

    @Test("the final work block can be restored after missed, including across midnight")
    func finalBlockStaysAfterMissed() async throws {
        let feed = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#3") {
            $0["status"] = "missed"
        }
        for time in ["2026-11-20 12:45", "2026-11-21 00:15"] {
            let outcome = await holdRefresh(feed: feed, at: ny(time))
            #expect(outcome.liveActivity?.content?.blockID == "2026-11-20#3")
            #expect(outcome.liveActivity?.showsButtons == true)
            #expect(outcome.liveActivity?.action == .started)
        }
    }

    @Test("the next break takes over and an older work block never returns after it")
    func nextBreakDoesNotResurrectOlderWork() async throws {
        let feed = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#2") {
            $0["kind"] = "break"
        }
        let during = await holdRefresh(feed: feed, at: ny("2026-11-20 10:40"))
        #expect(during.liveActivity?.content?.blockID == "2026-11-20#2")
        #expect(during.liveActivity?.content?.kind == .break)
        #expect(during.liveActivity?.showsButtons == false)

        let after = await holdRefresh(feed: feed, at: ny("2026-11-20 11:15"))
        #expect(after.liveActivity?.content?.blockID == "2026-11-20#3")
        #expect(after.liveActivity?.content?.phase == .waiting)
        #expect(after.liveActivity?.showsButtons == false)
    }

    @Test("an answered final block never resurrects earlier unanswered work", arguments: ["done", "failed", "skipped"])
    func answeredFinalBlockDoesNotResurrectOlderWork(status: String) async throws {
        let feed = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#3") {
            $0["status"] = status
        }
        let outcome = await holdRefresh(feed: feed, at: ny("2026-11-20 12:45"))
        #expect(outcome.liveActivity?.content == nil)
        #expect(outcome.liveActivity?.showsButtons == false)
    }

    @Test("an answered work block is not held during its following gap")
    func answeredBlockIsNotHeldThroughGap() async throws {
        let feed = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#1") {
            $0["status"] = "done"
        }
        let outcome = await holdRefresh(feed: feed, at: ny("2026-11-20 10:35"))
        #expect(outcome.liveActivity?.content?.blockID == "2026-11-20#2")
        #expect(outcome.liveActivity?.content?.phase == .waiting)
        #expect(outcome.liveActivity?.showsButtons == false)
    }

    @Test("an unknown outcome stays unanswered")
    func unknownStatusRemainsAnswerable() async throws {
        let feed = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#3") {
            $0["status"] = "future-outcome"
        }
        let outcome = await holdRefresh(feed: feed, at: ny("2026-11-20 12:45"))
        #expect(outcome.liveActivity?.content?.blockID == "2026-11-20#3")
        #expect(outcome.liveActivity?.showsButtons == true)
    }
}
