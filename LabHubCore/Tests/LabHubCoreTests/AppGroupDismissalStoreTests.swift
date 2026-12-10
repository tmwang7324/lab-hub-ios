import Foundation
import Testing
@testable import LabHubCore

@Suite("Persistent block dismissals: shared file")
struct AppGroupDismissalStoreTests {
    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    @Test func aNewStoreInstanceRemembersDismissals() throws {
        let root = directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let id = BlockIdentity(planDate: "2026-11-20", taskText: "Task 1", row: 1)
        try AppGroupDismissalStore(directory: root).save([id])
        #expect(try AppGroupDismissalStore(directory: root).load() == [id])
    }

    @Test func aStaleWriterDoesNotEraseAnotherProcessDismissal() throws {
        let root = directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppGroupDismissalStore(directory: root)
        let intent = AppGroupDismissalStore(directory: root)
        #expect(try app.load().isEmpty)
        let first = BlockIdentity(planDate: "2026-11-20", taskText: "Task 1", row: 1)
        let second = BlockIdentity(planDate: "2026-11-20", taskText: "Task 2", row: 2)
        try intent.save([first])
        try app.save([second])
        #expect(Set(try app.load()) == Set([first, second]))
    }

    @Test func corruptDismissalsAreMovedAsideAndReadAsEmpty() throws {
        let root = directory()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent(AppGroupDismissalStore.fileName)
        let bytes = Data("unreadable dismissal list".utf8)
        try bytes.write(to: file)
        let store = AppGroupDismissalStore(directory: root)
        #expect(try store.load().isEmpty)
        #expect(try Data(contentsOf: root.appendingPathComponent(AppGroupDismissalStore.corruptFileName)) == bytes)
        let id = BlockIdentity(planDate: "2026-11-20", taskText: "Task 1", row: 1)
        try store.save([id])
        #expect(try store.load() == [id])
    }

    @Test func storedIdentitiesNeverContainTaskText() throws {
        let root = directory()
        defer { try? FileManager.default.removeItem(at: root) }
        let id = BlockIdentity(planDate: "2026-11-20", taskText: "Private placeholder task", row: 1)
        try AppGroupDismissalStore(directory: root).save([id])
        let bytes = try Data(contentsOf: root.appendingPathComponent(AppGroupDismissalStore.fileName))
        #expect(!String(decoding: bytes, as: UTF8.self).contains("Private placeholder"))
    }
}
