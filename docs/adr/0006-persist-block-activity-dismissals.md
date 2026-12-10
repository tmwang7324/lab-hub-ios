# Remember Live Activity dismissals per block

> **Partly superseded by [ADR 0007](0007-swipe-dismissal-is-not-persisted.md):** a swipe is no longer remembered across restarts. Button dismissals (Done, Skipped, Failed) still are.

A dismissed Live Activity should not return for the same block when the app reopens, but the next block should still get its own tracker. Remember the dismissal per block across app and phone restarts, and have the phone and scheduled workflow honor it. This changes the temporary, activity-wide swipe suppression described by the existing Live Activity design (ADR 0003).

A swipe hides the tracker without changing the block's outcome. Done and Skipped dismiss it after the event is safely queued on the phone, without waiting for the vault; Failed does so after the note is submitted and its event is safely queued. Closing the note without submitting leaves the block unmarked and the activity visible. App and Live Activity buttons have the same effect. A later delivery rejection must be visible in the app, but does not bring the dismissed tracker back.

Keep an unanswered work block and its buttons visible through a gap, until the next block starts; there is no separate ten-minute grace period. The day's final work block remains visible until answered or swiped away, even after it is automatically marked missed; a later response may replace missed. The app's timeline remains available throughout the day. A work block still planned about an hour after its end is marked missed on a subsequent scheduled tick, allowing for scheduler delay.

Identify a block using its plan date and task text, with its original row as a possible tie-breaker. A renamed task must not cause dismissal of an unrelated block merely because it now occupies the old row. Duplicate task matches can become ambiguous after row changes; do not guess when the identity cannot be established. Stable block UUIDs were considered, but changing the plan format is not needed for the current use case.

## Consequences and open verification

- A dismissal stays effective for the dismissed block through a gap, until the next block starts. The final block stays suppressed after a swipe until a new block takes over. Cleanup must not make an old tracker reappear during that interval.
- The phone and scheduled workflow need compatible selection and dismissal rules. The workflow can start activities independently; if the phone is offline or cannot observe a swipe, a tracker may temporarily reappear. Verify background swipe detection and this behavior on a phone before relying on it.
- Preserve private task information when storing or communicating identities. The precise storage representation and synchronization mechanism are implementation decisions, not settled guarantees.
- GitHub scheduled runs and push delivery can be delayed; the next tracker is not guaranteed to appear exactly when its block starts.
