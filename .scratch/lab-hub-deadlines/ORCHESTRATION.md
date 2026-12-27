# Orchestration: lab-hub-deadlines

Spec: tmwang7324/lab-hub-ios#54
Batch start SHA: (set at B1)
Status: planned
Plugin: skibidi 0.8.0 (unknown)
Review: loop
Pauses: off
Tests by: claude
Tests PR: (none; Tests by: claude)
Batch PR: (set at B1)
Codex review: off
Codex models: (not used)

## Layers

One layer by the user's choice (2026-12-26): the shared New York date prefactor, the deadline list and the app wiring are one ticket so nothing in the layer blocks anything else.

### Layer 1 (fixed point: <SHA>)
| Ticket | Owns | Tests | Blocked by | Status |
|---|---|---|---|---|
| #55 Deadlines section: shared New York date, deadline list and app screen | `LabHubCore/Sources/LabHubCore/Deadlines.swift`, new New York date helper in `LabHubCore/Sources/LabHubCore/`, `LabHubCore/Sources/LabHubCore/Timeline.swift`, new fixtures in `LabHubCore/Tests/LabHubCoreTests/Fixtures/`, `App/ScreenState.swift`, `App/AppModel.swift`, `App/Views/DeadlinesView.swift`, the main screen view | `LabHubCore/Tests/LabHubCoreTests/DeadlinesTests.swift`, the helper's test file | none | todo |
| #56 Vault: feed builder emits deadlines (repo tmwang7324/Obsidian-Notes) | vault `.github/scripts/build_feed.py` | vault `.github/scripts/test_build_feed.py` | none | todo |
| #57 Sanitizer scrubs deadline text | `Scripts/sanitize_feed.py` | `Scripts/test_sanitize_feed.py` | none | todo |

## Notes for the run
- #56 lives in the vault repo: build it on the vault's `claude/eloquent-clarke-3rxwqx` branch, outside the lab-hub-ios worktrees.
- `swift test` and `xcodebuild` need a Mac; in a Linux container #55's Swift tests and build can't run, so its review must say what was not run.

## Review log

### Layer 1
| Council ID | Sources | Choice | Reason | Rule |
|---|---|---|---|---|
