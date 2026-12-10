// One durable, App Group dismissal list. Writes merge under a separate file lock so an intent and app
// cannot erase each other's dismissals, and the atomic rename never exposes a partial list. A corrupt
// or protected list throws; it is never replaced by an empty list. Only hashed identities are stored.

import Darwin
import Foundation

public struct AppGroupDismissalStore: DismissalStore {
    public static let fileName = "block-dismissals.json"
    private let directory: URL?
    private let log: LabHubLog

    public init(directory: URL?, log: LabHubLog = .shared) {
        self.directory = directory
        self.log = log
    }

    public func load() throws -> [BlockIdentity] {
        try withLock { directory in try read(from: directory) }
    }

    /// Dismissals are monotonic: a stale writer merges rather than dropping saved identities. There is
    /// intentionally no date-based pruning; a final unanswered block can still be showing tomorrow.
    public func save(_ blocks: [BlockIdentity]) throws {
        try withLock { directory in
            let merged = BlockDismissal.mergedRecords(try read(from: directory), blocks)
            let bytes = try JSONEncoder().encode(merged)
            try bytes.write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
            log.debug(.activity, "saved \(merged.count) block dismissal(s)")
        }
    }

    /// An explicit dismissal is one atomic operation, including revision assignment. Keeping the
    /// existing lock throughout prevents another process from interleaving a conflicting record.
    public func record(_ identity: BlockIdentity) throws -> [BlockIdentity] {
        try withLock { directory in
            let next = BlockDismissal.recording(identity, in: try read(from: directory))
            try JSONEncoder().encode(next).write(to: directory.appendingPathComponent(Self.fileName), options: .atomic)
            return next
        }
    }

    private func read(from directory: URL) throws -> [BlockIdentity] {
        let bytes: Data
        do {
            bytes = try Data(contentsOf: directory.appendingPathComponent(Self.fileName))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        }
        return try JSONDecoder().decode([BlockIdentity].self, from: bytes)
    }

    private func withLock<Value>(_ operation: (URL) throws -> Value) throws -> Value {
        guard let directory else { throw DismissalError.storeUnavailable }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let lock = directory.appendingPathComponent("block-dismissals.lock")
        let descriptor = lock.path.withCString { Darwin.open($0, O_CREAT | O_RDWR, mode_t(S_IRUSR | S_IWUSR)) }
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { Darwin.close(descriptor) }
        guard Darwin.flock(descriptor, LOCK_EX) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        defer { _ = Darwin.flock(descriptor, LOCK_UN) }
        return try operation(directory)
    }
}
