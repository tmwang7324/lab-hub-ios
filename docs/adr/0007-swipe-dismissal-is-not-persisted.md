# A swipe is not remembered across restarts

Supersedes the swipe part of [ADR 0006](0006-persist-block-activity-dismissals.md). Nothing else in 0006 changes.

ADR 0006 said a swipe is remembered per block across app and phone restarts. That is withdrawn (2026-12-10). A swipe hides that block's tracker only in memory, and the next app launch or foreground brings it back. Only the Done, Skipped and Failed buttons write a per-block dismissal to `block-dismissals.json`.

## Why

- **Storage and noise.** The dismissal file should hold deliberate answers about a block, not every swipe. A swipe says nothing about the block's outcome.
- **Swipes cannot be identified reliably.** The app learns of a swipe only while its process is alive (`activityStateUpdates`), and a push-started activity has no captured identity. ADR 0006 already asked for on-phone verification of background swipe detection (#23), which has not happened. Guessing a block would risk hiding an unrelated one.
- **Simplicity.** One in-memory flag (`swipedBlockID` in `LiveActivityPlanner`) replaces the pending-swipe retry queue in the activity controller.

## How it works now

- `LiveActivityPlanner` sets `swipedBlockID` when a refresh sees the activity `.dismissed` and the swipe is new. That block's work-phase tracker stays hidden until the app is next launched or foregrounded, which clears the flag.
- The app passes no `onDismissed` handler to `ActivityKitController`, so a swipe never reaches `DismissalStore`.
- A swipe from an older build that was saved as pending is dropped.

## Consequences

- A swiped tracker can reappear on reopening the app, or when the vault's scheduled workflow starts one. That is intended for now.
- The final work block of the day is no longer held hidden after a swipe across restarts (this reverses a consequence of 0006).
- Recording why a dismissal happened (swipe vs button) is not stored. If it is wanted later, add a `reason` field to the dismissal record rather than inferring it from the observation ID prefix. That would be a new ADR.
