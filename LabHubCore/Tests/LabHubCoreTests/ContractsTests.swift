import Foundation
import Testing
@testable import LabHubCore

// The shared contract (Contracts.swift): the Live Activity content state, the refresh triggers, the
// log categories, and the in-memory stand-ins in Fakes.swift. Checks only what a value encodes to
// and which calls a stand-in recorded.

@Suite("Contract: Live Activity content state")
struct ContentStateTests {
    private let state = LiveActivityContentState(
        blockID: "2026-11-20#1",
        start: ny("2026-11-20 09:00"),
        end: ny("2026-11-20 10:30"),
        kind: .work,
        phase: .block
    )

    private func json(_ state: LiveActivityContentState) throws -> [String: Any] {
        let data = try JSONEncoder().encode(state)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("it encodes to exactly the keys block_id, start, end, kind and phase")
    func contentStateEncodesExactKeys() throws {
        #expect(Set(try json(state).keys) == ["block_id", "start", "end", "kind", "phase"])
    }

    @Test("start and end encode as ISO 8601 text whatever the encoder's date strategy")
    func contentStateDatesAreISO8601() throws {
        for strategy in [JSONEncoder.DateEncodingStrategy.deferredToDate, .secondsSince1970, .iso8601] {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = strategy
            let object = try #require(
                try JSONSerialization.jsonObject(with: encoder.encode(state)) as? [String: Any])
            #expect(object["start"] as? String == "2026-11-20T14:00:00Z")
            #expect(object["end"] as? String == "2026-11-20T15:30:00Z")
        }
    }

    @Test("kind and phase use the exact words work|break and block|waiting|cant_refresh")
    func contentStateWordsAreExact() throws {
        #expect(LiveActivityContentState.Kind.allCases.map(\.rawValue) == ["work", "break"])
        #expect(LiveActivityContentState.Phase.allCases.map(\.rawValue) == ["block", "waiting", "cant_refresh"])
        var other = state
        other.kind = .break
        other.phase = .cantRefresh
        let object = try json(other)
        #expect(object["kind"] as? String == "break")
        #expect(object["phase"] as? String == "cant_refresh")
        #expect(object["block_id"] as? String == "2026-11-20#1")
    }

    @Test("every kind and phase survives encode then decode", arguments: LiveActivityContentState.Kind.allCases)
    func contentStateRoundTrips(kind: LiveActivityContentState.Kind) throws {
        for phase in LiveActivityContentState.Phase.allCases {
            var value = state
            value.kind = kind
            value.phase = phase
            let decoded = try JSONDecoder().decode(LiveActivityContentState.self, from: JSONEncoder().encode(value))
            #expect(decoded == value)
        }
    }

    @Test("it decodes the JSON the vault Action sends, with a time zone offset or fractional seconds")
    func contentStateDecodesActionJSON() throws {
        let text = """
            {"block_id":"2026-11-20#2","start":"2026-11-20T09:00:00-05:00",
             "end":"2026-11-20T10:30:00.000Z","kind":"break","phase":"waiting"}
            """
        let decoded = try JSONDecoder().decode(LiveActivityContentState.self, from: Data(text.utf8))
        #expect(decoded.blockID == "2026-11-20#2")
        #expect(decoded.start == ny("2026-11-20 09:00"))
        #expect(decoded.end == ny("2026-11-20 05:30"))
        #expect(decoded.kind == .break)
        #expect(decoded.phase == .waiting)
    }

    @Test("an unknown kind or phase is rejected rather than guessed")
    func contentStateRejectsUnknownWords() {
        let bad = #"{"block_id":"x#1","start":"2026-11-20T09:00:00Z","end":"2026-11-20T10:00:00Z","kind":"nap","phase":"block"}"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(LiveActivityContentState.self, from: Data(bad.utf8))
        }
    }

    @Test("it holds ids, times and two enums, and no field that could carry plan text")
    func contentStateHasNoTask() {
        let fields = Mirror(reflecting: state).children.compactMap(\.label)
        #expect(fields == ["blockID", "start", "end", "kind", "phase"])
        for child in Mirror(reflecting: state).children {
            #expect(!(child.value is [String]), "a list of strings could hold text")
        }
    }
}

@Suite("Contract: refresh triggers and log categories")
struct TriggerAndCategoryTests {
    @Test("there is a trigger for each way a refresh starts")
    func refreshTriggersAreComplete() {
        #expect(Set(RefreshTrigger.allCases.map(\.rawValue)) == [
            "app_launch", "foreground", "pull_to_refresh", "clock_tick", "widget_timeline", "feed_changed_push",
        ])
    }

    @Test("cache, activity and widget join the existing categories, and network and push are kept")
    func logCategoriesAdded() {
        let names = Set(LogCategory.allCases.map(\.rawValue))
        #expect(names.isSuperset(of: ["feed", "moment", "config", "network", "push", "cache", "activity", "widget"]))
    }

    @Test("every log category is documented in the logging rules at the top of Logging.swift")
    func everyLogCategoryIsDocumented() throws {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/LabHubCore/Logging.swift")
        let header = try String(contentsOf: source, encoding: .utf8)
            .components(separatedBy: "\nimport ")[0]
        for category in LogCategory.allCases {
            #expect(header.contains("//   \(category.rawValue):"), "category \(category.rawValue) is not documented")
        }
    }
}

@Suite("Contract: test stand-ins")
struct FakesTests {
    private let cached = CachedFeed(body: Data("{}".utf8), fetchedAt: ny("2026-11-20 09:00"), etag: "\"v1\"")

