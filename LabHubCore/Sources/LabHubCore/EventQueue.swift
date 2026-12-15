// The Event queue (ADR 0005): every tap on Done, Failed or Skipped becomes one Block event that waits here
// until the sender has delivered it. The queue is first in, first out, sends one event at a time, keeps an
// event until the sender succeeds, and keeps its list in a `BlockEventStore` so a restart loses nothing.
//
// Logs name the block id and counts only. Task text and notes are private and never reach a log.

import Foundation

/// What a sender throws when the vault itself refused an event (its run failed, or GitHub rejected the
/// inputs), as opposed to a network failure or a timeout. A failed run can also be an outage (checkout, push
/// or runner trouble), so a refusal is never a verdict: the queue holds an event that is refused
/// `EventQueue.maxRefusals` times back, so one bad event can't hold up every later one, but it keeps the
/// event, and tries it again when the app next starts.
public protocol RejectedEventError: Error {}

/// Why the queue is holding events, in a word the screen can explain. Never carries text from an event.
public enum SendProblem: Equatable, Sendable {
    /// No GitHub token is stored.
    case noToken
    /// GitHub answered 401, 403 or 404: the token lacks Actions read and write on the vault repo, or the
    /// `log-block` workflow isn't on its default branch yet.
    case tokenRejected
    /// The network failed.
    case offline
    /// The dispatch worked but the vault run didn't finish well, or didn't show up in time.
    case vault
}

/// What `EventQueue.enqueue` did with a tap.
public enum EnqueueResult: Equatable, Sendable {
    /// Queued and saved to the store.
    case saved
    /// The block already has a tap waiting (the first tap wins): nothing was queued.
    case duplicate
    /// Queued in memory and it will be sent, but the store couldn't save it (disk full, protected data, an
    /// unreadable list), so the app closing before the send lands loses it. The caller should say so.
    case notSaved
}

/// A tap still represented by the queue: its status and when it was tapped, so a surface can rebuild
/// "Marked done (late)" (through `LateDone`) after a refresh or restart.
public struct WaitingMark: Equatable, Sendable {
    public let status: TapStatus
    public let tappedAt: Date

    public init(status: TapStatus, tappedAt: Date) {
        self.status = status
        self.tappedAt = tappedAt
    }
}

