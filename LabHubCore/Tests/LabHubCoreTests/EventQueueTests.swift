import Foundation
import os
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

/// A sender whose `send` waits until the test releases it, so a tap or a drain can arrive while a send is in
/// flight (the actor is re-entered at that await).
private final class GatedSender: BlockEventSender, @unchecked Sendable {
    private struct State {
        var inFlight = 0
        var maxInFlight = 0
        var sent: [String] = []
        var waiters: [CheckedContinuation<Void, Never>] = []
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    let entered: AsyncStream<String>
    private let enteredContinuation: AsyncStream<String>.Continuation

    init() { (entered, enteredContinuation) = AsyncStream.makeStream(of: String.self) }

    var maxInFlight: Int { state.withLock { $0.maxInFlight } }
    var sentBlocks: [String] { state.withLock { $0.sent } }

    func send(_ event: BlockEvent) async throws {
        state.withLock { $0.inFlight += 1; $0.maxInFlight = max($0.maxInFlight, $0.inFlight) }
        await withCheckedContinuation { continuation in
            state.withLock { $0.waiters.append(continuation) }
            enteredContinuation.yield(event.blockID)  // after the waiter is registered, so release() always finds it
        }
        state.withLock { $0.inFlight -= 1; $0.sent.append(event.blockID) }
    }

    func release() {
        let next = state.withLock { $0.waiters.isEmpty ? nil : $0.waiters.removeFirst() }
        next?.resume()
    }
}

@Suite("EventQueue")
struct EventQueueTests {
    @Test("a tap made while a send is in flight waits behind it: one send at a time, in order")
    func tapDuringASend() async {
        let sender = GatedSender()
        let queue = EventQueue(store: FakeBlockEventStore(), sender: sender, log: LogRecorder().log)
        let first = Task { await tap(queue, "2026-11-20#1") }
        var entered = sender.entered.makeAsyncIterator()
        #expect(await entered.next() == "2026-11-20#1")  // the first send is in flight

        await tap(queue, "2026-11-20#2")  // returns at once: the running drain owns it
        await queue.drain()               // so does a second drain
        #expect(await queue.pending == 2)
        #expect(sender.maxInFlight == 1)

        sender.release()
        #expect(await entered.next() == "2026-11-20#2")
        sender.release()
        await first.value
        #expect(sender.sentBlocks == ["2026-11-20#1", "2026-11-20#2"])
        #expect(sender.maxInFlight == 1)
        #expect(await queue.pending == 0)
    }

    @Test("a second tap on a block that already has one waiting is ignored")
    func secondTapIsIgnored() async {
        let (queue, sender, store) = makeQueue(script: [.failure(FakeError.offline), .failure(FakeError.offline)])
        await tap(queue, "2026-11-20#1", .done)
        await tap(queue, "2026-11-20#1", .skipped)
        #expect(await queue.pending == 1)
        #expect(await queue.waitingMarks.mapValues(\.status) == ["2026-11-20#1": .done])
        #expect(Set(sender.sentEvents.map(\.eventID)).count == 1)  // only the first event was ever sent
        #expect(store.stored.map(\.status) == [.done])
    }

    @Test("enqueue saves the tap and returns without sending; a later drain sends it")
    func enqueueDoesNotSend() async {
        let (queue, sender, store) = makeQueue(script: [.success(())])
        let queued = await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .done, note: nil, at: ny("2026-11-20 10:00"))
        #expect(queued == .saved)
        #expect(sender.sentEvents.isEmpty)
        #expect(store.stored.map(\.blockID) == ["2026-11-20#1"])
        #expect(await queue.pending == 1)
        await queue.drain()
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1"])
        #expect(await queue.pending == 0)
    }

    @Test("enqueue on a block that already has a tap waiting queues nothing and says so")
    func enqueueDuplicate() async {
        let (queue, _, store) = makeQueue()
        #expect(await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .done, note: nil, at: ny("2026-11-20 10:00")) == .saved)
        #expect(await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .failed, note: "Example", at: ny("2026-11-20 10:01")) == .duplicate)
        #expect(store.stored.map(\.status) == [.done])
    }

    @Test("a dropped event is announced by its block id")
    func droppedEventIsAnnounced() async {
        let (queue, _, _) = makeQueue(script: [.failure(Refused()), .failure(Refused()), .failure(Refused())])
        var drops = await queue.drops().makeAsyncIterator()
        await tap(queue, "2026-11-20#1")
        await queue.drain()
        await queue.drain()
        #expect(await drops.next() == "2026-11-20#1")
        #expect(await queue.pending == 0)  // held back: not waiting to be sent any more
        #expect(await queue.waitingMarks.isEmpty)
        #expect(await queue.heldBack == 1)
    }

    @Test("lastProblem says why the queue is holding events, and clears when a send works")
    func lastProblem() async {
        let cases: [(Error, SendProblem)] = [
            (DispatchError.noToken, .noToken), (DispatchError.http(403), .tokenRejected), (DispatchError.http(404), .tokenRejected),
            (URLError(.notConnectedToInternet), .offline), (DispatchError.runNotFound, .vault), (Refused(), .vault),
        ]
        for (error, expected) in cases {
            let (queue, _, _) = makeQueue(script: [.failure(error), .success(())])
            #expect(await queue.lastProblem == nil)
            await tap(queue, "2026-11-20#1")
            #expect(await queue.lastProblem == expected)
            await queue.drain()
            #expect(await queue.lastProblem == nil)
        }
    }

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

