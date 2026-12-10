// CONTRACT RULE: this file is the shared contract between tickets, the app, the widget and the vault Action.
// Add only. A ticket may add a protocol method, a refresh trigger, a field or a log category if it
// lists the addition in its report. Nothing here is renamed, changed or removed without its own
// contract ticket, because tickets in the same layer build against it in parallel.
//
// What is here: the protocols for the network, the cached feed, the token store and the Live
// Activity; the refresh triggers; and the Live Activity content state (the exact JSON the vault
// Action sends). In-memory stand-ins for every protocol live in the test target (Fakes.swift).
// log-block.yml workflow_dispatch string inputs: event_id, block_id, task_text, status
// (done|failed|skipped), tapped_at (ISO 8601 with UTC offset), note (may be empty).

import CryptoKit
import Foundation

// MARK: - Feed transport

/// What the feed request came back with.
public struct FeedResponse: Equatable, Sendable {
    /// The HTTP status, e.g. 200 (new feed), 304 (unchanged), 401 (bad token).
    public let status: Int
    /// The feed bytes. `nil` for a 304 or an error.
    public let body: Data?
    /// The ETag to send next time.
    public let etag: String?
    /// When the GitHub token stops working, if the response said (`github-authentication-token-expiration`).
    public let tokenExpiry: Date?

    public init(status: Int, body: Data?, etag: String?, tokenExpiry: Date?) {
        self.status = status
        self.body = body
        self.etag = etag
        self.tokenExpiry = tokenExpiry
    }
}

/// Fetches `feed.json`. Throws when the network itself fails; an HTTP error is a `FeedResponse`, not a throw.
public protocol FeedTransport: Sendable {
    /// Sends the request, with `If-None-Match: <etag>` when an ETag is given.
    func fetch(etag: String?) async throws -> FeedResponse
}

// MARK: - Cached feed

/// The last good feed, kept on disk so every surface works offline.
public struct CachedFeed: Equatable, Sendable {
    /// The feed bytes exactly as fetched.
    public let body: Data
    /// When the phone fetched it. Staleness counts from here.
    public let fetchedAt: Date
    /// The ETag that came with it, for the next conditional request.
    public let etag: String?

    public init(body: Data, fetchedAt: Date, etag: String?) {
        self.body = body
        self.fetchedAt = fetchedAt
        self.etag = etag
    }
}

public protocol FeedStore: Sendable {
    /// The last good feed, or `nil` when nothing has been saved.
    func load() async throws -> CachedFeed?
    /// Replaces the last good feed.
    func save(_ feed: CachedFeed) async throws
}

// MARK: - Token store

/// Where the GitHub token lives (the Keychain, shared by the app and the widget).
public protocol TokenStore: Sendable {
    /// The token, or `nil` when none is stored.
    func read() async throws -> String?
    func write(_ token: String) async throws
}

// MARK: - Live Activity

/// What the Live Activity shows, and exactly the JSON a push sends as `content-state`.
/// It holds a block id and times only. Never plan text (ADR 0003): the view looks the text up in the
/// cached feed and applies the private rule from `Moment`.
public struct LiveActivityContentState: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case work
        case `break`
    }

    public enum Phase: String, Codable, CaseIterable, Sendable {
        /// A block is under way.
        case block
        /// Between blocks, waiting for the next one.
        case waiting
        /// The feed could not be refreshed; the view points to the app.
        case cantRefresh = "cant_refresh"
    }

    public var blockID: String
    public var start: Date
    public var end: Date
    public var kind: Kind
    public var phase: Phase

    public init(blockID: String, start: Date, end: Date, kind: Kind, phase: Phase) {
        self.blockID = blockID
        self.start = start
        self.end = end
        self.kind = kind
        self.phase = phase
    }

    private enum CodingKeys: String, CodingKey {
        case blockID = "block_id"
        case start, end, kind, phase
    }

    // Dates are ISO 8601 text however the caller configured its encoder or decoder (ActivityKit and
    // the push payload each use their own), so the Action's JSON and the app's agree.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        blockID = try c.decode(String.self, forKey: .blockID)
        start = try Self.date(c.decode(String.self, forKey: .start), key: .start, in: c)
        end = try Self.date(c.decode(String.self, forKey: .end), key: .end, in: c)
        kind = try c.decode(Kind.self, forKey: .kind)
        phase = try c.decode(Phase.self, forKey: .phase)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(blockID, forKey: .blockID)
        try c.encode(Self.text(start), forKey: .start)
        try c.encode(Self.text(end), forKey: .end)
        try c.encode(kind, forKey: .kind)
        try c.encode(phase, forKey: .phase)
    }

    // A formatter per call: `ISO8601DateFormatter` is not Sendable.
    private static func text(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    private static func date(_ text: String, key: CodingKeys, in c: KeyedDecodingContainer<CodingKeys>) throws -> Date {
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "not an ISO 8601 date: \(text)")
    }
}

