// The one refresh entry point for the app and the widget. See CONTEXT.md (Cached feed, Can't refresh,
// Refresh problem) and ADRs 0001 and 0002.
//
// Given a trigger and an instant, `Refresher` fetches the feed when the trigger calls for it, keeps the
// last good feed, falls back to the cached feed, and returns the Moment with any refresh problem, the
// cache's age and the token expiry. It never logs or returns a token or plan text (Logging.swift rules).

import Foundation

// MARK: - The request

/// The shape of the feed request, and the one place that knows it. `FeedTransport.fetch(etag:)` takes only
/// the ETag, so the real transport (`URLSessionFeedTransport(tokenStore:)` or `(tokenProvider:)`) holds the token and builds
/// every request here: token and ETag in, `URLRequest` out.
public enum FeedRequest {
    public static let host = "api.github.com"
    public static let path = "/repos/tmwang7324/Obsidian-Notes/contents/feed.json"
    public static let branch = "feed"
    /// Asks GitHub for the file's own bytes instead of a JSON wrapper around base64.
    public static let mediaType = "application/vnd.github.raw+json"

    public static var url: URL {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.path = path
        parts.queryItems = [URLQueryItem(name: "ref", value: branch)]
        // Safe: the scheme, host, path and query above are constants that always form a valid URL
        // (pinned by FeedRequestTests.requestShape).
        return parts.url!
    }

    /// GET the feed with a bearer token, and `If-None-Match` when an ETag is known. The URL cache is
    /// bypassed so the only conditional request is ours (the ETag from the Cached feed).
    public static func urlRequest(token: String, etag: String?) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue(mediaType, forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        return request
    }
}

// MARK: - Results

/// Why the feed could not be refreshed, in one line (CONTEXT.md, Refresh problem). Holds no token and no plan text.
public enum RefreshProblem: Equatable, Sendable {
    /// GitHub answered 401 or 403.
    case tokenRejected
    /// GitHub answered 404: the file or branch is not there, or the token can't see the repo.
    case notFound
    /// The request never got an answer.
    case networkFailure
    /// An answer came back but it is not a readable feed (or the cached copy no longer is).
    case unreadableFeed
    /// The feed we have is stale (older than 26 hours) and nothing in it is current or still to come, so
    /// the Moment is can't refresh even though no request failed (e.g. a 200 that is itself a stale feed).
    case feedStale
    /// Any other status, including a 304 when nothing is cached.
    case unexpectedResponse(status: Int)

    /// The one line the app shows under "can't refresh".
    public var message: String {
        switch self {
        case .tokenRejected: "GitHub rejected the token. Check that it is valid and has not expired."
        case .notFound: "GitHub could not find the feed. Check that the feed branch exists."
        case .networkFailure: "Could not reach GitHub. Check the connection."
        case .unreadableFeed: "The feed could not be read."
        case .feedStale: "The feed is out of date and the app can't refresh it. Check that the feed is being published."
        case .unexpectedResponse(let status): "GitHub answered with an unexpected status (\(status))."
        }
    }
}

/// What one refresh produced.
public struct RefreshOutcome: Equatable, Sendable {
    /// What the lock screen shows, from the fresh feed, or else the cached one.
    public let moment: Moment
    /// Why the fetch failed, when it did, even if the cached feed still gave a Moment. It is also set when
    /// the Moment is can't refresh because the feed is stale (`.feedStale`) or unreadable, whether or not
    /// a fetch was made. `nil` when nothing went wrong, and also when no fetch was made and there is
    /// nothing to explain: a clock tick never fetches, so with nothing cached it returns can't refresh
    /// with `nil`. The app holds the last problem across clock ticks and shows that one.
    public let problem: RefreshProblem?
    /// Seconds since the cached feed's body last changed, as of the instant (it counts from `fetchedAt`,
    /// which a 304 leaves as it was). `nil` when nothing is cached.
    public let cacheAge: TimeInterval?
    /// When the GitHub token stops working, from the last response's header, if it said. No warning UI yet.
    public let tokenExpiry: Date?
    /// What the refresh did to the Live Activity, and the phone state for the vault Action. `nil` when the
    /// refresher has no Live Activity (the widget's).
    public let liveActivity: LiveActivityOutcome?

    public init(moment: Moment, problem: RefreshProblem?, cacheAge: TimeInterval?, tokenExpiry: Date?,
                liveActivity: LiveActivityOutcome? = nil) {
        self.liveActivity = liveActivity
        self.moment = moment
        self.problem = problem
        self.cacheAge = cacheAge
        self.tokenExpiry = tokenExpiry
    }
}

extension RefreshTrigger {
    /// Launch, foreground, pull to refresh, widget timeline and feed-changed push fetch. The clock tick
    /// only re-resolves the Moment from the cache, so a ticking clock never costs a request.
    public var fetchesFeed: Bool { self != .clockTick }
}

// MARK: - Refresher

public struct Refresher: Sendable {
    private let transport: any FeedTransport
    private let store: any FeedStore
    private let log: LabHubLog
    private let liveActivity: LiveActivityPlanner?

    /// `liveActivity` is the app's planner; the widget passes none and gets no Live Activity outcome.
    public init(transport: any FeedTransport, store: any FeedStore, liveActivity: LiveActivityPlanner? = nil,
                log: LabHubLog = .shared) {
        self.transport = transport
        self.store = store
        self.liveActivity = liveActivity
        self.log = log
    }

    /// The text for a Live Activity content state, looked up in the cached feed. When
    /// `fetchRequested` is set the caller should refresh (the cached times don't match the push).
    /// `instant` is when the view is drawn; it decides `isStale`.
    public func liveActivityText(for content: LiveActivityContentState, at instant: Date = Date(),
                                 timeZone: TimeZone = .current) async -> LiveActivityText {
        let cached = await loadCache(at: instant)
        return LiveActivityPlan.text(for: content, cachedFeed: cached?.body, at: instant, timeZone: timeZone, log: log)
    }

