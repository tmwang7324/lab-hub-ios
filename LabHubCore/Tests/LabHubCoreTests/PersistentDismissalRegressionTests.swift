import Foundation
import Testing
@testable import LabHubCore

// ADR 0006 (#39): a dismissal belongs to one block and survives restarts. Placeholder text only.

private let inBlock1 = ny("2026-11-20 10:00")        // block 1: 09:30-10:30
private let inBlock2 = ny("2026-11-20 10:45")        // block 2: 10:40-11:10
private let gap = ny("2026-11-20 10:35")

private func resolver(taskFor: @escaping @Sendable (Int) -> String = { "Task \($0)" },
                       duplicates: @escaping @Sendable (Int) -> Int = { _ in 1 })
    -> @Sendable (LiveActivityContentState) -> ResolvedBlock? {
    { content in
        let parts = content.blockID.split(separator: "#")
        guard parts.count == 2, let row = Int(parts[1]) else { return nil }
        let id = BlockIdentity(planDate: String(parts[0]), taskText: taskFor(row), row: row)
        return ResolvedBlock(identity: id, sameTaskCount: duplicates(row))
    }
}

private struct Rig {
    let refresher: Refresher
    let controller: FakeLiveActivityController
    let store: FakeDismissalStore
    let planner: LiveActivityPlanner
    var changes: [FakeLiveActivityController.Call] { controller.calls.filter { $0 != .status } }
}

private func rig(status: LiveActivityStatus = .none, store: FakeDismissalStore = FakeDismissalStore(),
                 resolve: @escaping @Sendable (LiveActivityContentState) -> ResolvedBlock? = resolver()) throws -> Rig {
    let controller = FakeLiveActivityController(status: status)
    let recorder = LogRecorder()
    let feed = CachedFeed(body: try Fixture.data("feed-2026-11-20"), fetchedAt: ny("2026-11-20 06:05"), etag: "\"e\"")
    let planner = LiveActivityPlanner(controller: controller, swipeReportable: true, dismissals: store,
                                      resolveBlock: resolve, log: recorder.log)
    let refresher = Refresher(transport: FakeFeedTransport(), store: FakeFeedStore(cached: feed),
                              liveActivity: planner, log: recorder.log)
    return Rig(refresher: refresher, controller: controller, store: store, planner: planner)
}

private let block1ID = BlockIdentity(planDate: "2026-11-20", taskText: "Task 1", row: 1)

