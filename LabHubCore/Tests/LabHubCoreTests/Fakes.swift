import Foundation
import os
@testable import LabHubCore

// In-memory stand-ins for every protocol in Contracts.swift. Each one records every call, in order,
// so a test can check which call was made. Later tickets may add to these (add only); the app-core
// tests and the app target's previews use them in place of the network, disk, Keychain and ActivityKit.

enum FakeError: Error, Equatable {
    case offline
    case diskFull
    case keychainLocked
    case activityRefused
    case scriptExhausted
}

/// Answers `fetch` from a script, one entry per call, and records the ETag each request carried.
final class FakeFeedTransport: FeedTransport, @unchecked Sendable {
    private struct State {
        var script: [Result<FeedResponse, Error>]
        var requestedETags: [String?] = []
    }
    private let state: OSAllocatedUnfairLock<State>

    init(script: [Result<FeedResponse, Error>] = []) {
        state = OSAllocatedUnfairLock(initialState: State(script: script))
    }

    /// The ETag of each request, in order (`nil` when the request carried none).
    var requestedETags: [String?] { state.withLock { $0.requestedETags } }

    /// Adds answers to the end of the script.
    func enqueue(_ results: Result<FeedResponse, Error>...) { state.withLock { $0.script.append(contentsOf: results) } }

    func fetch(etag: String?) async throws -> FeedResponse {
        let next: Result<FeedResponse, Error> = state.withLock {
            $0.requestedETags.append(etag)
            return $0.script.isEmpty ? .failure(FakeError.scriptExhausted) : $0.script.removeFirst()
        }
        return try next.get()
    }
}

/// Keeps one cached feed in memory.
final class FakeFeedStore: FeedStore, @unchecked Sendable {
    enum Call: Equatable { case load, save(CachedFeed) }
    private struct State {
        var cached: CachedFeed?
        var calls: [Call] = []
        var loadError: Error?
        var saveError: Error?
    }
    private let state: OSAllocatedUnfairLock<State>

    init(cached: CachedFeed? = nil) { state = OSAllocatedUnfairLock(initialState: State(cached: cached)) }

    var calls: [Call] { state.withLock { $0.calls } }
    /// What is stored now, without recording a call.
    var stored: CachedFeed? { state.withLock { $0.cached } }
    var loadError: Error? {
        get { state.withLock { $0.loadError } }
        set { state.withLock { $0.loadError = newValue } }
    }
    var saveError: Error? {
        get { state.withLock { $0.saveError } }
        set { state.withLock { $0.saveError = newValue } }
    }
    func reset() { state.withLock { $0.calls = [] } }

    func load() async throws -> CachedFeed? {
        try state.withLock {
            $0.calls.append(.load)
            if let error = $0.loadError { throw error }
            return $0.cached
        }
    }

    func save(_ feed: CachedFeed) async throws {
        try state.withLock {
            $0.calls.append(.save(feed))
            if let error = $0.saveError { throw error }
            $0.cached = feed
        }
    }
}

/// Keeps one token in memory.
final class FakeTokenStore: TokenStore, @unchecked Sendable {
    enum Call: Equatable { case read, write(String) }
    private struct State {
        var token: String?
        var calls: [Call] = []
        var readError: Error?
        var writeError: Error?
    }
    private let state: OSAllocatedUnfairLock<State>

    init(token: String? = nil) { state = OSAllocatedUnfairLock(initialState: State(token: token)) }

    var calls: [Call] { state.withLock { $0.calls } }
    var stored: String? { state.withLock { $0.token } }
    var readError: Error? {
        get { state.withLock { $0.readError } }
        set { state.withLock { $0.readError = newValue } }
    }
    var writeError: Error? {
        get { state.withLock { $0.writeError } }
        set { state.withLock { $0.writeError = newValue } }
    }
    func reset() { state.withLock { $0.calls = [] } }

    func read() async throws -> String? {
        try state.withLock {
            $0.calls.append(.read)
            if let error = $0.readError { throw error }
            return $0.token
        }
    }

    func write(_ token: String) async throws {
        try state.withLock {
            $0.calls.append(.write(token))
            if let error = $0.writeError { throw error }
            $0.token = token
        }
    }
}

/// Plays the part of ActivityKit: start makes an activity, update changes it, end clears it.
/// Tests can set `status` directly to stage a swiped-away or already-running activity.
final class FakeLiveActivityController: LiveActivityController, @unchecked Sendable {
    enum Call: Equatable { case status, start(LiveActivityContentState), update(LiveActivityContentState), end }
    private struct State {
        var status: LiveActivityStatus = .none
        var calls: [Call] = []
        var startError: Error?
        var updateError: Error?
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    init(status: LiveActivityStatus = .none) { state.withLock { $0.status = status } }

    var calls: [Call] { state.withLock { $0.calls } }
    var currentStatus: LiveActivityStatus {
        get { state.withLock { $0.status } }
        set { state.withLock { $0.status = newValue } }
    }
    var startError: Error? {
        get { state.withLock { $0.startError } }
        set { state.withLock { $0.startError = newValue } }
    }
    var updateError: Error? {
        get { state.withLock { $0.updateError } }
        set { state.withLock { $0.updateError = newValue } }
    }
    func reset() { state.withLock { $0.calls = [] } }

