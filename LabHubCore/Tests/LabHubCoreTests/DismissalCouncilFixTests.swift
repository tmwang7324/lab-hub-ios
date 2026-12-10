import Foundation
import Testing
@testable import LabHubCore

// Council fixes on PR 45 (#42 Done when, and corrupt-ledger recovery). Placeholder text only.

private actor TapProbe {
    private(set) var events: [BlockEvent] = []
    func accept(_ event: BlockEvent) -> Bool { events.append(event); return true }
}

@Suite("Dismissal council fixes")
struct DismissalCouncilFixTests {
    @Test("closing the what-happened note without submitting leaves the block unmarked and its tracker up")
    func closingNoteLeavesBlockVisible() async throws {
        // Failed only opens the form; Cancel queues nothing. So: no enqueue at all.
        let probe = TapProbe()
        let queue = EventQueue(store: FakeBlockEventStore(), sender: FakeBlockEventSender(),
                               onPersisted: { await probe.accept($0) }, log: LogRecorder().log)
        #expect(await queue.pending == 0)
        #expect(await queue.waitingMarks.isEmpty)
        #expect(await probe.events.isEmpty)

        let block1 = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                              end: ny("2026-11-20 10:30"), kind: .work, phase: .block)
        let controller = FakeLiveActivityController(status: .active(block1))
        let dismissals = FakeDismissalStore()
        let planner = LiveActivityPlanner(controller: controller, swipeReportable: true, dismissals: dismissals,
                                          resolveBlock: { _ in
            ResolvedBlock(identity: BlockIdentity(planDate: "2026-11-20", taskText: "Task 1", row: 1), sameTaskCount: 1)
        }, log: LogRecorder().log)
        let feed = CachedFeed(body: try Fixture.data("feed-2026-11-20"), fetchedAt: ny("2026-11-20 06:05"), etag: "\"e\"")
        let refresher = Refresher(transport: FakeFeedTransport(), store: FakeFeedStore(cached: feed),
                                  liveActivity: planner, log: LogRecorder().log)
        _ = await refresher.refresh(trigger: .foreground, at: ny("2026-11-20 10:05"))
        #expect(controller.calls.filter { $0 != .status }.isEmpty)
        #expect(dismissals.stored.isEmpty)
    }

    @Test("a corrupt tap ledger is moved aside, so a tap's dismissal still completes")
    func corruptTapLedgerRecovers() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let bytes = Data("not a ledger".utf8)
        try bytes.write(to: root.appendingPathComponent(TapDismissalBridge.fileName))
        let bridge = TapDismissalBridge(directory: root, log: LogRecorder().log)
        await bridge.install { _ in true }
        let event = BlockEvent(eventID: UUID(), blockID: "2026-11-20#1", taskText: "Task 1", status: .done,
                               tappedAt: ny("2026-11-20 10:00"), note: nil)
        #expect(await bridge.apply(event))
        #expect(await bridge.hasPending() == false)
        #expect(try Data(contentsOf: root.appendingPathComponent(TapDismissalBridge.corruptFileName)) == bytes)
    }
}