/// What the phone reports about the Live Activity right now.
public enum LiveActivityStatus: Equatable, Sendable {
    /// No activity is running.
    case none
    /// One is running, showing this.
    case active(LiveActivityContentState)
    /// The user swiped it away (when the phone can report that).
    case dismissed
}

/// Starts, updates and ends the Live Activity (ActivityKit in the app; a stand-in in tests).
public protocol LiveActivityController: Sendable {
    func status() async -> LiveActivityStatus
    func start(_ content: LiveActivityContentState) async throws
    func update(_ content: LiveActivityContentState) async throws
    func end() async
}

// MARK: - Refresh triggers

/// Why a refresh is happening. The app-core entry point decides from this whether to fetch.
public enum RefreshTrigger: String, CaseIterable, Sendable {
    case appLaunch = "app_launch"
    case foreground
    case pullToRefresh = "pull_to_refresh"
    case clockTick = "clock_tick"
    case widgetTimeline = "widget_timeline"
    case feedChangedPush = "feed_changed_push"
}

// MARK: - Block events

// Vault log-block.yml workflow_dispatch inputs (strings): event_id, block_id, task_text,
// status (done|failed|skipped), tapped_at (ISO 8601 with UTC offset), and note (may be empty).

public enum TapStatus: String, Codable, Sendable { case done, failed, skipped }

/// A tap as observed by the phone. Task text and notes are private and must never be logged.
public struct BlockEvent: Codable, Equatable, Sendable {
    public let eventID: UUID
    public let blockID: String
    public let taskText: String
    public let status: TapStatus
    public let tappedAt: Date
    public let note: String?
    /// Same-task count captured with the tap; local dismissal metadata, never a workflow input.
    public let originalTaskCount: Int?

    public init(eventID: UUID, blockID: String, taskText: String, status: TapStatus, tappedAt: Date, note: String?,
                originalTaskCount: Int? = nil) {
        self.eventID = eventID
        self.blockID = blockID
        self.taskText = taskText
        self.status = status
        self.tappedAt = tappedAt
        self.note = note
        self.originalTaskCount = originalTaskCount
    }

    private enum CodingKeys: String, CodingKey { case eventID, blockID, taskText, status, tappedAt, note, originalTaskCount }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        eventID = try c.decode(UUID.self, forKey: .eventID)
        blockID = try c.decode(String.self, forKey: .blockID)
        taskText = try c.decode(String.self, forKey: .taskText)
        status = try c.decode(TapStatus.self, forKey: .status)
        let text = try c.decode(String.self, forKey: .tappedAt)
        let plain = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let date = plain.date(from: text) ?? fractional.date(from: text) else {
            throw DecodingError.dataCorruptedError(forKey: .tappedAt, in: c, debugDescription: "not an ISO 8601 date")
        }
        tappedAt = date
        note = try c.decodeIfPresent(String.self, forKey: .note)
        originalTaskCount = try c.decodeIfPresent(Int.self, forKey: .originalTaskCount)
        if let originalTaskCount, originalTaskCount <= 0 {
            throw DecodingError.dataCorruptedError(forKey: .originalTaskCount, in: c, debugDescription: "task count must be positive")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(eventID, forKey: .eventID)
        try c.encode(blockID, forKey: .blockID)
        try c.encode(taskText, forKey: .taskText)
        try c.encode(status, forKey: .status)
        try c.encode(ISO8601DateFormatter().string(from: tappedAt), forKey: .tappedAt)
        try c.encodeIfPresent(note, forKey: .note)
        try c.encodeIfPresent(originalTaskCount, forKey: .originalTaskCount)
    }
}

