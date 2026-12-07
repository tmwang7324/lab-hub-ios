import Foundation
import Testing
@testable import LabHubCore

// Carried finding P7, settled by the Layer 3 Spec review (P1, P2): the app's controller is the single
// source of `started_at` for an activity it did not start. It records the first sighting once, persists it,
// and the host reads it back on every refresh. The planner keeps no first-sighting memory of its own,
// because that would be lost on every relaunch and would report the relaunch time.
//
// The controller is ActivityKit-bound, so what can be tested here is the pure rule it uses
// (`LiveActivityPlan.conservativeStart`) and that the planner stays out of it.

private let block1 = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                              end: ny("2026-11-20 10:30"), kind: .work, phase: .block)

private func rig(status: LiveActivityStatus, startedAt: Date? = nil) throws -> Refresher {
    let controller = FakeLiveActivityController(status: status)
    let recorder = LogRecorder()
    let store = FakeFeedStore(cached: CachedFeed(body: try Fixture.data("feed-2026-11-20"),
                                                 fetchedAt: ny("2026-11-20 06:05"), etag: "\"e\""))
    let planner = LiveActivityPlanner(controller: controller, startedAt: startedAt, log: recorder.log)
    return Refresher(transport: FakeFeedTransport(), store: store, liveActivity: planner, log: recorder.log)
}

@Suite("Start time of an activity the app did not start (P7, P1, P2)")
struct LiveActivityStartedAtTests {
    @Test("the earlier of the first sighting and the block start is recorded")
    func earlierOfSightingAndBlockStart() {
        let sighting = ny("2026-11-20 11:00")
        #expect(LiveActivityPlan.conservativeStart(firstSeen: sighting, blockStart: ny("2026-11-20 09:30"))
                == ny("2026-11-20 09:30"))
    }

    @Test("a block start after the sighting (a waiting state names the next block) does not delay it")
    func laterBlockStartIsIgnored() {
        let sighting = ny("2026-11-20 10:00")
        #expect(LiveActivityPlan.conservativeStart(firstSeen: sighting, blockStart: ny("2026-11-20 13:00")) == sighting)
    }

    @Test("with no block start the sighting stands")
    func noBlockStart() {
        let sighting = ny("2026-11-20 10:00")
        #expect(LiveActivityPlan.conservativeStart(firstSeen: sighting, blockStart: nil) == sighting)
    }

    @Test("the planner does not invent a start for an activity it did not start")
    func plannerLeavesAnUnknownStartAlone() async throws {
        let refresher = try rig(status: .active(block1))
        let first = await refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:00"))
        let later = await refresher.refresh(trigger: .appLaunch, at: ny("2026-11-20 11:00"))
        #expect(first.liveActivity?.phoneState.activity == .running)
        #expect(first.liveActivity?.phoneState.startedAt == nil)
        #expect(later.liveActivity?.phoneState.startedAt == nil)
    }

    @Test("a start time the app already knew is reported with a UTC offset")
    func knownStartCarriesAnOffset() async throws {
        let refresher = try rig(status: .active(block1), startedAt: ny("2026-11-20 08:00"))
        let outcome = await refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:00"))
        let data = try #require(outcome.liveActivity?.phoneState.jsonData())
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["started_at"] as? String == "2026-11-20T08:00:00-05:00")
    }
}
