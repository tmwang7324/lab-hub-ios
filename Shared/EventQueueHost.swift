// The one Event queue of the process, and the one way a tap reaches it. The app's buttons and the Live
// Activity's buttons (#29) both call `mark`, so they build the same Block event (ADR 0005).
//
// The queue's list lives in the App Group container, next to the cached feed. The sender uses the Keychain
// token, which needs Actions read and write on the vault repo. Never logs task text or notes.

import Foundation
import LabHubCore

enum EventQueueHost {
    static let shared: EventQueue = {
        let config = LabHubStores.configValues()
        let directory = LabHubStores.cacheDirectory(config: config)
        return EventQueue(store: AppGroupEventStore(directory: directory),
                          sender: GitHubDispatchSender(tokenStore: LabHubStores.tokenStore(config: config)))
    }()

    /// Marks a block: finds its real task text in the cached feed, then queues the event and starts sending.
    /// Returns `false`, queuing nothing, when the cache holds no such block (a tap on a plan that isn't there).
    /// The call returns when the queue has finished sending what it can, which can take minutes (it waits for
    /// the vault's run), so callers that must not wait start it in a `Task`.
    @discardableResult
    static func mark(blockID: String, status: TapStatus, note: String? = nil, at: Date = .now) async -> Bool {
        let config = LabHubStores.configValues()
        let cache = AppGroupFeedCache(directory: LabHubStores.cacheDirectory(config: config))
        guard let cached = try? await cache.load(), let text = BlockLookup.taskText(blockID: blockID, feedData: cached.body) else {
            LabHubLog.shared.warning(.activity, "block \(blockID) not marked: it is not in the cached feed")
            return false
        }
        await shared.markBlock(blockID: blockID, taskText: text, status: status, note: note, at: at)
        return true
    }
}
