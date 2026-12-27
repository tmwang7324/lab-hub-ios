# Code review: lab-hub-deadlines (spec #54)

Mode: `/build-flow loop` (Review: loop, Pauses: off, Tests by: claude, Codex review: off).
Batch start: lab-hub-ios 41cf9a8, Obsidian-Notes ad83911, branch `claude/fervent-knuth-v0hgpy` in both.

## Where things stand
- Layer 1 (#55, #56, #57): done. Both axes CLEAN after round 2. lab-hub-ios 41cf9a8..ccffb4d (+ fab9d60 CODEBASE), vault ad83911..a69079d. Pushed to `claude/fervent-knuth-v0hgpy` in both. #56, #57 closed; #55 open.
- Tests: vault 160/160, sanitizer 9/9. Swift: not run.

## Waiting on the user
- Run `cd LabHubCore && swift test` and the unsigned `xcodebuild` on the Mac (never compiled; S1 was a likely compile error caught by reading).
- On-phone check of the deadlines section, then close #55 and turn off the daily email.

## Layer 1

### Round 1: Spec (reviewed lab-hub-ios 41cf9a8..10667c7, vault ad83911..f6ad95f)

## Spec

2 findings (0 must-fix, 1 should-fix, 1 nit). The worst is P1: some unreadable checklist lines are dropped with no build warning. No missing stories and no scope creep that matters.

Runs: vault Python tests 159/159 and sanitizer tests 9/9 pass. No Swift test compiled or run (no toolchain); Swift rows traced by reading only. Unsigned app build and on-phone check unrun.

Test trace: every story 1–30 and decision traced; S1, S15 message, S24, S25, S27, S28, S30 have no driving test by Testing Decision (view/wiring/manual). All Swift tests in `DeadlinesTests.swift` and `NewYorkDateTests.swift` unrun.

- ID: P1 · Spec · should-fix · vault `.github/scripts/build_feed.py:40`, `:315-317` (at f6ad95f)
  What: `CHECKLIST_ITEM` needs a `-`/`*` bullet and ≤1 char in the box; `- [  ]`, `- [ x]`, `+ [ ]`, `1. [ ]` are skipped with no deadline and no warning.
  Why: Stories 20, 21; decision "a line that looks like a checklist item but can't be read is skipped and adds a warning".
  Fix: widen the detector (e.g. `^\s*(?:[-*+]|\d+[.)])\s*\[[^\[\]]{0,3}\](?!\()`), keep link exclusions, add these lines to the warn test.
- ID: P2 · Spec · nit · vault `.github/scripts/build_feed.py:295-301`
  What: no priority + a `·` in the text → last segment taken as priority and dropped (`**date** · A · B` gives text `A`).
  Why: Stories 9, 22.
  Fix: strip the last segment only when it is high/med/low or a single word.

Codebase corrections: Commands says "156 passing" for the vault tests; now 159.
Codebase gaps: CODEBASE.md doesn't list `Deadlines.swift`, `NewYorkDate.swift`, `DeadlinesView.swift`, `parse_deadlines`, `feed-deadlines-2026-11-20.json`.

### Round 1: Standards (same range)

## Standards
3 findings: 1 must-fix, 1 should-fix, 1 nit. Worst: a likely Swift compile error at `NewYorkDate.swift:15`. Vault 159 OK, sanitizer 9 OK, no Swift compiled. No privacy leak in fixtures, tests or logs.

- ID: S1 · Standards · must-fix · `LabHubCore/Sources/LabHubCore/NewYorkDate.swift:15` (at 10667c7)
  What: `let calendar = calendar` in a static func initialises a local from the same-named static property; likely "variable used within its own initial value" (unverified, no compiler).
  Fix: `let calendar = Self.calendar`.
- ID: S2 · Standards · should-fix · `LabHubCore/Sources/LabHubCore/Deadlines.swift:52` (other decodes `Timeline.swift:61`, `Refresher.swift:234`)
  What: `DeadlineList.section` decodes the same cached bytes with the real log, repeating "decoding feed"/"feed decoded"/"feed decode failed" every refresh.
  Why: standards auto-fix rule 3 (duplicate log messages).
  Fix: `try? Feed.decode(feedData, log: LabHubLog(sinks: []))` (as `BlockLookup.swift:16` does), keep `log` for the counts.
- ID: S3 · Standards · nit · vault `.github/scripts/build_feed.py:295-297`
  What: no priority + `·` in text → last part dropped as an unknown priority. (Same as P2.)

Codebase corrections: vault test count 156 → 159; no entries yet for the new files or the `deadlines` key.
Codebase gaps: had to search for `AppGroupFeedCache.load`, `Moment.resolve(feedData:)` signatures and `Feed.decode` call sites.

### Round 1 decisions
| ID | Choice | Reason |
|---|---|---|
| S1 | fix | true at HEAD; cheap and safe either way |
| S2 | fix (auto, standards rule 3) | true at HEAD; `BlockLookup` already uses a silent log for this |
| P1 | fix | true at HEAD; stories 20–21 require a warning |
| P2 + S3 | fix | same finding from both axes; cheap, owned file; strip the last segment only when it is high/med/low or one word |


## Other issues found in the run
- skibidi plugin not installed in this session: agents run as general-purpose sub-agents following the plugin's agent and skill files from the Claude-code-skibidi checkout; no read-first hook, so the read-first rule is in each prompt.
- No Swift toolchain in this Linux container (package needs swift-tools 6.4, `os`, CryptoKit, Security, Darwin): #55's `swift test` and the unsigned `xcodebuild` were not run. Must run on the Mac.
- #56 built on the vault's `claude/fervent-knuth-v0hgpy`, not `claude/eloquent-clarke-3rxwqx` as ORCHESTRATION planned (the session may push only to fervent-knuth).
- #57 implementer's commit (b4c6a0d) carries a Sonnet Co-Authored-By line instead of the one given; harmless, left as is.
- #57 implementer found `FixtureLeakTests.swift` doesn't check the `deadlines` key, so the spec's "leak test keeps guarding" would be false. Orchestrator widened #55's Owns to include `LabHubCore/Tests/LabHubCoreTests/FixtureLeakTests.swift` (add new fixtures + a `^Deadline \d+$` text rule).
- #56: the first TDD slice's red run was lost to a bad test command; the implementer later confirmed all 7 new tests fail on the original builder. Commit f6ad95f also carries a Sonnet co-author line.
