import Foundation
import Testing
@testable import LabHubCore

private actor PersistedTapProbe {
    private(set) var events: [BlockEvent] = []
    private(set) var sawOnlySavedEvents = true
    var accepts = true
    func accept(_ event: BlockEvent, store: FakeBlockEventStore) -> Bool {
        events.append(event)
        sawOnlySavedEvents = sawOnlySavedEvents && store.stored.contains(event)
        return accepts
    }
    func setAccepts(_ value: Bool) { accepts = value }
}
private struct TapRefused: RejectedEventError {}
private actor QueuedDismissalProbe {
    private(set) var requests: [QueuedBlockDismissal] = []
    func accept(_ request: QueuedBlockDismissal) -> Bool { requests.append(request); return true }
}

@Suite("EventQueue: dismissal after durable queueing")
struct EventQueueDismissalTests {
    @Test func doneDismissesAfterQueue() async { await checkPersistedTap(.done) }
    @Test func skippedDismissesAfterQueue() async { await checkPersistedTap(.skipped) }

    @Test func failedDismissesAfterSubmit() async {
        let store = FakeBlockEventStore()
        let probe = PersistedTapProbe()
        let queue = EventQueue(store: store, sender: FakeBlockEventSender(), onPersisted: { event in
            await probe.accept(event, store: store)
        }, log: LogRecorder().log)
        let result = await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .failed,
                                         note: "Example note", at: ny("2026-11-20 10:00"), originalTaskCount: 2)
        #expect(result == .saved)
        #expect(await probe.events.first?.note == "Example note")
        #expect(await probe.events.first?.originalTaskCount == 2)
        #expect(await probe.sawOnlySavedEvents)
    }

    @Test func doneNotWaitingForVault() async {
        let store = FakeBlockEventStore()
        let sender = FakeBlockEventSender(script: [.failure(URLError(.notConnectedToInternet))])
        let probe = PersistedTapProbe()
        let queue = EventQueue(store: store, sender: sender, onPersisted: { event in
            #expect(sender.sentEvents.isEmpty)
            return await probe.accept(event, store: store)
        }, log: LogRecorder().log)
        _ = await queue.markBlock(blockID: "2026-11-20#1", taskText: "Task 1", status: .done,
                                  note: nil, at: ny("2026-11-20 10:00"))
        #expect(await probe.events.count == 1)
        #expect(await queue.pending == 1)
        #expect(await queue.lastProblem == .offline)
    }

    @Test func notSavedDoesNotDismissAndSavingAnotherTapRecoversBoth() async {
        let store = FakeBlockEventStore()
        store.saveError = FakeError.diskFull
        let probe = PersistedTapProbe()
        let queue = EventQueue(store: store, sender: FakeBlockEventSender(), onPersisted: { event in
            await probe.accept(event, store: store)
        }, log: LogRecorder().log)
        #expect(await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .done,
                                     note: nil, at: ny("2026-11-20 10:00")) == .notSaved)
        #expect(await probe.events.isEmpty)
        #expect(await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .skipped,
                                     note: nil, at: ny("2026-11-20 10:01")) == .notSaved)
        #expect(await probe.events.isEmpty)
        store.saveError = nil
        #expect(await queue.enqueue(blockID: "2026-11-20#2", taskText: "Task 2", status: .skipped,
                                     note: nil, at: ny("2026-11-20 10:02")) == .saved)
        #expect(await probe.events.map(\.blockID) == ["2026-11-20#1", "2026-11-20#2"])
        #expect(await probe.events.map(\.status) == [.done, .skipped])
        #expect(await probe.sawOnlySavedEvents)
    }

    @Test func duplicateRetriesOnlyTheOriginalDurableTap() async {
        let store = FakeBlockEventStore()
        store.saveError = FakeError.diskFull
        let probe = PersistedTapProbe()
        let queue = EventQueue(store: store, sender: FakeBlockEventSender(), onPersisted: { event in
            await probe.accept(event, store: store)
        }, log: LogRecorder().log)
        _ = await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .done,
                                note: nil, at: ny("2026-11-20 10:00"), originalTaskCount: 2)
        store.saveError = nil
        #expect(await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .skipped,
                                     note: nil, at: ny("2026-11-20 10:01"), originalTaskCount: 1) == .duplicate)
        #expect(await probe.events.count == 1)
        #expect(await probe.events.first?.status == .done)
        #expect(await probe.events.first?.originalTaskCount == 2)
    }

    @Test func localDismissalFailureDoesNotBlockDeliveryAndCanReplay() async {
        let event = BlockEvent(eventID: UUID(), blockID: "2026-11-20#1", taskText: "Task 1", status: .done,
                               tappedAt: ny("2026-11-20 10:00"), note: nil, originalTaskCount: 2)
        let store = FakeBlockEventStore(events: [event])
        let sender = FakeBlockEventSender(script: [.failure(URLError(.notConnectedToInternet))])
        let probe = PersistedTapProbe()
        await probe.setAccepts(false)
        let queue = EventQueue(store: store, sender: sender, onPersisted: { event in
            await probe.accept(event, store: store)
        }, log: LogRecorder().log)
        await queue.drain()
        #expect(sender.sentEvents.map(\.eventID) == [event.eventID])
        #expect(await queue.dismissalFailed)
        await probe.setAccepts(true)
        await queue.replayPersistedEvents()
        #expect(await probe.events.last?.originalTaskCount == 2)
        let count = await probe.events.count
        await queue.replayPersistedEvents()
        #expect(await probe.events.count == count)
        #expect(await queue.dismissalFailed == false)
    }

    @Test func rejectionShowsInAppNotTracker() async {
        let store = FakeBlockEventStore()
        let sender = FakeBlockEventSender(script: [.failure(TapRefused()), .failure(TapRefused()), .failure(TapRefused())])
        let probe = PersistedTapProbe()
        let queue = EventQueue(store: store, sender: sender, onPersisted: { event in
            await probe.accept(event, store: store)
        }, log: LogRecorder().log)
        var refused = await queue.drops().makeAsyncIterator()
        _ = await queue.markBlock(blockID: "2026-11-20#1", taskText: "Task 1", status: .done,
                                  note: nil, at: ny("2026-11-20 10:00"))
        await queue.drain()
        await queue.drain()
        #expect(await refused.next() == "2026-11-20#1")
        #expect(await queue.heldBack == 1)
        #expect(await probe.events.count == 1)
    }

    @Test func queuedCountMetadataRoundTripsWithoutChangingLegacyEvents() throws {
        let old = BlockEvent(eventID: UUID(), blockID: "2026-11-20#1", taskText: "Task 1", status: .done,
                             tappedAt: ny("2026-11-20 10:00"), note: nil)
        let encoder = JSONEncoder()
        let oldData = try encoder.encode(old)
        let oldObject = try #require(JSONSerialization.jsonObject(with: oldData) as? [String: Any])
        #expect(oldObject["originalTaskCount"] == nil)
        #expect(try JSONDecoder().decode(BlockEvent.self, from: oldData).originalTaskCount == nil)
        let new = BlockEvent(eventID: old.eventID, blockID: old.blockID, taskText: old.taskText, status: old.status,
                             tappedAt: old.tappedAt, note: old.note, originalTaskCount: 2)
        #expect(try JSONDecoder().decode(BlockEvent.self, from: encoder.encode(new)).originalTaskCount == 2)
    }

    @Test func localDismissalRetrySurvivesDeliveryAndRestartWithoutPrivateText() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bridge = TapDismissalBridge(directory: directory, log: LogRecorder().log)
        await bridge.install { _ in false }
        let store = FakeBlockEventStore()
        let queue = EventQueue(store: store, sender: FakeBlockEventSender(script: [.success(())]), onPersisted: { event in
            await bridge.apply(event)
        }, log: LogRecorder().log)
        _ = await queue.markBlock(blockID: "2026-11-20#1", taskText: "Private example task", status: .failed,
                                  note: "Private example note", at: ny("2026-11-20 10:00"), originalTaskCount: 2)
        #expect(await queue.pending == 0) // Vault delivery is independent of a local dismissal error.
        let bytes = try Data(contentsOf: directory.appendingPathComponent(TapDismissalBridge.fileName))
        let text = String(decoding: bytes, as: UTF8.self)
        #expect(!text.contains("Private example"))
        let restored = TapDismissalBridge(directory: directory, log: LogRecorder().log)
        let requests = QueuedDismissalProbe()
        await restored.install { request in await requests.accept(request) }
        await restored.retryPending()
        #expect(await requests.requests.count == 1)
        #expect(await requests.requests.first?.identity.originalTaskCount == 2)
        #expect(await requests.requests.first?.identity.taskDigest == BlockIdentity.digest(of: "Private example task"))
        await restored.retryPending()
        #expect(await requests.requests.count == 1)
        #expect(await restored.hasPending() == false)
    }

    @Test func failedDismissalStagingRetainsQueueEvidenceWithoutBlockingLaterDelivery() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        // A regular file at the directory path makes both ledger staging and retry fail.
        try Data("Blocked directory".utf8).write(to: directory)
        let bridge = TapDismissalBridge(directory: directory, log: LogRecorder().log)
        let requests = QueuedDismissalProbe()
        await bridge.install { request in await requests.accept(request) }
        let store = FakeBlockEventStore()
        let sender = FakeBlockEventSender(script: [.success(()), .success(())])
        let queue = EventQueue(store: store, sender: sender, onPersisted: { event in
            await bridge.apply(event)
        }, log: LogRecorder().log)
        _ = await queue.markBlock(blockID: "2026-11-20#1", taskText: "Task 1", status: .done,
                                  note: nil, at: ny("2026-11-20 10:00"), originalTaskCount: 2)
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1"])
        #expect(await queue.pending == 0)
        #expect(store.stored.map(\.blockID) == ["2026-11-20#1"])
        #expect(await queue.waitingMarks.mapValues(\.status) == ["2026-11-20#1": .done])
        #expect(await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: .skipped,
                                     note: nil, at: ny("2026-11-20 10:01")) == .duplicate)
        _ = await queue.markBlock(blockID: "2026-11-20#2", taskText: "Task 2", status: .skipped,
                                  note: nil, at: ny("2026-11-20 10:02"))
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1", "2026-11-20#2"])
        #expect(store.stored.map(\.status) == [.done, .skipped])
        #expect(await requests.requests.isEmpty)

        try FileManager.default.removeItem(at: directory)
        let restoredBridge = TapDismissalBridge(directory: directory, log: LogRecorder().log)
        await restoredBridge.install { request in await requests.accept(request) }
        let retrySender = FakeBlockEventSender(script: [.success(()), .success(())])
        let restoredQueue = EventQueue(store: store, sender: retrySender, onPersisted: { event in
            await restoredBridge.apply(event)
        }, log: LogRecorder().log)
        await restoredQueue.replayPersistedEvents()
        #expect(await requests.requests.map(\.eventID) == sender.sentEvents.map(\.eventID))
        #expect(await requests.requests.first?.identity.originalTaskCount == 2)
        // A restart can resend the already delivered IDs; the vault's event receipt makes that safe.
        await restoredQueue.drain()
        #expect(retrySender.sentEvents.map(\.eventID) == sender.sentEvents.map(\.eventID))
        #expect(store.stored.isEmpty)
        #expect(await restoredBridge.hasPending() == false)
    }

    @Test func cleanupFailureRetainsDeliveredEvidenceUntilSavingRecovers() async {
        let store = FakeBlockEventStore()
        let probe = PersistedTapProbe()
        await probe.setAccepts(false)
        let queue = EventQueue(store: store, sender: FakeBlockEventSender(script: [.success(())]), onPersisted: { event in
            await probe.accept(event, store: store)
        }, log: LogRecorder().log)
        _ = await queue.markBlock(blockID: "2026-11-20#1", taskText: "Task 1", status: .done,
                                  note: nil, at: ny("2026-11-20 10:00"))
        #expect(store.stored.count == 1)
        store.saveError = FakeError.diskFull
        await probe.setAccepts(true)
        await queue.replayPersistedEvents()
        #expect(await queue.pending == 0)
        #expect(await queue.waitingMarks.mapValues(\.status) == ["2026-11-20#1": .done])
        #expect(store.stored.count == 1)
        store.saveError = nil
        await queue.replayPersistedEvents()
        #expect(store.stored.isEmpty)
        #expect(await queue.waitingMarks.isEmpty)
    }

    private func checkPersistedTap(_ status: TapStatus) async {
        let store = FakeBlockEventStore()
        let sender = FakeBlockEventSender()
        let probe = PersistedTapProbe()
        let queue = EventQueue(store: store, sender: sender, onPersisted: { event in
            await probe.accept(event, store: store)
        }, log: LogRecorder().log)
        let result = await queue.enqueue(blockID: "2026-11-20#1", taskText: "Task 1", status: status,
                                         note: nil, at: ny("2026-11-20 10:00"))
        #expect(result == .saved)
        #expect(await probe.events.map(\.status) == [status])
        #expect(await probe.sawOnlySavedEvents)
        #expect(sender.sentEvents.isEmpty)
    }
}
