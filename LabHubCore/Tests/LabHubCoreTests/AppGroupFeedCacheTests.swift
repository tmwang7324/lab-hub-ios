import Foundation
import Testing
@testable import LabHubCore

// AppGroupFeedCache against a real temporary directory (the app passes the App Group container).

@Suite("AppGroupFeedCache")
struct AppGroupFeedCacheTests {
    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("labhub-cache-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private let planText = "PLAN-TEXT-should-never-be-logged"

    private func sample(etag: String? = "\"abc\"") -> CachedFeed {
        CachedFeed(body: Data("{\"task\":\"PLAN-TEXT-should-never-be-logged\"}".utf8),
                   fetchedAt: Date(timeIntervalSince1970: 1_800_000_000.25), etag: etag)
    }

    @Test("the cache reads back exactly what it wrote")
    func cacheReadsBackWhatItWrote() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = AppGroupFeedCache(directory: directory, log: LogRecorder().log)

        try await cache.save(sample())

        #expect(try await cache.load() == sample())
        #expect(try cache.loadSynchronously() == sample())
    }

    @Test("a feed saved without an etag reads back without one")
    func cacheKeepsAMissingEtagMissing() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = AppGroupFeedCache(directory: directory, log: LogRecorder().log)

        try await cache.save(sample(etag: nil))

        #expect(try await cache.load() == sample(etag: nil))
    }

    @Test("a second save replaces the first, and a second cache on the same directory sees it")
    func cacheReplacesTheLastFeed() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = AppGroupFeedCache(directory: directory, log: LogRecorder().log)
        let newer = CachedFeed(body: Data("{}".utf8), fetchedAt: Date(timeIntervalSince1970: 1_800_100_000), etag: "\"new\"")

        try await cache.save(sample())
        try await cache.save(newer)

        #expect(try await AppGroupFeedCache(directory: directory, log: LogRecorder().log).load() == newer)
    }

    @Test("the cache writes atomically: one file, no leftovers, and a failed save keeps the old feed")
    func cacheWritesAtomically() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = AppGroupFeedCache(directory: directory, log: LogRecorder().log)

        try await cache.save(sample())
        try await cache.save(sample(etag: "\"second\""))
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(files == [AppGroupFeedCache.fileName])

        // Saving into a directory that cannot be written throws and leaves the earlier file alone.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
        await #expect(throws: (any Error).self) { try await cache.save(sample(etag: "\"third\"")) }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        #expect(try await cache.load() == sample(etag: "\"second\""))
    }

    @Test("a missing file is no cache")
    func cacheTreatsAMissingFileAsNoCache() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = AppGroupFeedCache(directory: directory, log: LogRecorder().log)

        #expect(try await cache.load() == nil)
    }

    @Test("a directory that does not exist yet is created on save")
    func cacheCreatesItsDirectory() async throws {
        let parent = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let cache = AppGroupFeedCache(directory: parent.appendingPathComponent("nested/container"), log: LogRecorder().log)

        #expect(try await cache.load() == nil)
        try await cache.save(sample())
        #expect(try await cache.load() == sample())
    }

    @Test("a corrupt file is no cache, and says so in the log")
    func cacheTreatsACorruptFileAsNoCache() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = LogRecorder()
        let cache = AppGroupFeedCache(directory: directory, log: recorder.log)
        let file = directory.appendingPathComponent(AppGroupFeedCache.fileName)

        for garbage in [Data("not json at all".utf8), Data(), Data("{\"body\":123}".utf8), Data("[]".utf8)] {
            try garbage.write(to: file)
            #expect(try await cache.load() == nil)
        }
        #expect(recorder.messages(.warning, .cache).count == 4)

        #expect(try cache.loadSynchronously() == nil)
        #expect(recorder.messages(.warning, .cache).count == 5)

        // And the next save repairs it.
        try await cache.save(sample())
        #expect(try await cache.load() == sample())
    }

    @Test("an unreadable cache reports the error without exposing the path")
    func unreadableCacheIsLogged() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = LogRecorder()
        let cache = AppGroupFeedCache(directory: directory, log: recorder.log)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent(AppGroupFeedCache.fileName),
                                                withIntermediateDirectories: false)

        #expect(throws: (any Error).self) { try cache.loadSynchronously() }
        #expect(recorder.messages(.error, .cache).count == 1)
        #expect(!recorder.entries.contains { $0.message.contains(directory.path) })
    }

    @Test("nothing logs the feed text")
    func cacheLogsNoPlanText() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = LogRecorder()
        let cache = AppGroupFeedCache(directory: directory, log: recorder.log)
        let file = directory.appendingPathComponent(AppGroupFeedCache.fileName)

        _ = try await cache.load()
        try await cache.save(sample())
        _ = try await cache.load()
        // A corrupt file that itself holds plan text.
        try Data("{\"body\": \"\(planText)\" oops".utf8).write(to: file)
        _ = try await cache.load()

        #expect(!recorder.entries.isEmpty)
        for entry in recorder.entries {
            #expect(!entry.message.contains(planText))
            #expect(entry.category == .cache)
        }
    }
}
