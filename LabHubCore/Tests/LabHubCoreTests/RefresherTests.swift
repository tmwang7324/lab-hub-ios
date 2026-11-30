import Foundation
import Testing
@testable import LabHubCore

// Seam 2: the app-core refresh entry point, with stand-ins for the network, the cache and the Keychain.
// One test per acceptance criterion of #14. Placeholder text and tokens only: this repo is public.

private let planMarker = "PLAN-TEXT-MARKER-XYZ"
private let secretToken = "github_pat_PLACEHOLDER_SECRETSECRET"
private let noon = ny("2026-11-20 10:00")   // inside block 1 of feed-2026-11-20 (09:30-10:30)

/// A transport error whose description holds the token, to prove the refresher never copies it into a log.
private struct LeakyError: Error, CustomStringConvertible, LocalizedError {
    var description: String { "boom \(secretToken) \(planMarker)" }
    var errorDescription: String? { description }
}

private struct Rig {
    let refresher: Refresher
    let transport: FakeFeedTransport
    let store: FakeFeedStore
    let recorder: LogRecorder
}

private func rig(cached: CachedFeed? = nil, script: [Result<FeedResponse, Error>] = []) -> Rig {
    let transport = FakeFeedTransport(script: script)
    let store = FakeFeedStore(cached: cached)
    let recorder = LogRecorder()
    return Rig(refresher: Refresher(transport: transport, store: store, log: recorder.log),
               transport: transport, store: store, recorder: recorder)
}

private func response(_ status: Int, body: Data? = nil, etag: String? = nil, expiry: Date? = nil) -> Result<FeedResponse, Error> {
    .success(FeedResponse(status: status, body: body, etag: etag, tokenExpiry: expiry))
}

private func cachedFeed(_ name: String = "feed-2026-11-20", fetchedAt: Date = ny("2026-11-20 06:05"), etag: String? = "\"etag-old\"") throws -> CachedFeed {
    CachedFeed(body: try Fixture.data(name), fetchedAt: fetchedAt, etag: etag)
}

private func isInBlock1(_ moment: Moment) -> Bool {
    if case .inBlock(_, let id, _, _, _) = moment { return id == "2026-11-20#1" }
    return false
}

@Suite("Refresher: which triggers fetch")
struct RefreshTriggerFetchTests {
    @Test("launch, foreground, pull to refresh, widget timeline and feed-changed push fetch")
    func fetchingTriggers() async throws {
        let fetching: [RefreshTrigger] = [.appLaunch, .foreground, .pullToRefresh, .widgetTimeline, .feedChangedPush]
        for trigger in fetching {
            let body = try Fixture.data("feed-2026-11-20")
            let r = rig(script: [response(200, body: body, etag: "\"e\"")])
            let outcome = await r.refresher.refresh(trigger: trigger, at: noon)

            #expect(r.transport.requestedETags.count == 1, "\(trigger) should fetch")
            #expect(isInBlock1(outcome.moment))
            #expect(outcome.problem == nil)
        }
    }

    @Test("a clock tick never fetches: it resolves the Moment from the cached feed")
    func clockTickNeverFetches() async throws {
        let r = rig(cached: try cachedFeed())
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: noon)

        #expect(r.transport.requestedETags.isEmpty)
        #expect(isInBlock1(outcome.moment))
        #expect(outcome.problem == nil)
        #expect(r.store.calls == [.load], "a clock tick only reads the cache")
    }

    @Test("every trigger is either a fetching one or the clock tick")
    func triggerCoverage() {
        for trigger in RefreshTrigger.allCases {
            #expect(trigger.fetchesFeed == (trigger != .clockTick))
        }
    }
}

