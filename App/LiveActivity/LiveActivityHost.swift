// The app side of the Live Activity (ticket #22): carries out start, update and end through ActivityKit,
// and reports what #19's `PushTokenRegistrar` needs.
//
// WIRING. `AppModel` calls `didRefresh` after every refresh. The planner (LabHubCore) decides what to do,
// so `AppModel` should build its `Refresher` with `liveActivity: LiveActivityHost.planner`; then
// `outcome.liveActivity` is set and `didRefresh` only forwards the phone state. If it isn't wired,
// `didRefresh` plans by itself with the same planner (the kind of a waiting block is then assumed work,
// which only changes the content state's `kind`; buttons need phase `block`, so they are unaffected).
//
// FOR #19 (all `AsyncStream`s that keep the newest value until a consumer starts, so plugging in late
// loses nothing; each has one consumer):
//   LiveActivityHost.pushToStartTokens  : Data                      the Live Activity push-to-start token
//   LiveActivityHost.updateTokens       : LiveActivityUpdateToken   an activity's update token + activity id
//   LiveActivityHost.phoneStates        : LiveActivityPhoneState    running / dismissed / none, started_at
// `LiveActivityHost.start()` begins watching; `AppModel` and `didRefresh` call it, and it is idempotent.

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
