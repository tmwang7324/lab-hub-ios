// Push wiring (#19). LabHubApp installs this class with @UIApplicationDelegateAdaptor.
//   - Asks iOS for a device token at launch (a silent push needs no permission prompt) and hands it to
//     `PushTokenCenter`, which writes it to the vault repo's variables.
//   - A feed-changed push (`{"lab_hub": "feed_changed"}`, no plan data) runs a refresh with the
//     `feedChangedPush` trigger. Any other push is ignored.
// Needs the remote-notification background mode and aps-environment entitlement, both already set.
// Logs under `push`, never a token.

import LabHubCore
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        application.registerForRemoteNotifications()
        Self.forwardLiveActivityTokens()
        return true
    }

    /// The Live Activity host (#22) publishes tokens and the phone state as streams; this is their one
    /// consumer, and `PushTokenCenter` is the one writer of those variables.
    private static func forwardLiveActivityTokens() {
        LiveActivityHost.start()
        Task { @MainActor in
            for await token in LiveActivityHost.pushToStartTokens { await PushTokenCenter.shared.pushToStartToken(token) }
        }
        Task { @MainActor in
            for await update in LiveActivityHost.updateTokens { await PushTokenCenter.shared.updateToken(update.token) }
        }
        Task { @MainActor in
            for await state in LiveActivityHost.phoneStates { await PushTokenCenter.shared.phoneState(state) }
        }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        LabHubLog.shared.info(.push, "iOS issued a device token (\(deviceToken.count) bytes)")
        Task { @MainActor in await PushTokenCenter.shared.deviceToken(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        Task { @MainActor in PushTokenCenter.shared.registrationFailed(error) }
    }

    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        guard let trigger = FeedChangedPush.trigger(for: userInfo) else {
            LabHubLog.shared.info(.push, "a push arrived that is not a feed-changed push; ignored")
            return .noData
        }
        LabHubLog.shared.info(.push, "feed-changed push received; refreshing")
        await AppModel.shared.refresh(trigger)
        return .newData
    }
}
