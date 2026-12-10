import Foundation
import Testing
@testable import LabHubCore

@Suite("Live Activity taps: rendered identity")
struct RenderedBlockTapIdentityTests {
    @Test("an old button cannot mark the replacement task now occupying its row")
    func renderedTaskCannotRedirectToReplacement() throws {
        let feed = try Fixture.data("feed-2026-11-20")
        let shown = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: feed))
        let changed = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#1") {
            $0["task"] = "Replacement placeholder"
        }
        #expect(BlockLookup.tapTarget(expectedIdentity: shown.identity, feedData: changed) == nil)
        #expect(BlockLookup.tapTarget(expectedIdentity: shown.identity, feedData: feed)?.taskText == "Task 1")
    }

    @Test("a unique displayed task follows its row without marking a replacement")
    func uniqueTaskCanMoveRows() throws {
        let feed = try Fixture.data("feed-2026-11-20")
        let shown = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: feed))
        let moved = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#1") { $0["row"] = 7 }
        let target = try #require(BlockLookup.tapTarget(expectedIdentity: shown.identity, feedData: moved))
        #expect(target.taskText == "Task 1")
        #expect(target.sameTaskCount == 1)
    }

    @Test("private buttons retain the real task digest rather than Busy")
    func privateTapUsesRenderedRealIdentity() throws {
        let feed = try Fixture.withPrivateBlock("feed-2026-11-20", id: "2026-11-20#1")
        let shown = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: feed))
        let target = try #require(BlockLookup.tapTarget(expectedIdentity: shown.identity, feedData: feed))
        #expect(target.taskText == "Task 1")
        #expect(shown.identity.taskDigest != BlockIdentity.digest(of: "Busy"))
    }

    @Test("a duplicate cannot be guessed after its original row moves")
    func movedDuplicateCannotRedirectButton() throws {
        let duplicated = try Fixture.mutatedBlocks("feed-2026-11-20") { $0[1]["task"] = "Task 1" }
        let shown = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: duplicated))
        #expect(shown.sameTaskCount == 2)
        let moved = try Fixture.edited(duplicated) { object in
            var plans = object["plans"] as! [[String: Any]]
            var blocks = plans[plans.count - 1]["blocks"] as! [[String: Any]]
            blocks[0]["row"] = 7
            plans[plans.count - 1]["blocks"] = blocks
            object["plans"] = plans
        }
        #expect(BlockLookup.tapTarget(expectedIdentity: shown.identity, feedData: moved) == nil)
    }

    @Test("deleting a duplicate cannot redirect a displayed button to the survivor")
    func removedDuplicateDoesNotMarkSurvivor() throws {
        let duplicated = try Fixture.mutatedBlocks("feed-2026-11-20") { $0[1]["task"] = "Task 1" }
        let shown = try #require(BlockDismissal.resolve(blockID: "2026-11-20#1", feedData: duplicated))
        let removed = try Fixture.edited(duplicated) { object in
            var plans = object["plans"] as! [[String: Any]]
            var blocks = plans[plans.count - 1]["blocks"] as! [[String: Any]]
            blocks.removeFirst()
            plans[plans.count - 1]["blocks"] = blocks
            object["plans"] = plans
        }
        #expect(BlockLookup.tapTarget(expectedIdentity: shown.identity, feedData: removed) == nil)
    }

    @Test("an identity cannot cross plan dates or use an unreadable feed")
    func planDateAndReadableFeedAreRequired() throws {
        let feed = try Fixture.data("feed-2026-11-20")
        let wrongDate = BlockIdentity(planDate: "2026-11-21", taskText: "Task 1", row: 1, originalTaskCount: 1)
        #expect(BlockLookup.tapTarget(expectedIdentity: wrongDate, feedData: feed) == nil)
        #expect(BlockLookup.tapTarget(expectedIdentity: wrongDate, feedData: Data("invalid".utf8)) == nil)
    }
}
