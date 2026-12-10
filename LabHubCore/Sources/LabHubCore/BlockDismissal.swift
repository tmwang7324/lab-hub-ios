import Foundation

// ADR 0006: a swipe dismisses one block, remembered across restarts. Pure matching rules live here;
// `LiveActivityPlanner` holds the memory and `DismissalStore` persists it.

/// A block as the dismissal rule sees it: its identity, and how many blocks in the same plan share
/// its task text (so a duplicate can be told apart by row only).
public struct ResolvedBlock: Equatable, Sendable {
    public let identity: BlockIdentity
    public let sameTaskCount: Int

    public init(identity: BlockIdentity, sameTaskCount: Int) {
        self.identity = BlockIdentity(planDate: identity.planDate, taskDigest: identity.taskDigest, row: identity.row,
                                      originalTaskCount: identity.originalTaskCount ?? sameTaskCount,
                                      dismissalRevision: identity.dismissalRevision)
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
    /// once, the row decides. Newly captured records also remember the original matching-task count:
    /// any known cardinality change makes that task group ambiguous, including an old-row survivor.
    /// Legacy records cannot supply that evidence and retain the earlier matching behavior.
    public static func isDismissed(_ candidate: ResolvedBlock, in dismissed: [BlockIdentity]) -> Bool {
        let matchingTask = mergedRecords([], dismissed).filter {
            $0.planDate == candidate.identity.planDate && $0.taskDigest == candidate.identity.taskDigest
        }
        // Deleting a duplicate may leave another task on the old row. Historical evidence wins over
        // both a row match and a stale legacy record. Never infer which member survived.
        if matchingTask.contains(where: {
            $0.originalTaskCount.map { $0 != candidate.sameTaskCount } ?? false
        }) { return false }
        // Old three-field records have no cardinality history and retain their previous behavior.
        return matchingTask.contains { candidate.sameTaskCount <= 1 || $0.row == candidate.identity.row }
    }


    /// Latest started predecessor only, regardless of its kind or terminal status. It owns a gap until
    /// another block actually starts; this is suppression policy, separate from unanswered-work display.
    static func predecessor(feedData: Data, at instant: Date) -> ResolvedBlock? {
        guard let feed = try? Feed.decode(feedData, log: LabHubLog(sinks: [])) else { return nil }
        let blocks = feed.plans.flatMap(\.blocks).filter { $0.start < $0.end }
        guard !blocks.contains(where: { $0.start <= instant && instant < $0.end }),
              let previous = blocks.filter({ $0.start <= instant }).max(by: { $0.start < $1.start }) else { return nil }
        return resolve(blockID: previous.id, feedData: feedData)
    }

    /// Merges snapshots while retaining only the newest recording revision for each date/task group.
    /// A stale writer cannot resurrect evidence superseded by a later explicit user dismissal.
    static func mergedRecords(_ lhs: [BlockIdentity], _ rhs: [BlockIdentity]) -> [BlockIdentity] {
        let all = lhs + rhs
        var result: [BlockIdentity] = []
        for incoming in all {
            let latest = all.filter { sameTaskGroup($0, incoming) }.map { $0.dismissalRevision ?? 0 }.max() ?? 0
            guard (incoming.dismissalRevision ?? 0) == latest else { continue }
            let sameIdentity = result.filter { $0 == incoming }
            if let count = incoming.originalTaskCount {
                result.removeAll { $0 == incoming && $0.originalTaskCount == nil }
                if !sameIdentity.contains(where: { $0.originalTaskCount == count }) { result.append(incoming) }
            } else if sameIdentity.isEmpty {
                result.append(incoming)
            }
        }
        return result
    }

    /// New observations supersede ambiguous historical cardinality; unchanged cardinality preserves
    /// the other dismissed rows. Legacy groups are promoted together to their first explicit revision.
    static func recording(_ identity: BlockIdentity, in records: [BlockIdentity]) -> [BlockIdentity] {
        let records = mergedRecords([], records)
        let taskGroup = records.filter { sameTaskGroup($0, identity) }
        let priorRevision = taskGroup.map { $0.dismissalRevision ?? 0 }.max() ?? 0
        let changed = identity.originalTaskCount.map { count in
            taskGroup.contains { $0.originalTaskCount.map { $0 != count } ?? false }
        } ?? false
        let revision = changed ? priorRevision + 1 : max(1, priorRevision)
        let fresh = withRevision(identity, revision)
        let unaffected = records.filter { !sameTaskGroup($0, identity) }
        let retained = changed ? [] : taskGroup.map { withRevision($0, revision) }
        return mergedRecords(unaffected + retained, [fresh])
    }

    private static func sameTaskGroup(_ lhs: BlockIdentity, _ rhs: BlockIdentity) -> Bool {
        lhs.planDate == rhs.planDate && lhs.taskDigest == rhs.taskDigest
    }

    private static func withRevision(_ identity: BlockIdentity, _ revision: Int) -> BlockIdentity {
        BlockIdentity(planDate: identity.planDate, taskDigest: identity.taskDigest, row: identity.row,
                      originalTaskCount: identity.originalTaskCount, dismissalRevision: revision)
    }

    /// Drops dismissals from plan dates before `planDate` (`YYYY-MM-DD` sorts as text).
    public static func pruned(_ dismissed: [BlockIdentity], keepingFrom planDate: String) -> [BlockIdentity] {
        dismissed.filter { $0.planDate >= planDate }
    }
}

public extension DismissalStore {
    /// Existing stores remain source-compatible; production overrides this with durable receipts.
    func record(_ identity: BlockIdentity, observationID: String) throws -> [BlockIdentity] {
        try record(identity)
    }

    func record(_ identity: BlockIdentity) throws -> [BlockIdentity] {
        let next = BlockDismissal.recording(identity, in: try load())
        try save(next)
        return next
    }
}