public actor EventQueue {
    /// How many times a refused event is tried before it is held back.
    public static let maxRefusals = 3

    private let store: any BlockEventStore
    private let sender: any BlockEventSender
    private let onPersisted: (@Sendable (BlockEvent) async -> Bool)?
    private var durableEventIDs: Set<UUID>
    private var notifiedEventIDs: Set<UUID> = []
    private var notificationTasks: [UUID: (token: UUID, task: Task<Bool, Never>)] = [:]
    private let log: LabHubLog

    private var events: [BlockEvent]
    /// The store couldn't be read, so `events` may be missing what it holds. Until a read works the queue
    /// neither saves (that would overwrite the stored events) nor sends (that could overtake them).
    private var storeUnread: Bool
    private var refusals: [UUID: Int] = [:]
    /// Events refused `maxRefusals` times. They stay in `events` and in the store, but `drain` skips them and
    /// they don't count as waiting. Only in memory, so a restart gives each another set of tries.
    private var heldBackIDs: Set<UUID> = []
    /// Vault delivery succeeded, but its local dismissal has no durable acknowledgement yet.
    /// Keep the saved event as recovery evidence without sending it again in this process.
    private var deliveredAwaitingLocal: Set<UUID> = []
    private var draining = false
    private var watchers: [UUID: AsyncStream<Int>.Continuation] = [:]
    private var dropWatchers: [UUID: AsyncStream<String>.Continuation] = [:]

    /// Events held back after `maxRefusals` refused sends, since the queue was created.
    public private(set) var dropped = 0

    /// Events held back now: still saved, not being sent until the app restarts or the block is tapped again.
    public var heldBack: Int { events.filter { heldBackIDs.contains($0.eventID) }.count }

    /// The last save to the store failed, so what is waiting exists in memory only. Clears at the next save
    /// that works. The screen says so while events are waiting.
    public private(set) var saveFailed = false

    /// The last local dismissal callback failed. Delivery continues; the host retains a durable retry.
    public private(set) var dismissalFailed = false

    /// Why the last send failed, or `nil` when the last send worked (or none has run).
    public private(set) var lastProblem: SendProblem?

    public init(store: any BlockEventStore, sender: any BlockEventSender,
                onPersisted: (@Sendable (BlockEvent) async -> Bool)? = nil, log: LabHubLog = .shared) {
        self.store = store
        self.sender = sender
        self.onPersisted = onPersisted
        self.log = log
        do {
            let loaded = try store.load()
            events = loaded
            durableEventIDs = Set(loaded.map(\.eventID))
            storeUnread = false
            if !loaded.isEmpty { log.info(.activity, "event queue loaded \(loaded.count) waiting event(s)") }
        } catch {
            events = []
            durableEventIDs = []
            storeUnread = true
            log.error(.activity, "event queue could not read its store (\(type(of: error))); holding until it can")
        }
    }

    /// How many events await vault delivery (excluding held-back events and local-only retries).
    public var pending: Int { active.count }

    private var markedEvents: [BlockEvent] { events.filter { !heldBackIDs.contains($0.eventID) } }
    private var active: [BlockEvent] { markedEvents.filter { !deliveredAwaitingLocal.contains($0.eventID) } }

    /// Taps still represented by the queue, including delivered events awaiting a local dismissal.
    /// Retaining "Marked" prevents a contradictory second tap while that recovery evidence remains.
    public var waitingMarks: [String: WaitingMark] {
        Dictionary(markedEvents.map { ($0.blockID, WaitingMark(status: $0.status, tappedAt: $0.tappedAt)) },
                   uniquingKeysWith: { _, later in later })
    }

    /// The one entry point for a tap, used by the app and by the Live Activity's buttons: build the event
    /// (a new id, so a retry is the same event), queue it, save, and send what is waiting.
    ///
    /// A block that already has a tap waiting is not tapped twice: the first tap wins, and the new one is
    /// ignored (the vault would otherwise apply both and keep the later Actual end, story 12).
    @discardableResult
    public func markBlock(blockID: String, taskText: String, status: TapStatus, note: String?, at: Date,
                          originalTaskCount: Int? = nil) async -> EnqueueResult {
        let result = await enqueue(blockID: blockID, taskText: taskText, status: status, note: note, at: at,
                                   originalTaskCount: originalTaskCount)
        await drain()
        return result
    }

    /// Queues and saves a tap without sending it. A caller that must not lose the tap if its process ends
    /// soon (the Live Activity's intents) queues first, then sends with a time limit. `.duplicate` means the
    /// block already has a tap waiting (the first tap wins), so nothing was queued. `.notSaved` means the tap
    /// is queued in memory only (see `EnqueueResult`). A new tap on a block whose event is held back replaces
    /// that event: the person has answered again.
    @discardableResult
    public func enqueue(blockID: String, taskText: String, status: TapStatus, note: String?, at: Date,
                        originalTaskCount: Int? = nil) async -> EnqueueResult {
        reloadIfNeeded()
        if let existing = markedEvents.first(where: { $0.blockID == blockID }) {
            log.info(.activity, "block \(blockID) already has a tap waiting; ignoring this one")
            if !durableEventIDs.contains(existing.eventID) { persist() }
            let wasDurable = durableEventIDs.contains(existing.eventID)
            await notifyPersistedEvents()
            publish()
            return wasDurable ? .duplicate : .notSaved
        }
        for old in events where old.blockID == blockID && heldBackIDs.contains(old.eventID) {
            heldBackIDs.remove(old.eventID)
            events.removeAll { $0.eventID == old.eventID }
            log.info(.activity, "new tap on block \(blockID) replaces the event that was held back")
        }
        let event = BlockEvent(eventID: UUID(), blockID: blockID, taskText: taskText, status: status, tappedAt: at,
                               note: note, originalTaskCount: originalTaskCount)
        events.append(event)
        let saved = persist()
        await notifyPersistedEvents()
        publish()
        log.info(.activity, "block \(blockID) marked \(status.rawValue); \(active.count) waiting")
        return saved ? .saved : .notSaved
    }

    /// Sends waiting events first in, first out, one at a time. Stops at the first failure and keeps that
    /// event. A call made while a drain is running returns at once: the running drain also reaches events
    /// added after it started.
    public func drain() async {
        reloadIfNeeded()
        guard !storeUnread, !draining else { return }
        draining = true
        defer { draining = false }

        while let event = active.first {
            // A previous removal may have saved taps that were only in memory before.
            await notifyPersistedEvents()
            do {
                try await sender.send(event)
            } catch {
                if error is RejectedEventError {
                    let count = (refusals[event.eventID] ?? 0) + 1
                    if count >= Self.maxRefusals {
                        log.error(.activity, "event for block \(event.blockID) was refused \(count) times; holding it back until the app restarts")
                        refusals[event.eventID] = nil
                        heldBackIDs.insert(event.eventID)
                        dropped += 1
                        publish()
                        for continuation in dropWatchers.values { continuation.yield(event.blockID) }
                        continue
                    }
                    refusals[event.eventID] = count
                }
                lastProblem = Self.problem(for: error)
                log.warning(.activity, "event for block \(event.blockID) not sent (\(type(of: error))); \(active.count) waiting")
                return
            }
            refusals[event.eventID] = nil
            lastProblem = nil
            if onPersisted != nil, !notifiedEventIDs.contains(event.eventID) {
                deliveredAwaitingLocal.insert(event.eventID)
                // If the initial queue save failed, retry saving the local recovery evidence.
                if !durableEventIDs.contains(event.eventID) { persist() }
                publish()
            } else {
                remove(event)
            }
            log.info(.activity, "event for block \(event.blockID) sent; \(active.count) waiting")
        }
    }

    /// Replays safely saved taps after startup or local-dismissal recovery. This never sends to the vault.
    public func replayPersistedEvents() async {
        reloadIfNeeded()
        if onPersisted != nil, events.contains(where: { !durableEventIDs.contains($0.eventID) }) { persist() }
        await notifyPersistedEvents()
        publish()
    }

    /// The waiting count now, then again whenever it changes. For the screen's "still waiting" line.
    public func pendingCounts() -> AsyncStream<Int> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: Int.self, bufferingPolicy: .bufferingNewest(1))
        watchers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stopWatching(id) }
        }
        continuation.yield(active.count)
        return stream
    }

    /// The block id of each event the queue holds back (refused `maxRefusals` times), as it happens, so the
    /// screen can say a tap was not accepted instead of showing "Marked" forever.
    public func drops() -> AsyncStream<String> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: String.self, bufferingPolicy: .unbounded)
        dropWatchers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stopWatchingDrops(id) }
        }
        return stream
    }

    // MARK: - Private

    /// Callback attempts for the same event share one task across actor reentrancy. A successful
    /// notification is not repeated in this process; the host also records stable event receipts.
    private func notifyPersistedEvents() async {
        guard let onPersisted else { return }
        var attempted: Set<UUID> = []
        repeat {
            while let event = events.first(where: { durableEventIDs.contains($0.eventID)
                && !notifiedEventIDs.contains($0.eventID) && !attempted.contains($0.eventID) }) {
                attempted.insert(event.eventID)
                let notification: (token: UUID, task: Task<Bool, Never>)
                if let current = notificationTasks[event.eventID] { notification = current } else {
                    notification = (UUID(), Task { await onPersisted(event) })
                    notificationTasks[event.eventID] = notification
                }
                let succeeded = await notification.task.value
                if notificationTasks[event.eventID]?.token == notification.token {
                    notificationTasks[event.eventID] = nil
                }
                if succeeded { notifiedEventIDs.insert(event.eventID) }
                dismissalFailed = !succeeded
            }
            finishDeliveredDismissals()
            // Cleanup can successfully save another tap that previously existed only in memory.
        } while events.contains(where: { durableEventIDs.contains($0.eventID)
            && !notifiedEventIDs.contains($0.eventID) && !attempted.contains($0.eventID) })
    }

    /// Completion of the local callback is independent of vault delivery. Cleanup must itself save
    /// successfully before discarding the in-memory evidence, so another refresh can retry the write.
    private func finishDeliveredDismissals() {
        let completed = deliveredAwaitingLocal.intersection(notifiedEventIDs)
        guard !completed.isEmpty else { return }
        let retained = events
        events.removeAll { completed.contains($0.eventID) }
        if persist() {
            deliveredAwaitingLocal.subtract(completed)
        } else {
            events = retained
        }
    }

    private func stopWatching(_ id: UUID) {
        watchers[id] = nil
    }

    private func stopWatchingDrops(_ id: UUID) {
        dropWatchers[id] = nil
    }

    private static func problem(for error: Error) -> SendProblem {
        switch error {
        case DispatchError.noToken: .noToken
        case DispatchError.http(let status) where [401, 403, 404].contains(status): .tokenRejected
        case is URLError: .offline
        default: .vault
        }
    }

    private func publish() {
        for continuation in watchers.values { continuation.yield(active.count) }
    }

    private func remove(_ event: BlockEvent) {
        events.removeAll { $0.eventID == event.eventID }
        persist()
        publish()
    }

    /// Saves the list. `false` when it couldn't, in which case the events stay in memory and are sent; only
    /// the app closing before they land would lose them.
    @discardableResult
    private func persist() -> Bool {
        guard !storeUnread else { saveFailed = true; return false }
        do {
            try store.save(events)
            durableEventIDs = Set(events.map(\.eventID))
            saveFailed = false
            return true
        } catch {
            saveFailed = true
            log.error(.activity, "event queue could not save \(events.count) event(s) (\(type(of: error)))")
            return false
        }
    }

    /// After a failed first read, try again. Stored events go first: they are older than anything added since.
    private func reloadIfNeeded() {
        guard storeUnread else { return }
        do {
            let stored = try store.load()
            events = stored + events.filter { event in !stored.contains { $0.eventID == event.eventID } }
            durableEventIDs.formUnion(stored.map(\.eventID))
            storeUnread = false
            log.info(.activity, "event queue read its store after a failure; \(events.count) waiting")
            persist()
            publish()
        } catch {
            log.error(.activity, "event queue still can't read its store (\(type(of: error)))")
        }
    }
}

