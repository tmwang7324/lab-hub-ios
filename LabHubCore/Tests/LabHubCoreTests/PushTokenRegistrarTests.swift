import Foundation
import os
import Testing
@testable import LabHubCore

// Seam 2: push token registration (#19). The registrar writes the device token, the Live Activity tokens
// and the phone state to the vault repo's Actions variables, through a stand-in transport. One group of
// tests per acceptance criterion. Every token here is made up; this repo is public.

// MARK: - Stand-ins

/// Plays GitHub's variables API: PATCH updates a variable that exists (204) or says 404; POST creates (201).
/// `failing` overrides every answer with a status; `offline` makes every call throw.
final class FakeVariablesTransport: VariablesTransport, @unchecked Sendable {
    struct Call: Equatable { let write: VariableWrite; let name: String; let value: String }
    private struct State {
        var existing: Set<String>
        var calls: [Call] = []
        var failing: Int?
        var offline = false
    }
    private let state: OSAllocatedUnfairLock<State>

    init(existing: Set<String> = []) { state = OSAllocatedUnfairLock(initialState: State(existing: existing)) }

    var calls: [Call] { state.withLock { $0.calls } }
    var failing: Int? {
        get { state.withLock { $0.failing } }
        set { state.withLock { $0.failing = newValue } }
    }
    var offline: Bool {
        get { state.withLock { $0.offline } }
        set { state.withLock { $0.offline = newValue } }
    }

    func send(_ write: VariableWrite, name: String, value: String) async throws -> Int {
        try state.withLock {
            $0.calls.append(Call(write: write, name: name, value: value))
            if $0.offline { throw FakeError.offline }
            if let status = $0.failing { return status }
            switch write {
            case .update: return $0.existing.contains(name) ? 204 : 404
            case .create: $0.existing.insert(name); return 201
            }
        }
    }
}

/// Keeps what the registrar remembers in memory.
final class FakeRegisteredValueStore: RegisteredValueStore, @unchecked Sendable {
    private let state: OSAllocatedUnfairLock<[String: String]>
    init(_ initial: [String: String] = [:]) { state = OSAllocatedUnfairLock(initialState: initial) }
    var stored: [String: String] { state.withLock { $0 } }
    func load() -> [String: String] { state.withLock { $0 } }
    func save(_ digests: [String: String]) { state.withLock { $0 = digests } }
}

private struct Rig {
    let registrar: PushTokenRegistrar
    let transport: FakeVariablesTransport
    let memory: FakeRegisteredValueStore
    let recorder: LogRecorder
}

private func rig(existing: Set<String> = [], memory: FakeRegisteredValueStore = FakeRegisteredValueStore()) -> Rig {
    let transport = FakeVariablesTransport(existing: existing)
    let recorder = LogRecorder()
    return Rig(registrar: PushTokenRegistrar(transport: transport, memory: memory, log: recorder.log),
               transport: transport, memory: memory, recorder: recorder)
}

private let tokenBytes = Data([0xAB, 0xCD, 0x01, 0xFF])
private let tokenHex = "abcd01ff"
private let otherBytes = Data([0x11, 0x22, 0x33, 0x44])

// MARK: - Writes each changed value, create or update

@Suite("Push token registrar: writes")
struct PushTokenRegistrarWriteTests {
    @Test("the variable names are the ones the vault's workflows read (#12)")
    func variableNames() {
        #expect(PushVariable.deviceToken.rawValue == "APNS_DEVICE_TOKEN")
        #expect(PushVariable.environment.rawValue == "APNS_ENV")
        #expect(PushVariable.pushToStartToken.rawValue == "LA_PUSH_TO_START_TOKEN")
        #expect(PushVariable.updateToken.rawValue == "LA_UPDATE_TOKEN")
        #expect(PushVariable.phoneState.rawValue == "LA_PHONE_STATE")
        #expect(PushVariable.allCases.count == 5)
    }

    @Test("a variable that exists is updated")
    func updatesAnExistingVariable() async {
        let r = rig(existing: ["APNS_DEVICE_TOKEN"])
        let result = await r.registrar.register(.deviceToken, value: tokenHex)
        #expect(result == .updated)
        #expect(r.transport.calls == [.init(write: .update, name: "APNS_DEVICE_TOKEN", value: tokenHex)])
    }

