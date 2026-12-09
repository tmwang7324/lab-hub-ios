// Wires LabHubCore's Refresher to the screen. Holds no rules of its own except which refresh problem to
// keep on screen. Logs through LabHubLog, never a token or plan text.

import Foundation
import LabHubCore
import Observation
import WidgetKit

@MainActor
@Observable
final class AppModel {
    /// The one model, so the app delegate (#19) can ask for a refresh on a feed-changed push.
    static let shared = AppModel()

    private(set) var state: ScreenState

    @ObservationIgnored private let config: [String: String]
    @ObservationIgnored private let tokenStore: any TokenStore
    @ObservationIgnored private let refresher: Refresher
    @ObservationIgnored private let feedCache: AppGroupFeedCache
    @ObservationIgnored private let log: LabHubLog
    @ObservationIgnored private var started = false
    /// Refreshes can overlap (a pull while a tick runs). The one that started last wins, so an older
    /// answer that arrives late never replaces a newer one.
    @ObservationIgnored private var nextTicket = 0
    @ObservationIgnored private var appliedTicket = -1

    init(log: LabHubLog = .shared) {
        let config = LabHubStores.configValues()
        let directory = LabHubStores.cacheDirectory(config: config, log: log)
        let tokenStore = LabHubStores.tokenStore(config: config, log: log)
        self.config = config
        self.tokenStore = tokenStore
        self.log = log
        let feedCache = AppGroupFeedCache(directory: directory, log: log)
        self.feedCache = feedCache
        self.refresher = Refresher(transport: URLSessionFeedTransport(tokenStore: tokenStore, log: log),
                                   store: feedCache,
                                   liveActivity: LiveActivityHost.planner,
                                   log: log)
        var initial = ScreenState.initial
        initial.cachePath = LabHubStores.cacheFileURL(directory: directory).path
        self.state = initial
    }

    /// Launch: check the config, copy the bundled token into the Keychain, then refresh. Once only.
    func start() async {
        guard !started else { return }
        started = true
        let issues = AppConfig.validate(config, log: log)
        state.config = ScreenState.configRows(from: issues)
        // Before the first fetch, so the transport reads the token this build carries.
        _ = await TokenSync.sync(bundled: config[AppConfig.Key.githubToken.rawValue] ?? "", store: tokenStore, log: log)
        await refresh(.appLaunch)
    }

    func refresh(_ trigger: RefreshTrigger, at instant: Date = .now) async {
        let ticket = nextTicket
        nextTicket += 1
        let outcome = await refresher.refresh(trigger: trigger, at: instant)
        // Read before the guard and assigned together with the Moment below, with no suspension in between,
        // so the card and the timeline always come from the same refresh.
        let timeline = await timelineRows(at: instant)
        guard ticket > appliedTicket else { return }
        appliedTicket = ticket

        state.moment = outcome.moment
        state.problem = Self.problem(after: outcome, trigger: trigger, previous: state.problem)
        state.cacheAge = outcome.cacheAge
        state.hasRefreshed = true
        state.timeline = timeline
        // The widget keeps the schedule it last built until iOS asks again, so after a fetch tell it to
        // rebuild from the feed just cached. A clock tick fetches nothing, so it has nothing new to show.
        if trigger.fetchesFeed {
            WidgetCenter.shared.reloadAllTimelines()
            log.info(.widget, "asked the widget to reload after a \(trigger.rawValue) refresh")
        }
        await LiveActivityHost.didRefresh(outcome, trigger: trigger)
    }

    /// The timeline from the cached feed. No cache, or one that doesn't decode, gives no rows: the Moment
    /// card already says what is wrong. Never logs plan text.
    private func timelineRows(at instant: Date) async -> [TimelineRow] {
        guard let cached = try? await feedCache.load() else { return [] }
        return (try? DayTimeline.rows(feedData: cached.body, at: instant, log: log)) ?? []
    }

    /// A fetch's answer replaces the last problem (none means it worked). A clock tick never fetches, so
    /// `nil` from it means "nothing new to say" and the last problem stays.
    static func problem(after outcome: RefreshOutcome, trigger: RefreshTrigger, previous: RefreshProblem?) -> RefreshProblem? {
        trigger.fetchesFeed ? outcome.problem : (outcome.problem ?? previous)
    }
}
