import Foundation
import Testing
@testable import LabHubCore

// Seam 2: carried finding P7. An activity the app did not start (the vault's push-to-start made it) has
// no known start time, so the phone state used to carry no `started_at` and the vault Action never planned
// the 7 h restart. The planner now takes the first instant it sees such an activity as its start.

private let block1 = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                              end: ny("2026-11-20 10:30"), kind: .work, phase: .block)

private func rig(status: LiveActivityStatus, startedAt: Date? = nil) throws -> (refresher: Refresher, controller: FakeLiveActivityController) {
    let controller = FakeLiveActivityController(status: status)
    let recorder = LogRecorder()
    let store = FakeFeedStore(cached: CachedFeed(body: try Fixture.data("feed-2026-11-20"),
                                                 fetchedAt: ny("2026-11-20 06:05"), etag: "\"e\""))
    let planner = LiveActivityPlanner(controller: controller, startedAt: startedAt, log: recorder.log)
    return (Refresher(transport: FakeFeedTransport(), store: store, liveActivity: planner, log: recorder.log), controller)
}

@Suite("Live Activity: start time of an activity the app did not start (P7)")
struct LiveActivityStartedAtTests {
    @Test("the first instant the planner sees a running activity with no known start is reported as started_at")
    func firstSightingBecomesStartedAt() async throws {
        let r = try rig(status: .active(block1))
        let seen = ny("2026-11-20 10:00")
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: seen)
        let state = try #require(outcome.liveActivity?.phoneState)
        #expect(state.activity == .running)
        #expect(state.startedAt == seen)
    }

    @Test("the report carries a UTC offset, so the vault keeps it")
    func reportCarriesAnOffset() async throws {
        let r = try rig(status: .active(block1))
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: ny("2026-11-20 10:00"))
        let data = try #require(outcome.liveActivity?.phoneState.jsonData())
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["started_at"] as? String == "2026-11-20T10:00:00-05:00")
    }

    @Test("later refreshes keep the first sighting, not the newest instant")
    func laterRefreshesKeepIt() async throws {
        let r = try rig(status: .active(block1))
        let first = ny("2026-11-20 10:00")
        _ = await r.refresher.refresh(trigger: .clockTick, at: first)
        let later = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:05"))
        #expect(later.liveActivity?.phoneState.startedAt == first)
    }

    @Test("a start time the app already knew is not replaced by the sighting")
    func knownStartWins() async throws {
        let known = ny("2026-11-20 08:00")
        let r = try rig(status: .active(block1), startedAt: known)
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:00"))
        #expect(outcome.liveActivity?.phoneState.startedAt == known)
    }

    @Test("once the activity is gone the sighting is forgotten, and a new one starts a new clock")
    func goneThenSeenAgain() async throws {
        let r = try rig(status: .active(block1))
        _ = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:00"))
        r.controller.currentStatus = .none
        // A feed-changed push can't start an activity, so the planner sees "none" and starts nothing.
        let gone = await r.refresher.refresh(trigger: .feedChangedPush, at: ny("2026-11-20 10:05"))
        #expect(gone.liveActivity?.phoneState.startedAt == nil)
        r.controller.currentStatus = .active(block1)
        let again = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:10"))
        #expect(again.liveActivity?.phoneState.startedAt == ny("2026-11-20 10:10"))
    }
}
