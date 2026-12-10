import Foundation

/// The identity associated with content when the app actually displayed it. ActivityKit's content
/// contains a row id, not task text: looking that row up again later cannot recover its original task.
public struct DisplayedActivitySnapshot: Codable, Equatable, Sendable {
    public let content: LiveActivityContentState
    public let identity: BlockIdentity?

    /// Supply an identity only for an app-initiated start/update whose association is known.
    /// A push-started activity first seen after a cache edit has no trustworthy historical identity.
    public init(content: LiveActivityContentState, trustedIdentity: BlockIdentity?) {
        self.content = content
        self.identity = trustedIdentity
    }

    /// Repeated content and stale callbacks cannot replace an original identity with the task now
    /// occupying its row. Changed content establishes a new association only with explicit evidence.
    public func observing(_ next: LiveActivityContentState,
                          trustedIdentity: BlockIdentity? = nil) -> DisplayedActivitySnapshot {
        let sameBlock = content.blockID == next.blockID && content.start == next.start
            && content.end == next.end && content.kind == next.kind
        return DisplayedActivitySnapshot(content: next, trustedIdentity: sameBlock ? identity : trustedIdentity)
    }
}