    public func refresh(trigger: RefreshTrigger, at instant: Date) async -> RefreshOutcome {
        var cached = await loadCache(at: instant)
        var problem: RefreshProblem?
        var tokenExpiry: Date?
        var freshFeed: Feed?
        var freshFeedData: Data?

        if trigger.fetchesFeed {
            do {
                log.info(.network, "refresh (\(trigger.rawValue)): fetching, \(cached?.etag == nil ? "no ETag" : "with the cached ETag")")
                let response = try await transport.fetch(etag: cached?.etag)
                tokenExpiry = response.tokenExpiry
                log.info(.network, "refresh (\(trigger.rawValue)): status \(response.status), \(response.body.map { "\($0.count) bytes" } ?? "no body"), token expiry \(response.tokenExpiry.map { $0.formatted(.iso8601) } ?? "not given")")

                switch response.status {
                case 200:
                    if let body = response.body, let feed = try? Feed.decode(body, log: log) {
                        freshFeed = feed
                        freshFeedData = body
                        let candidate = CachedFeed(body: body, fetchedAt: instant, etag: response.etag)
                        do {
                            try await store.save(candidate)
                            cached = candidate
                            log.info(.cache, "saved the feed (\(body.count) bytes)")
                        } catch {
                            log.error(.cache, "could not save the feed (\(type(of: error))); the cached feed is unchanged")
                        }
                    } else {
                        problem = .unreadableFeed
                        log.error(.network, "refresh (\(trigger.rawValue)): the response is not a readable feed; the cached feed is unchanged")
                    }
                case 304 where cached != nil:
                    log.info(.network, "refresh (\(trigger.rawValue)): not modified; keeping the cached feed")
                case 401, 403:
                    problem = .tokenRejected
                    log.error(.network, "refresh (\(trigger.rawValue)): the token was rejected (\(response.status))")
                case 404:
                    problem = .notFound
                    log.error(.network, "refresh (\(trigger.rawValue)): the feed was not found (404)")
                default:
                    problem = .unexpectedResponse(status: response.status)
                    log.error(.network, "refresh (\(trigger.rawValue)): unexpected status \(response.status)")
                }
            } catch {
                // Only the error's type: its description could carry anything.
                problem = .networkFailure
                log.error(.network, "refresh (\(trigger.rawValue)): the request failed (\(type(of: error)))")
            }
        }

        let (moment, feed) = resolution(fresh: freshFeed, cached: cached, problem: &problem, at: instant)
        var activity: LiveActivityOutcome?
        if let planner = liveActivity {
            activity = await planner.plan(moment: moment, nextKind: waitingKind(of: moment, in: feed),
                                          trigger: trigger, at: instant, feedData: freshFeedData ?? cached?.body)
        }
        return RefreshOutcome(moment: moment,
                              problem: problem,
                              cacheAge: cached.map { instant.timeIntervalSince($0.fetchedAt) },
                              tokenExpiry: tokenExpiry,
                              liveActivity: activity)
    }

    /// The kind of the block a waiting Moment names (the Moment doesn't carry it), looked up in the feed the
    /// Moment came from. Work if it can't be found.
    private func waitingKind(of moment: Moment, in feed: Feed?) -> LiveActivityContentState.Kind {
        guard case .waiting(_, let id, _, _, _) = moment else { return .work }
        let block = feed?.plans.flatMap(\.blocks).first { $0.id == id }
        return block.map { LiveActivityContentState.Kind($0.kind) } ?? .work
    }

    /// The cached feed, or `nil` when there is none or it can't be read (logged either way).
    private func loadCache(at instant: Date) async -> CachedFeed? {
        do {
            guard let cached = try await store.load() else {
                log.info(.cache, "no cached feed")
                return nil
            }
            log.info(.cache, "loaded the cached feed, \(Int(instant.timeIntervalSince(cached.fetchedAt)))s old")
            return cached
        } catch {
            log.error(.cache, "could not read the cached feed (\(type(of: error)))")
            return nil
        }
    }

    /// The Moment from the fresh feed, else the cached one, with the feed it came from (decoded once, so
    /// the caller can look up the next block without decoding again). With neither feed, can't refresh
    /// and no feed; a cached feed that no longer decodes adds the unreadable-feed problem, and a feed that
    /// is stale with nothing current or upcoming adds the stale-feed problem, if nothing else explains it.
    private func resolution(fresh: Feed?, cached: CachedFeed?, problem: inout RefreshProblem?,
                            at instant: Date) -> (moment: Moment, feed: Feed?) {
        if let fresh { return (resolved(fresh, problem: &problem, at: instant), fresh) }
        guard let cached else {
            log.warning(.moment, "no usable feed; can't refresh")
            return (.cantRefresh, nil)
        }
        guard let feed = try? Feed.decode(cached.body, log: log) else {
            problem = problem ?? .unreadableFeed
            log.warning(.cache, "the cached feed can't be read; can't refresh")
            return (.cantRefresh, nil)
        }
        return (resolved(feed, problem: &problem, at: instant), feed)
    }

    /// `Moment.resolve`, plus the stale-feed problem when it comes out can't refresh (the only way a
    /// decoded feed does, because the feed is stale).
    private func resolved(_ feed: Feed, problem: inout RefreshProblem?, at instant: Date) -> Moment {
        let moment = Moment.resolve(feed: feed, at: instant, log: log)
        if moment == .cantRefresh { problem = problem ?? .feedStale }
        return moment
    }
}
