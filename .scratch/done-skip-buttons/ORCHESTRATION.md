# Orchestration: done-skip-buttons

Spec: #50 (tmwang7324/lab-hub-ios)
Batch start SHA: lab-hub-ios 9580b11, Obsidian-Notes 3409014 (branch claude/serene-brown-9c0hn5 in both)
Status: running
Tests by: claude
Tests PR: n/a
Batch PR: none (Codex review off, so no PR opened; owner's call whether to open one)
Codex review: off (the watcher sat 2 h unanswered in the last run; turn on only if it is confirmed running)
Explainer (Stage 6): skip (owner's call, 2026-12-15)
Standards: docs/agents/standards.md. Its three auto-fix rules (concurrency, duplicate lines solvable by an abstraction call, duplicate log messages) override the single-reviewer pause in batch-implement: fix them automatically.

Two repos: #51 and #53 are built in lab-hub-ios. #52 is built in Obsidian-Notes (`.github/scripts`) on its own branch, with its own PR; it shares no files with the other two.

## Layers

### Layer 1 (fixed point: lab-hub-ios 9580b11, Obsidian-Notes 3409014)
| Ticket | Owns | Tests | Blocked by | Status |
|---|---|---|---|---|
| #51 Contract: late-done rule and markable timeline rows | LabHubCore/Sources/LabHubCore/{Contracts,Timeline,EventQueue}.swift (a new LateDone.swift is allowed) | LabHubCore/Tests/LabHubCoreTests/{TimelineTests,EventQueueTests}.swift | none | done (5e7da78 + f280597; swift test not run, no toolchain) |
| #52 Vault records a late Done as failed (Obsidian-Notes) | .github/scripts/{log_block,sync_blocks}.py | .github/scripts/{test_log_block,test_sync_blocks}.py | none | done (Obsidian-Notes c8e63c5; 149 tests, 3 baseline failures) |

### Layer 2 (fixed point: f280597 + curate commit)
| Ticket | Owns | Tests | Blocked by | Status |
|---|---|---|---|---|
| #53 Phone: Done and Skip on every work block | App/**, Shared/Intents/LiveActivityIntents.swift, Shared/EventQueueHost.swift | none (checked by hand: Mac build + phone) | #51 | todo |

## Not tickets

- Vault CLAUDE.md hard-stop line and `/daily-plan` wording: changed by hand once the owner approves the text.

## Review log

### Layer 1
| Council ID | Sources | Choice | Reason | Rule |
|---|---|---|---|---|
| C1 | S1 | fixed (f280597) | `[Int] > [Int]` doesn't compile; orchestrator overruled the single-reviewer pause: unambiguous compile break in an owned file | |
| C2 | P1 | deferred to #53 | `App/AppModel.swift:119` is App/**, owned by #53; keep the whole `WaitingMark` in `state.marked` there. App target won't build between layers | |
| C3 | S2 | leave | one-liner read twice; standards exclude one-liner extraction | |
| C4 | S3 | leave | exhaustive switch, no fix proposed | |
| C5 | P2 | leave | matches spec's "unchanged" for answered rows; optional pinning test | |

### Layer 2
| Council ID | Sources | Choice | Reason | Rule |
|---|---|---|---|---|
