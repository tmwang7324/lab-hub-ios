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

    nonisolated static let controller = ActivityKitController(swipeReportable: swipeReportable)

    /// The planner for `Refresher(liveActivity:)`. It decides starts, updates and ends from each refresh.
    nonisolated static let planner = LiveActivityPlanner(controller: controller, swipeReportable: swipeReportable)

    nonisolated static var pushToStartTokens: AsyncStream<Data> { controller.pushToStartTokens }
    nonisolated static var updateTokens: AsyncStream<LiveActivityUpdateToken> { controller.updateTokens }
    nonisolated static var phoneStates: AsyncStream<LiveActivityPhoneState> { controller.phoneStates }

    /// Starts watching tokens, activities and swipes. Idempotent.
    static func start() {
        Task { await controller.beginObserving() }
    }

    static func didRefresh(_ outcome: RefreshOutcome, trigger: RefreshTrigger) async {
        start()
        let activity: LiveActivityOutcome
        if let planned = outcome.liveActivity {
            activity = planned
        } else {
            // Not wired into the Refresher: plan here, from the Moment that is on screen.
            activity = await planner.plan(moment: outcome.moment, trigger: trigger, at: .now)
        }
        // One source of `started_at`: the controller's persisted start date, which survives a relaunch and
        // covers an activity the vault's push started. The planner's value (memory only) is a fallback for
        // when the controller has none.
        var state = activity.phoneState
        if state.activity == .running {
            let persisted = await controller.phoneState().startedAt
            state = LiveActivityPhoneState(activity: .running, startedAt: persisted ?? state.startedAt,
                                           swipeReportable: state.swipeReportable)
        }
        await controller.publish(state)
    }
}
