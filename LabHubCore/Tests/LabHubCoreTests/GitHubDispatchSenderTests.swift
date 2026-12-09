import Foundation
import os
import Testing
@testable import LabHubCore

// Ticket #27: the sender posts one workflow_dispatch of the vault's log-block workflow, then waits for that
// run to finish, because GitHub keeps only one pending run per workflow group and would cancel the middle
// one of a burst. Success means the vault has the event; a run the vault refuses is `EventRefused`.

private let fakeToken = "ghp_FAKE_TOKEN_for_tests_0123456789"

private func reply(_ request: URLRequest, status: Int, body: String = "") -> (HTTPURLResponse, Data) {
    (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!, Data(body.utf8))
}

private func iso(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }

private func bodyData(_ request: URLRequest) -> Data? {
    if let body = request.httpBody { return body }
    guard let stream = request.httpBodyStream else { return nil }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let n = stream.read(&buffer, maxLength: buffer.count)
        if n <= 0 { break }
        data.append(buffer, count: n)
    }
    return data
}

/// A GitHub stand-in: answers the dispatch, then lists runs from a script, on a fake clock.
private final class FakeGitHub: @unchecked Sendable {
    struct State {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        var dispatchStatus = 204
        var dispatchedAt: Date?
        var runScript: [(status: String, conclusion: String?)] = []  // one answer per poll; the last repeats
        var runCreatedOffset: TimeInterval = 2                         // run created this long after the dispatch
        var polls = 0
        var sleeps = 0
        var requests: [URLRequest] = []
        var dispatchBody: Data?
        var dispatchedEventID = ""
        var runsStatus = 200
        var failFirstPolls = 0
        var strayRun = false  // also list a finished run of ANOTHER event, created after the dispatch
    }
    let state = OSAllocatedUnfairLock(initialState: State())

    var now: Date { state.withLock { $0.now } }

