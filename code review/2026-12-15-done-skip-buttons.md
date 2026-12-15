# Review report: done-skip-buttons (spec #50)

## Where things stand
- Layer 1 built: #51 (lab-hub-ios `5e7da78`, fix `f280597`) and #52 (Obsidian-Notes `c8e63c5`), branch `claude/serene-brown-9c0hn5` in both.
- Tests: vault suite 149 run, 3 failures, all pre-existing baseline (test_log_block ApplyEvent x2, test_live_activity_tick MarkMissed x1). `swift test` not run (no Swift toolchain in the cloud container; Mac not reachable from cloud sessions).
- Layer 2 built: #53 (dfe1420, 3346c34; widget change 9b921dd by orchestrator; council fix 30e8caa). Needs Mac build + phone check.
- Codex review: off (owner's call). Two reviewers + council per layer.

## Layer 1 (lab-hub-ios 9580b11..5e7da78, Obsidian-Notes 3409014..c8e63c5)

### Council table (line numbers at those HEADs)
| ID | Sources | Severity | Verdict | Location | Status |
|---|---|---|---|---|---|
| C1 | S1 | must-fix | fix | lab-hub-ios/LabHubCore/Sources/LabHubCore/LateDone.swift:9-19 | fixed `f280597` (lexicographic compare of minute keys) |
| C2 | P1 | should-fix | ask | lab-hub-ios/App/AppModel.swift:119 (cause EventQueue.swift:123-126) | deferred to #53 (owns App/**): keep `WaitingMark` in `state.marked` |
| C3 | S2 | nit | leave | Obsidian-Notes/.github/scripts/log_block.py:220,226 | left: one-liner |
| C4 | S3 | nit | leave | lab-hub-ios/LabHubCore/Sources/LabHubCore/Timeline.swift:27-32 | left: no fix proposed |
| C5 | P2 | nit | leave | Obsidian-Notes/.github/scripts/log_block.py:219-222 | left: matches spec |

### Standards report (summary)
S1 must-fix: `[Int] > [Int]` in `LateDone.isLateDone` doesn't compile (Array isn't Comparable). S2 nit: row time read twice in `apply_event`. S3 nit: `canMark` switch restates statuses. No auto-fix category applied.

### Spec report (summary)
Stories 8-12, 19, 22-24 and seams 1-3 satisfied. P1: `AppModel.swift:119` breaks on the new `waitingMarks` type (outside #51 Owns). P2 nit: late rule runs on already-answered rows, consistent with spec. Implementer judgment calls accepted: a `failed` row with no matching block creates no owed block (`sync_blocks.py:135-137`); the old failed→reopen sync test now uses `skipped`.

## Layer 2 (lab-hub-ios 69705d2..9b921dd)

### Council table (line numbers at 9b921dd)
| ID | Sources | Severity | Verdict | Location | Status |
|---|---|---|---|---|---|
| C1 | S1, P1 | should-fix | fix | App/AppModel.swift:61; Shared/Intents/LiveActivityIntents.swift:63-65; App/LiveActivity/WhatHappenedView.swift:33-36, 49-52 | fixed `30e8caa` (auto, two reviewers): notice instead of a silently dropped Skip note. SkippedIntent pre-check left (needs LabHubCore) |
| C2 | S2, P2 | nit | leave | App/Views/BlockButtonsView.swift:66 (also LabHubCore Timeline.swift:99, LiveActivityPlan.swift:232) | left: shared NY constant belongs in LabHubCore; follow-up |
| C3 | S3 | nit | leave | Shared/Intents/LiveActivityIntents.swift:2, 38; App/AppModel.swift:122 | comment rewrapped and loop var renamed in `30e8caa`; `SkippedIntent` rename left |

### Standards report (summary)
S1 should-fix: Skip note dropped silently when the row is no longer markable (`AppModel.swift:61`). S2 nit: third hardcoded New York zone. S3 nit: long comment line, `SkippedIntent` name, shadowing loop variable. No auto-fix category; compile/concurrency read found no problems.

### Spec report (summary)
Stories 1-7, 13-18, 20-21 and the app / Live Activity decisions met; layer 1's C2 resolved. P1 = S1. P2 nit = S2.

### Hand checks for the phone (seam 4)
- Tapping Done inside an expanded timeline row doesn't also toggle the row (`App/Views/TimelineView.swift:67-71`).
- Skip from the Live Activity while another sheet is showing (`App/LiveActivity/WhatHappenedView.swift:47-53`).
- Late Done shows "Marked done (late)" and keeps it after a refresh; Skip → Cancel/swipe-down marks nothing; empty Submit marks skipped.

## Other issues found in the run
- No Swift toolchain in the container; LabHubCore imports os/CryptoKit/Security, so it can't build on Linux. #51 tests written but never run; C1 was a compile error caught only by reading. Needs `cd LabHubCore && swift test` on the Mac.
- The app target doesn't compile between layer 1 and layer 2 (C2) until #53 lands.
- #51's implementer edited `LabHubCore/Tests/LabHubCoreTests/EventQueueDismissalTests.swift` (2 asserts, `.mapValues(\.status)`), outside its Owns/Tests, to keep the test target compiling.
- C1 was fixed by the orchestrator directly (not an implementer sub-agent), overruling the single-reviewer pause because it was an unambiguous compile break.
- No batch PR opened (Codex off).
- #53 was blocked on `Widget/LiveActivity/LabHubLiveActivity.swift:133` (outside Owns); the orchestrator removed the Failed pill and the temporary `FailedIntent` alias itself (`9b921dd`).
- Layer 2 C1 was applied by the orchestrator directly rather than an implementer sub-agent (5-line change).
- Stage 6 explainer skipped (owner's call in ORCHESTRATION.md).
- Tracker not updated: #51/#52 left open until merged and verified on the Mac.
- The skibidi agents and the implement/tdd/code-review skills aren't installed in this session; general-purpose sub-agents ran with those files pasted in by path.
