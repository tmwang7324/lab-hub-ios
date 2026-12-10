// What the Live Activity does and shows after a refresh (spec #8, ADR 0003). Everything here is pure
// except `LiveActivityPlanner`, which holds the swipe rule's memory and calls the controller.
//
// The content state holds a block id and times only. The view turns them into text with
// `LiveActivityPlan.text(for:cachedFeed:)`, which gets the private rule from `Moment` (the only place
// it lives). Logs go under `activity` and hold block ids, never plan text.

import Foundation

// MARK: - Kind mapping

extension LiveActivityContentState.Kind {
    /// The one place a feed block's kind becomes a content state's kind. An exhaustive switch, so a new
    /// feed kind fails to compile here instead of quietly falling back to work.
    init(_ kind: Block.Kind) {
        switch kind {
        case .work: self = .work
        case .break: self = .break
        }
    }
}

// MARK: - The plan

public enum LiveActivityPlan {
    /// What the view shows when the feed could not be refreshed. It points to the app.
    public static let cantRefreshText = "Can't refresh. Open Lab Hub."

    /// Content state for a Moment, or `nil` when nothing is left (the activity ends).
    ///
    /// `nextKind` is the kind of the block a `.waiting` Moment names, which the Moment does not carry.
    /// Can't refresh names no block here: the id is empty and both times are `instant`. The vault
    /// Action's own push names the last ended block when there is one, so the two differ; `decide`
    /// therefore compares phase only for can't refresh and never updates between them.
    public static func contentState(for moment: Moment, nextKind: LiveActivityContentState.Kind = .work,
                                    at instant: Date) -> LiveActivityContentState? {
        switch moment {
        case .inBlock(_, let id, let start, let end, _):
            LiveActivityContentState(blockID: id, start: start, end: end, kind: .work, phase: .block)
        case .inBreak(_, let id, let start, let end, _):
            LiveActivityContentState(blockID: id, start: start, end: end, kind: .break, phase: .block)
        case .waiting(_, let id, let start, let end, _):
            LiveActivityContentState(blockID: id, start: start, end: end, kind: nextKind, phase: .waiting)
        case .cantRefresh:
            LiveActivityContentState(blockID: "", start: instant, end: instant, kind: .work, phase: .cantRefresh)
        case .nothingLeft:
            nil
        }
    }

    /// Done, Failed and What happened? show for a work block only. They follow the content, not the
    /// clock: once the block ends the view still holds its content until the next block's content
    /// replaces it, so the buttons stay until then.
    public static func showsButtons(for content: LiveActivityContentState) -> Bool {
        content.kind == .work && content.phase == .block
    }

    /// Whether a running activity keeps showing its work block instead of the new content.
    ///
    /// Spec #8 says the buttons stay after the work block ends "until the next block takes over". That
    /// means the next block's content (`.inBlock` or `.inBreak`). The waiting state (a gap) is not a block
    /// taking over, so a work block's content is held through it. Can't refresh and nothing left are not
    /// held (they replace or end the activity as before), and a waiting state after a break, or with
    /// nothing running, is not held either.
    static func holdsWorkBlock(current: LiveActivityContentState, over new: LiveActivityContentState?) -> Bool {
        showsButtons(for: current) && new?.phase == .waiting
    }

    /// The start time to record for a running activity the app did not start (the vault's push-to-start
    /// made it). The app first sees it some time after iOS started it, so the first sighting can be hours
    /// late. The content state's `start` (the block start) is an upper bound on when it began, so the earlier
    /// of the two is used: an earlier start only makes the vault's restart earlier, which is safe against
    /// iOS's 8 h limit. The planner does not use this; the app's controller records it once and persists it.
    public static func conservativeStart(firstSeen: Date, blockStart: Date?) -> Date {
        guard let blockStart else { return firstSeen }
        return min(firstSeen, blockStart)
    }

    /// Triggers that may start an activity: the app is on screen. A widget timeline runs in the
    /// extension and a feed-changed push in the background, and neither can start one.
    static func mayStart(on trigger: RefreshTrigger) -> Bool {
        switch trigger {
        case .appLaunch, .foreground, .pullToRefresh, .clockTick: true
        case .widgetTimeline, .feedChangedPush: false
        }
    }

    /// Triggers that end a swipe's suppression.
    static func clearsSwipe(_ trigger: RefreshTrigger) -> Bool {
        trigger == .appLaunch || trigger == .foreground
    }

    enum Step: Equatable {
        case start(LiveActivityContentState)
        case update(LiveActivityContentState)
        case end
        case none
        case suppressed
    }

