# Block buttons, layer 0 review (2026-12-09)

Range: lab-hub-ios 78a2828..HEAD (#26) and Obsidian-Notes `origin/main...claude/project-thread-vyikog` (#25, #28; PR 6). #32 was Codex's (PR 34, merged, 363 tests on the Mac).

Where it stands: 372 Swift tests expected after the review fixes (371 before, plus one); vault suite 119 passes. The Mac re-run of the fixes is pending. Codex adversarial review of PR 35 is pending (label `codex:review`). No council ran: two reviewers only.

## Standards (12 findings: 7 should-fix, 5 nit) and Spec (9 findings: 1 must-fix, 5 should-fix, 3 nit)

Findings and their status are in the review log in `.scratch/block-buttons/ORCHESTRATION.md`. Summary of the substantive ones:

- **P1 must-fix, open for layer 1:** GitHub keeps one pending run per concurrency group and cancels older pending ones, so three quick dispatches can lose the middle event while the phone already saw 204. Decision: the layer 1 sender waits for the dispatched run to finish before reporting success.
- **S5/P2 fixed:** tick and tap workflows shared no lock and could conflict on the same plan file. Now one group, `plan-writes`, and retries restart from origin/main.
- **S7/P3 fixed:** in the evening the timeline switched to tomorrow's plan. Selection order changed (see CODEBASE).
- **S4/P5 fixed:** a dry run wrote and pushed plans; missed marking is now its own job, skipped on dry run, the only job with write permission.
- **S1-S3, P6a fixed:** canonical event id, no echoed input in `::error::` lines, fail closed when git history can't be read.
- **P4 left:** a plan with a struck-through row can't be rewritten by the plan writer; its events are rejected with a reason.

## Other issues found in the run

- Codex's contract PR 34 was opened as a draft with no `codex:` label, so the watcher did not handle it, and Codex wrote no tests-first PR for the other tickets (Tests by: claude for this batch).
- The vault manual dispatch (#25 "manual" done-when) has not been run.
- The `Live Activity tick` workflow stays disabled until setup #13, so missed marking starts only after it is enabled.
