# Orchestration: block-buttons

Spec: #24 (tickets #25–#30, contract #32)
Batch start SHA: 2620c99 (main before the Codex contract PR 34 merged)
Status: running
Tests by: claude (Codex wrote and Mac-tested only the #32 contract, PR 34; no tests-first PR for the other tickets)
Batch PR: this branch's PR (claude/project-thread-vyikog)
Codex review: off until the watcher labels a PR (PR 34 was never labeled)

## Rules for this batch

- **Contract can grow, never break.** #32 adds `TapStatus`, `BlockEvent`, `BlockEventSender`, `BlockEventStore` and their fakes. Later tickets only use them; changing them needs a new contract ticket.
- **Vault tickets** (#25, #28, and the vault half of #30) change `tmwang7324/Obsidian-Notes`, which isn't in this repo's worktrees. The orchestrator builds them in the main session, one at a time, with the same Standards and Spec review.
- **Shared app files** (`App/AppModel.swift`, `App/Views/RootView.swift`, `App/LabHubApp.swift`, `Shared/LabHubStores.swift`, `project.yml`, Info.plists, entitlements) are reported by implementers and applied by the orchestrator after merge.
- **Logging:** never log task text or a what-happened note (public repo, ADR 0004). Each review checks this.
- **Human step:** the phone's fine-grained token needs **Actions: read and write** on the vault repo before #27 can be checked on the phone.

## Layers

### Layer 0 (fixed point: )
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #32 Contract: Block event types, sender and store protocols, fakes | `Sources/LabHubCore/Contracts.swift` (add only), `Tests/LabHubCoreTests/{Fakes,ContractsTests}.swift` | none | done (Codex, PR 34 merged; 363 tests pass on the Mac) |
| #25 Vault logs a block event (main session) | vault `.github/scripts/{log_block,test_log_block}.py`, fixtures, `.github/workflows/log-block.yml` | none | built (Obsidian-Notes PR 6, 112 vault tests; manual dispatch not yet run) |
| #26 Timeline with the current block in orange | `App/Views/TimelineView.swift`; optional `Sources/LabHubCore/Timeline.swift` + test | none | built (371 tests, unsigned build succeeds on the Mac; type is `DayTimeline` because WidgetKit has `Timeline`) |
| #28 Missed after an hour (main session) | vault `.github/scripts/{live_activity_tick,test_live_activity_tick}.py`, `.github/workflows/live-activity-tick.yml` | none | built (Obsidian-Notes PR 6) |

### Layer 1 (fixed point: )
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #27 Mark a block from the app | `Sources/LabHubCore/{EventQueue,AppGroupEventStore,GitHubDispatchSender}.swift` + tests, `App/Views/BlockButtonsView.swift` | #32, #25 | todo |

### Layer 2 (fixed point: )
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #29 Live Activity buttons Done, Failed, Skipped | `Shared/Intents/LiveActivityIntents.swift`, `Widget/LiveActivity/**` | #27 | todo |
| #30 What-happened note to the journal | `App/LiveActivity/WhatHappenedView.swift`; vault `log_block.py` journal part + tests (main session) | #27, #25 | todo |

Paths without a prefix are under `LabHubCore/`.

## Review log

Layer 0 review: pending.