    @Test("a variable that does not exist yet is created")
    func createsAMissingVariable() async {
        let r = rig()
        let result = await r.registrar.register(.deviceToken, value: tokenHex)
        #expect(result == .created)
        #expect(r.transport.calls == [
            .init(write: .update, name: "APNS_DEVICE_TOKEN", value: tokenHex),
            .init(write: .create, name: "APNS_DEVICE_TOKEN", value: tokenHex),
        ])
    }

    @Test("the device token is written as lowercase hex, with the environment beside it")
    func deviceTokenAndEnvironment() async {
        let r = rig()
        let results = await r.registrar.registerDeviceToken(tokenBytes, environment: .sandbox)
        #expect(results[.deviceToken] == .created)
        #expect(results[.environment] == .created)
        let written = r.transport.calls.filter { $0.write == .create }
        #expect(written.contains(.init(write: .create, name: "APNS_DEVICE_TOKEN", value: tokenHex)))
        #expect(written.contains(.init(write: .create, name: "APNS_ENV", value: "sandbox")))
    }

    @Test("a production build writes the environment production")
    func productionEnvironment() async {
        let r = rig()
        _ = await r.registrar.registerDeviceToken(tokenBytes, environment: .production)
        #expect(r.transport.calls.contains(.init(write: .create, name: "APNS_ENV", value: "production")))
    }

    @Test("the Live Activity push-to-start and update tokens go to their own variables")
    func liveActivityTokens() async {
        let r = rig()
        _ = await r.registrar.registerPushToStartToken(tokenBytes)
        _ = await r.registrar.registerUpdateToken(otherBytes)
        let created = r.transport.calls.filter { $0.write == .create }
        #expect(created == [
            .init(write: .create, name: "LA_PUSH_TO_START_TOKEN", value: tokenHex),
            .init(write: .create, name: "LA_UPDATE_TOKEN", value: "11223344"),
        ])
    }

    @Test("the phone state is written as the JSON the vault Action reads")
    func phoneState() async throws {
        let r = rig()
        let state = LiveActivityPhoneState(activity: .running, startedAt: ny("2026-11-20 10:00"), swipeReportable: true)
        let result = await r.registrar.report(phoneState: state)
        #expect(result == .created)
        let call = try #require(r.transport.calls.last)
        #expect(call.name == "LA_PHONE_STATE")
        #expect(call.value == String(decoding: state.jsonData(), as: UTF8.self))
        #expect(call.value.contains("2026-11-20T10:00:00-05:00"))
    }
}

// MARK: - Unchanged values are not rewritten

@Suite("Push token registrar: unchanged values")
struct PushTokenRegistrarUnchangedTests {
    @Test("the same value twice is written once")
    func sameValueIsNotRewritten() async {
        let r = rig()
        _ = await r.registrar.register(.deviceToken, value: tokenHex)
        let callsAfterFirst = r.transport.calls.count
        let second = await r.registrar.register(.deviceToken, value: tokenHex)
        #expect(second == .unchanged)
        #expect(r.transport.calls.count == callsAfterFirst)
    }

    @Test("a changed value is written again")
    func changedValueIsRewritten() async {
        let r = rig()
        _ = await r.registrar.register(.deviceToken, value: tokenHex)
        let second = await r.registrar.register(.deviceToken, value: "0011")
        #expect(second == .updated)
        #expect(r.transport.calls.last == .init(write: .update, name: "APNS_DEVICE_TOKEN", value: "0011"))
    }

    @Test("a value written before a relaunch is not rewritten by the next launch")
    func rememberedAcrossLaunches() async {
        let memory = FakeRegisteredValueStore()
        let first = rig(memory: memory)
        _ = await first.registrar.register(.deviceToken, value: tokenHex)

        let second = rig(memory: memory)
        let result = await second.registrar.register(.deviceToken, value: tokenHex)
        #expect(result == .unchanged)
        #expect(second.transport.calls.isEmpty)
    }

    @Test("what is remembered is a digest, never the token itself")
    func memoryHoldsNoTokens() async {
        let r = rig()
        _ = await r.registrar.register(.deviceToken, value: tokenHex)
        let remembered = r.memory.stored
        #expect(remembered["APNS_DEVICE_TOKEN"] != nil)
        #expect(!remembered.values.contains(tokenHex))
        #expect(!remembered.values.contains { $0.contains(tokenHex) })
    }

    @Test("an unchanged phone state is not rewritten on every refresh")
    func phoneStateUnchanged() async {
        let r = rig()
        let state = LiveActivityPhoneState(activity: .running, startedAt: ny("2026-11-20 10:00"), swipeReportable: false)
        _ = await r.registrar.report(phoneState: state)
        let count = r.transport.calls.count
        let again = await r.registrar.report(phoneState: state)
        #expect(again == .unchanged)
        #expect(r.transport.calls.count == count)

        let changed = LiveActivityPhoneState(activity: .none, startedAt: nil, swipeReportable: false)
        #expect(await r.registrar.report(phoneState: changed) == .updated)
    }

