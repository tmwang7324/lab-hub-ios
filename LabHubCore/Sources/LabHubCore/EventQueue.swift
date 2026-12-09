// The Event queue (ADR 0005): every tap on Done, Failed or Skipped becomes one Block event that waits here
// until the sender has delivered it. The queue is first in, first out, sends one event at a time, keeps an
// event until the sender succeeds, and keeps its list in a `BlockEventStore` so a restart loses nothing.
//
// Logs name the block id and counts only. Task text and notes are private and never reach a log.

import Foundation

/// What a sender throws when the vault itself refused an event (its run failed, or GitHub rejected the
/// inputs), as opposed to a network failure or a timeout. The queue gives up on an event that is refused
/// `EventQueue.maxRefusals` times, so one bad event can't hold back every later one.
public protocol RejectedEventError: Error {}

public actor EventQueue {
    /// How many times a refused event is tried before it is dropped.
    public static let maxRefusals = 3

    private let store: any BlockEventStore
    private let sender: any BlockEventSender
    private let log: LabHubLog

    private var events: [BlockEvent]
    /// The store couldn't be read, so `events` may be missing what it holds. Until a read works the queue
    /// neither saves (that would overwrite the stored events) nor sends (that could overtake them).
    private var storeUnread: Bool
    private var refusals: [UUID: Int] = [:]
    private var draining = false
    private var watchers: [UUID: AsyncStream<Int>.Continuation] = [:]

    /// Events given up on after `maxRefusals` refused sends, since the queue was created.
    public private(set) var dropped = 0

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

    /// How many events are waiting to be sent.
    public var pending: Int { events.count }

    /// The one entry point for a tap, used by the app and by the Live Activity's buttons: build the event
    /// (a new id, so a retry is the same event), queue it, save, and send what is waiting.
    public func markBlock(blockID: String, taskText: String, status: TapStatus, note: String?, at: Date) async {
        reloadIfNeeded()
        let event = BlockEvent(eventID: UUID(), blockID: blockID, taskText: taskText, status: status, tappedAt: at, note: note)
        events.append(event)
        persist()
        publish()
        log.info(.activity, "block \(blockID) marked \(status.rawValue); \(events.count) waiting")
        await drain()
    }

    /// Sends waiting events first in, first out, one at a time. Stops at the first failure and keeps that
    /// event. A call made while a drain is running returns at once: the running drain also reaches events
    /// added after it started.
    public func drain() async {
        reloadIfNeeded()
        guard !storeUnread, !draining else { return }
        draining = true
        defer { draining = false }

        while let event = events.first {
            do {
                try await sender.send(event)
            } catch {
                if error is RejectedEventError {
                    let count = (refusals[event.eventID] ?? 0) + 1
                    if count >= Self.maxRefusals {
                        log.error(.activity, "event for block \(event.blockID) was refused \(count) times; dropping it")
                        refusals[event.eventID] = nil
                        dropped += 1
                        remove(event)
                        continue
                    }
                    refusals[event.eventID] = count
                }
                log.warning(.activity, "event for block \(event.blockID) not sent (\(type(of: error))); \(events.count) waiting")
                return
            }
            refusals[event.eventID] = nil
            remove(event)
            log.info(.activity, "event for block \(event.blockID) sent; \(events.count) waiting")
        }
    }

    /// The waiting count now, then again whenever it changes. For the screen's "still waiting" line.
    public func pendingCounts() -> AsyncStream<Int> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: Int.self, bufferingPolicy: .unbounded)
        watchers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stopWatching(id) }
        }
        continuation.yield(events.count)
        return stream
    }

    // MARK: - Private

    private func stopWatching(_ id: UUID) {
        watchers[id] = nil
    }

    private func publish() {
        for continuation in watchers.values { continuation.yield(events.count) }
    }

    private func remove(_ event: BlockEvent) {
        events.removeAll { $0.eventID == event.eventID }
        persist()
        publish()
    }

    private func persist() {
        guard !storeUnread else { return }
        do {
            try store.save(events)
        } catch {
            // The events stay in memory and are sent; only a restart before they land would lose them.
            log.error(.activity, "event queue could not save \(events.count) event(s) (\(type(of: error)))")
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