@Suite("Refresher: the request")
struct FeedRequestTests {
    @Test("GET the feed file on the feed branch with the raw media type and a bearer token")
    func requestShape() throws {
        let request = FeedRequest.urlRequest(token: secretToken, etag: nil)

        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "https://api.github.com/repos/tmwang7324/Obsidian-Notes/contents/feed.json?ref=feed")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github.raw+json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(secretToken)")
        #expect(request.value(forHTTPHeaderField: "If-None-Match") == nil, "no ETag, no conditional header")
    }

    @Test("the cached ETag goes out as If-None-Match, and the URL cache is bypassed")
    func conditionalRequest() {
        let request = FeedRequest.urlRequest(token: secretToken, etag: "\"abc\"")

        #expect(request.value(forHTTPHeaderField: "If-None-Match") == "\"abc\"")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test("the refresher sends the cached ETag to the transport")
    func etagReachesTransport() async throws {
        let r = rig(cached: try cachedFeed(etag: "\"etag-old\""), script: [response(304)])
        _ = await r.refresher.refresh(trigger: .foreground, at: noon)

        #expect(r.transport.requestedETags == ["\"etag-old\""])
    }

    @Test("with nothing cached the request carries no ETag")
    func noETagWhenNothingCached() async throws {
        let r = rig(script: [response(200, body: try Fixture.data("feed-2026-11-20"), etag: "\"e\"")])
        _ = await r.refresher.refresh(trigger: .appLaunch, at: noon)

        #expect(r.transport.requestedETags == [nil])
    }

    @Test("a 304 keeps the cache: nothing is saved and the Moment comes from the cached feed")
    func notModifiedKeepsCache() async throws {
        let cached = try cachedFeed(fetchedAt: ny("2026-11-20 07:00"))
        let r = rig(cached: cached, script: [response(304)])
        let outcome = await r.refresher.refresh(trigger: .foreground, at: noon)

        #expect(r.store.stored == cached)
        #expect(!r.store.calls.contains { if case .save = $0 { true } else { false } })
        #expect(isInBlock1(outcome.moment))
        #expect(outcome.problem == nil)
        #expect(outcome.cacheAge == noon.timeIntervalSince(ny("2026-11-20 07:00")))
    }
}

@Suite("Refresher: saving the cache")
struct RefresherSaveTests {
    @Test("a response that decodes is saved with the time it was fetched and its ETag")
    func savesGoodResponse() async throws {
        let body = try Fixture.data("feed-2026-11-20")
        let r = rig(cached: try cachedFeed(fetchedAt: ny("2026-11-19 20:00")),
                    script: [response(200, body: body, etag: "\"etag-new\"")])
        let outcome = await r.refresher.refresh(trigger: .pullToRefresh, at: noon)

        #expect(r.store.stored == CachedFeed(body: body, fetchedAt: noon, etag: "\"etag-new\""))
        #expect(outcome.cacheAge == 0)
        #expect(outcome.problem == nil)
    }

    @Test("an unreadable response leaves the cache untouched and the cached feed still answers")
    func unreadableResponseKeepsCache() async throws {
        let cached = try cachedFeed()
        let r = rig(cached: cached, script: [response(200, body: Data("<html>oops</html>".utf8), etag: "\"bad\"")])
        let outcome = await r.refresher.refresh(trigger: .foreground, at: noon)

        #expect(r.store.stored == cached)
        #expect(!r.store.calls.contains { if case .save = $0 { true } else { false } })
        #expect(isInBlock1(outcome.moment))
        #expect(outcome.problem == .unreadableFeed)
    }

    @Test("a 200 with no body counts as unreadable and saves nothing")
    func emptyBodyUnreadable() async throws {
        let cached = try cachedFeed()
        let r = rig(cached: cached, script: [response(200, body: nil, etag: "\"x\"")])
        let outcome = await r.refresher.refresh(trigger: .foreground, at: noon)

        #expect(r.store.stored == cached)
        #expect(outcome.problem == .unreadableFeed)
    }

    @Test("a feed that fails to save is still shown, the failure is logged under cache, and the age is the stored feed's")
    func saveFailure() async throws {
        let cached = try cachedFeed(fetchedAt: ny("2026-11-20 07:00"))
        let r = rig(cached: cached, script: [response(200, body: try Fixture.data("feed-2026-11-20"), etag: "\"n\"")])
        r.store.saveError = FakeError.diskFull
        let outcome = await r.refresher.refresh(trigger: .foreground, at: noon)

        #expect(isInBlock1(outcome.moment))
        #expect(r.store.stored == cached)
        #expect(outcome.cacheAge == noon.timeIntervalSince(ny("2026-11-20 07:00")))
        #expect(!r.recorder.messages(.error, .cache).isEmpty)
    }

    @Test("a cache that can't be read is treated as empty, so the request carries no ETag")
    func loadFailure() async throws {
        let r = rig(script: [response(200, body: try Fixture.data("feed-2026-11-20"), etag: "\"n\"")])
        r.store.loadError = FakeError.diskFull
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: noon)

        #expect(r.transport.requestedETags == [nil])
        #expect(isInBlock1(outcome.moment))
        #expect(!r.recorder.messages(.error, .cache).isEmpty)
    }
}

