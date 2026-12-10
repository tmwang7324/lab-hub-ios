// `LiveActivityController` over ActivityKit: starts, updates and ends the one Live Activity, and watches
// every activity of type `LabHubActivityAttributes`, including ones the vault Action started by push.
//
// What it reports through `LiveActivityHost` to `AppDelegate`:
//   - the push-to-start token (`pushToStartTokens`),
//   - each activity's update token (`updateTokens`, with the activity id),
//   - the phone state: running, dismissed or none, with when it started (`phoneStates`).
//
// A swipe is an activity that goes from active or stale straight to dismissed without this controller
// ending it. Whether the phone reports that reliably in the background is on-phone test 4 (#23), so
// `LiveActivityHost.swipeReportable` stays false until that is answered.
//
// Logs go under `activity`: block ids and states only, never plan text or token bytes.

import ActivityKit
import Foundation
import LabHubCore

/// One update token and the activity it belongs to.
struct LiveActivityUpdateToken: Equatable, Sendable {
    let activityID: String
    let token: Data
}

enum LiveActivityControllerError: Error {
    /// `update` was asked for with no running activity.
    case noActivity
}

actor ActivityKitController: LiveActivityController {
    typealias Activity = ActivityKit.Activity<LabHubActivityAttributes>

    // Streams buffer recent values until AppDelegate consumes them.
    nonisolated let pushToStartTokens: AsyncStream<Data>
    nonisolated let updateTokens: AsyncStream<LiveActivityUpdateToken>
    nonisolated let phoneStates: AsyncStream<LiveActivityPhoneState>
    private let pushToStartContinuation: AsyncStream<Data>.Continuation
    private let updateTokenContinuation: AsyncStream<LiveActivityUpdateToken>.Continuation
    private let phoneStateContinuation: AsyncStream<LiveActivityPhoneState>.Continuation

    private let log: LabHubLog
    private let defaults: UserDefaults
    private let swipeReportable: Bool
    private let identityResolver: @Sendable (LiveActivityContentState) -> BlockIdentity?
    private let onDismissed: (@Sendable (LiveActivityContentState, BlockIdentity?, String) async -> Bool)?
    private static let startDatesKey = "LiveActivityStartDates"
    private static let snapshotsKey = "LiveActivityDisplayedSnapshots"

    /// Activities this controller is ending, so their `dismissed` is not read as a swipe.
    private var endingIDs: Set<String> = []
    private var observedIDs: Set<String> = []
    private var userDismissed = false
    private var began = false
    private struct SnapshotStorage: Codable {
        var displayed: [String: DisplayedActivitySnapshot]
        var pending: [String: DisplayedActivitySnapshot]
    }
    private var displayedBlocks: [String: DisplayedActivitySnapshot] = [:]
    private var pendingDismissals: [String: DisplayedActivitySnapshot] = [:]
    private var snapshotStorageReadable = true
    private var savingDismissals: Set<String> = []
    private var dismissedBlock: BlockIdentity?
    private var phonePublicationRevision: UInt64 = 0

    init(swipeReportable: Bool, log: LabHubLog = .shared, defaults: UserDefaults = .standard,
         identityResolver: @escaping @Sendable (LiveActivityContentState) -> BlockIdentity? = { _ in nil },
         onDismissed: (@Sendable (LiveActivityContentState, BlockIdentity?, String) async -> Bool)? = nil) {
        self.swipeReportable = swipeReportable
        self.log = log
        self.defaults = defaults
        self.identityResolver = identityResolver
        self.onDismissed = onDismissed
        if let data = defaults.data(forKey: Self.snapshotsKey) {
            if let saved = try? JSONDecoder().decode(SnapshotStorage.self, from: data) {
                displayedBlocks = saved.displayed
                pendingDismissals = saved.pending
            } else {
                // Unreadable snapshots would block every later save. Drop them: the activities still showing
                // are captured again from their content, and an unknown one abstains (no guessed identity).
                defaults.removeObject(forKey: Self.snapshotsKey)
                log.warning(.activity, "activity identity snapshots unreadable (\(data.count) bytes); cleared")
            }
        }
        (pushToStartTokens, pushToStartContinuation) = AsyncStream.makeStream(of: Data.self, bufferingPolicy: .bufferingNewest(1))
        (updateTokens, updateTokenContinuation) = AsyncStream.makeStream(of: LiveActivityUpdateToken.self, bufferingPolicy: .bufferingNewest(4))
        (phoneStates, phoneStateContinuation) = AsyncStream.makeStream(of: LiveActivityPhoneState.self, bufferingPolicy: .bufferingNewest(1))
    }

    // MARK: Observing

    /// Starts watching tokens and activities. Safe to call more than once.
    func beginObserving() {
        guard !began else { return }
        began = true
        let activities = Activity.activities
        let currentIDs = Set(activities.map(\.id))
        let retainedDates = startDates().filter { currentIDs.contains($0.key) }
        defaults.set(retainedDates, forKey: Self.startDatesKey)
        // Pending swipes may refer to activities already removed by iOS; retain their exact identity.
        displayedBlocks = displayedBlocks.filter { currentIDs.contains($0.key) || pendingDismissals[$0.key] != nil }
        saveSnapshots()
        for activity in activities { observe(id: activity.id, startedHere: false) }
        Task { await Self.watchPushToStartTokens(of: self) }
        Task { await Self.watchNewActivities(of: self) }
        publishPhoneState()
    }

    // The watchers run outside the actor and pass only ids and `Sendable` values back in: an `Activity`
    // itself is never sent across, which Swift 6 would reject.

    private nonisolated static func watchPushToStartTokens(of owner: ActivityKitController) async {
        for await data in Activity.pushToStartTokenUpdates {
            await owner.gotPushToStartToken(data)
        }
    }

    /// Includes activities the vault Action starts by push while the app is running.
    private nonisolated static func watchNewActivities(of owner: ActivityKitController) async {
        for await activity in Activity.activityUpdates {
            await owner.observe(id: activity.id, startedHere: false)
        }
    }

    private nonisolated static func watchTokens(id: String, of owner: ActivityKitController) async {
        guard let activity = Activity.activities.first(where: { $0.id == id }) else { return }
        for await token in activity.pushTokenUpdates {
            await owner.gotUpdateToken(token, for: id)
        }
    }

    private nonisolated static func watchState(id: String, of owner: ActivityKitController) async {
        guard let activity = Activity.activities.first(where: { $0.id == id }) else { return }
        var previous = activity.activityState
        for await state in activity.activityStateUpdates {
            await owner.stateChanged(id: id, from: previous, to: state, content: activity.content.state)
            previous = state
        }
    }

    private nonisolated static func watchContent(id: String, of owner: ActivityKitController) async {
        guard let activity = Activity.activities.first(where: { $0.id == id }) else { return }
        for await content in activity.contentUpdates {
            await owner.capture(content.state, for: id)
        }
    }

    private func capture(_ content: LiveActivityContentState, for id: String, trusted: Bool = false) {
        let identity = trusted ? identityResolver(content) : nil
        if let previous = displayedBlocks[id] {
            displayedBlocks[id] = previous.observing(content, trustedIdentity: identity)
        } else {
            displayedBlocks[id] = DisplayedActivitySnapshot(content: content, trustedIdentity: identity)
        }
        saveSnapshots()
    }

    private func saveSnapshots() {
        guard snapshotStorageReadable else { return }
        do {
            let data = try JSONEncoder().encode(SnapshotStorage(displayed: displayedBlocks, pending: pendingDismissals))
            defaults.set(data, forKey: Self.snapshotsKey)
        } catch {
            log.error(.activity, "activity identity snapshots could not be encoded (\(type(of: error)))")
        }
    }

    private func gotPushToStartToken(_ data: Data) {
        // Length only: a token is a credential for pushing to this phone.
        log.info(.push, "Live Activity push-to-start token received (\(data.count) bytes)")
        pushToStartContinuation.yield(data)
    }

    private func observe(id: String, startedHere: Bool) {
        guard observedIDs.insert(id).inserted else { return }
        if let content = Activity.activities.first(where: { $0.id == id })?.content.state {
            // First observation of a push-started activity cannot prove which task occupied this row
            // when the push was sent. Only reuse a matching snapshot, never today's row lookup.
            capture(content, for: id)
            clearDismissalIfNewBlock(content, for: id)
            if Activity.activities.first(where: { $0.id == id })?.activityState == .dismissed,
               let shown = displayedBlocks[id], shown.identity != nil {
                userDismissed = true
                pendingDismissals[id] = shown
                saveSnapshots()
                Task { await self.savePendingDismissal(id: id) }
            }
        }
        if startDates()[id] == nil {
            // An activity this controller did not start (the vault's push-to-start made it) has no recorded
            // start. Record the earlier of now and its block start, once, and persist it: it is the single
            // source of `started_at` for the vault, and it survives a relaunch.
            let blockStart = Activity.activities.first(where: { $0.id == id })?.content.state.start
            saveStartDate(LiveActivityPlan.conservativeStart(firstSeen: Date(), blockStart: blockStart), for: id)
            log.info(.activity, "no recorded start for a running activity: recorded the earlier of now and its block start")
        }
        log.info(.activity, "watching an activity (\(startedHere ? "started here" : "found"))")
        Task { await Self.watchTokens(id: id, of: self) }
        Task { await Self.watchState(id: id, of: self) }
        Task { await Self.watchContent(id: id, of: self) }
        publishPhoneState()
    }

    private func gotUpdateToken(_ data: Data, for id: String) {
        log.info(.push, "Live Activity update token received (\(data.count) bytes)")
        updateTokenContinuation.yield(LiveActivityUpdateToken(activityID: id, token: data))
    }

    private func stateChanged(id: String, from previous: ActivityState, to state: ActivityState,
                              content: LiveActivityContentState) async {
        guard state == .dismissed || state == .ended else {
            capture(content, for: id)
            return
        }
        if state == .dismissed, previous == .active || previous == .stale, !endingIDs.contains(id) {
            userDismissed = true
            // Its own content remains available even if Activity.activities no longer contains this id.
            capture(content, for: id)
            // Only a swipe with a known identity can be saved; one without stays unattributed (as in observe()).
            if let snapshot = displayedBlocks[id], snapshot.identity != nil { pendingDismissals[id] = snapshot }
            saveSnapshots()
            log.info(.activity, "the activity was dismissed from the lock screen")
            await savePendingDismissal(id: id)
        }
        endingIDs.remove(id)
        displayedBlocks[id] = nil
        saveSnapshots()
        forgetStartDate(for: id)
        publishPhoneState()
    }

    /// Retry failed persistence with the original displayed identity on the next app refresh.
    func retryPendingDismissals() async {
        for id in Array(pendingDismissals.keys) { await savePendingDismissal(id: id) }
    }

    private func savePendingDismissal(id: String) async {
        guard !savingDismissals.contains(id), let pending = pendingDismissals[id], let onDismissed else { return }
        savingDismissals.insert(id)
        defer { savingDismissals.remove(id) }
        guard await onDismissed(pending.content, pending.identity, id) else { return }
        pendingDismissals[id] = nil
        saveSnapshots()
        // The handler publishes the authoritative current plan after recording. Replaying an older
        // swipe must not replace a newer dismissal with the original pending request's identity.
        publishPhoneState()
    }

    private func clearDismissalIfNewBlock(_ content: LiveActivityContentState, for id: String) {
        guard let dismissedBlock else { return }
        if let current = displayedBlocks[id]?.observing(content).identity, current != dismissedBlock {
            self.dismissedBlock = nil
            userDismissed = false
        }
    }

    // MARK: LiveActivityController

    func status() async -> LiveActivityStatus {
        if let activity = running().first { return .active(activity.content.state) }
        return userDismissed ? .dismissed : .none
    }

    func start(_ content: LiveActivityContentState) async throws {
        let activity = try Activity.request(attributes: LabHubActivityAttributes(),
                                            content: Self.activityContent(content), pushType: .token)
        userDismissed = false
        capture(content, for: activity.id, trusted: true)
        clearDismissalIfNewBlock(content, for: activity.id)
        saveStartDate(Date(), for: activity.id)
        observe(id: activity.id, startedHere: true)
    }

    func update(_ content: LiveActivityContentState) async throws {
        guard !running().isEmpty else { throw LiveActivityControllerError.noActivity }
        let next = Self.activityContent(content)
        for activity in Activity.activities where activity.activityState == .active || activity.activityState == .stale {
            let identity = identityResolver(content)
            let snapshot = displayedBlocks[activity.id]?.observing(content, trustedIdentity: identity)
                ?? DisplayedActivitySnapshot(content: content, trustedIdentity: identity)
            await activity.update(next)
            if activity.content.state == content {
                displayedBlocks[activity.id] = snapshot
                saveSnapshots()
                clearDismissalIfNewBlock(content, for: activity.id)
            }
        }
    }

    func end() async {
        userDismissed = false
        for activity in Activity.activities {
            endingIDs.insert(activity.id)
            await activity.end(nil, dismissalPolicy: .immediate)
            displayedBlocks[activity.id] = nil
        }
        saveSnapshots()
        publishPhoneState()
    }

    /// The content ActivityKit holds. The stale date is the block's end, so the phone redraws it as ended
    /// on time with no network (ADR 0003). Can't refresh has no end of its own, so it never goes stale.
    static func activityContent(_ content: LiveActivityContentState) -> ActivityContent<LiveActivityContentState> {
        ActivityContent(state: content, staleDate: content.phase == .cantRefresh ? nil : content.end)
    }

    // MARK: Phone state

    private func running() -> [Activity] {
        Activity.activities.filter { $0.activityState == .active || $0.activityState == .stale }
    }

    /// What the vault Action should be told right now.
    func phoneState() -> LiveActivityPhoneState {
        if let activity = running().first {
            clearDismissalIfNewBlock(activity.content.state, for: activity.id)
            return LiveActivityPhoneState(activity: .running, startedAt: startDates()[activity.id],
                                          swipeReportable: swipeReportable, dismissedBlock: dismissedBlock)
        }
        return LiveActivityPhoneState(activity: userDismissed || dismissedBlock != nil ? .dismissed : .none,
                                      startedAt: nil, swipeReportable: swipeReportable, dismissedBlock: dismissedBlock)
    }

    func publicationRevision() -> UInt64 { phonePublicationRevision }

    /// Reserve before authoritative planning, so later callbacks invalidate earlier in-flight results.
    func beginAuthoritativePublication() -> UInt64 {
        phonePublicationRevision &+= 1
        return phonePublicationRevision
    }

    /// Conditional publication cannot overwrite a newer authoritative tap/swipe result.
    func publish(_ proposed: LiveActivityPhoneState, expectedRevision: UInt64? = nil) {
        if let expectedRevision, expectedRevision != phonePublicationRevision { return }
        // A refresh can finish after the user swiped. Check ActivityKit before accepting its earlier
        // running result, otherwise it would erase the dismissal just saved by the swipe handler.
        var state = proposed.activity == .running && running().isEmpty ? phoneState() : proposed
        if proposed.activity == .dismissed, let current = running().first {
            let shown = displayedBlocks[current.id]?.observing(current.content.state).identity
            if proposed.dismissedBlock == nil || shown != proposed.dismissedBlock { state = phoneState() }
        }
        if let identity = state.dismissedBlock {
            dismissedBlock = identity
        } else if state.activity == .running, let activity = running().first {
            clearDismissalIfNewBlock(activity.content.state, for: activity.id)
        }
        // Generic activity callbacks must not erase a known dismissal while no new block is running.
        if state.activity != .running, let dismissedBlock {
            phoneStateContinuation.yield(LiveActivityPhoneState(activity: .dismissed, startedAt: nil,
                swipeReportable: state.swipeReportable, dismissedBlock: dismissedBlock))
        } else {
            phoneStateContinuation.yield(state)
        }
    }

    private func publishPhoneState() {
        phoneStateContinuation.yield(phoneState())
    }

    // MARK: Start dates (kept across launches; ActivityKit doesn't expose them)

    private func startDates() -> [String: Date] {
        (defaults.dictionary(forKey: Self.startDatesKey) as? [String: Date]) ?? [:]
    }

    private func saveStartDate(_ date: Date, for id: String) {
        var all = startDates()
        all[id] = date
        defaults.set(all, forKey: Self.startDatesKey)
    }

    private func forgetStartDate(for id: String) {
        var all = startDates()
        all[id] = nil
        defaults.set(all, forKey: Self.startDatesKey)
    }
}
