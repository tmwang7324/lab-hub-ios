# Orchestration: lab-hub-deadlines

Spec: tmwang7324/lab-hub-ios#54
Batch start SHA: lab-hub-ios 41cf9a8, Obsidian-Notes ad83911 (branch claude/fervent-knuth-v0hgpy in both)
Status: done (code); Mac `swift test`, unsigned build and phone check pending for #55
Plugin: skibidi 0.8.0 (unknown), 0.9.0 (e4b5d10; run from the Claude-code-skibidi checkout, plugin not installed)
Review: loop
Pauses: off
Tests by: claude
Tests PR: (none; Tests by: claude)
Batch PR: (none; Pauses: off and no PR asked for)
Codex review: off
Codex models: (not used)

## Layers

One layer by the user's choice (2026-12-26): the shared New York date prefactor, the deadline list and the app wiring are one ticket so nothing in the layer blocks anything else.

### Layer 1 (fixed point: lab-hub-ios 41cf9a8, vault ad83911)
| Ticket | Owns | Tests | Blocked by | Status |
|---|---|---|---|---|
| #55 Deadlines section: shared New York date, deadline list and app screen | `LabHubCore/Sources/LabHubCore/Deadlines.swift`, new New York date helper in `LabHubCore/Sources/LabHubCore/`, `LabHubCore/Sources/LabHubCore/Timeline.swift`, new fixtures in `LabHubCore/Tests/LabHubCoreTests/Fixtures/`, `App/ScreenState.swift`, `App/AppModel.swift`, `App/Views/DeadlinesView.swift`, the main screen view | `LabHubCore/Tests/LabHubCoreTests/DeadlinesTests.swift`, the helper's test file | none | done |
| #56 Vault: feed builder emits deadlines (repo tmwang7324/Obsidian-Notes) | vault `.github/scripts/build_feed.py` | vault `.github/scripts/test_build_feed.py` | none | done |
| #57 Sanitizer scrubs deadline text | `Scripts/sanitize_feed.py` | `Scripts/test_sanitize_feed.py` | none | done |

## Notes for the run
- #56 lives in the vault repo: build it on the vault's `claude/fervent-knuth-v0hgpy` branch (the session's only allowed branch; `eloquent-clarke` was the plan's branch), outside the lab-hub-ios worktrees.
- `swift test` and `xcodebuild` need a Mac; in a Linux container #55's Swift tests and build can't run, so its review must say what was not run.

## Agents

- Layer 1 implementers (general-purpose, Sonnet): #55 afd28b120feb0cacc (wt/55), #56 a1bc70351d207c8bf (vault wt/56), #57 a189ef00fbe2b6b89 (wt/57)
- Merged: #55 7d8ada8, #57 b4c6a0d (merge 10667c7) into lab-hub-ios; #56 f6ad95f fast-forwarded into the vault. Python suites pass (vault 159, sanitizer 9); Swift not run (no toolchain).
- Layer 1 reviewers round 1: Standards a8f457bb6fad4a81b, Spec a63ec8ea594fea364

## Review log

### Layer 1
| Council ID | Sources | Choice | Reason | Rule |
|---|---|---|---|---|

### Layer 1 loop (lab-hub-ios 41cf9a8..10667c7, vault ad83911..f6ad95f)
| ID | Choice | Reason | Confirmed |
|---|---|---|---|
| S1 | fixed ccffb4d | `let calendar = calendar` likely won't compile | Standards r2 |
| S2 | fixed ccffb4d (auto, standards) | duplicate feed-decode log lines | Standards r2, Spec r2 |
| P1 | fixed a69079d | unreadable checklist lines skipped without a warning (stories 20–21) | Spec r2, Standards r2 |
| P2/S3 | fixed a69079d | text after a `·` lost when no priority | Spec r2, Standards r2 |
Result: both axes CLEAN after round 2. lab-hub-ios 41cf9a8..ccffb4d, vault ad83911..a69079d.
