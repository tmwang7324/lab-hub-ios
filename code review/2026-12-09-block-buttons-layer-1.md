# Block buttons, layer 1 review (2026-12-09)

Range: lab-hub-ios ac2c6a5..HEAD, ticket #27. Standards (11 findings) and Spec (6) reviewers; no Codex, no council.

The Mac passed 405 tests and the unsigned build before the review fixes; the fixes are being re-checked there. Choices for every finding are in the review log of `.scratch/block-buttons/ORCHESTRATION.md`.

## What mattered

- **Double taps (S1, P5, must-fix):** the queue now owns them: a block with a tap waiting ignores a second tap, and "Marked" survives a restart.
- **Silent loss (S2, P2):** an event dropped after three refusals was invisible, and any non-success conclusion counted as a refusal. Now only `failure` and a 422 do, and a drop shows a notice.
- **Wrong run (S5, P1):** the sender picked the newest run by time, so a finished run of another event could look like success and delete an unsent tap. Runs are named after the event id in the vault and matched by that.
- **Background time (S3):** the usual flow is tap, then lock the phone; sends now hold background time. iOS gives about 30 seconds, so a long vault run can still end the send early; the event stays queued and a resend is safe.
- **Untested reentrancy (S6, P3):** added a gated sender test.

## Other issues found in the run

- The vault run-name change is in Obsidian-Notes PR 6 and must be merged with it, or the sender never finds its run (`runNotFound`).
- The token needs Actions read and write on the vault repo (human step). Without it the screen says so under the waiting line.
- Failed from the app sends nothing until #30.