    /// The one decision: what to ask the controller for.
    static func decide(content: LiveActivityContentState?, status: LiveActivityStatus,
                       mayStart: Bool, suppressed: Bool) -> Step {
        guard let content else {
            if case .active = status { return .end }
            return .none
        }
        if suppressed {
            if case .active = status { return .end }
            return .suppressed
        }
        if case .active(let current) = status {
            // A running can't-refresh activity already shows it. Its id and times (the vault's last ended
            // block, or this plan's refresh instant) would otherwise differ on every tick.
            if content.phase == .cantRefresh, current.phase == .cantRefresh { return .none }
            return current == content ? .none : .update(content)
        }
        guard content.phase != .cantRefresh else { return .none }
        return mayStart ? .start(content) : .none
    }
}

// MARK: - Text lookup

/// What the view shows for a content state, and whether the phone should fetch.
public struct LiveActivityText: Equatable, Sendable {
    public let text: String
    /// The cached feed doesn't match the push, so the phone should fetch.
    public let fetchRequested: Bool
    /// The cached feed is stale at the instant the caller asked about (CONTEXT.md, Stale feed), so the
    /// view can mark the block. `false` when there is no readable cached feed.
    public let isStale: Bool

    public init(text: String, fetchRequested: Bool, isStale: Bool = false) {
        self.text = text
        self.fetchRequested = fetchRequested
        self.isStale = isStale
    }
}

extension LiveActivityPlan {
    /// The text for a content state, from the cached feed bytes.
    ///
    /// A cached block with the same id and times gives its display text ("Busy" if private). Times that
    /// differ, or a block that is missing, give "Block · until <end>" and ask for a fetch (ADR 0003).
    ///
    /// `instant` is when the view is drawn: staleness is judged then, while the block is found at its own start.
    public static func text(for content: LiveActivityContentState, cachedFeed: Data?, at instant: Date = Date(),
                            timeZone: TimeZone = .current, log: LabHubLog = .shared) -> LiveActivityText {
        if content.phase == .cantRefresh {
            return LiveActivityText(text: cantRefreshText, fetchRequested: false)
        }
        let fallbackText = "Block \u{00B7} until \(clock(content.end, in: timeZone))"
        var fallback = LiveActivityText(text: fallbackText, fetchRequested: true)
        guard let cachedFeed else {
            log.info(.activity, "text for \(content.blockID): no cached feed; fallback, fetch requested")
            return fallback
        }
        // At the block's own start it is current, so the Moment names it with the one private rule.
        let quiet = LabHubLog(sinks: [])
        guard let feed = try? Feed.decode(cachedFeed, log: quiet) else {
            log.warning(.activity, "text for \(content.blockID): the cached feed can't be read; fallback, fetch requested")
            return fallback
        }
        let isStale = feed.isStale(at: instant)
        let moment = Moment.resolve(feed: feed, at: content.start, log: quiet)
        fallback = LiveActivityText(text: fallbackText, fetchRequested: true, isStale: isStale)
        let named: (text: String, id: String, start: Date, end: Date)?
        switch moment {
        case .inBlock(let t, let id, let s, let e, _), .inBreak(let t, let id, let s, let e, _), .waiting(let t, let id, let s, let e, _):
            named = (t, id, s, e)
        case .nothingLeft, .cantRefresh:
            named = nil
        }
        guard let named, named.id == content.blockID else {
            log.info(.activity, "text for \(content.blockID): not in the cached feed; fallback, fetch requested")
            return fallback
        }
        guard named.start == content.start, named.end == content.end else {
            log.info(.activity, "text for \(content.blockID): the cached times differ; fallback, fetch requested")
            return fallback
        }
        log.info(.activity, "text for \(content.blockID): from the cached feed")
        return LiveActivityText(text: named.text, fetchRequested: false, isStale: isStale)
    }

    /// `h:mm AM`, spelled out so the text doesn't change with the OS's spacing characters.
    public static func clock(_ date: Date, in zone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        return "\(hour12):\(String(format: "%02d", parts.minute ?? 0)) \(hour < 12 ? "AM" : "PM")"
    }
}

// MARK: - Phone state for the vault Action

/// What the phone reports to the vault's Action (`LA_PHONE_STATE`, written by #19):
/// `{activity, started_at, swipe_reportable}`.
public struct LiveActivityPhoneState: Equatable, Sendable {
    public enum Activity: String, CaseIterable, Sendable {
        case running, none, dismissed, unknown
    }

    public let activity: Activity
    /// When the running activity started, if the app knows. Without it the Action plans no restart.
    public let startedAt: Date?
    /// Whether this phone can tell a swipe from an ended activity. When `false` the Action treats
    /// `dismissed` as `none`.
    public let swipeReportable: Bool
    /// The block the user dismissed, if any (`dismissed_block`; ADR 0006). Only a digest of the task.
    public let dismissedBlock: BlockIdentity?

