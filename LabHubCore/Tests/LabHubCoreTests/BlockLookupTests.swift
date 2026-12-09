import Foundation
import Testing
@testable import LabHubCore

// Ticket #27: the one way a tap finds the task text to send. It reads the real text from the cached feed,
// so a private block still matches by task text in the vault (the screen shows "Busy"; the event does not).

@Suite("BlockLookup")
struct BlockLookupTests {
    @Test("finds a block's task text by its id")
    func findsTheTask() throws {
        let data = try Fixture.data("feed-2026-11-20")
        #expect(BlockLookup.taskText(blockID: "2026-11-20#2", feedData: data) == "Task 2")
        #expect(BlockLookup.taskText(blockID: "2026-11-19#4", feedData: data) == "Break 4")
    }

    @Test("a private block gives its real text, never Busy")
    func privateBlockGivesRealText() throws {
        let data = try Fixture.withPrivateBlock("feed-2026-11-20", id: "2026-11-20#2")
        #expect(BlockLookup.taskText(blockID: "2026-11-20#2", feedData: data) == "Task 2")
    }

    @Test("an unknown block or an undecodable feed gives nil")
    func unknownGivesNil() throws {
        #expect(BlockLookup.taskText(blockID: "2026-11-20#99", feedData: try Fixture.data("feed-2026-11-20")) == nil)
        #expect(BlockLookup.taskText(blockID: "2026-11-20#1", feedData: Data("nope".utf8)) == nil)
    }
}
