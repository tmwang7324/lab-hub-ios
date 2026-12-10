// One durable, App Group dismissal list. Writes merge under a separate file lock so an intent and app
// cannot erase each other's dismissals, and the atomic rename never exposes a partial list. A corrupt
// list is moved aside to block-dismissals.corrupt.json (its bytes kept) and reading starts empty, so one bad
// file can't stop the Live Activity for good; a protected or unreadable file still throws. Only hashed identities and opaque observation IDs are stored.

import Darwin
import Foundation

public struct AppGroupDismissalStore: DismissalStore {
    public static let fileName = "block-dismissals.json"
    public static let corruptFileName = "block-dismissals.corrupt.json"
    private let directory: URL?
    private let log: LabHubLog

    private struct Snapshot: Codable {
        var blocks: [BlockIdentity]
        var appliedObservationIDs: [String]
        private enum CodingKeys: String, CodingKey {
            case blocks
            case appliedObservationIDs = "applied_observation_ids"
        }
    }

    public init(directory: URL?, log: LabHubLog = .shared) {
        self.directory = directory
        self.log = log
    }

    public func load() throws -> [BlockIdentity] {
        try withLock { directory in try read(from: directory).blocks }
    }

    /// Dismissals are monotonic: a stale writer merges rather than dropping saved identities. There is
    /// intentionally no date-based pruning; a final unanswered block can still be showing tomorrow.
    public func save(_ blocks: [BlockIdentity]) throws {
        try withLock { directory in
            var snapshot = try read(from: directory)
            snapshot.blocks = BlockDismissal.mergedRecords(snapshot.blocks, blocks)
            try write(snapshot, to: directory)
            log.debug(.activity, "saved \(snapshot.blocks.count) block dismissal(s)")
        }
    }

    /// An explicit dismissal is one atomic operation, including revision assignment. Keeping the
    /// existing lock throughout prevents another process from interleaving a conflicting record.
    public func record(_ identity: BlockIdentity) throws -> [BlockIdentity] {
        try withLock { directory in
            var snapshot = try read(from: directory)
            snapshot.blocks = BlockDismissal.recording(identity, in: snapshot.blocks)
            try write(snapshot, to: directory)
            return snapshot.blocks
        }
    }

    /// The receipt and revised identities share one atomic file replacement under the same lock.
    /// A replay after a bridge/process crash returns the current state, even if its payload changed.
    public func record(_ identity: BlockIdentity, observationID: String) throws -> [BlockIdentity] {
        try withLock { directory in
            var snapshot = try read(from: directory)
            guard !snapshot.appliedObservationIDs.contains(observationID) else { return snapshot.blocks }
            snapshot.blocks = BlockDismissal.recording(identity, in: snapshot.blocks)
            snapshot.appliedObservationIDs.append(observationID)
            try write(snapshot, to: directory)
            return snapshot.blocks
        }
    }

    private func write(_ snapshot: Snapshot, to directory: URL) throws {
        try JSONEncoder().encode(snapshot).write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
    }

    private func read(from directory: URL) throws -> Snapshot {
        let bytes: Data
        do {
            bytes = try Data(contentsOf: directory.appendingPathComponent(Self.fileName))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return Snapshot(blocks: [], appliedObservationIDs: [])
        }
        do {
            // Legacy files contain only an array. Every new envelope requires both fields.
            let object = try JSONSerialization.jsonObject(with: bytes)
            if object is [Any] {
                return Snapshot(blocks: try JSONDecoder().decode([BlockIdentity].self, from: bytes),
                                appliedObservationIDs: [])
            }
            return try JSONDecoder().decode(Snapshot.self, from: bytes)
        } catch {
            // The bytes were read but don't decode: a corrupt file, not an outage. Keep it aside and start
            // empty. A tracker may reappear once (ADR 0006 accepts that); a wedged one never would.
            log.warning(.activity, "dismissal list is corrupt (\(bytes.count) bytes); moving it aside and starting empty")
            let aside = directory.appendingPathComponent(Self.corruptFileName)
            try? FileManager.default.removeItem(at: aside)
            try FileManager.default.moveItem(at: directory.appendingPathComponent(Self.fileName), to: aside)
            return Snapshot(blocks: [], appliedObservationIDs: [])
        }
    }

    private func withLock<Value>(_ operation: (URL) throws -> Value) throws -> Value {
        guard let directory else { throw DismissalError.storeUnavailable }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let lock = directory.appendingPathComponent("block-dismissals.lock")
        // O_EXLOCK takes the flock(2) lock as part of opening (Swift hides the `flock` function behind
        // the struct of the same name). Closing the descriptor releases it.
        let descriptor = lock.path.withCString {
            Darwin.open($0, O_CREAT | O_RDWR | O_EXLOCK, mode_t(S_IRUSR | S_IWUSR))
        }
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { Darwin.close(descriptor) }
        return try operation(directory)
    }
}
