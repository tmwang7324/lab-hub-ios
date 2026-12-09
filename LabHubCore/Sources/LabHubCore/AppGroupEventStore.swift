// The Event queue's waiting events, as one file in a container directory (the App Group container, next
// to the cached feed). Missing file: an empty queue. A corrupt file is moved aside and reads as empty, so
// the queue is never stuck on it and the bytes are still there to look at.
//
// Logs say how many events there are, never what is in them (task text and notes are private).

import Foundation

public struct AppGroupEventStore: BlockEventStore {
    public static let fileName = "block-events.json"
    public static let corruptFileName = "block-events.corrupt.json"

    private let directory: URL
    private let log: LabHubLog

    private var fileURL: URL { directory.appendingPathComponent(Self.fileName) }

    public init(directory: URL, log: LabHubLog = .shared) {
        self.directory = directory
        self.log = log
    }

    public func load() throws -> [BlockEvent] {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return []
        }
        do {
            return try JSONDecoder().decode([BlockEvent].self, from: data)
        } catch {
            log.warning(.activity, "event queue file is corrupt (\(data.count) bytes); moving it aside and starting empty")
            let aside = directory.appendingPathComponent(Self.corruptFileName)
            try? FileManager.default.removeItem(at: aside)
            try FileManager.default.moveItem(at: fileURL, to: aside)
            return []
        }
    }

    public func save(_ events: [BlockEvent]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // `.atomic` writes a temporary file and renames it, so a reader never sees half a list.
        try JSONEncoder().encode(events).write(to: fileURL, options: .atomic)
    }
}
