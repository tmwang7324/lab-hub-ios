// Wires LabHubCore's Refresher to the screen. Holds no rules of its own except which refresh problem to
// keep on screen. Logs through LabHubLog, never a token or plan text.

import Foundation
import LabHubCore
import Observation
import UIKit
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

    /// A tap on Done for a block (the current card or a timeline row; see `mark(blockID:status:note:at:)`).
    /// Skip doesn't come here: it opens the what-happened form, which sends the Skipped event with its note.
    func mark(_ status: TapStatus, blockID: String, at instant: Date = .now) {
        mark(blockID: blockID, status: status, note: nil, at: instant)
    }

    /// Queues a tap and starts sending it. The send waits for the vault's run, so it runs in a `Task` with
    /// background time (the phone is usually locked right after a tap); the buttons give way to a "Marked"
    /// line at once. The what-happened form calls this for Skip, with the note. The block is looked up in
    /// `state.timeline` (not the Moment, so a past or future block works); a row that can't be marked
    /// (a break, or already done or failed) is ignored; a skipped row takes only Done, sent by the form (ADR 0009). `failed` is never created here: the vault
    /// decides it from a late Done (ADR 0008).
    func mark(blockID: String, status: TapStatus, note: String?, at instant: Date = .now,
              expectedIdentity: BlockIdentity? = nil) {
        let row = state.timeline.first(where: { $0.blockID == blockID })
        // Done on a block the plan shows skipped: you finished it after all (the form sends it, with a note).
        let doneAfterSkip = status == .done && row?.canMarkDoneAfterSkip == true
        if let row, !row.canMark, !doneAfterSkip {
            // Same rule as below: a typed note must never vanish silently.
            if note != nil { state.notice = "This block is already answered in the plan, so your note was not sent." }
            return
        }
        if let existing = state.marked[blockID], !(doneAfterSkip && existing.status == .skipped) {
            // First tap wins. A note typed into the form for a block that already has a tap would vanish
            // silently, so say so.
            if note != nil { state.notice = "This block is already marked \(existing.status.rawValue), so your note was not sent." }
            return
        }
        state.notice = nil
        state.marked[blockID] = WaitingMark(status: status, tappedAt: instant)

        // let block = state.moment.block(for: blockID)
        // if block.end < instant {
        //     // trigger failure logic

        // }
        Task {
            let result = await Self.withBackgroundTime("send tap") {
                await EventQueueHost.mark(blockID: blockID, status: status, note: note, at: instant,
                                          expectedIdentity: expectedIdentity)
            }
            if result == nil {
                state.marked[blockID] = nil  // nothing was queued, so offer the buttons again
                state.notice = "Can't mark this block yet: today's plan isn't loaded. Pull down to refresh."
            }
            if result == .duplicate, doneAfterSkip {
                // The Skip is still waiting in the queue, so this Done was not queued. Offer Done again.
                state.marked[blockID] = nil
                state.notice = "Your Skip on this block is still being sent, so the Done was not. Try again once it shows as skipped."
            }
            if result == .notSaved {
                state.notice = "A tap could not be saved on this phone. It is being sent, but it can be lost if the app closes first."
            } else if result != nil, await EventQueueHost.hasPendingDismissal() {
                state.notice = "Your tap is saved. Its tracker could not be dismissed yet; the app will retry."
            }
            state.sendProblem = await EventQueueHost.shared.lastProblem
        }
    }

    /// Sends what is waiting, if anything. Not awaited by refreshes: a send waits for the vault's run.
    private func drainQueue() async {
        guard await EventQueueHost.shared.pending > 0 else { return }
        await Self.withBackgroundTime("send taps") { await EventQueueHost.shared.drain() }
        state.sendProblem = await EventQueueHost.shared.lastProblem
    }

    /// Runs `work` with background time, so a send that has started can finish after the phone locks.
    /// iOS ends the time after about 30 seconds; the vault's run can take longer, in which case the event stays
    /// queued and the vault skips it if it is sent again (its Event-Id is already there).
    private static func withBackgroundTime<T>(_ name: String, _ work: () async -> T) async -> T {
        let handle = BackgroundTaskHandle()
        handle.id = UIApplication.shared.beginBackgroundTask(withName: name) { [handle] in
            MainActor.assumeIsolated { handle.end() }
        }
        let result = await work()
        handle.end()
        return result
    }

    /// Launch: check the config, copy the bundled token into the Keychain, then refresh. Once only.
    func start() async {
        guard !started else { return }
        started = true
        let issues = AppConfig.validate(config, log: log)
        state.config = ScreenState.configRows(from: issues)
        // Before the first fetch, so the transport reads the token this build carries.
        _ = await TokenSync.sync(bundled: config[AppConfig.Key.githubToken.rawValue] ?? "", store: tokenStore, log: log)
        // The screen's "waiting to be sent" count, and which blocks have a tap waiting (also after a restart),
        // follow the queue; so does the notice for a tap the vault refused.
        Task {
            let queue = EventQueueHost.shared
            for await count in await queue.pendingCounts() {
                state.pendingEvents = count
                for (blockID, waiting) in await queue.waitingMarks { state.marked[blockID] = waiting }
                if count > 0, await queue.saveFailed {
                    state.notice = "A tap could not be saved on this phone. It is being sent, but it can be lost if the app closes first."
                }
            }
        }
        Task {
            for await blockID in await EventQueueHost.shared.drops() {
                state.marked[blockID] = nil
                state.notice = "The vault did not accept a tap. That block still shows as it is in the plan; the tap is kept and tried again when the app next opens, or when you tap the block again."
            }
        }
        await refresh(.appLaunch)
    }

    func refresh(_ trigger: RefreshTrigger, at instant: Date = .now) async {
        let ticket = nextTicket
        nextTicket += 1
        // Install/replay safely queued dismissals before the planner considers starting a tracker.
        await LiveActivityHost.prepare()
        let publicationRevision = await LiveActivityHost.controller.publicationRevision()
        let outcome = await refresher.refresh(trigger: trigger, at: instant)
        // Read before the guard and assigned together with the Moment below, with no suspension in between,
        // so the card, the timeline and the deadlines always come from the same refresh.
        let cached = try? await feedCache.load()
        let timeline = timelineRows(cached?.body, at: instant)
        // Rebuilt on every refresh, clock tick included, so labels and overdue turn at midnight without a fetch.
        let deadlines = DeadlineList.section(feedData: cached?.body, at: instant, log: log)
        guard ticket > appliedTicket else { return }
        appliedTicket = ticket

        state.moment = outcome.moment
        state.problem = Self.problem(after: outcome, trigger: trigger, previous: state.problem)
        state.cacheAge = outcome.cacheAge
        state.hasRefreshed = true
        state.timeline = timeline
        state.deadlines = deadlines
        // The widget keeps the schedule it last built until iOS asks again, so after a fetch tell it to
        // rebuild from the feed just cached. A clock tick fetches nothing, so it has nothing new to show.
        if trigger.fetchesFeed {
            WidgetCenter.shared.reloadAllTimelines()
            log.info(.widget, "asked the widget to reload after a \(trigger.rawValue) refresh")
        }
        // Every refresh (launch, foreground, pull, feed push, and the minute tick) sends what is still waiting.
        // Not awaited: a send waits for the vault's run.
        Task { await drainQueue() }
        await LiveActivityHost.didRefresh(outcome, trigger: trigger, publicationRevision: publicationRevision)
    }

    /// The timeline from the cached feed. No cache, or one that doesn't decode, gives no rows: the Moment
    /// card already says what is wrong. Never logs plan text.
    private func timelineRows(_ feedData: Data?, at instant: Date) -> [TimelineRow] {
        guard let feedData else { return [] }
        return (try? DayTimeline.rows(feedData: feedData, at: instant, log: log)) ?? []
    }

    /// A fetch's answer replaces the last problem (none means it worked). A clock tick never fetches, so
    /// `nil` from it means "nothing new to say" and the last problem stays.
    static func problem(after outcome: RefreshOutcome, trigger: RefreshTrigger, previous: RefreshProblem?) -> RefreshProblem? {
        trigger.fetchesFeed ? outcome.problem : (outcome.problem ?? previous)
    }
}

/// One background-task assignment, ended once. Main actor only.
@MainActor
private final class BackgroundTaskHandle {
    var id = UIBackgroundTaskIdentifier.invalid

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
