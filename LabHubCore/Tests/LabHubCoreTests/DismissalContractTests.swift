import Foundation
import Testing
@testable import LabHubCore

@Suite("Contract: block identity and dismissal")
struct DismissalContractTests {
    @Test func identityDigestIsStable() {
        let a = BlockIdentity(planDate: "2026-12-09", taskText: "Write the spec", row: 2)
        let b = BlockIdentity(planDate: "2026-12-09", taskText: "  Write the spec\n", row: 2)
        #expect(a == b)
        #expect(a.taskDigest.count == 64)
        #expect(a.taskDigest != BlockIdentity.digest(of: "Write the specs"))
    }

    @Test func identityNeverHoldsTaskText() throws {
        let id = BlockIdentity(planDate: "2026-12-09", taskText: "Secret task words", row: 1)
        let json = String(decoding: try JSONEncoder().encode(id), as: UTF8.self)
        #expect(!json.contains("Secret"))
        #expect(json.contains("task_digest"))
        #expect(try JSONDecoder().decode(BlockIdentity.self, from: Data(json.utf8)) == id)
    }

    @Test func phoneStateEncodesDismissedBlock() throws {
        let id = BlockIdentity(planDate: "2026-12-09", taskText: "Task", row: 3)
        let state = LiveActivityPhoneState(activity: .dismissed, startedAt: nil, swipeReportable: true, dismissedBlock: id)
        let object = try #require(JSONSerialization.jsonObject(with: state.jsonData()) as? [String: Any])
        let block = try #require(object["dismissed_block"] as? [String: Any])
        #expect(block["plan_date"] as? String == "2026-12-09")
        #expect(block["task_digest"] as? String == id.taskDigest)
        #expect(block["row"] as? Int == 3)
    }

    @Test func phoneStateWithoutDismissalUnchanged() throws {
        let state = LiveActivityPhoneState(activity: .none, startedAt: nil, swipeReportable: false)
        let object = try #require(JSONSerialization.jsonObject(with: state.jsonData()) as? [String: Any])
        #expect(object["dismissed_block"] == nil)
        #expect(Set(object.keys) == ["activity", "started_at", "swipe_reportable"])
    }

    @Test func fakeStoreRecordsCalls() throws {
        let store = FakeDismissalStore()
        let id = BlockIdentity(planDate: "2026-12-09", taskText: "T", row: 1)
        try store.save([id])
        #expect(try store.load() == [id])
        #expect(store.calls == [.save([id]), .load])
    }
}