public protocol BlockEventSender: Sendable {
    func send(_ event: BlockEvent) async throws
}

public protocol BlockEventStore: Sendable {
    func load() throws -> [BlockEvent]
    func save(_ events: [BlockEvent]) throws
}

// MARK: - Per-block dismissal (ADR 0006, #38)

/// Names one block for the dismissal rule: plan date, a SHA-256 digest of the task text, and the
/// block's original row as a tie-breaker. The task text itself is never held (ADR 0004: public repo).
public struct BlockIdentity: Equatable, Hashable, Codable, Sendable {
    public let planDate: String
    public let taskDigest: String
    public let row: Int
    /// Number of same-task blocks when this dismissal was captured. Legacy records have no history.
    /// This is matching evidence, not part of the three-field block identity.
    public let originalTaskCount: Int?
    /// Internal task-group recording revision. Legacy records are revision zero. This is provenance,
    /// not a stable block identifier, and does not participate in identity equality or hashing.
    public let dismissalRevision: Int?

    public init(planDate: String, taskDigest: String, row: Int, originalTaskCount: Int? = nil,
                dismissalRevision: Int? = nil) {
        self.planDate = planDate
        self.taskDigest = taskDigest
        self.row = row
        self.originalTaskCount = originalTaskCount
        self.dismissalRevision = dismissalRevision
    }

    /// The identity of a block from its plan date (`YYYY-MM-DD`), task text and row.
    public init(planDate: String, taskText: String, row: Int, originalTaskCount: Int? = nil,
                dismissalRevision: Int? = nil) {
        self.init(planDate: planDate, taskDigest: Self.digest(of: taskText), row: row,
                  originalTaskCount: originalTaskCount, dismissalRevision: dismissalRevision)
    }

    public static func == (lhs: BlockIdentity, rhs: BlockIdentity) -> Bool {
        lhs.planDate == rhs.planDate && lhs.taskDigest == rhs.taskDigest && lhs.row == rhs.row
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(planDate)
        hasher.combine(taskDigest)
        hasher.combine(row)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        planDate = try container.decode(String.self, forKey: .planDate)
        taskDigest = try container.decode(String.self, forKey: .taskDigest)
        row = try container.decode(Int.self, forKey: .row)
        originalTaskCount = try container.decodeIfPresent(Int.self, forKey: .originalTaskCount)
        dismissalRevision = try container.decodeIfPresent(Int.self, forKey: .dismissalRevision)
        if let dismissalRevision, dismissalRevision < 0 {
            throw DecodingError.dataCorruptedError(forKey: .dismissalRevision, in: container,
                                                   debugDescription: "dismissal revision must be nonnegative")
        }
        if let originalTaskCount, originalTaskCount <= 0 {
            throw DecodingError.dataCorruptedError(forKey: .originalTaskCount, in: container,
                                                   debugDescription: "task count must be positive")
        }
    }

    /// Lowercase hex SHA-256 of the task text, trimmed of surrounding whitespace.
    public static func digest(of taskText: String) -> String {
        let trimmed = taskText.trimmingCharacters(in: .whitespacesAndNewlines)
        return SHA256.hash(data: Data(trimmed.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private enum CodingKeys: String, CodingKey {
        case planDate = "plan_date", taskDigest = "task_digest", row
        case originalTaskCount = "original_task_count"
        case dismissalRevision = "dismissal_revision"
    }
}

/// Remembers which blocks the user dismissed, across app and phone restarts.
public protocol DismissalStore: Sendable {
    func load() throws -> [BlockIdentity]
    func save(_ blocks: [BlockIdentity]) throws
    /// Authoritatively records a new user dismissal and returns the durable list. Production stores
    /// perform this read/record/write atomically; the default preserves older conformers and fakes.
    func record(_ identity: BlockIdentity) throws -> [BlockIdentity]
    /// Records this observation once, atomically with its receipt in production storage.
    func record(_ identity: BlockIdentity, observationID: String) throws -> [BlockIdentity]
}
