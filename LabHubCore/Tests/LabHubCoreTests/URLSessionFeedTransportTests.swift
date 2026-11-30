import Foundation
import os
import Testing
@testable import LabHubCore

// URLSessionFeedTransport against a stub URLProtocol: no real network. Each test registers its
// handler under its own host, so tests running in parallel never see each other's requests.

/// Answers requests from a handler registered per host.
final class StubFeedURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let handlers = OSAllocatedUnfairLock(initialState: [String: Handler]())

    /// Registers a handler and returns the URL (on a fresh host) and a session that routes to it.
    static func register(_ handler: @escaping Handler) -> (url: URL, session: URLSession) {
        let host = "stub-\(UUID().uuidString.lowercased()).test"
        handlers.withLock { $0[host] = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubFeedURLProtocol.self]
        let url = URL(string: "https://\(host)/repos/example/notes/contents/feed.json?ref=feed")!
        return (url, URLSession(configuration: config))
    }

    /// Registers a handler for the real feed host (`api.github.com`) and returns a session routed to it.
    /// Handlers are per host, so only ONE test may use this; the rest use `register`.
    static func registerRealHost(_ handler: @escaping Handler) -> URLSession {
        handlers.withLock { $0[FeedRequest.host] = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubFeedURLProtocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let host = request.url?.host ?? ""
        guard let handler = Self.handlers.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }
}

private func reply(_ request: URLRequest, status: Int, headers: [String: String] = [:], body: String = "") -> (HTTPURLResponse, Data) {
    let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    return (response, Data(body.utf8))
}

private let fakeToken = "ghp_FAKE_TOKEN_for_tests_0123456789"
private let givenHeaders = [
    "Authorization": "Bearer \(fakeToken)",
    "Accept": "application/vnd.github.raw+json",
]

/// 2026-12-31 23:59:59 UTC.
private let expiryDate = Date(timeIntervalSince1970: 1_798_761_599)

