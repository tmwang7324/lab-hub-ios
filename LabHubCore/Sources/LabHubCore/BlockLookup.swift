// Finds the task text a tap sends, from the cached feed. The app and the Live Activity's buttons both use
// it, so they build the same Block event. The text is the block's real task, even for a private block:
// the vault matches a tap by task text first, and "Busy" would only ever match by row. It goes into the
// event only and is never logged (ADR 0004: the feed's text is plan text).

import Foundation

public enum BlockLookup {
    /// A task found from the identity captured by the rendered button, never by an unrelated old row.
    public struct TapTarget: Equatable, Sendable {
        public let taskText: String
        public let sameTaskCount: Int
    }

    public static func tapTarget(expectedIdentity: BlockIdentity, feedData: Data) -> TapTarget? {
        guard let feed = try? Feed.decode(feedData, log: LabHubLog(sinks: [])) else { return nil }
        let matches = feed.plans.filter { $0.date == expectedIdentity.planDate }.flatMap(\.blocks)
            .filter { BlockIdentity.digest(of: $0.task) == expectedIdentity.taskDigest }
        guard !matches.isEmpty else { return nil }
        if let original = expectedIdentity.originalTaskCount, original != matches.count { return nil }
        let block = matches.count == 1 ? matches.first : matches.first { $0.row == expectedIdentity.row }
        guard let block else { return nil }
        return TapTarget(taskText: block.task, sameTaskCount: matches.count)
    }

    /// The block's task text, or `nil` when the feed can't be read or holds no such block.
    public static func taskText(blockID: String, feedData: Data) -> String? {
        guard let feed = try? Feed.decode(feedData, log: LabHubLog(sinks: [])) else { return nil }
        return feed.plans.lazy.flatMap(\.blocks).first { $0.id == blockID }?.task
    }
}