/// The local consequence of a safely queued tap. No task text or note is needed to retry dismissal.
public struct QueuedBlockDismissal: Codable, Equatable, Sendable {
    public let eventID: UUID
    public let identity: BlockIdentity

    public init?(event: BlockEvent) {
        let parts = event.blockID.split(separator: "#", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, let row = Int(parts[1]), row > 0 else { return nil }
        eventID = event.eventID
        identity = BlockIdentity(planDate: String(parts[0]), taskText: event.taskText, row: row,
                                 originalTaskCount: event.originalTaskCount)
    }
}

/// Bridges the shared queue to the app's ActivityKit host. A failed local dismissal remains durable
/// even if vault delivery has already removed its event. The handler uses eventID as an atomic store
/// receipt: a crash after recording dismissal but before saving this acknowledgement is safe to replay.
public actor TapDismissalBridge {
    public static let fileName = "block-tap-dismissals.json"
    public static let corruptFileName = "block-tap-dismissals.corrupt.json"
    private struct Ledger: Codable {
        var pending: [QueuedBlockDismissal] = []
        var completed: [UUID] = []
    }
    private let directory: URL
    private let log: LabHubLog
    private var handler: (@Sendable (QueuedBlockDismissal) async -> Bool)?
    private var processing: Set<UUID> = []

    public init(directory: URL, log: LabHubLog = .shared) {
        self.directory = directory
        self.log = log
    }

    public func install(_ handler: @escaping @Sendable (QueuedBlockDismissal) async -> Bool) {
        self.handler = handler
    }

    public func apply(_ event: BlockEvent) async -> Bool {
        guard let request = QueuedBlockDismissal(event: event) else { return false }
        do {
            var ledger = try read()
            if ledger.completed.contains(request.eventID) { return true }
            if !ledger.pending.contains(where: { $0.eventID == request.eventID }) {
                ledger.pending.append(request)
                try save(ledger)
            }
        } catch {
            report(error)
            return false
        }
        return await process(request.eventID)
    }

    /// Called at startup and before a refresh, independently of whether the tap is still queued.
    public func retryPending() async {
        do {
            let pending = try read().pending
            for request in pending { _ = await process(request.eventID) }
        } catch { report(error) }
    }

    public func hasPending() -> Bool {
        do {
            let ledger = try read()
            return !ledger.pending.isEmpty
        } catch { return true }
    }

    private func process(_ eventID: UUID) async -> Bool {
        guard !processing.contains(eventID), let handler else { return false }
        let request: QueuedBlockDismissal
        do {
            let ledger = try read()
            if ledger.completed.contains(eventID) { return true }
            guard let pending = ledger.pending.first(where: { $0.eventID == eventID }) else { return true }
            request = pending
        } catch { report(error); return false }
        processing.insert(eventID)
        defer { processing.remove(eventID) }
        guard await handler(request) else { return false }
        do {
            // The actor may have accepted another request while the handler suspended.
            var ledger = try read()
            ledger.pending.removeAll { $0.eventID == eventID }
            if !ledger.completed.contains(eventID) { ledger.completed.append(eventID) }
            try save(ledger)
            return true
        } catch { report(error); return false }
    }

    private func read() throws -> Ledger {
        let data: Data
        do { data = try Data(contentsOf: directory.appendingPathComponent(Self.fileName)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return Ledger()
        }
        do {
            return try JSONDecoder().decode(Ledger.self, from: data)
        } catch {
            // A corrupt ledger would leave every tap "Marked" for good. Keep its bytes aside and start empty.
            log.warning(.activity, "tap dismissal ledger is corrupt (\(data.count) bytes); moving it aside and starting empty")
            let aside = directory.appendingPathComponent(Self.corruptFileName)
            try? FileManager.default.removeItem(at: aside)
            try FileManager.default.moveItem(at: directory.appendingPathComponent(Self.fileName), to: aside)
            return Ledger()
        }
    }

    private func save(_ ledger: Ledger) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(ledger).write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
    }

    private func report(_ error: Error) {
        log.error(.activity, "queued dismissal retry could not be saved or read (\(type(of: error)))")
    }
}
