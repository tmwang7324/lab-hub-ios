# Review report: done-skip-buttons (spec #50)

## Where things stand
- Layer 1 built: #51 (lab-hub-ios `5e7da78`, fix `f280597`) and #52 (Obsidian-Notes `c8e63c5`), branch `claude/serene-brown-9c0hn5` in both.
- Tests: vault suite 149 run, 3 failures, all pre-existing baseline (test_log_block ApplyEvent x2, test_live_activity_tick MarkMissed x1). `swift test` not run (no Swift toolchain in the cloud container; Mac not reachable from cloud sessions).
- Layer 2 (#53, app) next.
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

## Other issues found in the run
- No Swift toolchain in the container; LabHubCore imports os/CryptoKit/Security, so it can't build on Linux. #51 tests written but never run; C1 was a compile error caught only by reading. Needs `cd LabHubCore && swift test` on the Mac.
- The app target doesn't compile between layer 1 and layer 2 (C2) until #53 lands.
- #51's implementer edited `LabHubCore/Tests/LabHubCoreTests/EventQueueDismissalTests.swift` (2 asserts, `.mapValues(\.status)`), outside its Owns/Tests, to keep the test target compiling.
- C1 was fixed by the orchestrator directly (not an implementer sub-agent), overruling the single-reviewer pause because it was an unambiguous compile break.
- No batch PR opened (Codex off).
- Tracker not updated: #51/#52 left open until merged and verified on the Mac.
- The skibidi agents and the implement/tdd/code-review skills aren't installed in this session; general-purpose sub-agents ran with those files pasted in by path.
