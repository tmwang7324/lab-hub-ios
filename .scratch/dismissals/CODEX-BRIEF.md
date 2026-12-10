# Brief for Codex: ticket #39, planner remembers a dismissal per block

Spec #37, ADR `docs/adr/0006-persist-block-activity-dismissals.md`. Layer 1 (PR 43) is the base: `BlockIdentity`, `DismissalStore`, `FakeDismissalStore`, `LiveActivityPhoneState.dismissedBlock`.

Make `LabHubCore/Tests/LabHubCoreTests/LiveActivityDismissalTests.swift` pass. Do not edit that file or any existing test. Run `cd LabHubCore && swift test` (all existing tests must still pass).

## Required API (the tests compile against exactly this)
- New file `Sources/LabHubCore/BlockDismissal.swift`:
  - `public struct ResolvedBlock: Equatable, Sendable { identity: BlockIdentity; sameTaskCount: Int; init(identity:sameTaskCount:) }`
  - `public enum BlockDismissal { static func isDismissed(_ candidate: ResolvedBlock, in dismissed: [BlockIdentity]) -> Bool; static func pruned(_ dismissed: [BlockIdentity], keepingFrom planDate: String) -> [BlockIdentity] }`
  - Match needs same plan date and task digest; if `sameTaskCount > 1` the row must also match (a moved duplicate is not guessed).
- `LiveActivityPlanner.init(controller:swipeReportable:startedAt:dismissals:resolveBlock:log:)` with `dismissals: (any DismissalStore)? = nil` and `resolveBlock: (@Sendable (LiveActivityContentState) -> ResolvedBlock?)? = nil`.
  - With no `resolveBlock` the old activity-wide swipe rule stays unchanged (existing tests).
  - With it: a swipe (`status == .dismissed`) records the block that was showing (or the current candidate) and saves through the store; the stored dismissal survives a new planner; a launch or foreground does not clear it; the next block starts normally; a waiting (gap) content does not start while a dismissal exists for that plan date; `LiveActivityOutcome.phoneState.dismissedBlock` carries the hidden block's identity while hidden.
- Never log or store task text (public repo, ADR 0004).

Files you may touch: `Sources/LabHubCore/{BlockDismissal,LiveActivityPlan}.swift`.