    func status() async -> LiveActivityStatus {
        state.withLock {
            $0.calls.append(.status)
            return $0.status
        }
    }

    func start(_ content: LiveActivityContentState) async throws {
        try state.withLock {
            $0.calls.append(.start(content))
            if let error = $0.startError { throw error }
            $0.status = .active(content)
        }
    }

    func update(_ content: LiveActivityContentState) async throws {
        try state.withLock {
            $0.calls.append(.update(content))
            if let error = $0.updateError { throw error }
            $0.status = .active(content)
        }
    }

    func end() async {
        state.withLock {
            $0.calls.append(.end)
            $0.status = .none
        }
    }
}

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


/// Holds each write until a test releases it, so overlapping registrations can be inspected.
actor PausedVariablesTransport: VariablesTransport {
    private(set) var values: [String] = []
    private var pending: [CheckedContinuation<Int, Never>] = []
    private var waiters: [(Int, CheckedContinuation<Void, Never>)] = []

    func send(_ write: VariableWrite, name: String, value: String) async throws -> Int {
        values.append(value)
        let ready = waiters.filter { values.count >= $0.0 }
        waiters.removeAll { values.count >= $0.0 }
        for (_, waiter) in ready { waiter.resume() }
        return await withCheckedContinuation { pending.append($0) }
    }

    func waitForCalls(_ count: Int) async {
        if values.count >= count { return }
        await withCheckedContinuation { waiters.append((count, $0)) }
    }

    func completeNext() { pending.removeFirst().resume(returning: 204) }
}

/// Records every attempt, including failures; answers come from the script in order.
final class FakeBlockEventSender: BlockEventSender, @unchecked Sendable {
    private struct State {
        var script: [Result<Void, Error>]
        var sentEvents: [BlockEvent] = []
    }
    private let state: OSAllocatedUnfairLock<State>
    init(script: [Result<Void, Error>] = []) {
        state = OSAllocatedUnfairLock(initialState: State(script: script))
    }
    var sentEvents: [BlockEvent] { state.withLock { $0.sentEvents } }
    func enqueue(_ results: Result<Void, Error>...) { state.withLock { $0.script.append(contentsOf: results) } }
    func reset() { state.withLock { $0.sentEvents = [] } }
    func send(_ event: BlockEvent) async throws {
        let result: Result<Void, Error> = state.withLock {
            $0.sentEvents.append(event)
            return $0.script.isEmpty ? .failure(FakeError.scriptExhausted) : $0.script.removeFirst()
        }
        try result.get()
    }
}

/// An in-memory queue, with calls recorded even when a configured error is thrown.
final class FakeBlockEventStore: BlockEventStore, @unchecked Sendable {
    enum Call: Equatable { case load, save([BlockEvent]) }
    private struct State {
        var events: [BlockEvent]
        var calls: [Call] = []
        var loadError: Error?
        var saveError: Error?
    }
    private let state: OSAllocatedUnfairLock<State>
    init(events: [BlockEvent] = []) { state = OSAllocatedUnfairLock(initialState: State(events: events)) }
    var calls: [Call] { state.withLock { $0.calls } }
    var stored: [BlockEvent] { state.withLock { $0.events } }
    var loadError: Error? {
        get { state.withLock { $0.loadError } }
        set { state.withLock { $0.loadError = newValue } }
    }
    var saveError: Error? {
        get { state.withLock { $0.saveError } }
        set { state.withLock { $0.saveError = newValue } }
    }
    func reset() { state.withLock { $0.calls = [] } }
    func load() throws -> [BlockEvent] {
        try state.withLock {
            $0.calls.append(.load)
            if let error = $0.loadError { throw error }
            return $0.events
        }
    }
    func save(_ events: [BlockEvent]) throws {
        try state.withLock {
            $0.calls.append(.save(events))
            if let error = $0.saveError { throw error }
            $0.events = events
        }
    }
}


final class FakeDismissalStore: DismissalStore, @unchecked Sendable {
    enum Call: Equatable { case load, save([BlockIdentity]) }
    private struct State {
        var blocks: [BlockIdentity]
        var calls: [Call] = []
        var loadError: Error?
        var saveError: Error?
    }
    private let state: OSAllocatedUnfairLock<State>
    init(blocks: [BlockIdentity] = []) { state = OSAllocatedUnfairLock(initialState: State(blocks: blocks)) }
    var calls: [Call] { state.withLock { $0.calls } }
    var stored: [BlockIdentity] { state.withLock { $0.blocks } }
    var loadError: Error? {
        get { state.withLock { $0.loadError } }
        set { state.withLock { $0.loadError = newValue } }
    }
    var saveError: Error? {
        get { state.withLock { $0.saveError } }
        set { state.withLock { $0.saveError = newValue } }
    }
    func reset() { state.withLock { $0.calls = [] } }
    func load() throws -> [BlockIdentity] {
        try state.withLock {
            $0.calls.append(.load)
            if let error = $0.loadError { throw error }
            return $0.blocks
        }
    }
    func save(_ blocks: [BlockIdentity]) throws {
        try state.withLock {
            $0.calls.append(.save(blocks))
            if let error = $0.saveError { throw error }
            $0.blocks = blocks
        }
    }
}