    func handle(_ request: URLRequest) -> (HTTPURLResponse, Data) {
        state.withLock { $0.requests.append(request) }
        if request.httpMethod == "POST" {
            let body = bodyData(request)
            return state.withLock { s in
                s.dispatchBody = body
                if let body, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                   let inputs = json["inputs"] as? [String: String] { s.dispatchedEventID = inputs["event_id"] ?? "" }
                s.dispatchedAt = s.now
                return reply(request, status: s.dispatchStatus)
            }
        }
        return state.withLock { s in
            s.polls += 1
            if s.runsStatus != 200 || s.polls <= s.failFirstPolls { return reply(request, status: s.runsStatus == 200 ? 500 : s.runsStatus) }
            guard let at = s.dispatchedAt, !s.runScript.isEmpty else { return reply(request, status: 200, body: #"{"workflow_runs":[]}"#) }
            let answer = s.runScript[min(s.polls - 1 - s.failFirstPolls, s.runScript.count - 1)]
            let conclusion = answer.conclusion.map { "\"\($0)\"" } ?? "null"
            let old = #"{"id":1,"status":"completed","conclusion":"success","display_title":"Log block 00000000-0000-0000-0000-000000000001","created_at":"\#(iso(at.addingTimeInterval(-40)))"}"#
            let mine = #"{"id":2,"status":"\#(answer.status)","conclusion":\#(conclusion),"display_title":"Log block \#(s.dispatchedEventID)","created_at":"\#(iso(at.addingTimeInterval(s.runCreatedOffset)))"}"#
            let stray = #"{"id":3,"status":"completed","conclusion":"success","display_title":"Log block 00000000-0000-0000-0000-000000000002","created_at":"\#(iso(at.addingTimeInterval(s.runCreatedOffset + 1)))"}"#
            return reply(request, status: 200, body: #"{"workflow_runs":[\#(s.strayRun ? stray + "," : "")\#(mine),\#(old)]}"#)
        }
    }

    func sender(token: String? = fakeToken, tokenStore: FakeTokenStore? = nil, log: LabHubLog = LogRecorder().log) -> GitHubDispatchSender {
        let (url, session) = StubFeedURLProtocol.register { self.handle($0) }
        let timing = DispatchTiming(
            pollInterval: .seconds(3), findRunWithin: .seconds(30), finishWithin: .seconds(180),
            sleep: { [self] duration in
                state.withLock { $0.sleeps += 1; $0.now = $0.now.addingTimeInterval(Double(duration.components.seconds)) }
            },
            now: { [self] in now })
        return GitHubDispatchSender(tokenStore: tokenStore ?? FakeTokenStore(token: token), baseURL: URL(string: "https://\(url.host!)")!,
                                    session: session, timing: timing, log: log)
    }
}

private let sample = BlockEvent(eventID: UUID(uuidString: "12345678-1234-1234-1234-123456789ABC")!, blockID: "2026-11-20#2",
                                taskText: "Placeholder task", status: .failed, tappedAt: ny("2026-11-20 10:00"), note: "Example note")

@Suite("GitHubDispatchSender")
struct GitHubDispatchSenderTests {
    @Test("posts the inputs to the dispatch URL; 204 and a finished run succeed")
    func postsTheInputs() async throws {
        let github = FakeGitHub()
        github.state.withLock { $0.runScript = [("completed", "success")] }
        try await github.sender().send(sample)

        let post = try #require(github.state.withLock { $0.requests.first })
        #expect(post.httpMethod == "POST")
        #expect(post.url?.path == "/repos/tmwang7324/Obsidian-Notes/actions/workflows/log-block.yml/dispatches")
        #expect(post.value(forHTTPHeaderField: "Authorization") == "Bearer \(fakeToken)")
        #expect(post.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
        let body = try #require(github.state.withLock { $0.dispatchBody })
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(json["ref"] as? String == "main")
        let inputs = try #require(json["inputs"] as? [String: String])
        #expect(inputs == [
            "event_id": "12345678-1234-1234-1234-123456789abc", "block_id": "2026-11-20#2", "task_text": "Placeholder task",
            "status": "failed", "tapped_at": "2026-11-20T15:00:00Z", "note": "Example note",
        ])
    }

    @Test("an event with no note sends an empty note input")
    func emptyNote() async throws {
        let github = FakeGitHub()
        github.state.withLock { $0.runScript = [("completed", "success")] }
        let event = BlockEvent(eventID: sample.eventID, blockID: sample.blockID, taskText: sample.taskText, status: .done,
                               tappedAt: sample.tappedAt, note: nil)
        try await github.sender().send(event)
        let body = try #require(github.state.withLock { $0.dispatchBody })
        let inputs = try #require((try JSONSerialization.jsonObject(with: body) as? [String: Any])?["inputs"] as? [String: String])
        #expect(inputs["note"] == "")
    }

    @Test("waits for the run to finish before it reports success")
    func waitsForTheRun() async throws {
        let github = FakeGitHub()
        github.state.withLock { $0.runScript = [("queued", nil), ("in_progress", nil), ("in_progress", nil), ("completed", "success")] }
        try await github.sender().send(sample)
        #expect(github.state.withLock { $0.polls } == 4)
        #expect(github.state.withLock { $0.sleeps } == 3)
    }

    @Test("a run the vault failed is a refused event")
    func failedRunIsRefused() async {
        let github = FakeGitHub()
        github.state.withLock { $0.runScript = [("completed", "failure")] }
        await #expect(throws: EventRefused.self) { try await github.sender().send(sample) }
        #expect((EventRefused(reason: "failure") as Error) is RejectedEventError)
    }

    @Test("a run that timed out or was skipped is not a refusal either")
    func otherConclusionsAreTransient() async {
        for conclusion in ["timed_out", "startup_failure", "skipped", "neutral", "action_required"] {
            let github = FakeGitHub()
            github.state.withLock { $0.runScript = [("completed", conclusion)] }
            do {
                try await github.sender().send(sample)
                Issue.record("expected a throw for \(conclusion)")
            } catch {
                #expect(error as? DispatchError == .runEnded(conclusion))
                #expect(!(error is RejectedEventError))
            }
        }
    }

    @Test("a finished run of another event is never taken for this one")
    func otherEventsRunIsIgnored() async throws {
        let github = FakeGitHub()
        github.state.withLock { $0.strayRun = true; $0.runScript = [("in_progress", nil), ("completed", "success")] }
        try await github.sender().send(sample)
        #expect(github.state.withLock { $0.polls } == 2)  // it waited for its own run; the stray success would have ended it at once
    }

    @Test("a failed poll does not make the sender dispatch again, up to three in a row")
    func pollBlipsAreTolerated() async throws {
        let github = FakeGitHub()
        github.state.withLock { $0.failFirstPolls = 2; $0.runScript = [("completed", "success")] }
        try await github.sender().send(sample)
        #expect(github.state.withLock { $0.requests.filter { $0.httpMethod == "POST" }.count } == 1)
        #expect(github.state.withLock { $0.polls } == 3)

        let down = FakeGitHub()
        down.state.withLock { $0.failFirstPolls = 5; $0.runScript = [("completed", "success")] }
        do {
            try await down.sender().send(sample)
            Issue.record("expected a throw")
        } catch {
            #expect(error as? DispatchError == .http(500))
        }
    }

    @Test("a cancelled run is not a refusal, so the event is sent again")
    func cancelledRunIsTransient() async {
        let github = FakeGitHub()
        github.state.withLock { $0.runScript = [("completed", "cancelled")] }
        do {
            try await github.sender().send(sample)
            Issue.record("expected a throw")
        } catch {
            #expect(error as? DispatchError == .runCancelled)
            #expect(!(error is RejectedEventError))
        }
    }

    @Test("a dispatch GitHub rejects as unprocessable is refused; other statuses are not")
    func dispatchStatuses() async {
        let refused = FakeGitHub()
        refused.state.withLock { $0.dispatchStatus = 422 }
        await #expect(throws: EventRefused.self) { try await refused.sender().send(sample) }

        for status in [401, 403, 404, 500] {
            let github = FakeGitHub()
            github.state.withLock { $0.dispatchStatus = status }
            do {
                try await github.sender().send(sample)
                Issue.record("expected a throw for \(status)")
            } catch {
                #expect(error as? DispatchError == .http(status))
                #expect(github.state.withLock { $0.polls } == 0)
            }
        }
    }

    @Test("no run appearing within 30 seconds is a transient failure")
    func noRunAppears() async {
        let github = FakeGitHub()  // an empty script: the list never holds a run of ours
        do {
            try await github.sender().send(sample)
            Issue.record("expected a throw")
        } catch {
            #expect(error as? DispatchError == .runNotFound)
            #expect(github.state.withLock { $0.polls } > 1)
        }
    }

    @Test("a run that never finishes is a transient failure after three minutes")
    func runNeverFinishes() async {
        let github = FakeGitHub()
        github.state.withLock { $0.runScript = [("in_progress", nil)] }
        do {
            try await github.sender().send(sample)
            Issue.record("expected a throw")
        } catch {
            #expect(error as? DispatchError == .runTimedOut)
        }
    }

    @Test("a finished run from before the dispatch is not mistaken for this event's run")
    func ignoresEarlierRuns() async {
        let github = FakeGitHub()
        // The script offers only a run created 20 seconds before the dispatch (outside the clock allowance).
        github.state.withLock { $0.runScript = [("completed", "success")]; $0.runCreatedOffset = -20 }
        do {
            try await github.sender().send(sample)
            Issue.record("expected a throw")
        } catch {
            #expect(error as? DispatchError == .runNotFound)
        }
    }

    @Test("with no token nothing is sent")
    func noToken() async {
        let github = FakeGitHub()
        do {
            try await github.sender(token: nil).send(sample)
            Issue.record("expected a throw")
        } catch {
            #expect(error as? DispatchError == .noToken)
            #expect(github.state.withLock { $0.requests.isEmpty })
        }
    }

    @Test("a failing run list is a transient failure")
    func runListFails() async {
        let github = FakeGitHub()
        github.state.withLock { $0.runsStatus = 500 }
        do {
            try await github.sender().send(sample)
            Issue.record("expected a throw")
        } catch {
            #expect(error as? DispatchError == .http(500))
        }
    }

    @Test("logs never hold the token, the task or the note")
    func logsHoldNoSecrets() async throws {
        let recorder = LogRecorder()
        let github = FakeGitHub()
        github.state.withLock { $0.runScript = [("completed", "success")] }
        let event = BlockEvent(eventID: UUID(), blockID: "2026-11-20#2", taskText: "Secret task words", status: .failed,
                               tappedAt: sample.tappedAt, note: "Secret note words")
        try await github.sender(log: recorder.log).send(event)
        #expect(!recorder.entries.isEmpty)
        #expect(recorder.entries.allSatisfy { !$0.message.contains("Secret") && !$0.message.contains(fakeToken) })
    }
}