    @Test("the transport hands back its scripted answers in order and records each request's ETag")
    func fakeTransportRoundTrips() async throws {
        let ok = FeedResponse(status: 200, body: Data("a".utf8), etag: "\"v1\"", tokenExpiry: ny("2027-01-01 00:00"))
        let notModified = FeedResponse(status: 304, body: nil, etag: "\"v1\"", tokenExpiry: nil)
        let transport = FakeFeedTransport(script: [.success(ok), .success(notModified), .failure(FakeError.offline)])

        #expect(try await transport.fetch(etag: nil) == ok)
        #expect(try await transport.fetch(etag: "\"v1\"") == notModified)
        await #expect(throws: FakeError.offline) { try await transport.fetch(etag: "\"v1\"") }
        #expect(transport.requestedETags == [nil, "\"v1\"", "\"v1\""])
    }

    @Test("the feed store gives back what was saved, with its fetch time, and nothing before")
    func fakeStoreRoundTrips() async throws {
        let store = FakeFeedStore()
        #expect(try await store.load() == nil)
        try await store.save(cached)
        #expect(try await store.load() == cached)
        #expect(store.calls == [.load, .save(cached), .load])
    }

    @Test("the token store gives back what was written")
    func fakeTokenStoreRoundTrips() async throws {
        let tokens = FakeTokenStore()
        #expect(try await tokens.read() == nil)
        try await tokens.write("placeholder-token")
        #expect(try await tokens.read() == "placeholder-token")
        #expect(tokens.calls == [.read, .write("placeholder-token"), .read])
    }

    @Test("the activity stand-in follows start, update and end, and reports its status")
    func fakeActivityRoundTrips() async throws {
        let first = LiveActivityContentState(
            blockID: "2026-11-20#1", start: ny("2026-11-20 09:00"), end: ny("2026-11-20 10:00"), kind: .work, phase: .block)
        var second = first
        second.phase = .waiting
        let activity = FakeLiveActivityController()

        #expect(await activity.status() == .none)
        try await activity.start(first)
        #expect(await activity.status() == .active(first))
        try await activity.update(second)
        #expect(await activity.status() == .active(second))
        await activity.end()
        #expect(await activity.status() == .none)
        #expect(activity.calls == [.status, .start(first), .status, .update(second), .status, .end, .status])
    }

    @Test("a stand-in told to fail throws and still records the call")
    func fakesRecordFailedCalls() async {
        let store = FakeFeedStore()
        store.saveError = FakeError.diskFull
        await #expect(throws: FakeError.diskFull) { try await store.save(cached) }
        #expect(store.calls == [.save(cached)])
    }

    @Test("every stand-in records each call, in order, and can be reset")
    func fakesRecordCalls() async throws {
        let transport = FakeFeedTransport(script: [.success(FeedResponse(status: 200, body: nil, etag: nil, tokenExpiry: nil))])
        let store = FakeFeedStore()
        let tokens = FakeTokenStore()
        let activity = FakeLiveActivityController()

        _ = try await transport.fetch(etag: nil)
        _ = try await store.load()
        _ = try await tokens.read()
        _ = await activity.status()

        #expect(transport.requestedETags.count == 1)
        #expect(store.calls == [.load])
        #expect(tokens.calls == [.read])
        #expect(activity.calls == [.status])

        store.reset()
        #expect(store.calls.isEmpty)
    }
}

@Suite("Contract: block events")
struct BlockEventContractTests {
    private let event = BlockEvent(
        eventID: UUID(uuidString: "12345678-1234-1234-1234-123456789ABC")!,
        blockID: "2026-11-20#1", taskText: "Task 1", status: .failed,
        tappedAt: ny("2026-11-20 09:00"), note: "Example note")

    @Test("events round trip with and without a note for each status")
    func roundTrip() throws {
        for status in [TapStatus.done, .failed, .skipped] {
            for note in [nil, "Example note"] as [String?] {
                let value = BlockEvent(eventID: event.eventID, blockID: event.blockID, taskText: event.taskText,
                                       status: status, tappedAt: event.tappedAt, note: note)
                let data = try JSONEncoder().encode(value)
                #expect(try JSONDecoder().decode(BlockEvent.self, from: data) == value)
            }
        }
    }

    @Test("tap time is ISO 8601 regardless of the encoder strategy")
    func datesAreISO8601() throws {
        for strategy in [JSONEncoder.DateEncodingStrategy.deferredToDate, .secondsSince1970, .iso8601] {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = strategy
            let object = try #require(try JSONSerialization.jsonObject(with: encoder.encode(event)) as? [String: Any])
            #expect(object["tappedAt"] as? String == "2026-11-20T14:00:00Z")
        }
    }

    @Test("sender records attempts in order, including failures, and resets its calls")
    func sender() async throws {
        let sender = FakeBlockEventSender(script: [.failure(FakeError.offline), .success(())])
        let next = BlockEvent(eventID: UUID(), blockID: "2026-11-20#2", taskText: "Task 2",
                              status: .done, tappedAt: event.tappedAt, note: nil)
        await #expect(throws: FakeError.offline) { try await sender.send(event) }
        try await sender.send(next)
        #expect(sender.sentEvents == [event, next])
        await #expect(throws: FakeError.scriptExhausted) { try await sender.send(event) }
        sender.reset()
        #expect(sender.sentEvents.isEmpty)
    }

    @Test("store records calls and retains the saved queue when saving fails")
    func store() throws {
        let store = FakeBlockEventStore()
        #expect(try store.load().isEmpty)
        try store.save([event])
        store.saveError = FakeError.diskFull
        #expect(throws: FakeError.diskFull) { try store.save([]) }
        #expect(try store.load() == [event])
        #expect(store.calls == [.load, .save([event]), .save([]), .load])
        store.reset()
        #expect(store.calls.isEmpty)
        #expect(store.stored == [event])
    }
}