@Suite("URLSessionFeedTransport")
struct URLSessionFeedTransportTests {
    @Test("transport sends the headers it is given, and no If-None-Match without an etag")
    func transportSendsTheHeadersItIsGiven() async throws {
        let seen = OSAllocatedUnfairLock(initialState: [URLRequest]())
        let (url, session) = StubFeedURLProtocol.register { request in
            seen.withLock { $0.append(request) }
            return reply(request, status: 200, body: "{}")
        }
        let transport = URLSessionFeedTransport(url: url, headers: givenHeaders, session: session, log: LogRecorder().log)

        _ = try await transport.fetch(etag: nil)

        let request = try #require(seen.withLock { $0.first })
        #expect(request.url == url)
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(fakeToken)")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github.raw+json")
        #expect(request.value(forHTTPHeaderField: "If-None-Match") == nil)
    }

    @Test("transport adds If-None-Match when it is given an etag")
    func transportAddsIfNoneMatchForAnEtag() async throws {
        let seen = OSAllocatedUnfairLock(initialState: [URLRequest]())
        let (url, session) = StubFeedURLProtocol.register { request in
            seen.withLock { $0.append(request) }
            return reply(request, status: 304)
        }
        let transport = URLSessionFeedTransport(url: url, headers: givenHeaders, session: session, log: LogRecorder().log)

        _ = try await transport.fetch(etag: "\"abc123\"")

        let request = try #require(seen.withLock { $0.first })
        #expect(request.value(forHTTPHeaderField: "If-None-Match") == "\"abc123\"")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(fakeToken)")
    }

    @Test("transport maps status, body, ETag and the token expiry header")
    func transportMapsStatusBodyEtagAndTokenExpiry() async throws {
        let (url, session) = StubFeedURLProtocol.register { request in
            reply(request, status: 200, headers: [
                "ETag": "W/\"feed-v1\"",
                "github-authentication-token-expiration": "2026-12-31 23:59:59 UTC",
            ], body: "{\"hello\":1}")
        }
        let transport = URLSessionFeedTransport(url: url, headers: givenHeaders, session: session, log: LogRecorder().log)

        let response = try await transport.fetch(etag: nil)

        #expect(response.status == 200)
        #expect(response.body == Data("{\"hello\":1}".utf8))
        #expect(response.etag == "W/\"feed-v1\"")
        #expect(response.tokenExpiry == expiryDate)
    }

    @Test("a 304 and an HTTP error come back as responses with no body, not as throws, and still carry the token expiry")
    func transportReturnsHTTPErrorsAsResponses() async throws {
        for status in [304, 401, 403, 404, 500] {
            let (url, session) = StubFeedURLProtocol.register { request in
                reply(request, status: status,
                      headers: ["github-authentication-token-expiration": "2026-12-31 23:59:59 UTC"],
                      body: "{\"message\":\"nope\"}")
            }
            let transport = URLSessionFeedTransport(url: url, headers: givenHeaders, session: session, log: LogRecorder().log)

            let response = try await transport.fetch(etag: nil)

            #expect(response.status == status)
            #expect(response.body == nil)
            #expect(response.etag == nil)
            #expect(response.tokenExpiry == expiryDate, "status \(status) should still map the token expiry")
        }
    }

    @Test("a 304 carrying the ETag and the expiry header maps both, with no body")
    func transportMapsEtagAndExpiryOnNotModified() async throws {
        let (url, session) = StubFeedURLProtocol.register { request in
            reply(request, status: 304, headers: [
                "ETag": "W/\"feed-v1\"",
                "github-authentication-token-expiration": "2026-12-31 23:59:59 UTC",
            ])
        }
        let transport = URLSessionFeedTransport(url: url, headers: givenHeaders, session: session, log: LogRecorder().log)

        let response = try await transport.fetch(etag: "W/\"feed-v1\"")

        #expect(response.status == 304)
        #expect(response.body == nil)
        #expect(response.etag == "W/\"feed-v1\"")
        #expect(response.tokenExpiry == expiryDate)
    }

    @Test("a 401 with an ETag header does not hand the ETag on")
    func transportIgnoresEtagOnErrors() async throws {
        let (url, session) = StubFeedURLProtocol.register { request in
            reply(request, status: 401, headers: ["ETag": "\"nope\""])
        }
        let transport = URLSessionFeedTransport(url: url, headers: givenHeaders, session: session, log: LogRecorder().log)

        #expect(try await transport.fetch(etag: nil).etag == nil)
    }

    @Test("a missing or unparseable token expiry header maps to nil")
    func transportTokenExpiryIsNilWhenUnparseable() async throws {
        for header in [nil, "", "soon", "2026-13-45 99:99:99 UTC"] as [String?] {
            let (url, session) = StubFeedURLProtocol.register { request in
                reply(request, status: 200,
                      headers: header.map { ["github-authentication-token-expiration": $0] } ?? [:], body: "{}")
            }
            let transport = URLSessionFeedTransport(url: url, headers: givenHeaders, session: session, log: LogRecorder().log)
            #expect(try await transport.fetch(etag: nil).tokenExpiry == nil)
        }
    }

    @Test("the token expiry parser accepts GitHub's format and a few close variants")
    func tokenExpiryParserAcceptsCommonFormats() {
        #expect(URLSessionFeedTransport.parseTokenExpiry("2026-12-31 23:59:59 UTC") == expiryDate)
        #expect(URLSessionFeedTransport.parseTokenExpiry("2026-12-31 23:59:59 +0000") == expiryDate)
        #expect(URLSessionFeedTransport.parseTokenExpiry("2026-12-31T23:59:59Z") == expiryDate)
        #expect(URLSessionFeedTransport.parseTokenExpiry("  2026-12-31 23:59:59 UTC  ") == expiryDate)
        #expect(URLSessionFeedTransport.parseTokenExpiry("2026-12-31 18:59:59 -0500") == expiryDate)
        #expect(URLSessionFeedTransport.parseTokenExpiry("tomorrow") == nil)
    }

    @Test("a network failure throws")
    func transportThrowsOnNetworkFailure() async {
        let (url, session) = StubFeedURLProtocol.register { _ in throw URLError(.notConnectedToInternet) }
        let transport = URLSessionFeedTransport(url: url, headers: givenHeaders, session: session, log: LogRecorder().log)

        await #expect(throws: URLError.self) { try await transport.fetch(etag: nil) }
    }

    @Test("nothing logs the token or the feed text")
    func transportLogsNeitherTokenNorPlanText() async throws {
        let planText = "PLAN-TEXT-should-never-be-logged"
        let recorder = LogRecorder()
        let (okURL, okSession) = StubFeedURLProtocol.register { request in
            reply(request, status: 200, headers: ["ETag": "\"e1\""], body: "{\"task\":\"\(planText)\"}")
        }
        let (failURL, failSession) = StubFeedURLProtocol.register { _ in throw URLError(.timedOut) }
        let (errURL, errSession) = StubFeedURLProtocol.register { request in
            reply(request, status: 401, body: "{\"message\":\"Bad credentials \(fakeToken)\"}")
        }

        _ = try await URLSessionFeedTransport(url: okURL, headers: givenHeaders, session: okSession, log: recorder.log)
            .fetch(etag: "\"e0\"")
        _ = try? await URLSessionFeedTransport(url: failURL, headers: givenHeaders, session: failSession, log: recorder.log)
            .fetch(etag: nil)
        _ = try await URLSessionFeedTransport(url: errURL, headers: givenHeaders, session: errSession, log: recorder.log)
            .fetch(etag: nil)

        let lines = recorder.entries.map(\.formatted)
        #expect(!lines.isEmpty)
        for line in lines {
            #expect(!line.contains(fakeToken))
            #expect(!line.contains("ghp_"))
            #expect(!line.contains("Bearer"))
            #expect(!line.contains(planText))
        }
        #expect(recorder.entries.allSatisfy { $0.category == .network })
    }
}

