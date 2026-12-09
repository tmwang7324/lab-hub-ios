// The last good feed, kept as one file in a container directory. The app passes the App Group
// container so the widget reads the same file (ADR 0001).
//
// A missing or unreadable-as-JSON file is "no cache", never a crash: the next fetch repairs it.
// Logs say how big things are, never what is in them (the feed holds plan text, ADR 0003).

import Foundation

public struct AppGroupFeedCache: FeedStore {
    /// The one file this cache owns inside its directory.
    public static let fileName = "feed-cache.json"

    private let directory: URL
    private let log: LabHubLog

    private var fileURL: URL { directory.appendingPathComponent(Self.fileName) }

    public init(directory: URL, log: LabHubLog = .shared) {
        self.directory = directory
        self.log = log
    }

    /// What goes on disk. Dates use the encoder's default (seconds as a Double), which round-trips exactly.
    private struct Stored: Codable {
        var body: Data
        var fetchedAt: Date
        var etag: String?
    }

    public func load() async throws -> CachedFeed? {
        try loadSynchronously()
    }

    /// Reads the same cache in synchronous contexts, such as a Live Activity view.
    public func loadSynchronously() throws -> CachedFeed? {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            log.debug(.cache, "no cached feed on disk")
            return nil
        } catch {
            log.error(.cache, "reading the cached feed failed: \((error as NSError).domain) \((error as NSError).code)")
            throw error
        }
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data) else {
            log.warning(.cache, "cached feed file is corrupt (\(data.count) bytes); treating it as no cache")
            return nil
        }
        log.debug(.cache, "cached feed loaded (\(stored.body.count) bytes)")
        return CachedFeed(body: stored.body, fetchedAt: stored.fetchedAt, etag: stored.etag)
    }

    public func save(_ feed: CachedFeed) async throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Stored(body: feed.body, fetchedAt: feed.fetchedAt, etag: feed.etag))
            // `.atomic` writes a temporary file and renames it over the old one, so a reader (the
            // widget) sees the old feed or the new one, never half of one.
            try data.write(to: fileURL, options: .atomic)
        } catch {
            log.error(.cache, "saving the cached feed failed: \((error as NSError).domain) \((error as NSError).code)")
            throw error
        }
        log.debug(.cache, "cached feed saved (\(feed.body.count) bytes)")
    }
}
