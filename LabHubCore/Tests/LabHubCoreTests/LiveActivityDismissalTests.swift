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
    return Rig(refresher: refresher, controller: controller, store: store)
}

private let block1ID = BlockIdentity(planDate: "2026-11-20", taskText: "Task 1", row: 1)

@Suite("Live Activity: per-block dismissal")
struct LiveActivityDismissalTests {
    // Swipes were rolled back on 2026-12-10: a swipe records no per-block dismissal. Only Done, Skipped
    // and Failed do. A swipe hides the tracker until the app is next opened, as before ADR 0006.
    @Test("a swipe saves nothing and hides the tracker only until the app is opened")
    func swipeIsNotAPerBlockDismissal() async throws {
        let block1 = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                              end: ny("2026-11-20 10:30"), kind: .work, phase: .block)
        let r = try rig(status: .active(block1))
        _ = await r.refresher.refresh(trigger: .clockTick, at: inBlock1)
        r.controller.currentStatus = .dismissed
        let swiped = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:01"))
        #expect(swiped.liveActivity?.action == .suppressed)
        #expect(swiped.liveActivity?.phoneState.dismissedBlock == nil)
        r.controller.currentStatus = .none
        _ = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:02"))
        #expect(r.changes.isEmpty)
        #expect(r.store.stored.isEmpty)
        _ = await r.refresher.refresh(trigger: .appLaunch, at: ny("2026-11-20 10:05"))
        #expect(r.changes == [.start(block1)])
    }

    @Test("a swipe is not remembered after a restart")
    func swipeIsForgottenAfterRestart() async throws {
        let block1 = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                              end: ny("2026-11-20 10:30"), kind: .work, phase: .block)
        let first = try rig(status: .active(block1))
        _ = await first.refresher.refresh(trigger: .clockTick, at: inBlock1)
        first.controller.currentStatus = .dismissed
        _ = await first.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:01"))
        let second = try rig(store: first.store)
        let outcome = await second.refresher.refresh(trigger: .appLaunch, at: ny("2026-11-20 10:05"))
        #expect(outcome.liveActivity?.action == .started)
    }

    @Test("the next block starts its own tracker")
    func nextBlockStartsFresh() async throws {
        let r = try rig(store: FakeDismissalStore(blocks: [block1ID]))
        _ = await r.refresher.refresh(trigger: .appLaunch, at: inBlock2)
        #expect(r.changes.count == 1)
        if case .start(let c) = r.changes.first { #expect(c.blockID == "2026-11-20#2") } else { Issue.record("no start") }
    }

    @Test("the gap after a dismissed block does not start a waiting tracker")
    func gapStaysHidden() async throws {
        let r = try rig(store: FakeDismissalStore(blocks: [block1ID]))
        _ = await r.refresher.refresh(trigger: .appLaunch, at: gap)
        #expect(r.changes.isEmpty)
    }

    @Test("the final block stays suppressed after a button dismissal")
    func finalBlockStaysSuppressed() async throws {
        let last = BlockIdentity(planDate: "2026-11-20", taskText: "Task 3", row: 3)
        let r = try rig(store: FakeDismissalStore(blocks: [last]))
        _ = await r.refresher.refresh(trigger: .appLaunch, at: ny("2026-11-20 11:40"))
        #expect(r.changes.isEmpty)
    }

    @Test("a renamed task on the old row does not match")
    func renamedTaskOnOldRowDoesNotMatch() async throws {
        let r = try rig(store: FakeDismissalStore(blocks: [block1ID]),
                        resolve: resolver(taskFor: { $0 == 1 ? "Renamed task" : "Task \($0)" }))
        _ = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        #expect(r.changes.count == 1)
    }

    @Test("a duplicate task whose row moved is not guessed")
    func ambiguousDuplicateIsNotGuessed() async throws {
        let moved = BlockIdentity(planDate: "2026-11-20", taskText: "Task 1", row: 5)
        let r = try rig(store: FakeDismissalStore(blocks: [moved]), resolve: resolver(duplicates: { _ in 2 }))
        _ = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        #expect(r.changes.count == 1)
    }

    @Test("the row tells duplicates apart")
    func rowTieBreaksDuplicates() async throws {
        let r = try rig(store: FakeDismissalStore(blocks: [block1ID]), resolve: resolver(duplicates: { _ in 2 }))
        _ = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        #expect(r.changes.isEmpty)
    }

    @Test("pruning drops earlier plan dates only")
    func pruning() {
        let old = BlockIdentity(planDate: "2026-11-19", taskText: "A", row: 1)
        #expect(BlockDismissal.pruned([old, block1ID], keepingFrom: "2026-11-20") == [block1ID])
    }
}
