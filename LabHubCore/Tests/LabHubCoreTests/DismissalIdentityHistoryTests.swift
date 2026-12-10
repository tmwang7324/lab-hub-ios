import Foundation
import Testing
@testable import LabHubCore

@Suite("Dismissal identities: historical duplicate evidence")
struct DismissalIdentityHistoryTests {
    private let date = "2026-11-20"
    private func identity(row: Int, count: Int?) -> BlockIdentity {
        BlockIdentity(planDate: date, taskText: "Placeholder work", row: row, originalTaskCount: count)
    }

    @Test(arguments: [1, 2])
    func removingADuplicateNeverTransfersTheDismissalToItsSurvivor(row: Int) {
        let saved = identity(row: 1, count: 2)
        let survivor = ResolvedBlock(identity: identity(row: row, count: 1), sameTaskCount: 1)
        #expect(!BlockDismissal.isDismissed(survivor, in: [saved]))
    }

    @Test func originallyUniqueWorkStillMatchesAfterItsRowMoves() {
        let candidate = ResolvedBlock(identity: identity(row: 9, count: 1), sameTaskCount: 1)
        #expect(BlockDismissal.isDismissed(candidate, in: [identity(row: 1, count: 1)]))
    }

    @Test func stableDuplicatesAreDistinguishedByTheirRows() {
        let saved = identity(row: 1, count: 2)
        #expect(BlockDismissal.isDismissed(ResolvedBlock(identity: identity(row: 1, count: 2), sameTaskCount: 2), in: [saved]))
        #expect(!BlockDismissal.isDismissed(ResolvedBlock(identity: identity(row: 2, count: 2), sameTaskCount: 2), in: [saved]))
    }

    @Test func legacyRecordsCannotBypassKnownAmbiguity() {
        let legacy = identity(row: 2, count: nil)
        let known = identity(row: 1, count: 2)
        let survivor = ResolvedBlock(identity: identity(row: 2, count: 1), sameTaskCount: 1)
        #expect(!BlockDismissal.isDismissed(survivor, in: [legacy, known]))
    }

    @Test func metadataDoesNotChangeTheThreeFieldIdentity() {
        let old = identity(row: 1, count: nil)
        let enriched = identity(row: 1, count: 2)
        #expect(old == enriched)
        #expect(Set([old, enriched]).count == 1)
    }

    @Test func legacyThreeFieldRecordsRemainDecodable() throws {
        let old = identity(row: 1, count: nil)
        let bytes = try JSONEncoder().encode(old)
        let json = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(json["original_task_count"] == nil)
        let decoded = try JSONDecoder().decode(BlockIdentity.self, from: bytes)
        #expect(decoded == old)
        #expect(decoded.originalTaskCount == nil)
    }

    @Test func phoneStateCarriesHistoricalTaskCount() throws {
        let state = LiveActivityPhoneState(activity: .dismissed, startedAt: nil, swipeReportable: true,
                                          dismissedBlock: identity(row: 1, count: 2))
        let json = try #require(JSONSerialization.jsonObject(with: state.jsonData()) as? [String: Any])
        let block = try #require(json["dismissed_block"] as? [String: Any])
        #expect(block["original_task_count"] as? Int == 2)
    }

