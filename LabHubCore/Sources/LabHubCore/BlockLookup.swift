// Finds the task text a tap sends, from the cached feed. The app and the Live Activity's buttons both use
// it, so they build the same Block event. The text is the block's real task, even for a private block:
// the vault matches a tap by task text first, and "Busy" would only ever match by row. It goes into the
// event only and is never logged (ADR 0004: the feed's text is plan text).

import Foundation

public enum BlockLookup {
    /// The block's task text, or `nil` when the feed can't be read or holds no such block.
    public static func taskText(blockID: String, feedData: Data) -> String? {
        guard let feed = try? Feed.decode(feedData, log: LabHubLog(sinks: [])) else { return nil }
        return feed.plans.lazy.flatMap(\.blocks).first { $0.id == blockID }?.task
    }
}