    public init(activity: Activity, startedAt: Date?, swipeReportable: Bool, dismissedBlock: BlockIdentity? = nil) {
        self.activity = activity
        self.startedAt = startedAt
        self.swipeReportable = swipeReportable
        self.dismissedBlock = dismissedBlock
    }

    /// Metadata enrichment must reach the vault even though it does not change block identity.
    public static func == (lhs: LiveActivityPhoneState, rhs: LiveActivityPhoneState) -> Bool {
        lhs.activity == rhs.activity && lhs.startedAt == rhs.startedAt
            && lhs.swipeReportable == rhs.swipeReportable && lhs.dismissedBlock == rhs.dismissedBlock
            && lhs.dismissedBlock?.originalTaskCount == rhs.dismissedBlock?.originalTaskCount
    }

    /// The JSON the Action reads. `started_at` is ISO 8601 with a numeric UTC offset (never `Z`),
    /// because the Action drops a time without an offset. New York by default, like the vault.
    public func jsonData(timeZone: TimeZone = TimeZone(identifier: "America/New_York") ?? .current) -> Data {
        let started: Any = startedAt.map { Self.text($0, in: timeZone) } ?? NSNull()
        var object: [String: Any] = ["activity": activity.rawValue, "started_at": started, "swipe_reportable": swipeReportable]
        if let dismissedBlock {
            var block: [String: Any] = ["plan_date": dismissedBlock.planDate, "task_digest": dismissedBlock.taskDigest,
                                         "row": dismissedBlock.row]
            if let count = dismissedBlock.originalTaskCount { block["original_task_count"] = count }
            object["dismissed_block"] = block
        }
        // Safe: strings, a bool and null always serialise.
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
    }

    private static func text(_ date: Date, in zone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = zone
        let text = formatter.string(from: date)
        return text.hasSuffix("Z") ? String(text.dropLast()) + "+00:00" : text
    }
}

// MARK: - The planner

/// What one refresh did to the Live Activity.
public struct LiveActivityOutcome: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case started, updated, ended
        /// Nothing needed doing.
        case unchanged
        /// The selected block has been dismissed and cannot restart.
        case suppressed
        /// The controller threw.
        case failed
    }

    /// What the activity should show, or `nil` when nothing is left.
    public let content: LiveActivityContentState?
    public let action: Action
    public let showsButtons: Bool
    /// For #19 to write to the vault's `LA_PHONE_STATE`.
    public let phoneState: LiveActivityPhoneState
}