    @Test func rawFeedCaptureCountsRepeatedTaskText() throws {
        let bytes = try Fixture.mutatedBlocks("feed-2026-11-20") { blocks in blocks[1]["task"] = "Task 1" }
        let block = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: bytes))
        #expect(block.identity.originalTaskCount == 2)
    }

    @Test func aStaleLegacySaveCannotEraseDuplicateHistory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppGroupDismissalStore(directory: root)
        try store.save([identity(row: 1, count: nil)])
        try store.save([identity(row: 1, count: 2)])
        try store.save([identity(row: 1, count: nil)])
        let loaded = try store.load()
        #expect(loaded.count == 1)
        #expect(loaded.first?.originalTaskCount == 2)
        let survivor = ResolvedBlock(identity: identity(row: 1, count: 1), sameTaskCount: 1)
        #expect(!BlockDismissal.isDismissed(survivor, in: loaded))
    }
    @Test func conflictingKnownCountsCannotBeErasedByAStaleWriter() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppGroupDismissalStore(directory: root)
        try store.save([identity(row: 1, count: 2)])
        try store.save([identity(row: 1, count: 1)])
        try store.save([identity(row: 1, count: nil)])
        let loaded = try store.load()
        #expect(Set(loaded.compactMap(\.originalTaskCount)) == Set([1, 2]))
        let survivor = ResolvedBlock(identity: identity(row: 1, count: 1), sameTaskCount: 1)
        #expect(!BlockDismissal.isDismissed(survivor, in: loaded))
    }

    @Test(arguments: [0, -1])
    func malformedHistoricalCountsAreNeverReadAsMissingHistory(count: Int) throws {
        let bytes = try JSONEncoder().encode(identity(row: 1, count: count))
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(BlockIdentity.self, from: bytes) }
    }

    @Test func phoneStateEqualityIncludesMetadataEnrichment() {
        let legacy = LiveActivityPhoneState(activity: .dismissed, startedAt: nil, swipeReportable: true,
                                           dismissedBlock: identity(row: 1, count: nil))
        let enriched = LiveActivityPhoneState(activity: .dismissed, startedAt: nil, swipeReportable: true,
                                             dismissedBlock: identity(row: 1, count: 2))
        #expect(legacy != enriched)
        #expect(legacy.dismissedBlock == enriched.dismissedBlock)
    }

    @Test func explicitNewCardinalitySupersedesOlderHistoryUnderTheFileLock() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppGroupDismissalStore(directory: root)
        let stale = try store.record(identity(row: 1, count: 2))
        let current = try store.record(identity(row: 2, count: 1))
        #expect((current.first?.dismissalRevision ?? 0) > (stale.first?.dismissalRevision ?? 0))
        try store.save(stale)
        let loaded = try store.load()
        let candidate = ResolvedBlock(identity: identity(row: 2, count: 1), sameTaskCount: 1)
        #expect(BlockDismissal.isDismissed(candidate, in: loaded))
        #expect(loaded.count == 1)
        #expect(loaded.first?.row == 2)
    }

    @Test func stableDuplicateCardinalityPreservesOtherRowsDismissedInThisRevision() throws {
        let store = FakeDismissalStore()
        _ = try store.record(identity(row: 1, count: 2))
        let saved = try store.record(identity(row: 2, count: 2))
        #expect(Set(saved.map(\.row)) == Set([1, 2]))
        #expect(Set(saved.compactMap(\.dismissalRevision)).count == 1)
        for row in [1, 2] {
            #expect(BlockDismissal.isDismissed(ResolvedBlock(identity: identity(row: row, count: 2), sameTaskCount: 2), in: saved))
        }
    }

    @Test func aRepeatedObservationCannotAdvanceOverANewerDismissal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AppGroupDismissalStore(directory: root)
        let firstID = UUID().uuidString
        let nextID = UUID().uuidString
        let stale = try store.record(identity(row: 1, count: 2), observationID: firstID)
        let current = try store.record(identity(row: 2, count: 1), observationID: nextID)
        try store.save(stale)
        let restarted = AppGroupDismissalStore(directory: root)
        let replayed = try restarted.record(identity(row: 1, count: 99), observationID: firstID)
        #expect(replayed.count == 1)
        #expect(replayed.first?.row == 2)
        #expect(replayed.first?.originalTaskCount == 1)
        #expect(replayed.first?.dismissalRevision == current.first?.dismissalRevision)
        #expect(BlockDismissal.isDismissed(ResolvedBlock(identity: identity(row: 2, count: 1), sameTaskCount: 1), in: replayed))
    }

    @Test func legacyArrayStorageMigratesWithoutLosingDismissals() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let first = identity(row: 1, count: 2)
        try JSONEncoder().encode([first]).write(to: root.appendingPathComponent(AppGroupDismissalStore.fileName))
        let store = AppGroupDismissalStore(directory: root)
        #expect(try store.load() == [first])
        let recorded = try store.record(identity(row: 2, count: 2), observationID: UUID().uuidString)
        #expect(Set(recorded.map(\.row)) == Set([1, 2]))
        #expect(Set(try AppGroupDismissalStore(directory: root).load().map(\.row)) == Set([1, 2]))
    }

}
