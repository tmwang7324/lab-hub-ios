// The one Event queue of the process, and the one way a tap reaches it. The app's buttons and the Live
// Activity's buttons (#29) both call `mark`, so they build the same Block event (ADR 0005).
//
// The queue's list lives in the App Group container, next to the cached feed. The sender uses the Keychain
// token, which needs Actions read and write on the vault repo. Never logs task text or notes.

import Foundation
import LabHubCore

enum EventQueueHost {
    private static let dismissalBridge = TapDismissalBridge(
        directory: LabHubStores.cacheDirectory(config: LabHubStores.configValues()))

    /// Installed by the app host; this file is also compiled by the widget and names no app-only type.
    static func installPersistedHandler(_ handler: @escaping @Sendable (QueuedBlockDismissal) async -> Bool) async {
        await dismissalBridge.install(handler)
        await retryPersistedDismissals()
    }

    static func retryPersistedDismissals() async {
        await dismissalBridge.retryPending()
        await shared.replayPersistedEvents()
    }

    static func hasPendingDismissal() async -> Bool { await dismissalBridge.hasPending() }

    static let shared: EventQueue = {
        let config = LabHubStores.configValues()
        let directory = LabHubStores.cacheDirectory(config: config)
        return EventQueue(store: AppGroupEventStore(directory: directory),
                          sender: GitHubDispatchSender(tokenStore: LabHubStores.tokenStore(config: config)),
                          onPersisted: { event in await dismissalBridge.apply(event) })
    }()

    /// Marks a block: finds its real task text in the cached feed, then queues the event and starts sending.
    /// Returns `nil`, queuing nothing, when the cache holds no such block (a tap on a plan that isn't there),
    /// otherwise what the queue did (`.notSaved` means the tap can be lost if the app closes before it lands).
    /// The call returns when the queue has finished sending what it can, which can take minutes (it waits for
    /// the vault's run), so callers that must not wait start it in a `Task`.
    @discardableResult
    static func mark(blockID: String, status: TapStatus, note: String? = nil, at: Date = .now,
                     expectedIdentity: BlockIdentity? = nil) async -> EnqueueResult? {
        guard let tap = await cachedTap(blockID: blockID, expectedIdentity: expectedIdentity) else { return nil }
        return await shared.markBlock(blockID: blockID, taskText: tap.text, status: status, note: note, at: at,
                                      originalTaskCount: tap.count)
    }

    /// How long a Live Activity button waits for the send before its intent returns. iOS gives an intent a
    /// short run; the tap is already saved by then, so a send that isn't done goes on later (the app's next
    /// drain) and the vault skips an event it has already applied.
    static let intentSendLimit: Duration = .seconds(25)

    /// A Live Activity button's tap: find the real task text, save the event, then try to send it for up to
    /// `intentSendLimit`. The save comes first, so the tap survives the process ending. The send is not
    /// cancelled at the limit; the intent just stops waiting for it. Returns `false` when the cache has
    /// no such block or its tap could not be saved locally.
    @discardableResult
    static func markFromIntent(blockID: String, status: TapStatus, at: Date = .now,
                               expectedIdentity: BlockIdentity? = nil) async -> Bool {
        guard let expectedIdentity,
              let tap = await cachedTap(blockID: blockID, expectedIdentity: expectedIdentity) else { return false }
        let queue = shared
        let result = await queue.enqueue(blockID: blockID, taskText: tap.text, status: status, note: nil, at: at,
                                          originalTaskCount: tap.count)
        // Race the send against the limit. Two unstructured tasks and a stream, because waiting on a task's
        // `value` ignores cancellation: a task group would not return before the send did.
        let (finished, finish) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let timer = Task { try? await Task.sleep(for: intentSendLimit); finish.yield() }
        Task { await queue.drain(); finish.yield() }
        for await _ in finished { break }
        timer.cancel()
        return result != .notSaved
    }

    /// Recheck before opening a Failed note; submission validates the same snapshot again.
    static func canMark(blockID: String, expectedIdentity: BlockIdentity) async -> Bool {
        guard let _ = await cachedTap(blockID: blockID, expectedIdentity: expectedIdentity) else { return false }
        return true
    }

    private static func cachedTap(blockID: String, expectedIdentity: BlockIdentity? = nil) async -> (text: String, count: Int)? {
        let config = LabHubStores.configValues()
        let cache = AppGroupFeedCache(directory: LabHubStores.cacheDirectory(config: config))
        guard let cached = try? await cache.load() else { return nil }
        if let expectedIdentity {
            guard blockID == "\(expectedIdentity.planDate)#\(expectedIdentity.row)",
                  let target = BlockLookup.tapTarget(expectedIdentity: expectedIdentity, feedData: cached.body) else {
                LabHubLog.shared.warning(.activity, "block \(blockID) not marked: the displayed task no longer matches")
                return nil
            }
            return (target.taskText, target.sameTaskCount)
        }
        guard let text = BlockLookup.taskText(blockID: blockID, feedData: cached.body),
              let block = BlockDismissal.resolve(blockID: blockID, feedData: cached.body) else {
            LabHubLog.shared.warning(.activity, "block \(blockID) not marked: it is not in the cached feed")
            return nil
        }
        return (text, block.sameTaskCount)
    }
}