@Suite("Refresher: no usable feed")
struct RefresherCantRefreshTests {
    private func assertCantRefresh(_ result: Result<FeedResponse, Error>, _ problem: RefreshProblem) async {
        let r = rig(script: [result])
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: noon)

        #expect(outcome.moment == .cantRefresh)
        #expect(outcome.problem == problem)
        #expect(outcome.cacheAge == nil)
    }

    @Test("401 is token rejected")
    func unauthorized() async { await assertCantRefresh(response(401), .tokenRejected) }

    @Test("403 is token rejected")
    func forbidden() async { await assertCantRefresh(response(403), .tokenRejected) }

    @Test("404 is not found")
    func notFound() async { await assertCantRefresh(response(404), .notFound) }

    @Test("a network failure is a network failure")
    func networkFailure() async { await assertCantRefresh(.failure(FakeError.offline), .networkFailure) }

    @Test("an unreadable feed is an unreadable feed")
    func unreadable() async {
        await assertCantRefresh(response(200, body: Data("not json".utf8), etag: nil), .unreadableFeed)
    }

    @Test("any other status is an unexpected response that names the status")
    func unexpectedStatus() async { await assertCantRefresh(response(500), .unexpectedResponse(status: 500)) }

    @Test("a 304 with nothing cached is an unexpected response, not a Moment")
    func notModifiedWithoutCache() async { await assertCantRefresh(response(304), .unexpectedResponse(status: 304)) }

    @Test("a failed fetch with a cached feed still answers from the cache, and reports the problem")
    func failedFetchFallsBackToCache() async throws {
        let r = rig(cached: try cachedFeed(), script: [.failure(FakeError.offline)])
        let outcome = await r.refresher.refresh(trigger: .foreground, at: noon)

        #expect(isInBlock1(outcome.moment))
        #expect(outcome.problem == .networkFailure)
        #expect(outcome.cacheAge == noon.timeIntervalSince(ny("2026-11-20 06:05")))
    }

    @Test("a stale cached feed with nothing left, after a failed fetch, is can't refresh with the problem")
    func staleCacheAfterFailedFetch() async throws {
        let r = rig(cached: try cachedFeed(), script: [response(401)])
        let outcome = await r.refresher.refresh(trigger: .foreground, at: ny("2026-11-22 12:00"))

        #expect(outcome.moment == .cantRefresh)
        #expect(outcome.problem == .tokenRejected)
    }

    @Test("a cached feed that no longer decodes is can't refresh with an unreadable-feed problem, even without a fetch")
    func corruptCache() async {
        let corrupt = CachedFeed(body: Data("{}".utf8), fetchedAt: ny("2026-11-20 06:05"), etag: nil)
        let r = rig(cached: corrupt)
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: noon)

        #expect(outcome.moment == .cantRefresh)
        #expect(outcome.problem == .unreadableFeed)
    }

    @Test("a 200 for a stale feed with nothing current or upcoming is can't refresh with a stale-feed problem")
    func staleFreshFetch() async throws {
        let body = try Fixture.data("feed-2026-11-20")
        let r = rig(script: [response(200, body: body, etag: "\"e\"")])
        let outcome = await r.refresher.refresh(trigger: .foreground, at: ny("2026-11-22 12:00"))

        #expect(outcome.moment == .cantRefresh)
        #expect(outcome.problem == .feedStale)
    }

    @Test("a stale cached feed with nothing left and no fetch (clock tick) is can't refresh with a stale-feed problem")
    func staleCacheOnClockTick() async throws {
        let r = rig(cached: try cachedFeed())
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-22 12:00"))

        #expect(outcome.moment == .cantRefresh)
        #expect(outcome.problem == .feedStale)
    }

    @Test("a clock tick with nothing cached is can't refresh with no problem: the app holds the last one")
    func clockTickWithoutCache() async {
        let r = rig()
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: noon)

        #expect(outcome.moment == .cantRefresh)
        #expect(outcome.problem == nil)
        #expect(r.transport.requestedETags.isEmpty)
    }

    @Test("a fetch problem is not replaced by the stale-feed problem")
    func fetchProblemWins() async throws {
        let r = rig(cached: try cachedFeed(), script: [.failure(FakeError.offline)])
        let outcome = await r.refresher.refresh(trigger: .foreground, at: ny("2026-11-22 12:00"))

        #expect(outcome.moment == .cantRefresh)
        #expect(outcome.problem == .networkFailure)
    }

    @Test("every refresh problem has a one-line message")
    func messages() {
        let problems: [RefreshProblem] = [.tokenRejected, .notFound, .networkFailure, .unreadableFeed, .feedStale, .unexpectedResponse(status: 500)]
        for problem in problems {
            #expect(!problem.message.isEmpty)
            #expect(!problem.message.contains("\n"))
        }
    }
}

