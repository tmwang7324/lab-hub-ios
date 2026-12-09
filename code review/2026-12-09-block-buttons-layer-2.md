# Block buttons, layer 2 review (#29, #30 Swift half)

Reviewed by the orchestrator inline (Standards + Spec lenses, no subagents, Codex off). Diff: 8325119..32aa1c8.
Mac at 32aa1c8: 416 tests in 59 suites pass, unsigned `xcodebuild` succeeds.

## Standards
- Never log task text or notes: `FailedIntent` logs the block id only; `WhatHappenedNote` and the form never log. OK.
- `Shared/` has no UIKit use. `markFromIntent` uses only Foundation and LabHubCore. OK.
- Tests first: `EventQueueTests` (enqueue, duplicate), `WhatHappenedNoteTests`. The host race is not unit tested (S2).
- **S1 (fixed):** the form's note for a block that already has a tap waiting was dropped without a word. A notice now says so.

## Spec (#29, #30)
- Done, Failed, Skipped buttons on the Live Activity: met. Done and Skipped queue the event first, then wait up to 25 s for the send.
- Failed opens the app to the form; Submit marks the block Failed and sends the note word for word; empty note just marks it: met.
- The vault writes the note into the day's journal (Obsidian-Notes PR 6, `log_block.py`): met, 127 vault tests.
- The old What happened? button and intent are gone, replaced by Failed opening the form.

## Left
- S2 race has no unit test; check on the phone.
- S3 stale-cache tap does nothing (logged).
