import Foundation
import Testing
@testable import LabHubCore

// The vault's scheduled Action (live_activity_tick.py) picks the current or next block by time, in Python.
// It must pick the same block Moment.resolve does, so both are tested against one cases file. An identical
// copy lives in the vault at .github/scripts/fixtures/block-choice-cases.json.

@Suite("Block choice agrees with the vault's Action")
struct BlockChoiceCasesTests {
    struct Case: Decodable, CustomTestStringConvertible, Sendable {
        let fixture: String
        let at: String
        let phase: String
        let blockID: String?

        enum CodingKeys: String, CodingKey { case fixture, at, phase, blockID = "block_id" }
        var testDescription: String { "\(fixture) at \(at)" }
    }

    static let cases: [Case] = {
        struct File: Decodable { let cases: [Case] }
        // A failure here shows up as a suite with no arguments, which `casesAreLoaded` catches.
        guard let data = try? Fixture.data("block-choice-cases"),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.cases
    }()

    @Test("the cases file is there and not empty")
    func casesAreLoaded() {
        #expect(Self.cases.count >= 10)
    }

    @Test("Moment.resolve picks the case's block", arguments: cases)
    func momentMatchesCase(_ testCase: Case) throws {
        let instant = try #require(ISO8601DateFormatter().date(from: testCase.at))
        let moment = try Moment.resolve(feedData: Fixture.data(testCase.fixture), at: instant, log: LogRecorder().log)

        let (phase, blockID): (String, String?) = switch moment {
        case .inBlock(_, let id, _, _, _), .inBreak(_, let id, _, _, _): ("block", id)
        case .waiting(_, let id, _, _, _): ("waiting", id)
        case .nothingLeft: ("nothing_left", nil)
        case .cantRefresh: ("cant_refresh", nil)
        }
        #expect(phase == testCase.phase)
        #expect(blockID == testCase.blockID)
    }
}