    @Test("two writes of the same value at once send it once")
    func concurrentWrites() async {
        let r = rig()
        async let a = r.registrar.register(.updateToken, value: tokenHex)
        async let b = r.registrar.register(.updateToken, value: tokenHex)
        let results = await [a, b]
        #expect(r.transport.calls.filter { $0.write == .create }.count == 1)
        #expect(results.contains(.created))
    }
}

// MARK: - Failures: logged with status only

@Suite("Push token registrar: failures")
struct PushTokenRegistrarFailureTests {
    @Test("an HTTP error is a failed result, logged under push with its status")
    func httpErrorLogsStatus() async {
        let r = rig()
        r.transport.failing = 403
        let result = await r.registrar.register(.deviceToken, value: tokenHex)
        #expect(result == .failed(.status(403)))
        let lines = r.recorder.messages(nil, .push)
        #expect(lines.contains { $0.contains("APNS_DEVICE_TOKEN") && $0.contains("403") })
    }

    @Test("a network failure is a failed result, logged under push")
    func networkFailure() async {
        let r = rig()
        r.transport.offline = true
        let result = await r.registrar.register(.deviceToken, value: tokenHex)
        #expect(result == .failed(.network))
        #expect(!r.recorder.messages(.warning, .push).isEmpty)
    }

    @Test("a failed write is tried again with the same value next time")
    func failureIsRetried() async {
        let r = rig()
        r.transport.failing = 500
        _ = await r.registrar.register(.deviceToken, value: tokenHex)
        r.transport.failing = nil
        let retry = await r.registrar.register(.deviceToken, value: tokenHex)
        #expect(retry == .created)
        #expect(r.memory.stored["APNS_DEVICE_TOKEN"] != nil)
    }

    @Test("a create that is refused is a failure and is not remembered")
    func createRefused() async {
        let r = rig()
        r.transport.failing = 404
        let result = await r.registrar.register(.updateToken, value: tokenHex)
        #expect(result == .failed(.status(404)))
        #expect(r.memory.stored.isEmpty)
    }

    @Test("no log line holds a token value or the phone state's contents")
    func neverLogsAValue() async {
        let r = rig()
        _ = await r.registrar.registerDeviceToken(tokenBytes, environment: .sandbox)
        _ = await r.registrar.registerPushToStartToken(otherBytes)
        r.transport.failing = 422
        _ = await r.registrar.registerUpdateToken(Data([0xDE, 0xAD, 0xBE, 0xEF]))
        _ = await r.registrar.report(phoneState: LiveActivityPhoneState(activity: .running, startedAt: ny("2026-11-20 10:00"), swipeReportable: true))
        r.transport.offline = true
        _ = await r.registrar.register(.deviceToken, value: "feedface")

        let all = r.recorder.entries.map(\.message).joined(separator: "\n")
        for secret in [tokenHex, "11223344", "deadbeef", "feedface", "2026-11-20T10:00"] {
            #expect(!all.contains(secret), "a log line holds a value")
        }
        #expect(r.recorder.entries.allSatisfy { $0.category == .push })
        #expect(!r.recorder.entries.isEmpty)
    }
}

// MARK: - The real transport and its request

@Suite("Push token registrar: the GitHub variables request")
struct VariablesRequestTests {
    private let token = "ghp_FAKE_TOKEN_for_tests_0123456789"

