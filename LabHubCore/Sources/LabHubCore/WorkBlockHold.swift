// ADR 0006: only the Live Activity holds unanswered work after its scheduled end.
// Moment and the app/widget timeline remain time-based. Reconstruct the hold from the cached feed,
// so a restart does not lose the final block and no timer or grace deadline is needed.

import Foundation

enum WorkBlockHold {
    static func contentState(feedData: Data?, at instant: Date) -> LiveActivityContentState? {
        guard let feedData,
              let feed = try? Feed.decode(feedData, log: LabHubLog(sinks: [])) else { return nil }
        let blocks = feed.plans.flatMap(\.blocks).filter { $0.start < $0.end }
        // A newer block taking over is final: never search backward past it for unanswered work.
        // This includes a break or a block already answered in the vault.
        guard !blocks.contains(where: { $0.start <= instant && instant < $0.end }),
              let previous = blocks.filter({ $0.start <= instant }).max(by: { $0.start < $1.start }),
              previous.kind == .work else { return nil }
        switch previous.status {
        case .some(.done), .some(.failed), .some(.skipped):
            return nil
        case .some(.planned), .some(.missed), .none:
            return LiveActivityContentState(blockID: previous.id, start: previous.start,
                                            end: previous.end, kind: .work, phase: .block)
        }
    }
}
