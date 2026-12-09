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

public actor EventQueue {
    /// How many times a refused event is tried before it is held back.
    public static let maxRefusals = 3

    private let store: any BlockEventStore
    private let sender: any BlockEventSender
    private let log: LabHubLog

    private var events: [BlockEvent]
    /// The store couldn't be read, so `events` may be missing what it holds. Until a read works the queue
    /// neither saves (that would overwrite the stored events) nor sends (that could overtake them).
    private var storeUnread: Bool
    private var refusals: [UUID: Int] = [:]
    /// Events refused `maxRefusals` times. They stay in `events` and in the store, but `drain` skips them and
    /// they don't count as waiting. Only in memory, so a restart gives each another set of tries.
    private var heldBackIDs: Set<UUID> = []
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

    /// Why the last send failed, or `nil` when the last send worked (or none has run).
    public private(set) var lastProblem: SendProblem?

    public init(store: any BlockEventStore, sender: any BlockEventSender, log: LabHubLog = .shared) {
        self.store = store
        self.sender = sender
        self.log = log
        do {
            let loaded = try store.load()
            events = loaded
            storeUnread = false
            if !loaded.isEmpty { log.info(.activity, "event queue loaded \(loaded.count) waiting event(s)") }
        } catch {
            events = []
            storeUnread = true
            log.error(.activity, "event queue could not read its store (\(type(of: error))); holding until it can")
        }
    }

    /// How many events are waiting to be sent (not counting the ones held back).
    public var pending: Int { active.count }

    private var active: [BlockEvent] { events.filter { !heldBackIDs.contains($0.eventID) } }

    /// The waiting taps by block, so the screen can show "Marked" for a block whose tap hasn't landed yet,
    /// also after a restart. Only Done and Skipped are ever queued from the app buttons; Failed arrives with its note.
    public var waitingMarks: [String: TapStatus] {
        Dictionary(active.map { ($0.blockID, $0.status) }, uniquingKeysWith: { _, later in later })
    }

    /// The one entry point for a tap, used by the app and by the Live Activity's buttons: build the event
    /// (a new id, so a retry is the same event), queue it, save, and send what is waiting.
    ///
    /// A block that already has a tap waiting is not tapped twice: the first tap wins, and the new one is
    /// ignored (the vault would otherwise apply both and keep the later Actual end, story 12).
    @discardableResult
    public func markBlock(blockID: String, taskText: String, status: TapStatus, note: String?, at: Date) async -> EnqueueResult {
        let result = await enqueue(blockID: blockID, taskText: taskText, status: status, note: note, at: at)
        await drain()
        return result
    }

    /// Queues and saves a tap without sending it. A caller that must not lose the tap if its process ends
    /// soon (the Live Activity's intents) queues first, then sends with a time limit. `.duplicate` means the
    /// block already has a tap waiting (the first tap wins), so nothing was queued. `.notSaved` means the tap
    /// is queued in memory only (see `EnqueueResult`). A new tap on a block whose event is held back replaces
    /// that event: the person has answered again.
    @discardableResult
    public func enqueue(blockID: String, taskText: String, status: TapStatus, note: String?, at: Date) async -> EnqueueResult {
        reloadIfNeeded()
        if active.contains(where: { $0.blockID == blockID }) {
            log.info(.activity, "block \(blockID) already has a tap waiting; ignoring this one")
            return .duplicate
        }
        for old in events where old.blockID == blockID && heldBackIDs.contains(old.eventID) {
            heldBackIDs.remove(old.eventID)
            events.removeAll { $0.eventID == old.eventID }
            log.info(.activity, "new tap on block \(blockID) replaces the event that was held back")
        }
        let event = BlockEvent(eventID: UUID(), blockID: blockID, taskText: taskText, status: status, tappedAt: at, note: note)
        events.append(event)
        let saved = persist()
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
            remove(event)
            log.info(.activity, "event for block \(event.blockID) sent; \(active.count) waiting")
        }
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
            storeUnread = false
            log.info(.activity, "event queue read its store after a failure; \(events.count) waiting")
            persist()
            publish()
        } catch {
            log.error(.activity, "event queue still can't read its store (\(type(of: error)))")
        }
    }
}
