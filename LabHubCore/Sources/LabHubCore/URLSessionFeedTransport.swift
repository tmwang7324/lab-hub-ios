// The real network for the feed: one GET of `feed.json` through URLSession.
//
// Production builds it with a token (`init(tokenProvider:)` or `init(tokenStore:)`): every request then
// comes from `FeedRequest.urlRequest`, the one owner of the request shape (URL, `Accept`, bearer token,
// `If-None-Match`). `init(url:headers:)` stays for callers that bring their own URL and headers (tests,
// a different feed); it adds only `If-None-Match`.
// It never logs a header value or a body (logging rules 1 and 2 in Logging.swift).

import Foundation

public struct URLSessionFeedTransport: FeedTransport {
    /// GitHub's header saying when the token stops working.
    static let tokenExpiryHeader = "github-authentication-token-expiration"

    /// Where each request comes from.
    private enum Source: Sendable {
        /// The caller's own URL and headers.
        case fixed(url: URL, headers: [String: String])
        /// `FeedRequest.urlRequest`, with the token read afresh for each request.
        case feedRequest(tokenProvider: @Sendable () async throws -> String?)
    }

    private let source: Source
    private let session: URLSession
    private let log: LabHubLog

    /// The real feed: every request is built by `FeedRequest.urlRequest(token:etag:)`.
    ///
    /// The token comes from a provider rather than a fixed string because the Keychain read is async and
    /// the token can change under a running app (`TokenSync` replaces a rotated one). It is read on every
    /// fetch. A provider that throws makes the fetch throw. A provider that gives `nil` (no token stored)
    /// makes the fetch answer 401 without sending anything, which the Refresher reports as a rejected token.
    ///
    /// - Parameter session: as for `init(url:headers:session:log:)`.
    public init(tokenProvider: @escaping @Sendable () async throws -> String?,
                session: URLSession = URLSession(configuration: .ephemeral), log: LabHubLog = .shared) {
        self.source = .feedRequest(tokenProvider: tokenProvider)
        self.session = session
        self.log = log
    }

    /// The real feed, with the token read from `tokenStore` (the Keychain) on every fetch.
    public init(tokenStore: any TokenStore, session: URLSession = URLSession(configuration: .ephemeral),
                log: LabHubLog = .shared) {
        self.init(tokenProvider: { try await tokenStore.read() }, session: session, log: log)
    }

    /// - Parameters:
    ///   - url: e.g. `https://api.github.com/repos/<owner>/<repo>/contents/feed.json?ref=feed`.
    ///   - headers: sent on every request, e.g. `Authorization` and `Accept`.
    ///   - session: defaults to an ephemeral session, so URLSession's own cache never answers or
    ///     adds a conditional header behind our back (the app keeps its own ETag).
    public init(url: URL, headers: [String: String], session: URLSession = URLSession(configuration: .ephemeral),
                log: LabHubLog = .shared) {
        self.source = .fixed(url: url, headers: headers)
        self.session = session
        self.log = log
    }

    public func fetch(etag: String?) async throws -> FeedResponse {
        let request: URLRequest
        switch source {
        case .fixed(let url, let headers):
            var built = URLRequest(url: url)
            built.httpMethod = "GET"
            built.cachePolicy = .reloadIgnoringLocalCacheData
            for (name, value) in headers { built.setValue(value, forHTTPHeaderField: name) }
            if let etag { built.setValue(etag, forHTTPHeaderField: "If-None-Match") }
            request = built
        case .feedRequest(let tokenProvider):
            let token: String?
            do {
                token = try await tokenProvider()
            } catch {
                log.error(.network, "feed request not sent: could not read the token (\(type(of: error)))")
                throw error
            }
            guard let token, !token.isEmpty else {
                log.warning(.network, "feed request not sent: no token is stored; answering 401")
                return FeedResponse(status: 401, body: nil, etag: nil, tokenExpiry: nil)
            }
            request = FeedRequest.urlRequest(token: token, etag: etag)
        }

        log.debug(.network, "feed request sent (conditional: \(etag != nil))")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            log.warning(.network, "feed request failed: \((error as? URLError)?.code.rawValue.description ?? "not a URL error")")
            throw error
        }
        guard let http = response as? HTTPURLResponse else {
            log.warning(.network, "feed request got a response that is not HTTP")
            throw URLError(.badServerResponse)
        }

        // The body is the feed only on a 2xx. The ETag is worth keeping on a 2xx and on a 304 (the server
        // confirming the one we sent). The token expiry rides on every response GitHub sends, errors
        // included, so a 401 or a 304 still reports it.
        let ok = (200..<300).contains(http.statusCode)
        let expiry = http.value(forHTTPHeaderField: Self.tokenExpiryHeader).flatMap(Self.parseTokenExpiry)
        let result = FeedResponse(
            status: http.statusCode,
            body: ok ? data : nil,
            etag: ok || http.statusCode == 304 ? http.value(forHTTPHeaderField: "ETag") : nil,
            tokenExpiry: expiry
        )
        log.info(.network, "feed response: status \(http.statusCode), \(result.body?.count ?? 0) bytes, etag \(result.etag != nil ? "present" : "absent"), token expiry \(expiry != nil ? "present" : "absent")")
        return result
    }

    /// Reads GitHub's `2026-12-31 23:59:59 UTC`, and close variants (`+0000` offsets, ISO 8601).
    /// `nil` when the text is none of those.
    static func parseTokenExpiry(_ text: String) -> Date? {
        let text = text.trimmingCharacters(in: .whitespaces)
        for format in ["yyyy-MM-dd HH:mm:ss zzz", "yyyy-MM-dd HH:mm:ss Z"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return iso.date(from: text)
    }
}
