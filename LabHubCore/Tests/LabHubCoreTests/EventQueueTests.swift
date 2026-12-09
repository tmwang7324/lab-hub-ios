import Foundation
import Testing
@testable import LabHubCore

// Ticket #27, seam 1: mark block plus the Event queue, with a fake sender and a fake store.
// Placeholder text only: a test never holds a real task or note.

private struct Refused: RejectedEventError {}

private func makeQueue(script: [Result<Void, Error>] = [], store: FakeBlockEventStore = FakeBlockEventStore(),
                       log: LabHubLog = LogRecorder().log) -> (queue: EventQueue, sender: FakeBlockEventSender, store: FakeBlockEventStore) {
    let sender = FakeBlockEventSender(script: script)
    return (EventQueue(store: store, sender: sender, log: log), sender, store)
}

private func tap(_ queue: EventQueue, _ id: String, _ status: TapStatus = .done, note: String? = nil, at: String = "2026-11-20 10:00") async {
    await queue.markBlock(blockID: id, taskText: "Task \(id)", status: status, note: note, at: ny(at))
}

@Suite("EventQueue")
struct EventQueueTests {
    @Test("sends events in tap order")
    func sendsInTapOrder() async {
        let (queue, sender, _) = makeQueue(script: [.success(()), .success(()), .success(())])
        await tap(queue, "2026-11-20#1")
        await tap(queue, "2026-11-20#2", .skipped)
        await tap(queue, "2026-11-20#3", .failed, note: "Example note")
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1", "2026-11-20#2", "2026-11-20#3"])
        #expect(sender.sentEvents.map(\.status) == [.done, .skipped, .failed])
        #expect(sender.sentEvents.last?.note == "Example note")
        #expect(await queue.pending == 0)
    }

    @Test("keeps a failed event and sends it on the next drain")
    func keepsAFailedEvent() async {
        let (queue, sender, store) = makeQueue(script: [.failure(FakeError.offline), .success(())])
        await tap(queue, "2026-11-20#1")
        #expect(await queue.pending == 1)
        #expect(store.stored.map(\.blockID) == ["2026-11-20#1"])
        await queue.drain()
        #expect(await queue.pending == 0)
        #expect(store.stored.isEmpty)
        #expect(sender.sentEvents.count == 2)
        #expect(sender.sentEvents[0] == sender.sentEvents[1])  // the same event, so the vault can skip a repeat
    }

    @Test("a failure stops the drain, so a later event never overtakes an earlier one")
    func failureStopsTheDrain() async {
        let (queue, sender, _) = makeQueue(script: [.failure(FakeError.offline), .success(()), .success(())])
        await tap(queue, "2026-11-20#1")
        await tap(queue, "2026-11-20#2")  // drains: the kept first event goes out before the new one
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1", "2026-11-20#1", "2026-11-20#2"])
        #expect(await queue.pending == 0)
    }

    @Test("reloads waiting events from the store")
    func reloadsFromTheStore() async {
        let first = makeQueue(script: [.failure(FakeError.offline)])
        await tap(first.queue, "2026-11-20#1", .failed, note: "Example note")
        await tap(first.queue, "2026-11-20#2")  // not sent either: the script is empty now
        #expect(first.store.stored.count == 2)

        // A new queue over the same store, as after a restart.
        let (second, sender, store) = makeQueue(script: [.success(()), .success(())], store: first.store)
        #expect(await second.pending == 2)
        await second.drain()
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1", "2026-11-20#2"])
        #expect(sender.sentEvents.first?.note == "Example note")
        #expect(store.stored.isEmpty)
    }

    @Test("the Live Activity path and the app path build the same event")
    func bothPathsBuildTheSameEvent() async {
        // Both call markBlock with the same inputs; only the event id (a fresh UUID) differs.
        let app = makeQueue(script: [.success(())])
        let activity = makeQueue(script: [.success(())])
        await tap(app.queue, "2026-11-20#2", .skipped)
        await tap(activity.queue, "2026-11-20#2", .skipped)
        let a = app.sender.sentEvents[0], b = activity.sender.sentEvents[0]
        #expect(a.eventID != b.eventID)
        #expect((a.blockID, a.taskText, a.status, a.tappedAt, a.note) == (b.blockID, b.taskText, b.status, b.tappedAt, b.note))
    }

