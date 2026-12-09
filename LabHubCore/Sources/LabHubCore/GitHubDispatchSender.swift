// Sends a Block event to the vault: one `workflow_dispatch` of log-block.yml, then waits for that run to
// finish (ADR 0005).
//
// Why wait: GitHub keeps at most one pending run per concurrency group and cancels older pending ones, and
// a dispatch answers 204 before anything runs. Returning at the 204 would let the queue send the next event
// at once, and the middle event of a burst could be cancelled with nobody the wiser. So `send` returns only
// when the vault's run has finished successfully. Resending is always safe: the vault skips an `Event-Id`
// it already has.
//
// The run is found by its name and its time: the vault names each run "Log block <event id>" (`run-name` in
// log-block.yml), so the newest run with this event's id that was created after this dispatch started is
// this event's run. A run of another event, or one started by hand, never matches.
//
// Needs the token's Actions permission (read and write). Logs hold block ids and statuses only: never the
// token, the task or the note.

import Foundation

/// The one place that knows the dispatch and run-list request shapes.
public enum DispatchRequest {
    public static let workflow = "log-block.yml"
    public static let defaultBaseURL = URL(string: "https://api.github.com")!

    static func dispatch(token: String, event: BlockEvent, baseURL: URL) -> URLRequest {
        var request = base(token: token, path: "actions/workflows/\(workflow)/dispatches", baseURL: baseURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let inputs: [String: String] = [
            "event_id": event.eventID.uuidString.lowercased(),
            "block_id": event.blockID,
            "task_text": event.taskText,
            "status": event.status.rawValue,
            "tapped_at": ISO8601DateFormatter().string(from: event.tappedAt),
            "note": event.note ?? "",
        ]
        // Safe: a dictionary of strings always serialises.
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["ref": "main", "inputs": inputs], options: [.sortedKeys])
        return request
    }

    static func runs(token: String, baseURL: URL) -> URLRequest {
        var request = base(token: token, path: "actions/workflows/\(workflow)/runs", baseURL: baseURL)
        var parts = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "event", value: "workflow_dispatch"), URLQueryItem(name: "per_page", value: "10")]
        request.url = parts.url
        return request
    }

    private static func base(token: String, path: String, baseURL: URL) -> URLRequest {
        let url = baseURL.appending(path: "repos/\(VariablesRequest.repository)/\(path)")
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        return request
    }
}

/// The vault refused the event: its run failed, or GitHub rejected the inputs. The queue gives up on an
/// event that is refused `EventQueue.maxRefusals` times.
public struct EventRefused: RejectedEventError, Equatable {
    public let reason: String
}

/// Everything else that can go wrong. The event is kept and sent again.
public enum DispatchError: Error, Equatable, Sendable {
    case noToken
    /// The dispatch or the run list answered with this status.
    case http(Int)
    /// No run of this dispatch showed up in the run list in time.
    case runNotFound
    /// The run was cancelled (for example by GitHub's concurrency rule).
    case runCancelled
    /// The run ended without succeeding or clearly failing (timed out, startup failure, skipped). Sent again.
    case runEnded(String)
    /// The run didn't finish in time.
    case runTimedOut
}

/// How long and how often to look. The clock and the sleep are injected so tests run instantly.
public struct DispatchTiming: Sendable {
    public var pollInterval: Duration
    public var findRunWithin: Duration
    public var finishWithin: Duration
    /// Allowance for the phone's clock being a little off GitHub's, in seconds. The run is also matched by
    /// its name, so this only has to keep an earlier run of the same event from being taken for this one.
    public var clockAllowance: TimeInterval
    public var sleep: @Sendable (Duration) async throws -> Void
    public var now: @Sendable () -> Date

    public init(pollInterval: Duration = .seconds(3), findRunWithin: Duration = .seconds(30),
                finishWithin: Duration = .seconds(180), clockAllowance: TimeInterval = 10,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.pollInterval = pollInterval
        self.findRunWithin = findRunWithin
        self.finishWithin = finishWithin
        self.clockAllowance = clockAllowance
        self.sleep = sleep
        self.now = now
    }
}

public struct GitHubDispatchSender: BlockEventSender {
    private let tokenProvider: @Sendable () async throws -> String?
    private let baseURL: URL
    private let session: URLSession
    private let timing: DispatchTiming
    private let log: LabHubLog

