// The real network for the feed: one GET of `feed.json` through URLSession.
//
// The caller (the app or the widget) decides the URL and the headers (bearer token, `Accept:
// application/vnd.github.raw+json`, ...) and hands them in. This type adds only `If-None-Match`.
// It never logs a header value or a body (logging rules 1 and 2 in Logging.swift).

import Foundation

public struct URLSessionFeedTransport: FeedTransport {
    /// GitHub's header saying when the token stops working.
    static let tokenExpiryHeader = "github-authentication-token-expiration"

    private let url: URL
    private let headers: [String: String]
    private let session: URLSession
    private let log: LabHubLog

    /// - Parameters:
    ///   - url: e.g. `https://api.github.com/repos/<owner>/<repo>/contents/feed.json?ref=feed`.
    ///   - headers: sent on every request, e.g. `Authorization` and `Accept`.
    ///   - session: defaults to an ephemeral session, so URLSession's own cache never answers or
    ///     adds a conditional header behind our back (the app keeps its own ETag).
    public init(url: URL, headers: [String: String], session: URLSession = URLSession(configuration: .ephemeral),
                log: LabHubLog = .shared) {
        self.url = url
        self.headers = headers
        self.session = session
        self.log = log
    }

    public func fetch(etag: String?) async throws -> FeedResponse {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }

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

        let ok = (200..<300).contains(http.statusCode)
        let expiry = http.value(forHTTPHeaderField: Self.tokenExpiryHeader).flatMap(Self.parseTokenExpiry)
        let result = FeedResponse(
            status: http.statusCode,
            body: ok ? data : nil,
            etag: ok ? http.value(forHTTPHeaderField: "ETag") : nil,
            tokenExpiry: ok ? expiry : nil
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
