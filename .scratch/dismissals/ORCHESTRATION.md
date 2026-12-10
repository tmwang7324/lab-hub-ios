# Orchestration: dismissals

Spec: #37 (tickets #38–42), ADR 0006
Batch start SHA: cfe17174db42f6ccde56de2084fef32e790fc964
Status: running
Tests by: claude
Tests PR: #44, claude/dismissals-layer-2-tests (explicit handoff; supplied tests preserved)
Contract PR: #43, claude/dismissals-layer-1 (reported 424 passing tests; independently reviewed, not merged here)
Batch PR: #45, codex/persistent-block-dismissals (stacked on #44)
Codex review: independent adversarial subagent in this session; no external watcher assumed

## Layers

### Layer 1 (fixed point: 88827cffb30e9e2460728c8d8746c032f682d786)
| Ticket | Owns | Tests | Blocked by | Status |
|---|---|---|---|---|
| #38 contract | Contracts.swift and phone-state encoding | DismissalContractTests.swift | none | supplied by PR43; no serious contract blocker |

### Layer 2 (fixed point: cfe17174db42f6ccde56de2084fef32e790fc964)
| Ticket | Owns | Tests | Blocked by | Status |
|---|---|---|---|---|
| #39 planner and persistence | LiveActivityPlan.swift, BlockDismissal.swift, AppGroupDismissalStore.swift; Refresher.swift integration | supplied LiveActivityDismissalTests.swift (unchanged); new regressions | #38 | running, isolated worktree |
| #39 production integration | App/LiveActivity/LiveActivityHost.swift, ActivityKitController.swift | package coverage plus Mac build required | #38 | running, separate integration owner |
| #40 visibility | WorkBlockHold.swift (shared integration through #39 owner) | WorkBlockHoldTests.swift | #38 | implementation committed; awaiting integration/review |
| #41 and vault #40 | vault live_activity_tick.py, log_block.py, relevant workflow | corresponding Python tests | #38 | running, scripts-only snapshot preserving full remote tree on publication |

### Layer 3
| Ticket | Owns | Tests | Blocked by | Status |
|---|---|---|---|---|
| #42 buttons and rejection visibility | Shared/EventQueueHost.swift, Shared/Intents/LiveActivityIntents.swift, App/LiveActivity/WhatHappenedView.swift, App/Views/BlockButtonsView.swift, EventQueue.swift; explicit AppModel integration if needed | new queue/dismissal regression tests | #39, #40 | todo |

## Review log

### Tests PR
- PR43 head8acd611 reviewed: backward-compatible optional identity field, no serious contract blocker. Swift424-pass result is Claude-reported, not independently reproduced here.
- PR44 headcfe1717 reviewed and commented: final-block test is insufficient alone; gap phone identity and storage failure recovery need complementary regressions. Supplied tests and all pre-existing tests stay unchanged.
- New spec/ADR governs actual cached-feed behavior. Broad legacy gap fallback is retained only where needed without feed context; do not misreport the next block or prune the final dismissal on date rollover.

## Verification limits
- This Linux environment has no swift/xcodebuild; no new Swift test/build pass is claimed. Mac verification remains required.
- Current vault baseline d5826580d13626f5f05c346e22dd20b764288f06: 127 Python tests pass. Git fetch credentials unavailable; gh API works, so publication uses a tree based on the exact full vault base.
- Existing runtime swipe detection remains a real-phone check (#23 test4); swipeReportable stays false.

## Layer 2 council

Reviewed cfe1717..5aa15ae; vault b160312..d9cd13f. Three independent general-purpose reviewers (Standards, Spec, adversarial), separate council. Native Claude agent types/external watcher unavailable. Full reports are local in code review/2026-12-09-dismissals-batch.md and will be posted on PR45 for Claude.

| Council | Sources | Decision | Status |
|---|---|---|---|
| C1 | S1, X2 | fix, authoritative observed identity before next candidate | fixed 795156f |
| C2 | S2, P3 | fix, persist/retain displayed snapshot and abstain unknown associations | controller fixed 6ce10c0, residual core follow-up pending |
| C3 | P1, X3 | fix, defer starts on unreadable state | fixed 795156f |
| C4 | P2, X1 | fix, predecessor suppression independent of work-hold | fixed 795156f |
| C5 | P4 | fix via additive contract issue46; optional cardinality + atomic authoritative recording revision | phone partial 795156f; vault 8b5254b/PR9, 156 tests pass; recording follow-up pending |

Orchestrator overrides council C5 ask: #46 is a necessary additive implementation contract fix within authorized spec37, with no stable-UUID/product identity change. Supplied/all pre-existing Swift tests remain unchanged.

### Layer 2 accepted (subject to Mac verification)

Council verification at89c2958: C1–C5 fixed; C2 residual raw-row capture and C5 fresh-action/stale-writer conflict resolved in89c2958. Optional recording provenance stays internal; vault needs only original_task_count in the single reported identity. Vault156 tests pass; Swift/build unavailable. Proceed to#42. No findings left by choice.

Companion vault PR: https://github.com/tmwang7324/Obsidian-Notes/pull/9, remote204cb30.