/// Decides and performs the Live Activity calls after each refresh. It remembers a swipe, and when it
/// started the activity (the app should persist `startedAt` across launches and pass it back in).
public actor LiveActivityPlanner {
    private let controller: any LiveActivityController
    private let swipeReportable: Bool
    private let log: LabHubLog
    private var startedAt: Date?
    // Compatibility for callers that do not provide either a store, resolver or feed.
    private var suppressed = false
    private var dismissalAcknowledged = false
    private let resolveBlock: (@Sendable (LiveActivityContentState) -> ResolvedBlock?)?
    private let dismissals: (any DismissalStore)?
    private var dismissed: [BlockIdentity] = []
    private var pendingDismissals: [BlockIdentity] = []
    private var storeReadable = false
    private var lastShown: ResolvedBlock?
    private var lastShownContent: LiveActivityContentState?
    private var lastFeedData: Data?

    public init(controller: any LiveActivityController, swipeReportable: Bool = false,
                startedAt: Date? = nil, dismissals: (any DismissalStore)? = nil,
                resolveBlock: (@Sendable (LiveActivityContentState) -> ResolvedBlock?)? = nil,
                log: LabHubLog = .shared) {
        self.controller = controller
        self.swipeReportable = swipeReportable
        self.startedAt = startedAt
        self.dismissals = dismissals
        self.resolveBlock = resolveBlock
        self.log = log
    }

    private func merged(_ lhs: [BlockIdentity], _ rhs: [BlockIdentity]) -> [BlockIdentity] {
        BlockDismissal.mergedRecords(lhs, rhs)
    }

    /// Re-read on every refresh, since the app and intent can use separate store instances.
    /// Never replace unread storage with the incomplete in-memory list.
    private func loadDismissals() {
        storeReadable = false
        guard let dismissals else { return }
        do {
            dismissed = merged(try dismissals.load(), dismissed)
            storeReadable = true
            savePendingDismissals()
        } catch {
            log.error(.activity, "dismissals unreadable (\(type(of: error)))")
        }
    }

    private func savePendingDismissals() {
        guard storeReadable, let dismissals else { return }
        for identity in pendingDismissals {
            do {
                dismissed = merged(try dismissals.record(identity), dismissed)
                pendingDismissals.removeAll {
                    $0 == identity && $0.originalTaskCount == identity.originalTaskCount
                        && $0.dismissalRevision == identity.dismissalRevision
                }
            } catch {
                log.error(.activity, "dismissal not saved; will retry (\(type(of: error)))")
                return
            }
        }
    }

    private func rememberSwipe(_ block: ResolvedBlock) {
        dismissed = BlockDismissal.recording(block.identity, in: dismissed)
        pendingDismissals = merged(pendingDismissals, [block.identity])
        savePendingDismissals()
    }

    private func resolve(_ content: LiveActivityContentState, feedData: Data?) -> ResolvedBlock? {
        if let resolveBlock { return resolveBlock(content) }
        guard let data = feedData ?? lastFeedData else { return nil }
        return BlockDismissal.resolve(blockID: content.blockID, feedData: data)
    }

    /// A button calls this only after its event has been safely queued. A failed save throws and
    /// leaves the currently shown activity alone. The identity can come from that queued snapshot.
    public func dismiss(identity: BlockIdentity, feedData: Data? = nil,
                        observationID: String? = nil) async throws {
        guard let dismissals else { throw DismissalError.storeUnavailable }
        if let feedData { lastFeedData = feedData }
        let next: [BlockIdentity]
        if let observationID {
            next = try dismissals.record(identity, observationID: observationID)
        } else {
            next = try dismissals.record(identity)
        }
        dismissed = merged(next, dismissed)
        pendingDismissals.removeAll { $0 == identity && $0.originalTaskCount == identity.originalTaskCount }
        storeReadable = true
        // The controller already supplied the identity of this observed swipe or button. Consume that
        // observation before awaiting: a subsequent .dismissed status must not be attributed to B.
        dismissalAcknowledged = true
        let status = await controller.status()
        if case .active(let current) = status,
           let shown = resolve(current, feedData: feedData) ?? lastShown.flatMap({
               current.blockID == "\($0.identity.planDate)#\($0.identity.row)" ? $0 : nil
           }),
           BlockDismissal.isDismissed(shown, in: [identity]) {
            await controller.end()
            startedAt = nil
        }
    }

    /// Resolves from the same cached feed that supplied the queued tap; no row-only fallback.
    @discardableResult
    public func dismiss(blockID: String, feedData: Data) async throws -> Bool {
        guard let block = BlockDismissal.resolve(blockID: blockID, feedData: feedData) else { return false }
        try await dismiss(identity: block.identity, feedData: feedData)
        return true
    }

    public func plan(moment: Moment, nextKind: LiveActivityContentState.Kind = .work,
                     trigger: RefreshTrigger, at instant: Date, feedData: Data? = nil) async -> LiveActivityOutcome {
        if let feedData { lastFeedData = feedData }
        loadDismissals()
        let perBlock = dismissals != nil || resolveBlock != nil
        if !perBlock, LiveActivityPlan.clearsSwipe(trigger) { suppressed = false }
        let status = await controller.status()
        var content = LiveActivityPlan.contentState(for: moment, nextKind: nextKind, at: instant)
        if perBlock, let held = WorkBlockHold.contentState(feedData: feedData, at: instant) { content = held }
        // Without feed bytes, preserve compatibility with already-running activities through a gap.
        if (!perBlock || feedData == nil), case .active(let current) = status,
           LiveActivityPlan.holdsWorkBlock(current: current, over: content) {
            log.info(.activity, "holding \(current.blockID) through the gap: the next block takes over")
            content = current
        }
        let candidate = content.flatMap { resolve($0, feedData: feedData) }
        switch status {
        case .dismissed:
            if perBlock {
                // Production raw-feed resolution cannot identify an unknown push-started activity
                // from .dismissed alone. Only a recorded shown identity (or the explicit legacy test
                // resolver contract) can identify what was swiped.
                let fallback = (feedData == nil || resolveBlock != nil) ? candidate : nil
                if !dismissalAcknowledged, let hidden = lastShown ?? fallback { rememberSwipe(hidden) }
                dismissalAcknowledged = true
            } else if LiveActivityPlan.clearsSwipe(trigger) {
                dismissalAcknowledged = true
            } else if !dismissalAcknowledged {
                suppressed = true
            }
            startedAt = nil
        case .active(let current):
            suppressed = false
            dismissalAcknowledged = false
            if resolveBlock != nil {
                // Preserve the original injected-resolver seam for existing callers.
                lastShown = resolve(current, feedData: feedData)
                lastShownContent = current
            } else if lastShownContent != current {
                // ActivityKit content contains a row, not the original task identity. A push-started
                // activity or a renamed cached row cannot establish a trusted identity snapshot.
                lastShown = nil
                lastShownContent = nil
            }
        case .none:
            startedAt = nil
            dismissalAcknowledged = false
            lastShown = nil
            lastShownContent = nil
        }

        if dismissals != nil, !storeReadable {
            // Protected or corrupt storage may contain a dismissal we cannot see. An empty in-memory
            // list is not permission to restart it. Retry the read on the next refresh instead.
            return LiveActivityOutcome(content: content, action: .failed,
                showsButtons: content.map(LiveActivityPlan.showsButtons(for:)) ?? false,
                phoneState: LiveActivityPhoneState(activity: .unknown, startedAt: nil,
                                                   swipeReportable: swipeReportable))
        }

        // Older direct callers may provide only a resolver and a waiting Moment. They lack the raw
        // feed needed to recover held content. Limit that fallback to a saved earlier row in this plan,
        // and report that saved identity; never label the upcoming candidate as dismissed.
        let priorGapDismissal: BlockIdentity? = {
            guard perBlock else { return nil }
            if let feedData {
                guard let predecessor = BlockDismissal.predecessor(feedData: feedData, at: instant),
                      BlockDismissal.isDismissed(predecessor, in: dismissed) else { return nil }
                return predecessor.identity
            }
            guard content?.phase == .waiting, let candidate else { return nil }
            if let previous = lastShown, BlockDismissal.isDismissed(previous, in: dismissed),
               previous.identity.planDate == candidate.identity.planDate,
               previous.identity.row < candidate.identity.row { return previous.identity }
            return dismissed.filter {
                $0.planDate == candidate.identity.planDate && $0.row < candidate.identity.row
            }.max { $0.row < $1.row }
        }()
        let candidateHidden = candidate.map { BlockDismissal.isDismissed($0, in: dismissed) } ?? false
        let hidden = perBlock ? (candidateHidden || priorGapDismissal != nil) : suppressed
        let hiddenIdentity = candidateHidden ? candidate?.identity : priorGapDismissal
        let step: LiveActivityPlan.Step
        if perBlock, hidden, case .active(let current) = status {
            // A stale refresh for the prior block must not end a different block that has taken over.
            let currentHidden = resolve(current, feedData: feedData)
                .map { BlockDismissal.isDismissed($0, in: dismissed) } ?? false
            if currentHidden {
                step = .end
            } else {
                step = .none
                content = current
            }
        } else if perBlock, hidden {
            step = .suppressed
        } else {
            step = LiveActivityPlan.decide(content: content, status: status,
                                          mayStart: LiveActivityPlan.mayStart(on: trigger), suppressed: hidden)
        }
        var action = LiveActivityOutcome.Action.unchanged
        var running: Bool = { if case .active = status { true } else { false } }()
        switch step {
        case .start(let c):
            do {
                try await controller.start(c)
                lastShown = resolve(c, feedData: feedData)
                lastShownContent = c
                dismissalAcknowledged = false
                startedAt = instant
                running = true
                action = .started
                log.info(.activity, "started for \(c.blockID) (\(c.phase.rawValue))")
            } catch {
                action = .failed
                log.error(.activity, "start for \(c.blockID) failed (\(type(of: error)))")
            }
        case .update(let c):
            do {
                try await controller.update(c)
                lastShown = resolve(c, feedData: feedData)
                lastShownContent = c
                action = .updated
                log.info(.activity, "updated to \(c.blockID) (\(c.phase.rawValue))")
            } catch {
                action = .failed
                log.error(.activity, "update to \(c.blockID) failed (\(type(of: error)))")
            }
        case .end:
            await controller.end()
            startedAt = nil
            running = false
            action = .ended
        case .suppressed:
            action = .suppressed
        case .none:
            break
        }
        let activity: LiveActivityPhoneState.Activity = running ? .running : (hidden ? .dismissed : .none)
        return LiveActivityOutcome(
            content: content,
            action: action,
            showsButtons: content.map(LiveActivityPlan.showsButtons(for:)) ?? false,
            phoneState: LiveActivityPhoneState(activity: activity, startedAt: running ? startedAt : nil,
                                               swipeReportable: swipeReportable,
                                               dismissedBlock: (!running && hidden) ? hiddenIdentity : nil))
    }
}

public enum DismissalError: Error {
    case storeUnavailable
}
