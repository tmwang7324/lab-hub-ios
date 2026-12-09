# Orchestration: block-buttons

Spec: #24 (tickets #25–#30, contract #32)
Batch start SHA: 2620c99 (main before the Codex contract PR 34 merged)
Status: running
Tests by: claude (Codex wrote and Mac-tested only the #32 contract, PR 34; no tests-first PR for the other tickets)
Batch PR: this branch's PR (claude/project-thread-vyikog)
Codex review: ran once on PR 35 at ccb17bd (posted as a PR comment, 2 findings, both P1); see the log below

## Rules for this batch

- **Contract can grow, never break.** #32 adds `TapStatus`, `BlockEvent`, `BlockEventSender`, `BlockEventStore` and their fakes. Later tickets only use them; changing them needs a new contract ticket.
- **Vault tickets** (#25, #28, and the vault half of #30) change `tmwang7324/Obsidian-Notes`, which isn't in this repo's worktrees. The orchestrator builds them in the main session, one at a time, with the same Standards and Spec review.
- **Shared app files** (`App/AppModel.swift`, `App/Views/RootView.swift`, `App/LabHubApp.swift`, `Shared/LabHubStores.swift`, `project.yml`, Info.plists, entitlements) are reported by implementers and applied by the orchestrator after merge.
- **Logging:** never log task text or a what-happened note (public repo, ADR 0004). Each review checks this.
- **Human step:** the phone's fine-grained token needs **Actions: read and write** on the vault repo before #27 can be checked on the phone.

## Layers

### Layer 0 (fixed point: 78a2828)
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #32 Contract: Block event types, sender and store protocols, fakes | `Sources/LabHubCore/Contracts.swift` (add only), `Tests/LabHubCoreTests/{Fakes,ContractsTests}.swift` | none | done (Codex, PR 34 merged; 363 tests pass on the Mac) |
| #25 Vault logs a block event (main session) | vault `.github/scripts/{log_block,test_log_block}.py`, fixtures, `.github/workflows/log-block.yml` | none | built (Obsidian-Notes PR 6, 112 vault tests; manual dispatch not yet run) |
| #26 Timeline with the current block in orange | `App/Views/TimelineView.swift`; optional `Sources/LabHubCore/Timeline.swift` + test | none | built (371 tests, unsigned build succeeds on the Mac; type is `DayTimeline` because WidgetKit has `Timeline`) |
| #28 Missed after an hour (main session) | vault `.github/scripts/{live_activity_tick,test_live_activity_tick}.py`, `.github/workflows/live-activity-tick.yml` | none | built (Obsidian-Notes PR 6) |

### Layer 1 (fixed point: ac2c6a5)
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #27 Mark a block from the app | `Sources/LabHubCore/{EventQueue,AppGroupEventStore,GitHubDispatchSender}.swift` + tests, `App/Views/BlockButtonsView.swift` (also `BlockLookup.swift`, `Shared/EventQueueHost.swift` added by the orchestrator) | #32, #25 | built, 405 tests + build pass on the Mac before the review fixes |

### Layer 2 (fixed point: 32aa1c8)
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #29 Live Activity buttons Done, Failed, Skipped | `Shared/Intents/LiveActivityIntents.swift`, `Widget/LiveActivity/**` | #27 | built (416 tests + unsigned build pass on the Mac at 32aa1c8) |
| #30 What-happened note to the journal | `App/LiveActivity/WhatHappenedView.swift`; vault `log_block.py` journal part + tests (main session) | #27, #25 | built (vault: Obsidian-Notes PR 6, 127 tests; app: form submits a Failed event) |

Paths without a prefix are under `LabHubCore/`.

## Review log

### Layer 0 (Standards + Spec reviewers, no Codex yet, no council; full reports in `code review/2026-12-09-block-buttons-layer-0.md`)
| IDs | Choice | Reason |
|---|---|---|
| S5, P2 (shared lock) | fixed (auto) | Two reviewers agree: tick and tap workflows now share group `plan-writes` (deviates from #25's `log-block` group name); push retry resets to origin/main and re-runs instead of a half rebase |
| S4, P5 (dry run, job permissions) | fixed (auto) | Missed marking is its own job, skipped on dry run, only it has write permission |
| S3, P6a, S1, S2 | fixed | Git log failure fails the run; event id canonicalized; block id fullmatch; no input echoed in reasons |
| S7, P3 (plan selection) | fixed (auto) | Current block's plan, else today in New York, else next block's plan; test with tomorrow in the feed |
| S6, S8, S9, S11, S12, P8, P9 | fixed | Timeline read with the Moment in one step; `DayTimelineView`; exhaustive status switch; loading gate; extra tests |
| P1, S5b (one pending run per group) | open, decided for #27 | The sender must not treat 204 as sent: #27's `GitHubDispatchSender` waits for its run to finish before the queue sends the next event |
| P4 (struck rows) | left | Writer can't render them; documented in `log_block.py` and CODEBASE |
| P6b, P6c | left for #27, #29 | Queue owns double taps; #29 contract already sends the real task text from the cache |
| P7 | approved deviation | `Moment.displayText` internal, reported here |
| S10 (fixed time column width) | left | Cosmetic; revisit on the phone

### Layer 1 (Standards + Spec reviewers; Codex off; no council; report `code review/2026-12-09-block-buttons-layer-1.md`)
| IDs | Choice | Reason |
|---|---|---|
| S1, P5 (double taps) | fixed (auto) | Queue ignores a second tap on a block that has one waiting (first wins); `waitingMarks` restores "Marked" after a restart; buttons also hidden when the plan already shows the block answered |
| S2, P2 (silent drop, coarse refusal) | fixed (auto) | Only `failure` and a 422 are refusals; timed_out, startup_failure, skipped etc. are transient; a drop is announced (`drops()`) and shown as a notice, the block's "Marked" is cleared |
| S5, P1 (run matching) | fixed (auto) | Vault `run-name: Log block <event id>`; the sender matches `display_title`; clock allowance 10 s |
| S4 (poll blip re-dispatches) | fixed | Three failed polls in a row before the wait gives up |
| S6, P3 (no reentrancy test) | fixed (auto) | `GatedSender` test: a tap during an in-flight send waits behind it, one at a time, in order. A cancellation test was left out (a checked continuation isn't cancellable) |
| S3 (no background time) | fixed | `AppModel` runs sends inside `beginBackgroundTask`; long runs stay best effort, a resend is safe |
| P4 (clock tick drains) | fixed | Every refresh drains if anything is waiting |
| S7 (silent stuck queue) | fixed | `lastProblem` shown under the waiting line |
| S8, S9 | fixed | Newest-only count stream; notice when a tap can't be queued |
| S10, S11 | left | Corrupt-file `.bak` and a monotonic clock: nits; revisit if either bites |
| P6 | recorded | CODEBASE says `send` returns after a successful run, not at the 204 |

### Layer 2 (Standards + Spec read by the orchestrator inline, no subagents, Codex off; report `code review/2026-12-09-block-buttons-layer-2.md`)
| IDs | Choice | Reason |
|---|---|---|
| S1 (a note for a block that already has a tap vanishes) | fixed | `AppModel.mark` shows a notice when the form's note meets an existing tap; first tap still wins |
| S2 (intent send limit has no unit test) | left | `markFromIntent` lives in `Shared/` (app process, needs the App Group); the queue half (`enqueue`) is tested, the race is a 10-line stream; check on the phone |
| S3 (Live Activity tap on a block missing from the cache does nothing) | left | Logged by block id; the activity redraws from the same feed, so this is a stale-cache edge |
| P1 (acceptance: three buttons, Failed opens the form, note goes word for word) | met | Done, Failed, Skipped; `WhatHappenedNote.normalized` keeps text unchanged; vault appends it under the day's journal (PR 6) |

### Codex adversarial review of PR 35 at ccb17bd (X1, X2; no council, reconciled by the orchestrator)
| IDs | Choice | Reason |
|---|---|---|
| X1 (a failed store write counts as a queued tap) | fixed | Verified in the code: `persist()` only logged, `enqueue` returned `true`. `enqueue` now returns `EnqueueResult` (`.saved`, `.duplicate`, `.notSaved`); `saveFailed` is set while the store can't save, and the screen shows a notice while events wait. Tests: failed save, unreadable store. Left: the Live Activity itself shows nothing (no place for an error); the notice appears in the app. |
| X2 (a generic `failure` conclusion erases a valid event after three tries) | fixed (changes the layer 1 decision) | Agreed: a failed run can be checkout, push or runner trouble. A third refusal now holds the event back instead of deleting it: it stays in the store, leaves the waiting count, and is retried after a restart or replaced by a new tap on its block. Tests: held back, restart retry (note kept), replacement. |