    public init(tokenStore: any TokenStore, baseURL: URL = DispatchRequest.defaultBaseURL,
                session: URLSession = URLSession(configuration: .ephemeral), timing: DispatchTiming = DispatchTiming(),
                log: LabHubLog = .shared) {
        self.tokenProvider = { try await tokenStore.read() }
        self.baseURL = baseURL
        self.session = session
        self.timing = timing
        self.log = log
    }

    public func send(_ event: BlockEvent) async throws {
        guard let token = try await tokenProvider(), !token.isEmpty else {
            log.warning(.network, "block \(event.blockID) not sent: no token is stored")
            throw DispatchError.noToken
        }
        let dispatchedAt = timing.now()
        let status = try await statusCode(of: DispatchRequest.dispatch(token: token, event: event, baseURL: baseURL))
        log.info(.network, "dispatch for block \(event.blockID) (\(event.status.rawValue)) answered \(status)")
        guard status == 204 else {
            if status == 422 { throw EventRefused(reason: "dispatch answered 422") }
            throw DispatchError.http(status)
        }
        try await waitForRun(token: token, since: dispatchedAt.addingTimeInterval(-timing.clockAllowance),
                             eventID: event.eventID.uuidString.lowercased(), blockID: event.blockID)
    }

    // MARK: - Waiting for the run

    private struct RunList: Decodable {
        struct Run: Decodable {
            let status: String
            let conclusion: String?
            let createdAt: Date
            let displayTitle: String?
            enum CodingKeys: String, CodingKey { case status, conclusion, createdAt = "created_at", displayTitle = "display_title" }
        }
        let workflowRuns: [Run]
        enum CodingKeys: String, CodingKey { case workflowRuns = "workflow_runs" }
    }

    /// How many run-list requests in a row may fail before the wait gives up. The dispatch already happened,
    /// so a blip must not make the queue dispatch the event again.
    private static let maxPollFailures = 3

    private func waitForRun(token: String, since: Date, eventID: String, blockID: String) async throws {
        let started = timing.now()
        let findBy = started.addingTimeInterval(seconds(timing.findRunWithin))
        let finishBy = started.addingTimeInterval(seconds(timing.finishWithin))
        var failures = 0
        while true {
            let run: RunList.Run?
            do {
                run = try await newestRun(token: token, since: since, eventID: eventID)
                failures = 0
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                failures += 1
                log.warning(.network, "run list for block \(blockID) failed (\(type(of: error))); \(failures) in a row")
                if failures >= Self.maxPollFailures { throw error }
                try await timing.sleep(timing.pollInterval)
                continue
            }
            if let run {
                if run.status == "completed" {
                    switch run.conclusion {
                    case "success":
                        log.info(.network, "run for block \(blockID) finished: success")
                        return
                    case "cancelled":
                        log.warning(.network, "run for block \(blockID) was cancelled")
                        throw DispatchError.runCancelled
                    case "failure":
                        log.error(.network, "run for block \(blockID) finished: failure")
                        throw EventRefused(reason: "failure")
                    default:
                        // Timed out, startup failure, skipped...: the vault never said no, so try again.
                        log.warning(.network, "run for block \(blockID) ended: \(run.conclusion ?? "no conclusion")")
                        throw DispatchError.runEnded(run.conclusion ?? "none")
                    }
                }
                if timing.now() >= finishBy {
                    log.warning(.network, "run for block \(blockID) is still \(run.status) after the wait")
                    throw DispatchError.runTimedOut
                }
            } else if timing.now() >= findBy {
                log.warning(.network, "no run appeared for block \(blockID)")
                throw DispatchError.runNotFound
            }
            try await timing.sleep(timing.pollInterval)
        }
    }

    private func newestRun(token: String, since: Date, eventID: String) async throws -> RunList.Run? {
        let request = DispatchRequest.runs(token: token, baseURL: baseURL)
        let (data, response) = try await perform(request)
        guard response.statusCode == 200 else { throw DispatchError.http(response.statusCode) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let list = try decoder.decode(RunList.self, from: data)
        return list.workflowRuns
            .filter { $0.createdAt >= since && ($0.displayTitle ?? "").lowercased().contains(eventID) }
            .max { $0.createdAt < $1.createdAt }
    }

    // MARK: - Network

    private func statusCode(of request: URLRequest) async throws -> Int {
        try await perform(request).1.statusCode
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    private func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
    }
}