@Suite("Refresher: nothing secret in problems or logs")
struct RefresherLeakTests {
    private func plannedFeed() throws -> Data {
        try Fixture.mutatedFirstBlock("feed-2026-11-20") { $0["task"] = planMarker }
    }

    private func assertClean(_ r: Rig, _ outcome: RefreshOutcome, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(!outcome.problem.map { $0.message.contains(planMarker) || $0.message.contains("PLACEHOLDER") }.orFalse, sourceLocation: sourceLocation)
        for line in r.recorder.entries.map(\.message) {
            #expect(!line.contains(planMarker), "log held plan text: \(line)", sourceLocation: sourceLocation)
            #expect(!line.contains(secretToken) && !line.contains("PLACEHOLDER"), "log held the token: \(line)", sourceLocation: sourceLocation)
        }
    }

    @Test("a successful refresh logs and returns no plan text beyond the Moment itself")
    func successfulRefresh() async throws {
        let r = rig(script: [response(200, body: try plannedFeed(), etag: "\"e\"", expiry: ny("2027-01-01 00:00"))])
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: noon)

        #expect(!r.recorder.entries.isEmpty)
        assertClean(r, outcome)
    }

    @Test("every failure path leaves no token or plan text in the problem or the logs")
    func failurePaths() async throws {
        let planned = try plannedFeed()
        let broken = try Fixture.mutatedFirstBlock("feed-2026-11-20") { $0["task"] = planMarker; $0["kind"] = "meeting" }
        let scripts: [[Result<FeedResponse, Error>]] = [
            [response(401)], [response(403)], [response(404)], [response(500)], [response(304)],
            [.failure(FakeError.offline)],
            [.failure(LeakyError())],
            [response(200, body: broken, etag: "\"b\"")],
        ]
        for script in scripts {
            let r = rig(cached: CachedFeed(body: planned, fetchedAt: ny("2026-11-20 06:05"), etag: "\"old\""), script: script)
            let outcome = await r.refresher.refresh(trigger: .foreground, at: noon)
            assertClean(r, outcome)
        }
        for script in scripts {
            let r = rig(script: script)
            let outcome = await r.refresher.refresh(trigger: .appLaunch, at: noon)
            assertClean(r, outcome)
        }
    }

    @Test("network logs say the status and the ETag outcome, under the network category")
    func networkLogs() async throws {
        let r = rig(cached: try cachedFeed(), script: [response(304, expiry: ny("2027-01-01 00:00"))])
        _ = await r.refresher.refresh(trigger: .foreground, at: noon)

        let lines = r.recorder.messages(nil, .network).joined(separator: "\n")
        #expect(lines.contains("304"))
        #expect(lines.contains("foreground"))
    }
}

@Suite("Refresher: token expiry")
struct RefresherTokenExpiryTests {
    private let expiry = ny("2027-02-01 00:00")

    @Test("the expiry header is read from a 200 and returned")
    func onSuccess() async throws {
        let r = rig(script: [response(200, body: try Fixture.data("feed-2026-11-20"), etag: "\"e\"", expiry: expiry)])
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: noon)
        #expect(outcome.tokenExpiry == expiry)
    }

    @Test("the expiry header is returned from a 304 too")
    func onNotModified() async throws {
        let r = rig(cached: try cachedFeed(), script: [response(304, expiry: expiry)])
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: noon)
        #expect(outcome.tokenExpiry == expiry)
    }

    @Test("and from an error response")
    func onError() async {
        let r = rig(script: [response(403, expiry: expiry)])
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: noon)
        #expect(outcome.tokenExpiry == expiry)
    }

    @Test("no header, no expiry; and a clock tick (no fetch) has none")
    func absent() async throws {
        let r = rig(script: [response(200, body: try Fixture.data("feed-2026-11-20"), etag: "\"e\"")])
        #expect(await r.refresher.refresh(trigger: .appLaunch, at: noon).tokenExpiry == nil)
        #expect(await r.refresher.refresh(trigger: .clockTick, at: noon).tokenExpiry == nil)
    }
}

private extension Optional where Wrapped == Bool {
    var orFalse: Bool { self ?? false }
}