@Suite("Live Activity: persistent dismissal regressions")
struct PersistentDismissalRegressionTests {
    @Test("the gap after a dismissed block does not start a waiting tracker")
    func gapStaysHidden() async throws {
        let r = try rig(store: FakeDismissalStore(blocks: [block1ID]))
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: gap)
        #expect(r.changes.isEmpty)
        #expect(outcome.liveActivity?.phoneState.dismissedBlock == block1ID)
        let next = await r.refresher.refresh(trigger: .clockTick, at: inBlock2)
        #expect(next.liveActivity?.action == .started)
        #expect(next.liveActivity?.phoneState.dismissedBlock == nil)
    }

    @Test("the final block stays suppressed after a button dismissal")
    func finalBlockStaysSuppressed() async throws {
        let last = BlockIdentity(planDate: "2026-11-20", taskText: "Task 3", row: 3)
        let r = try rig(store: FakeDismissalStore(blocks: [last]))
        let afterEnd = ny("2026-11-20 12:40")
        let visible = try rig()
        let baseline = await visible.refresher.refresh(trigger: .appLaunch, at: afterEnd)
        #expect(baseline.liveActivity?.action == .started)
        #expect(baseline.liveActivity?.content?.blockID == "2026-11-20#3")
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: afterEnd)
        #expect(r.changes.isEmpty)
        #expect(outcome.liveActivity?.action == .suppressed)
        #expect(outcome.liveActivity?.phoneState.dismissedBlock == last)
    }

    @Test("a swipe never writes the dismissal store, even after an unreadable store recovers")
    func swipeNeverWritesTheStore() async throws {
        let previous = BlockIdentity(planDate: "2026-11-19", taskText: "Earlier work", row: 6)
        let store = FakeDismissalStore(blocks: [previous])
        let block1 = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                              end: ny("2026-11-20 10:30"), kind: .work, phase: .block)
        let r = try rig(status: .active(block1), store: store)
        _ = await r.refresher.refresh(trigger: .clockTick, at: inBlock1)
        store.loadError = FakeError.diskFull
        r.controller.currentStatus = .dismissed
        _ = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:01"))
        store.loadError = nil
        r.controller.currentStatus = .none
        _ = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:02"))
        #expect(store.stored == [previous])
        #expect(!store.calls.contains { if case .save = $0 { true } else { false } })
    }

    @Test("a swipe at the next block boundary does not hide the next block")
    func immediateSwipeDoesNotDismissNextBlock() async throws {
        let r = try rig()
        _ = await r.refresher.refresh(trigger: .clockTick, at: inBlock1)
        r.controller.currentStatus = .dismissed
        let next = await r.refresher.refresh(trigger: .clockTick, at: inBlock2)
        #expect(r.store.stored.isEmpty)
        #expect(next.liveActivity?.action == .started)
        #expect(next.liveActivity?.content?.blockID == "2026-11-20#2")
    }

    @Test("explicit dismissal saves before ending, and a failed save leaves the activity visible")
    func explicitDismissalRequiresDurableSave() async throws {
        let current = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                               end: ny("2026-11-20 10:30"), kind: .work, phase: .block)
        let r = try rig(status: .active(current))
        r.store.saveError = FakeError.diskFull
        do {
            try await r.planner.dismiss(identity: block1ID)
            Issue.record("the failing store was acknowledged")
        } catch {}
        #expect(r.changes.isEmpty)
        r.store.saveError = nil
        try await r.planner.dismiss(identity: block1ID)
        #expect(r.store.stored == [block1ID])
        #expect(r.changes == [.end])
    }

    @Test("answering a prior block never ends the next block's tracker")
    func priorButtonDoesNotEndNextTracker() async throws {
        let current = LiveActivityContentState(blockID: "2026-11-20#2", start: ny("2026-11-20 10:40"),
                                               end: ny("2026-11-20 11:10"), kind: .work, phase: .block)
        let r = try rig(status: .active(current))
        try await r.planner.dismiss(identity: block1ID)
        #expect(r.store.stored == [block1ID])
        #expect(r.changes.isEmpty)
    }

    @Test("real feed identities use private task text instead of the lock-screen Busy label")
    func rawPrivateIdentityMatchesDismissal() async throws {
        let bytes = try Fixture.withPrivateBlock("feed-2026-11-20", id: "2026-11-20#1")
        let controller = FakeLiveActivityController()
        let planner = LiveActivityPlanner(controller: controller, dismissals: FakeDismissalStore(blocks: [block1ID]))
        let moment = try Moment.resolve(feedData: bytes, at: inBlock1, log: LabHubLog(sinks: []))
        let outcome = await planner.plan(moment: moment, trigger: .appLaunch, at: inBlock1, feedData: bytes)
        #expect(outcome.action == .suppressed)
        #expect(outcome.phoneState.dismissedBlock == block1ID)
    }

    @Test("a unique task keeps its dismissal after the plan row moves")
    func uniqueTaskSurvivesRowMovement() async throws {
        let bytes = try Fixture.mutatedFirstBlock("feed-2026-11-20") { $0["row"] = 9 }
        let controller = FakeLiveActivityController()
        let planner = LiveActivityPlanner(controller: controller, dismissals: FakeDismissalStore(blocks: [block1ID]))
        let moment = try Moment.resolve(feedData: bytes, at: inBlock1, log: LabHubLog(sinks: []))
        let outcome = await planner.plan(moment: moment, trigger: .appLaunch, at: inBlock1, feedData: bytes)
        #expect(outcome.action == .suppressed)
        #expect(outcome.phoneState.dismissedBlock?.row == 9)
    }

    @Test("a direct planner without feed bytes keeps the prior dismissal identity through a gap")
    func noFeedGapReportsPreviousIdentity() async throws {
        let r = try rig(store: FakeDismissalStore(blocks: [block1ID]))
        let waiting = Moment.waiting(text: "Task 2", blockID: "2026-11-20#2", start: ny("2026-11-20 10:40"),
                                     end: ny("2026-11-20 11:10"))
        let gapOutcome = await r.planner.plan(moment: waiting, trigger: .appLaunch, at: gap)
        #expect(gapOutcome.action == .suppressed)
        #expect(gapOutcome.phoneState.dismissedBlock == block1ID)
        #expect(r.changes.isEmpty)
        let next = Moment.inBlock(text: "Task 2", blockID: "2026-11-20#2", start: ny("2026-11-20 10:40"),
                                  end: ny("2026-11-20 11:10"))
        let nextOutcome = await r.planner.plan(moment: next, trigger: .clockTick, at: inBlock2)
        #expect(nextOutcome.action == .started)
        #expect(nextOutcome.phoneState.dismissedBlock == nil)
    }

    @Test("a remote push cannot keep an already-dismissed block running")
    func pushedDismissedTrackerIsEnded() async throws {
        let current = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                               end: ny("2026-11-20 10:30"), kind: .work, phase: .block)
        let r = try rig(status: .active(current), store: FakeDismissalStore(blocks: [block1ID]))
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: inBlock1)
        #expect(outcome.liveActivity?.action == .ended)
        #expect(outcome.liveActivity?.phoneState.dismissedBlock == block1ID)
        #expect(r.changes == [.end])
    }

    @Test("suppressing a prior block never ends a different active tracker")
    func priorDismissalLeavesDifferentActiveTrackerAlone() async throws {
        let next = LiveActivityContentState(blockID: "2026-11-20#2", start: ny("2026-11-20 10:40"),
                                            end: ny("2026-11-20 11:10"), kind: .work, phase: .block)
        let r = try rig(status: .active(next), store: FakeDismissalStore(blocks: [block1ID]))
        let prior = Moment.inBlock(text: "Task 1", blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                   end: ny("2026-11-20 10:30"))
        _ = await r.planner.plan(moment: prior, trigger: .clockTick, at: inBlock1)
        #expect(r.changes.isEmpty)
    }

}
