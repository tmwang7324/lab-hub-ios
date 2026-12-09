import Foundation
import Testing
@testable import LabHubCore

// Ticket #27: the Event queue's list on disk, in the same container directory as the cached feed.

private func tempDirectory() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "labhub-events-\(UUID().uuidString)", directoryHint: .isDirectory)
}

private func event(_ block: String, _ status: TapStatus = .done, note: String? = nil) -> BlockEvent {
    BlockEvent(eventID: UUID(), blockID: block, taskText: "Task \(block)", status: status, tappedAt: ny("2026-11-20 10:00"), note: note)
}

@Suite("AppGroupEventStore")
struct AppGroupEventStoreTests {
    @Test("events round trip in order, with and without a note")
    func roundTrip() throws {
        let store = AppGroupEventStore(directory: tempDirectory(), log: LogRecorder().log)
        let events = [event("2026-11-20#1"), event("2026-11-20#2", .failed, note: "Example note")]
        try store.save(events)
        #expect(try store.load() == events)
    }

    @Test("a missing file is an empty queue")
    func missingFileIsEmpty() throws {
        let store = AppGroupEventStore(directory: tempDirectory(), log: LogRecorder().log)
        #expect(try store.load().isEmpty)
    }

    @Test("saving an empty list empties the queue")
    func savingEmpty() throws {
        let store = AppGroupEventStore(directory: tempDirectory(), log: LogRecorder().log)
        try store.save([event("2026-11-20#1")])
        try store.save([])
        #expect(try store.load().isEmpty)
    }

    @Test("a corrupt file is moved aside and reads as empty, so the queue can't be stuck on it")
    func corruptFileIsMovedAside() throws {
        let directory = tempDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: AppGroupEventStore.fileName)
        try Data("not json".utf8).write(to: file)
        let recorder = LogRecorder()
        let store = AppGroupEventStore(directory: directory, log: recorder.log)

        #expect(try store.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(FileManager.default.fileExists(atPath: directory.appending(path: AppGroupEventStore.corruptFileName).path))
        #expect(recorder.messages(.warning, .activity).count == 1)
        try store.save([event("2026-11-20#1")])  // writable again
        #expect(try store.load().count == 1)
    }

    @Test("logs never hold the task or the note")
    func logsHoldNoPlanText() throws {
        let recorder = LogRecorder()
        let store = AppGroupEventStore(directory: tempDirectory(), log: recorder.log)
        try store.save([BlockEvent(eventID: UUID(), blockID: "2026-11-20#1", taskText: "Secret task words", status: .failed,
                                   tappedAt: ny("2026-11-20 10:00"), note: "Secret note words")])
        _ = try store.load()
        #expect(recorder.entries.allSatisfy { !$0.message.contains("Secret") })
    }

    @Test("the queue survives a restart through this store")
    func queueSurvivesARestart() async throws {
        let directory = tempDirectory()
        let first = EventQueue(store: AppGroupEventStore(directory: directory, log: LogRecorder().log),
                               sender: FakeBlockEventSender(script: [.failure(FakeError.offline)]), log: LogRecorder().log)
        await first.markBlock(blockID: "2026-11-20#1", taskText: "Task 1", status: .skipped, note: nil, at: ny("2026-11-20 10:00"))

        let sender = FakeBlockEventSender(script: [.success(())])
        let second = EventQueue(store: AppGroupEventStore(directory: directory, log: LogRecorder().log), sender: sender, log: LogRecorder().log)
        #expect(await second.pending == 1)
        await second.drain()
        #expect(sender.sentEvents.map(\.blockID) == ["2026-11-20#1"])
    }
}
