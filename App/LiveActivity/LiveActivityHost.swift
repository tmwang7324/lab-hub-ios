// The app side of the Live Activity (ticket #22): carries out start, update and end through ActivityKit,
// and reports what #19's `PushTokenRegistrar` needs.
//
// `AppModel` passes this host's planner to `Refresher` and calls `didRefresh` after each refresh.
// The host publishes the resulting phone state, preferring the controller's saved start date.
// If an outcome has no Live Activity plan, `didRefresh` plans from the on-screen Moment.
//
// `AppDelegate` consumes these streams and forwards their values to `PushTokenCenter`:
//   LiveActivityHost.pushToStartTokens  : Data                      the Live Activity push-to-start token
//   LiveActivityHost.updateTokens       : LiveActivityUpdateToken   an activity's update token + activity id
//   LiveActivityHost.phoneStates        : LiveActivityPhoneState    running / dismissed / none, started_at
// `LiveActivityHost.start()` begins watching and is safe to call more than once.

import Foundation
import LabHubCore

@MainActor
enum LiveActivityHost {
    /// Whether this phone reports a swipe reliably while the app is in the background. Unknown until
    /// on-phone test 4 (#23); `false` makes the vault treat `dismissed` as `none`. Flip it there.
    nonisolated static let swipeReportable = false

    nonisolated private static let cacheDirectory = LabHubStores.cacheDirectory(config: LabHubStores.configValues())
    nonisolated static let dismissalStore = AppGroupDismissalStore(directory: cacheDirectory)

    nonisolated static let controller = ActivityKitController(
        swipeReportable: swipeReportable,
        identityResolver: { content in
            guard let feed = cachedFeed() else { return nil }
            return BlockDismissal.resolve(blockID: content.blockID, feedData: feed.body)?.identity
        },
        onDismissed: { content, identity, activityID in
            await persistSwipe(content: content, identity: identity, activityID: activityID)
        })

    /// The planner for `Refresher(liveActivity:)`. It decides starts, updates and ends from each refresh.
    nonisolated static let planner = LiveActivityPlanner(controller: controller, swipeReportable: swipeReportable,
                                                         dismissals: dismissalStore)

    nonisolated static var pushToStartTokens: AsyncStream<Data> { controller.pushToStartTokens }
    nonisolated static var updateTokens: AsyncStream<LiveActivityUpdateToken> { controller.updateTokens }
    nonisolated static var phoneStates: AsyncStream<LiveActivityPhoneState> { controller.phoneStates }

    private static var installation: Task<Void, Never>?

    /// Installs the queue callback exactly once, including when an intent starts the app process.
    static func start() {
        guard installation == nil else { return }
        installation = Task {
            await controller.beginObserving()
            await EventQueueHost.installPersistedHandler { event in
                await persistQueuedDismissal(event)
            }
        }
    }

    /// Call before the first planner refresh: a tap saved just before process termination must replay
    /// its local dismissal before the planner can restart that block. Nothing here waits for the vault.
    static func prepare() async {
        start()
        await installation?.value
        await controller.retryPendingDismissals()
        await EventQueueHost.retryPersistedDismissals()
    }

    static func didRefresh(_ outcome: RefreshOutcome, trigger: RefreshTrigger) async {
        await prepare()
        let activity: LiveActivityOutcome
        if let planned = outcome.liveActivity {
            activity = planned
        } else {
            // Not wired into the Refresher: plan here, from the Moment that is on screen.
            activity = await planner.plan(moment: outcome.moment, trigger: trigger, at: .now,
                                          feedData: cachedFeed()?.body)
        }
        // One source of `started_at`: the controller's persisted start date, which survives a relaunch and
        // covers an activity the vault's push started. The planner's value (memory only) is a fallback for
        // when the controller has none.
        var state = activity.phoneState
        if state.activity == .running {
            let persisted = await controller.phoneState().startedAt
            state = LiveActivityPhoneState(activity: .running, startedAt: persisted ?? state.startedAt,
                                           swipeReportable: state.swipeReportable, dismissedBlock: state.dismissedBlock)
        }
        await controller.publish(state)
    }

    nonisolated private static func cachedFeed() -> CachedFeed? {
        try? AppGroupFeedCache(directory: cacheDirectory).loadSynchronously()
    }

    /// The stable event receipt makes replay after a crash idempotent even before the bridge saves its
    /// acknowledgement. The event contains the task/duplicate-count snapshot from the successful save.
    /// A later feed edit must not redirect this tap to whichever task now occupies its original row.
    nonisolated private static func persistQueuedDismissal(_ event: BlockEvent) async -> Bool {
        let parts = event.blockID.split(separator: "#", omittingEmptySubsequences: false)
        guard parts.count == 2, let row = Int(parts[1]), row > 0 else {
            LabHubLog.shared.error(.activity, "queued event has an invalid block id; dismissal not recorded")
            return false
        }
        let identity = BlockIdentity(planDate: String(parts[0]), taskText: event.taskText, row: row,
                                     originalTaskCount: event.originalTaskCount)
        do {
            try await planner.dismiss(identity: identity, feedData: cachedFeed()?.body,
                                      observationID: "event:" + event.eventID.uuidString)
            await controller.publishPersistedDismissal(identity)
            return true
        } catch {
            LabHubLog.shared.error(.activity, "queued tap dismissal could not be saved (\(type(of: error))); will retry")
            return false
        }
    }

    /// Use the identity captured while the block was displayed, so a row edit cannot redirect a swipe.
    nonisolated private static func persistSwipe(content: LiveActivityContentState,
                                                 identity: BlockIdentity?, activityID: String) async -> BlockIdentity? {
        let feed = cachedFeed()?.body
        guard let dismissed = identity else {
            // With no original identity, a task now on the old row may be unrelated. Never guess.
            LabHubLog.shared.warning(.activity, "dismissed activity has no captured block identity")
            return nil
        }
        do {
            try await planner.dismiss(identity: dismissed, feedData: feed, observationID: "swipe:" + activityID)
            return dismissed
        } catch {
            LabHubLog.shared.error(.activity, "swipe dismissal could not be saved (\(type(of: error))); will retry")
            return nil
        }
    }
}
