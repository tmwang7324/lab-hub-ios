import Foundation
import Testing
@testable import LabHubCore

@Suite("Displayed activity identity snapshots")
struct DisplayedActivitySnapshotTests {
    private let content = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
        end: ny("2026-11-20 10:30"), kind: .work, phase: .block)
    private let original = BlockIdentity(planDate: "2026-11-20", taskText: "Original placeholder task", row: 1)
    private let edited = BlockIdentity(planDate: "2026-11-20", taskText: "Replacement placeholder task", row: 1)

    @Test func unchangedContentRetainsOriginalIdentityAfterCacheEdit() {
        let shown = DisplayedActivitySnapshot(content: content, trustedIdentity: original)
        let staleCallback = shown.observing(content, trustedIdentity: edited)
        #expect(staleCallback.identity == original)
        #expect(staleCallback.identity != edited)
    }

    @Test func originalIdentitySurvivesRelaunchBeforeStaleCallback() throws {
        let shown = DisplayedActivitySnapshot(content: content, trustedIdentity: original)
        let data = try JSONEncoder().encode(["activity-placeholder": shown])
        let restored = try JSONDecoder().decode([String: DisplayedActivitySnapshot].self, from: data)
        let snapshot = try #require(restored["activity-placeholder"])
        #expect(snapshot.observing(content, trustedIdentity: edited).identity == original)
        #expect(!String(decoding: data, as: UTF8.self).contains("placeholder task"))
    }

    @Test func observingUnknownPushContentDoesNotGuessFromCurrentRow() {
        let unknown = DisplayedActivitySnapshot(content: content, trustedIdentity: nil)
        #expect(unknown.observing(content, trustedIdentity: edited).identity == nil)
    }

    @Test func remoteBlockChangeCannotReusePreviousIdentity() {
        let shown = DisplayedActivitySnapshot(content: content, trustedIdentity: original)
        let next = LiveActivityContentState(blockID: "2026-11-20#2", start: ny("2026-11-20 10:40"),
            end: ny("2026-11-20 11:10"), kind: .work, phase: .block)
        let nextIdentity = BlockIdentity(planDate: "2026-11-20", taskText: "Next placeholder task", row: 2)
        #expect(shown.observing(next, trustedIdentity: nil).identity == nil)
        #expect(shown.observing(next, trustedIdentity: nextIdentity).identity == nextIdentity)
    }

    @Test func phaseChangeRetainsSameBlockAssociation() {
        let shown = DisplayedActivitySnapshot(content: content, trustedIdentity: original)
        var waiting = content
        waiting.phase = .waiting
        #expect(shown.observing(waiting, trustedIdentity: edited).identity == original)
    }
}