    @Test("an update is a PATCH to the variable's own URL")
    func updateRequest() throws {
        let request = VariablesRequest.urlRequest(token: token, write: .update, name: "LA_UPDATE_TOKEN", value: "ab12")
        #expect(request.httpMethod == "PATCH")
        #expect(request.url?.absoluteString == "https://api.github.com/repos/tmwang7324/Obsidian-Notes/actions/variables/LA_UPDATE_TOKEN")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
        let bytes = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: String])
        #expect(body == ["name": "LA_UPDATE_TOKEN", "value": "ab12"])
    }

    @Test("a create is a POST to the variables collection")
    func createRequest() throws {
        let request = VariablesRequest.urlRequest(token: token, write: .create, name: "LA_UPDATE_TOKEN", value: "ab12")
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://api.github.com/repos/tmwang7324/Obsidian-Notes/actions/variables")
        let bytes = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: String])
        #expect(body == ["name": "LA_UPDATE_TOKEN", "value": "ab12"])
    }

    @Test("the transport reads the stored token, sends the request and returns the HTTP status")
    func transportReturnsStatus() async throws {
        let seen = OSAllocatedUnfairLock(initialState: [URLRequest]())
        let (url, session) = StubFeedURLProtocol.register { request in
            seen.withLock { $0.append(request) }
            return (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)!, Data("{}".utf8))
        }
        let host = try #require(url.host)
        let base = try #require(URL(string: "https://\(host)"))
        let transport = URLSessionVariablesTransport(tokenStore: FakeTokenStore(token: token), baseURL: base,
                                                     session: session, log: LogRecorder().log)
        let status = try await transport.send(.update, name: "APNS_ENV", value: "sandbox")
        #expect(status == 404)
        let request = try #require(seen.withLock { $0.first })
        #expect(request.httpMethod == "PATCH")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)")
    }

    @Test("with no stored token nothing is sent and the answer is 401")
    func noTokenIsA401() async throws {
        let sent = OSAllocatedUnfairLock(initialState: 0)
        let (url, session) = StubFeedURLProtocol.register { request in
            sent.withLock { $0 += 1 }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!, Data())
        }
        let host = try #require(url.host)
        let base = try #require(URL(string: "https://\(host)"))
        let transport = URLSessionVariablesTransport(tokenStore: FakeTokenStore(token: nil), baseURL: base,
                                                     session: session, log: LogRecorder().log)
        let status = try await transport.send(.create, name: "APNS_ENV", value: "sandbox")
        #expect(status == 401)
        #expect(sent.withLock { $0 } == 0)
    }

    @Test("a network failure throws, like the feed transport")
    func networkFailureThrows() async throws {
        let (url, session) = StubFeedURLProtocol.register { _ in throw URLError(.notConnectedToInternet) }
        let host = try #require(url.host)
        let base = try #require(URL(string: "https://\(host)"))
        let transport = URLSessionVariablesTransport(tokenStore: FakeTokenStore(token: token), baseURL: base,
                                                     session: session, log: LogRecorder().log)
        await #expect(throws: (any Error).self) { try await transport.send(.update, name: "APNS_ENV", value: "sandbox") }
    }
}

// MARK: - Manual entry

@Suite("Push token registrar: manual entry")
struct PushTokenManualEntryTests {
    @Test("the gh command names the variable and the vault repo")
    func ghCommand() {
        let command = PushVariable.deviceToken.ghCommand(value: tokenHex)
        #expect(command == "gh variable set APNS_DEVICE_TOKEN --repo tmwang7324/Obsidian-Notes --body 'abcd01ff'")
    }

    @Test("without a value the command shows a placeholder to fill in")
    func ghCommandWithoutAValue() {
        #expect(PushVariable.updateToken.ghCommand(value: nil) == "gh variable set LA_UPDATE_TOKEN --repo tmwang7324/Obsidian-Notes --body '<value>'")
    }

    @Test("a value with a quote is escaped for the shell")
    func ghCommandEscapes() {
        let command = PushVariable.phoneState.ghCommand(value: "it's")
        #expect(command.hasSuffix("--body 'it'\\''s'"))
    }

    @Test("hex text of token bytes is lowercase and fixed width")
    func hexText() {
        #expect(PushTokenRegistrar.hex(Data([0x00, 0x0A, 0xFF])) == "000aff")
        #expect(PushTokenRegistrar.hex(Data()) == "")
    }
}

// MARK: - Feed-changed push

@Suite("Push token registrar: feed-changed push")
struct FeedChangedPushTests {
    /// What the vault sends (`feed_changed_push.py`): content-available and a marker.
    private let payload: [AnyHashable: Any] = ["aps": ["content-available": 1], "lab_hub": "feed_changed"]

    @Test("the vault's feed-changed payload asks for the feed-changed push trigger")
    func payloadGivesTheTrigger() {
        #expect(FeedChangedPush.trigger(for: payload) == .feedChangedPush)
    }

    @Test("any other push asks for nothing")
    func otherPushes() {
        #expect(FeedChangedPush.trigger(for: ["aps": ["content-available": 1]]) == nil)
        #expect(FeedChangedPush.trigger(for: ["lab_hub": "something_else"]) == nil)
        #expect(FeedChangedPush.trigger(for: [:]) == nil)
    }

    @Test("a feed-changed push makes the refresh fetch and save the new feed")
    func pushRunsAFetchingRefresh() async throws {
        let feed = try Fixture.data("feed-2026-11-20")
        let old = CachedFeed(body: Data("{}".utf8), fetchedAt: ny("2026-11-20 06:00"), etag: "\"old\"")
        let store = FakeFeedStore(cached: old)
        let transport = FakeFeedTransport(script: [.success(FeedResponse(status: 200, body: feed, etag: "\"new\"", tokenExpiry: nil))])
        let refresher = Refresher(transport: transport, store: store, log: LogRecorder().log)

        let trigger = try #require(FeedChangedPush.trigger(for: payload))
        let outcome = await refresher.refresh(trigger: trigger, at: ny("2026-11-20 10:00"))

        #expect(transport.requestedETags == ["\"old\""])
        #expect(store.stored?.body == feed)
        #expect(outcome.problem == nil)
        if case .inBlock = outcome.moment {} else { Issue.record("expected the new feed's current block") }
    }
}