    @Test("events in the queue are persisted before they are sent")
    func persistedBeforeSend() async {
        let (queue, _, store) = makeQueue(script: [.failure(FakeError.offline)])
        await tap(queue, "2026-11-20#1")
        #expect(store.calls.contains(.save(store.stored)))
        #expect(store.stored.count == 1)
    }

    @Test("a send that is refused three times is dropped, so one bad event can't block the rest")
    func refusedEventIsDropped() async {
        let (queue, sender, store) = makeQueue(script: [.failure(Refused()), .failure(Refused()), .failure(Refused()), .success(())])
        await tap(queue, "2026-11-20#1")
        await queue.drain()
        #expect(await queue.pending == 1)
        await tap(queue, "2026-11-20#2")  // drains: the first is refused a third time and dropped, then #2 is sent
        #expect(await queue.dropped == 1)
        #expect(await queue.pending == 0)
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1", "2026-11-20#1", "2026-11-20#1", "2026-11-20#2"])
        #expect(store.stored.isEmpty)
    }

    @Test("a network failure is never dropped")
    func networkFailureIsNeverDropped() async {
        let (queue, _, _) = makeQueue(script: Array(repeating: .failure(FakeError.offline), count: 6))
        await tap(queue, "2026-11-20#1")
        for _ in 0..<5 { await queue.drain() }
        #expect(await queue.pending == 1)
        #expect(await queue.dropped == 0)
    }

    @Test("a store that fails to save keeps the event in memory and still sends it")
    func saveFailureKeepsTheEvent() async {
        let store = FakeBlockEventStore()
        store.saveError = FakeError.diskFull
        let (queue, sender, _) = makeQueue(script: [.success(())], store: store)
        await tap(queue, "2026-11-20#1")
        #expect(sender.sentEvents.count == 1)
        #expect(await queue.pending == 0)
    }

    @Test("a store that can't be read at first is not overwritten, and its events come back when it can")
    func unreadableStoreIsNotClobbered() async {
        let store = FakeBlockEventStore(events: [BlockEvent(eventID: UUID(), blockID: "2026-11-20#1", taskText: "Task 1",
                                                            status: .done, tappedAt: ny("2026-11-20 09:00"), note: nil)])
        store.loadError = FakeError.diskFull
        let (queue, sender, _) = makeQueue(script: [.success(()), .success(())], store: store)
        await tap(queue, "2026-11-20#2")  // nothing is saved or sent while the stored list is unread
        #expect(store.stored.map(\.blockID) == ["2026-11-20#1"])
        #expect(sender.sentEvents.isEmpty)
        store.loadError = nil
        await queue.drain()  // reads the stored list, puts it first, sends both in order
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1", "2026-11-20#2"])
        #expect(await queue.pending == 0)
    }

    @Test("pending counts are published as events come and go")
    func pendingCountsArePublished() async {
        let (queue, _, _) = makeQueue(script: [.failure(FakeError.offline), .success(())])
        var counts = await queue.pendingCounts().makeAsyncIterator()
        #expect(await counts.next() == 0)  // the current count first
        await tap(queue, "2026-11-20#1")
        #expect(await counts.next() == 1)
        await queue.drain()
        #expect(await counts.next() == 0)
    }

    @Test("logs name the block and the count, never the task or the note")
    func logsNeverHoldPlanText() async {
        let recorder = LogRecorder()
        let (queue, _, _) = makeQueue(script: [.failure(FakeError.offline)], log: recorder.log)
        await queue.markBlock(blockID: "2026-11-20#1", taskText: "Secret task words", status: .failed, note: "Secret note words", at: ny("2026-11-20 10:00"))
        let all = recorder.messages(.info, .activity) + recorder.messages(.warning, .activity) + recorder.messages(.error, .activity)
        #expect(!all.isEmpty)
        #expect(all.allSatisfy { !$0.contains("Secret") })
    }
}