    @Test("a send that is refused three times is held back, so one bad event can't block the rest, and it is not erased")
    func refusedEventIsHeldBack() async {
        let (queue, sender, store) = makeQueue(script: [.failure(Refused()), .failure(Refused()), .failure(Refused()), .success(())])
        await tap(queue, "2026-11-20#1")
        await queue.drain()
        #expect(await queue.pending == 1)
        await tap(queue, "2026-11-20#2")  // drains: the first is refused a third time and held back, then #2 is sent
        #expect(await queue.heldBack == 1)
        #expect(await queue.pending == 0)
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1", "2026-11-20#1", "2026-11-20#1", "2026-11-20#2"])
        #expect(store.stored.map(\.blockID) == ["2026-11-20#1"], "the refused event stays in the store: a refusal can be an outage, not a verdict")
    }

    @Test("three failed runs during an outage lose nothing: after a restart the event is sent")
    func heldBackEventIsRetriedAfterARestart() async {
        let store = FakeBlockEventStore()
        let (queue, _, _) = makeQueue(script: [.failure(Refused()), .failure(Refused()), .failure(Refused())], store: store)
        await tap(queue, "2026-11-20#1", .failed, note: "Example note")
        await queue.drain()
        await queue.drain()
        #expect(await queue.heldBack == 1)
        let (restarted, sender, _) = makeQueue(script: [.success(())], store: store)  // the app reopens: a new queue reads the store
        #expect(await restarted.pending == 1)
        await restarted.drain()
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1"])
        #expect(sender.sentEvents.first?.note == "Example note")
        #expect(await restarted.pending == 0)
    }

    @Test("a new tap on a block whose event is held back replaces it")
    func newTapReplacesAHeldBackEvent() async {
        let (queue, sender, store) = makeQueue(script: [.failure(Refused()), .failure(Refused()), .failure(Refused()), .success(())])
        await tap(queue, "2026-11-20#1", .done)
        await queue.drain()
        await queue.drain()
        #expect(await queue.heldBack == 1)
        await tap(queue, "2026-11-20#1", .skipped)
        #expect(sender.sentEvents.last?.status == .skipped)
        #expect(await queue.heldBack == 0)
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

    @Test("a store that fails to save keeps the event in memory, still sends it, and tells the caller it was not saved")
    func saveFailureKeepsTheEvent() async {
        let store = FakeBlockEventStore()
        store.saveError = FakeError.diskFull
        let (queue, sender, _) = makeQueue(script: [.success(())], store: store)
        let result = await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .done, note: nil, at: ny("2026-11-20 10:00"))
        #expect(result == .notSaved)
        #expect(await queue.saveFailed)
        #expect(await queue.pending == 1)
        await queue.drain()
        #expect(sender.sentEvents.count == 1)
        #expect(await queue.pending == 0)
    }

    @Test("a tap added while the stored list is unreadable is reported as not saved")
    func unreadableStoreReportsNotSaved() async {
        let store = FakeBlockEventStore()
        store.loadError = FakeError.diskFull
        let (queue, _, _) = makeQueue(store: store)
        let result = await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .done, note: nil, at: ny("2026-11-20 10:00"))
        #expect(result == .notSaved)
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

    @Test("waiting marks carry each waiting tap's status and tap time")
    func waitingMarksCarryTapTime() async {
        let (queue, _, _) = makeQueue(script: [.failure(FakeError.offline), .failure(FakeError.offline)])
        await tap(queue, "2026-11-20#1", .done, at: "2026-11-20 10:31")
        await tap(queue, "2026-11-20#2", .skipped, at: "2026-11-20 10:05")
        let marks = await queue.waitingMarks
        #expect(marks["2026-11-20#1"] == WaitingMark(status: .done, tappedAt: ny("2026-11-20 10:31")))
        #expect(marks["2026-11-20#2"] == WaitingMark(status: .skipped, tappedAt: ny("2026-11-20 10:05")))
        #expect(marks.count == 2)
    }

    @Test("waiting marks keep the tap time after a reload from the store")
    func waitingMarksSurviveReload() async {
        let first = makeQueue(script: [.failure(FakeError.offline)])
        await tap(first.queue, "2026-11-20#1", .done, at: "2026-11-20 10:31")
        // A new queue over the same store, as after a restart.
        let (second, _, _) = makeQueue(store: first.store)
        #expect(await second.waitingMarks == ["2026-11-20#1": WaitingMark(status: .done, tappedAt: ny("2026-11-20 10:31"))])
    }

    @Test("a first tap's time stays when a second tap on the block is ignored")
    func firstTapTimeWins() async {
        let (queue, _, _) = makeQueue(script: [.failure(FakeError.offline), .failure(FakeError.offline)])
        await tap(queue, "2026-11-20#1", .done, at: "2026-11-20 10:31")
        await tap(queue, "2026-11-20#1", .skipped, at: "2026-11-20 10:40")
        #expect(await queue.waitingMarks == ["2026-11-20#1": WaitingMark(status: .done, tappedAt: ny("2026-11-20 10:31"))])
    }

    @Test("an old queued failed event still decodes")
    func oldFailedEventStillDecodes() throws {
        let json = #"{"eventID":"6F9619FF-8B86-D011-B42D-00C04FC964FF","blockID":"2026-11-20#1","taskText":"Task 1","status":"failed","tappedAt":"2026-11-20T15:31:00Z"}"#
        let event = try JSONDecoder().decode(BlockEvent.self, from: Data(json.utf8))
        #expect(event.status == .failed)
    }
}