/// The token initializer always targets the real feed host, and the stub routes by host, so these tests
/// share one handler slot and run one at a time. Each re-registers its handler first.
@Suite("URLSessionFeedTransport: the FeedRequest request", .serialized)
struct URLSessionFeedTransportFeedRequestTests {
    @Test("the token initializer sends the whole request FeedRequest describes: GET, path, ref, raw media type, bearer token, If-None-Match")
    func sendsTheFeedRequestShape() async throws {
        let seen = OSAllocatedUnfairLock(initialState: [URLRequest]())
        let session = StubFeedURLProtocol.registerRealHost { request in
            seen.withLock { $0.append(request) }
            return reply(request, status: 200, body: "{}")
        }
        let transport = URLSessionFeedTransport(tokenProvider: { fakeToken }, session: session, log: LogRecorder().log)

        _ = try await transport.fetch(etag: "\"abc123\"")

        let request = try #require(seen.withLock { $0.first })
        #expect(request.httpMethod == "GET")
        #expect(request.url?.host == "api.github.com")
        #expect(request.url?.path == "/repos/tmwang7324/Obsidian-Notes/contents/feed.json")
        #expect(request.url?.query == "ref=feed")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github.raw+json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(fakeToken)")
        #expect(request.value(forHTTPHeaderField: "If-None-Match") == "\"abc123\"")
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(request.url == FeedRequest.url)
    }

    @Test("with no ETag the request carries no If-None-Match")
    func noEtagNoConditionalHeader() async throws {
        let seen = OSAllocatedUnfairLock(initialState: [URLRequest]())
        let session = StubFeedURLProtocol.registerRealHost { request in
            seen.withLock { $0.append(request) }
            return reply(request, status: 200, body: "{}")
        }
        let transport = URLSessionFeedTransport(tokenProvider: { fakeToken }, session: session, log: LogRecorder().log)

        _ = try await transport.fetch(etag: nil)

        let request = try #require(seen.withLock { $0.first })
        #expect(request.value(forHTTPHeaderField: "If-None-Match") == nil)
    }

    @Test("a token store works as the provider, and is read on every fetch so a rotated token is picked up")
    func tokenStoreIsReadEachFetch() async throws {
        let seen = OSAllocatedUnfairLock(initialState: [String?]())
        let session = StubFeedURLProtocol.registerRealHost { request in
            seen.withLock { $0.append(request.value(forHTTPHeaderField: "Authorization")) }
            return reply(request, status: 200, body: "{}")
        }
        let store = FakeTokenStore(token: "ghp_FAKE_FIRST_0123456789")
        let transport = URLSessionFeedTransport(tokenStore: store, session: session, log: LogRecorder().log)

        _ = try await transport.fetch(etag: nil)
        try await store.write("ghp_FAKE_SECOND_0123456789")
        _ = try await transport.fetch(etag: nil)

        #expect(seen.withLock { $0 } == ["Bearer ghp_FAKE_FIRST_0123456789", "Bearer ghp_FAKE_SECOND_0123456789"])
    }

    @Test("with no token the transport answers 401 itself and sends nothing")
    func noTokenAnswers401WithoutARequest() async throws {
        let seen = OSAllocatedUnfairLock(initialState: [URLRequest]())
        let session = StubFeedURLProtocol.registerRealHost { request in
            seen.withLock { $0.append(request) }
            return reply(request, status: 200, body: "{}")
        }
        let recorder = LogRecorder()
        let transport = URLSessionFeedTransport(tokenProvider: { nil }, session: session, log: recorder.log)

        let response = try await transport.fetch(etag: nil)

        #expect(response == FeedResponse(status: 401, body: nil, etag: nil, tokenExpiry: nil))
        #expect(seen.withLock { $0.isEmpty })
        #expect(!recorder.messages(.warning, .network).isEmpty)
    }

    @Test("a token provider that throws makes the fetch throw, before any request")
    func tokenProviderErrorThrows() async {
        let seen = OSAllocatedUnfairLock(initialState: [URLRequest]())
        let session = StubFeedURLProtocol.registerRealHost { request in
            seen.withLock { $0.append(request) }
            return reply(request, status: 200, body: "{}")
        }
        let transport = URLSessionFeedTransport(tokenProvider: { throw FakeError.keychainLocked }, session: session,
                                                log: LogRecorder().log)

        await #expect(throws: FakeError.self) { try await transport.fetch(etag: nil) }
        #expect(seen.withLock { $0.isEmpty })
    }

    @Test("the token never reaches a log line")
    func tokenNeverLogged() async throws {
        let session = StubFeedURLProtocol.registerRealHost { request in
            reply(request, status: 401, body: "{\"message\":\"Bad credentials \(fakeToken)\"}")
        }
        let recorder = LogRecorder()
        let transport = URLSessionFeedTransport(tokenProvider: { fakeToken }, session: session, log: recorder.log)

        _ = try await transport.fetch(etag: nil)

        let lines = recorder.entries.map(\.formatted)
        #expect(!lines.isEmpty)
        for line in lines {
            #expect(!line.contains(fakeToken) && !line.contains("ghp_") && !line.contains("Bearer"))
        }
    }
}
