import Foundation
import Testing
@testable import LabHubCore

@Suite("Persistent dismissals: review regressions")
struct DismissalReviewFixTests {
    private let quiet = LabHubLog(sinks: [])

    private func plan(_ planner: LiveActivityPlanner, bytes: Data, at time: String) async throws -> LiveActivityOutcome {
        let instant = ny(time)
        let moment = try Moment.resolve(feedData: bytes, at: instant, log: quiet)
        return await planner.plan(moment: moment, trigger: .clockTick, at: instant, feedData: bytes)
    }

    @Test func authoritativeSwipeAtBoundaryNeverDismissesNextBlock() async throws {
        let bytes = try Fixture.data("feed-2026-11-20")
        let first = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: bytes))
        let store = FakeDismissalStore()
        let controller = FakeLiveActivityController(status: .dismissed)
        let planner = LiveActivityPlanner(controller: controller, dismissals: store, log: quiet)
        try await planner.dismiss(identity: first.identity, feedData: bytes)
        let outcome = try await plan(planner, bytes: bytes, at: "2026-11-20 10:45")
        #expect(outcome.action == .started)
        #expect(outcome.content?.blockID == "2026-11-20#2")
        #expect(store.stored == [first.identity])
        #expect(!store.stored.contains { $0.row == 2 })
    }

    @Test func anUnknownColdSwipeNeverGuessesTheCurrentBlock() async throws {
        let bytes = try Fixture.data("feed-2026-11-20")
        let store = FakeDismissalStore()
        let controller = FakeLiveActivityController(status: .dismissed)
        let planner = LiveActivityPlanner(controller: controller, dismissals: store, log: quiet)
        let outcome = try await plan(planner, bytes: bytes, at: "2026-11-20 10:45")
        #expect(store.stored.isEmpty)
        #expect(outcome.action == .started)
        #expect(outcome.phoneState.dismissedBlock == nil)
    }

    @Test func unreadDismissalStorageDefersStartingUntilTheReadRecovers() async throws {
        let bytes = try Fixture.data("feed-2026-11-20")
        let first = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: bytes))
        let store = FakeDismissalStore(blocks: [first.identity])
        store.loadError = FakeError.diskFull
        let controller = FakeLiveActivityController()
        let planner = LiveActivityPlanner(controller: controller, dismissals: store, log: quiet)
        let failed = try await plan(planner, bytes: bytes, at: "2026-11-20 10:00")
        #expect(failed.action == .failed)
        #expect(failed.phoneState.activity == .unknown)
        #expect(failed.phoneState.dismissedBlock == nil)
        #expect(controller.calls.allSatisfy { $0 == .status })
        store.loadError = nil
        let recovered = try await plan(planner, bytes: bytes, at: "2026-11-20 10:00")
        #expect(recovered.action == .suppressed)
        #expect(recovered.phoneState.dismissedBlock == first.identity)
        #expect(controller.calls.allSatisfy { $0 == .status })
    }

    @Test(arguments: ["done", "failed", "skipped"])
    func anAnsweredPredecessorStaysDismissedThroughItsGap(status: String) async throws {
        let bytes = try Fixture.mutatedFirstBlock("feed-2026-11-20") { $0["status"] = status }
        let first = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: bytes))
        let controller = FakeLiveActivityController()
        let planner = LiveActivityPlanner(controller: controller,
            dismissals: FakeDismissalStore(blocks: [first.identity]), log: quiet)
        let gap = try await plan(planner, bytes: bytes, at: "2026-11-20 10:35")
        #expect(gap.action == .suppressed)
        #expect(gap.phoneState.dismissedBlock == first.identity)
        let next = try await plan(planner, bytes: bytes, at: "2026-11-20 10:45")
        #expect(next.action == .started)
        #expect(next.phoneState.dismissedBlock == nil)
    }

    @Test func aDismissedBreakStaysHiddenUntilTheNextBlockStarts() async throws {
        let bytes = try Fixture.mutatedFirstBlock("feed-2026-11-20") { $0["kind"] = "break" }
        let first = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: bytes))
        let controller = FakeLiveActivityController()
        let planner = LiveActivityPlanner(controller: controller,
            dismissals: FakeDismissalStore(blocks: [first.identity]), log: quiet)
        let gap = try await plan(planner, bytes: bytes, at: "2026-11-20 10:35")
        #expect(gap.action == .suppressed)
        #expect(gap.phoneState.dismissedBlock == first.identity)
        let next = try await plan(planner, bytes: bytes, at: "2026-11-20 10:45")
        #expect(next.action == .started)
    }

    @Test func aLaterUndismissedBreakReleasesAnEarlierDismissal() async throws {
        let bytes = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#2") { $0["kind"] = "break" }
        let first = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: bytes))
        let controller = FakeLiveActivityController()
        let planner = LiveActivityPlanner(controller: controller,
            dismissals: FakeDismissalStore(blocks: [first.identity]), log: quiet)
        let gap = try await plan(planner, bytes: bytes, at: "2026-11-20 11:15")
        #expect(gap.action == .started)
        #expect(gap.content?.blockID == "2026-11-20#3")
        #expect(gap.phoneState.dismissedBlock == nil)
    }
    @Test func observingAnUnknownPushDoesNotResolveItsRenamedRowAsShownIdentity() async throws {
        let renamed = try Fixture.mutatedFirstBlock("feed-2026-11-20") { $0["task"] = "Renamed placeholder" }
        let shown = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                             end: ny("2026-11-20 10:30"), kind: .work, phase: .block)
        let store = FakeDismissalStore()
        let controller = FakeLiveActivityController(status: .active(shown))
        let planner = LiveActivityPlanner(controller: controller, dismissals: store, log: quiet)
        let active = try await plan(planner, bytes: renamed, at: "2026-11-20 10:00")
        #expect(active.action == .unchanged)
        controller.currentStatus = .dismissed
        _ = try await plan(planner, bytes: renamed, at: "2026-11-20 10:05")
        #expect(store.stored.isEmpty)
    }

    @Test func explicitlyDismissingASurvivingDuplicateSticksAfterRestartAndStaleSave() async throws {
        let original = try Fixture.mutatedBlocks("feed-2026-11-20") { blocks in blocks[1]["task"] = "Task 1" }
        let survivor = try Fixture.mutatedBlocks("feed-2026-11-20") { blocks in
            blocks[1]["task"] = "Task 1"
            blocks.removeFirst()
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppGroupDismissalStore(directory: root)
        let earlier = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: original))
        let stale = try store.record(earlier.identity)
        let controller = FakeLiveActivityController()
        let planner = LiveActivityPlanner(controller: controller, dismissals: store, log: quiet)
        #expect(try await planner.dismiss(blockID: "2026-11-20#2", feedData: survivor))
        try store.save(stale)
        let restarted = LiveActivityPlanner(controller: FakeLiveActivityController(),
                                            dismissals: AppGroupDismissalStore(directory: root), log: quiet)
        let outcome = try await plan(restarted, bytes: survivor, at: "2026-11-20 10:45")
        #expect(outcome.action == .suppressed)
        #expect(outcome.phoneState.dismissedBlock?.row == 2)
        #expect(outcome.phoneState.dismissedBlock?.originalTaskCount == 1)
    }

    @Test func replayingAnOlderQueueEventAfterItsReceiptPreservesTheNewerDismissal() async throws {
        let original = try Fixture.mutatedBlocks("feed-2026-11-20") { $0[1]["task"] = "Task 1" }
        let survivor = try Fixture.mutatedBlocks("feed-2026-11-20") { blocks in
            blocks[1]["task"] = "Task 1"
            blocks.removeFirst()
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppGroupDismissalStore(directory: root)
        let a = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: original))
        let b = try #require(BlockDismissal.resolve(blockID: "2026-11-20#2", feedData: survivor))
        let aID = UUID().uuidString
        let planner = LiveActivityPlanner(controller: FakeLiveActivityController(), dismissals: store, log: quiet)
        try await planner.dismiss(identity: a.identity, feedData: original, observationID: aID)
        let stale = try store.load()
        try await planner.dismiss(identity: b.identity, feedData: survivor, observationID: UUID().uuidString)
        try store.save(stale)
        let restarted = LiveActivityPlanner(controller: FakeLiveActivityController(),
                                            dismissals: AppGroupDismissalStore(directory: root), log: quiet)
        try await restarted.dismiss(identity: a.identity, feedData: survivor, observationID: aID)
        let outcome = try await plan(restarted, bytes: survivor, at: "2026-11-20 10:45")
        #expect(outcome.action == .suppressed)
        #expect(outcome.phoneState.dismissedBlock?.row == 2)
        #expect(outcome.phoneState.dismissedBlock?.originalTaskCount == 1)
    }

}
