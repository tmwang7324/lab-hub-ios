import Foundation

// ADR 0006: a swipe dismisses one block, remembered across restarts. Pure matching rules live here;
// `LiveActivityPlanner` holds the memory and `DismissalStore` persists it.

/// A block as the dismissal rule sees it: its identity, and how many blocks in the same plan share
/// its task text (so a duplicate can be told apart by row only).
public struct ResolvedBlock: Equatable, Sendable {
    public let identity: BlockIdentity
    public let sameTaskCount: Int

    public init(identity: BlockIdentity, sameTaskCount: Int) {
        self.identity = identity
        self.sameTaskCount = sameTaskCount
    }
}

public enum BlockDismissal {
    /// Resolves the real task, including private blocks, without storing or returning task text.
    public static func resolve(blockID: String, feedData: Data) -> ResolvedBlock? {
        guard let feed = try? Feed.decode(feedData, log: LabHubLog(sinks: [])) else { return nil }
        let matches = feed.plans.flatMap(\.blocks).filter { $0.id == blockID }
        guard matches.count == 1, let block = matches.first else { return nil }
        let identity = BlockIdentity(planDate: block.date, taskText: block.task, row: block.row)
        let duplicates = feed.plans.filter { $0.date == block.date }.flatMap(\.blocks)
            .filter { BlockIdentity.digest(of: $0.task) == identity.taskDigest }.count
        return ResolvedBlock(identity: identity, sameTaskCount: duplicates)
    }

    /// Whether `candidate` is a block the user dismissed.
    ///
    /// Same plan date and task digest are required, so a renamed task on an old row never matches. When
    /// the task text appears once in the plan, a changed row does not matter. When it appears more than
    /// once, the row decides; a duplicate whose row moved can't be told apart, so it is not guessed
    /// (the tracker shows rather than hides).
    public static func isDismissed(_ candidate: ResolvedBlock, in dismissed: [BlockIdentity]) -> Bool {
        dismissed.contains { d in
            guard d.planDate == candidate.identity.planDate, d.taskDigest == candidate.identity.taskDigest else { return false }
            return candidate.sameTaskCount <= 1 || d.row == candidate.identity.row
        }
    }

    /// Drops dismissals from plan dates before `planDate` (`YYYY-MM-DD` sorts as text).
    public static func pruned(_ dismissed: [BlockIdentity], keepingFrom planDate: String) -> [BlockIdentity] {
        dismissed.filter { $0.planDate >= planDate }
    }
}
