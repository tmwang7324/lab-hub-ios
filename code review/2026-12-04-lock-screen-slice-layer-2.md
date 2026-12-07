# Code review report: lock-screen-slice, Layer 2

Date: 2026-12-04. Spec: #8. Tickets: #17, #18, #20 (vault), and the #13 setup script.

## Summary

**Waiting on:** nothing for Layer 2. You chose on 2026-12-06: fix S1–S4 and P6, leave P4. You did not name S5–S9, so they are recorded as left (not selected), with no `rule` tag. Say so if you want any of them fixed.

**Note:** S1 was given to the implementer that is fixing P3 before you chose it, because both change the same lines in `Refresher.swift`. You then chose to fix it, so it stays.

| Layer | Tickets | Reviewed range | Spec findings | Standards findings |
|---|---|---|---|---|
| 2 | #17, #18, #13 script, #20 | here `d3b5699..dc71521`; vault `e955d89` (`.github/` only) | 8: 5 should-fix, 3 nit | 9: 3 should-fix, 6 nit |

**Closed 2026-12-07:** #13, #17, #18 and #20.

Result: P1, P2, P3, P5, P6, S1, S2 and S4 fixed; S3 partly fixed (cancellation remains); P4 left by choice after a partial fix; P7 carried to #19 and #22; P8 settled (the `Shared/` files are kept); S5–S9 left, not selected.

## Where things stand

- **Built:**
  - #17: `e5e7836`, merged in `d5f2981`.
  - #18: `a3a4303`, merged in `dc71521`.
  - #13 setup script: `a04807d`.
  - #20: vault `e955d89`.
- **Integration check (2026-12-06):** all four local agent branches are merged into `main` through `af1e7ed`; #20 is in the vault, including the S3 fix `e57f2e1` (cancellation can still drop a push). No new branch merge was needed. Afterwards `main` was reset and the fixes since `39b57ac` (S2 `16c5b63`, S4 and P6 `1427e72`, merge `af1e7ed`) were squashed into `3fa824d` with these docs, and pushed. Its code is identical to `af1e7ed`.
- **Tests (2026-12-06):** 322 Swift tests in 45 suites, 78 vault tests, and 5 sanitizer tests pass; `bash -n Scripts/setup-wizard.sh` passes. Swift tests required access outside the sandbox for system facilities.
- **Build (2026-12-06):** `xcodegen` followed by an unsigned `xcodebuild` for the generic iOS Simulator succeeds.
- **Simulator:** #18's implementer ran the app with normal signing, and it fetched the real feed.

## Spec findings

None for #20.

| ID | Severity | What | Location (at `dc71521`) | Status |
|---|---|---|---|---|
| P1 | should-fix | The Live Activity is updated every minute while in can't refresh | `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:29-30`, `:72-74` | fixed (`5208b07`, merged `39b57ac`) |
| P2 | should-fix | The swipe rule is re-armed by an old dismissal after a launch | `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:226-234`, `:66-78` | fixed (`5208b07`, merged `39b57ac`) |
| P3 | should-fix | The text lookup drops `isStale`, so the Live Activity can't mark a stale block | `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:84-93`, `:110-132`; `Refresher.swift:130-133` | fixed (`5208b07`, merged `39b57ac`) |
| P4 | should-fix | The setup script copies `AppConfig.validate`'s rules in bash instead of running it | `Scripts/setup-wizard.sh:220-232`, `:205` | partly fixed (`361c6e9`): comments are read the way the app reads them, and the copy is labelled. Running the Swift check needs a new executable in `Package.swift`, outside the owned files. **Left** (your choice, 2026-12-06): five short rules are cheaper to keep in sync by hand than a new executable |
| P5 | should-fix | The setup script could push a placeholder as `APNS_TEAM_ID` or `APNS_TOPIC` | `Scripts/setup-wizard.sh:302-303` | fixed (`361c6e9`) |
| P6 | nit | With the app open, the buttons disappear when a work block ends, before the next block starts | `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:36-41`, `:236-238` | fixed (in `3fa824d`; was `1427e72`): while the activity shows a work block, a move to a waiting gap sends no update (`LiveActivityPlan.holdsWorkBlock`, `LiveActivityPlan.swift:65`, used at `:288`). Applies to every trigger. The vault Action still turns to waiting at its next tick |
| P7 | nit | A Live Activity started by a push has no `started_at`, so it never restarts | `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:276-282` | carried to #19 and #22 |
| P8 | nit | Copy step before #19; stages 5 and 10 go beyond #13; files added to `Shared/` | `Scripts/setup-wizard.sh:354`; `Shared/LabHubActivityAttributes.swift:11-15`, `Shared/LabHubStores.swift:8-48` | Copy step fixed (`361c6e9`). You approved stages 5 and 10. The `Shared/` files are kept: #21 and #22 need them |


## Standards findings

| ID | Severity | What | Location (at `dc71521`, vault at `e955d89`) | Status |
|---|---|---|---|---|
| S1 | should-fix | A cache read error in `liveActivityText` is silent | `LabHubCore/Sources/LabHubCore/Refresher.swift:130-133` | fixed with P3 (`5208b07`), before you chose it |
| S2 | should-fix | The token is passed to `awk -v`, so it shows in `ps` | `Scripts/setup-wizard.sh:212-215` | fixed (in `3fa824d`; was `16c5b63`): the value reaches awk through `ENVIRON`, so it stays out of `ps` and keeps its backslashes |
| S3 | should-fix | A rejected push turns the feed run red; a cancel can drop it | vault `.github/workflows/feed.yml:52-60` | partly fixed (vault `e57f2e1`): failure no longer makes the run red; cancellation can still drop a push |
| S4 | nit | `waitingKind` decodes the feed a second time; kind is mapped through raw strings | `LabHubCore/Sources/LabHubCore/Refresher.swift:198-203` | fixed (in `3fa824d`; was `1427e72`): one decode per refresh; `LiveActivityContentState.Kind.init(_: Block.Kind)` (`LiveActivityPlan.swift:15`) owns the mapping |
| S5 | nit | `plan` is long; the closure that sets `running` is hard to read | `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:246-305` | left: not selected (P6 made `plan` a little longer) |
| S6 | nit | `aps-environment` is always `development` | `project.yml:57` | left: not selected; needed before TestFlight |
| S7 | nit | `SWIFT_VERSION 6.0` against swift-tools 6.4 | `project.yml:410` | left: not selected |
| S8 | nit | A redundant `.gitignore` line | `.gitignore:13-14` | left: not selected |
| S9 | nit | `HEX.match` should be `fullmatch`; an unused `argv`; a redundant assert | vault `.github/scripts/feed_changed_push.py:36`, `:39`, `:44`; `test_feed_changed_push.py:188-189` | left: not selected |

## Other issues found in the run

### Open

- **The wizard's Copy step:** `Scripts/setup-wizard.sh:355` says "tap Copy" in the app's Config section, but the app has no Copy button yet (`App/Views/RootView.swift:21-28`). #19 adds it.
- **The wizard on failure:**
  - A failed `brew install` stops the whole wizard through `set -e` (`Scripts/setup-wizard.sh:241`).
  - So does a failed `xcodegen`, and it isn't added to the summary of steps left to do (`:343`).
  - The `.p8` path prompt doesn't expand `~` (`:298-300`).
- **Late refresh results:** `AppModel` drops an older refresh result that arrives late (`App/AppModel.swift:55-63`), but the Live Activity planner has already acted on it inside the Refresher.
- **Not run or not checked:**
  - The wizard has not been run end to end; it waits for human input.
  - #18's previews compile but haven't been opened in Xcode.
  - The clock tick and foreground refresh haven't been seen running.
  - The widget extension was built but never run.
- **Phone and vault disagree on a gap (P6):** the app holds a work block through a gap, but the vault Action turns the activity to waiting at its next tick (vault `.github/scripts/live_activity_tick.py:65-74`), so the buttons last only until that push. Left for #22 or a vault change.
- **Not installed:** shellcheck.
- **Not checked:** the GitHub API call that the setup script's stage 6 uses to create and delete a test variable (the Spec reviewer didn't check it).

### Worked around

- Vault backup `113c7c9` (6:11 PM, most likely from another device) deleted #20's two scripts and its `feed.yml` step. They were restored at your request in vault `174d4ba`. All 77 vault tests pass, and feed run 47444986896 ran the push step, which succeeded. A device without them could delete them again unless it pulls first.

- A reply was cut off before the wizard was written. It was written afterwards.
- **Feed builder marked a task starting with "Close" as a break** (vault `.github/scripts/build_feed.py:34`, prefix match at `:250`). Found while you tested on 2026-12-06; "close" removed from `BREAK_WORDS` at your request (vault `90cd23e`, 3 new tests, 81 vault tests pass).
- **`main` rewritten by another session:** after `af1e7ed`, `main` was reset and the work squashed into `3fa824d` (code identical), which also committed and pushed this report. Nothing was lost.
- The S4 and P6 implementer flagged `log.warning(.moment, ...)` at `Refresher.swift:229` as outside the batch's categories. Checked: `moment` is a defined `LogCategory` (`Logging.swift`), so it is not an issue.
- The auto-mode classifier failed once on the merge command; the retry worked.
- #18's implementer couldn't run compound `git` commands in its worktree, so it ran them one at a time.

## Layer 2: full reports

### Layer 2 Standards report

## Standards

Axis run: Standards only, d3b5699..HEAD (dc71521), against CLAUDE.md, CODEBASE.md, ADRs 0001-0004 and the batch rules. No standards file exists (docs/agents/standards.md). I also applied the smell baseline as judgement calls. `swift test` passes (306 tests in 43 suites). The vault tests also pass (`python3 -I -m unittest discover`). `bash -n` is clean on the wizard. shellcheck is not installed.

Batch rules, checked and held:
- Contracts.swift is untouched, so the add-only rule holds.
- No log line in the diff carries a token or plan text. Logs use block ids and phase names only.
- App/Info.plist and Widget/Info.plist hold `$(KEY)` references, not values. The `.gitignore` change now covers Secrets.xcconfig at any path.
- The wizard feeds the token to curl through `--config -`, so it stays out of argv there.

Summary: 9 findings (0 must-fix, 3 should-fix, 6 nit). The worst is S1, the swallowed cache-read error in `Refresher.liveActivityText`, which breaks the rule that every piece logs under its category.

- ID: S1
  Axis: Standards
  Severity: should-fix
  Location: LabHubCore/Sources/LabHubCore/Refresher.swift:130-133 (compare the logging loader at :206-218)
  What: `liveActivityText` reads the cache with `try? await store.load()`. A read error, or no cache at all, is silent. The existing `loadCache(at:)` logs both cases under `cache`. The new path also duplicates that load.
  Why: Batch rule "every piece logs under its category" (cache). Smell: Duplicated Code.
  Fix: Make `loadCache` usable from here (it only needs an instant for its age log line), or catch the error and log it under `.cache` the way `loadCache` does. Pass the result's `body` on to `LiveActivityPlan.text`.

- ID: S2
  Axis: Standards
  Severity: should-fix
  Location: Scripts/setup-wizard.sh:212-215 (called at :281)
  What: `xc_set` passes the secret value as `awk -v v="$value"`. For the GitHub token stage the token is therefore in awk's argv, visible in `ps` for that moment. awk `-v` also expands backslash escapes in the value. This sits against the header claim (:189) that "Nothing here prints the GitHub token". It is not printed, but it is exposed.
  Why: Security best practice (secrets stay out of process arguments); the repo is public and the token is read-only but real. Batch rule "nothing logs a token".
  Fix: Pass it through the environment: `V="$value" awk -v k="$key" '... print k " = " ENVIRON["V"] ...'`. ENVIRON also avoids the escape processing.

- ID: S3
  Axis: Standards
  Severity: should-fix
  Location: /Users/tmwang7324/Documents/Obsidian-Notes/.github/workflows/feed.yml:52-60 (commit e955d89)
  What: The push step is the last step of the job, after the publish step. A push rejection makes it exit 1, for example a stale device token after a reinstall (`BadDeviceToken` or 410). That turns the whole "Build feed" run red even though feed.json was already published. `concurrency: cancel-in-progress: true` (:22-24) can also cancel a run between publish and push, so the push is silently lost.
  Why: Best practice for a best-effort side effect. The script's own docstring treats a missing token as a notice, not a failure.
  Fix: Add `continue-on-error: true` to the push step, or make non-fatal APNs statuses exit 0 with `::warning::`. Optionally note the cancel case in the workflow comment.

- ID: S4
  Axis: Standards
  Severity: nit
  Location: LabHubCore/Sources/LabHubCore/Refresher.swift:198-203
  What: `waitingKind` decodes the whole feed a second time to find one block's kind, using a silent log. It then maps kind to kind through `Kind(rawValue: $0.kind.rawValue)`, which is a stringly typed bridge. The fresh and cached cases decode in different places.
  Why: Smells (judgement): Primitive Obsession and Duplicated Code. The same cache body is decoded in `moment(fresh:cached:...)` at :229.
  Fix: Resolve the next block's kind where the feed is already decoded and pass it along. Or add one `Block.kind` to `LiveActivityContentState.Kind` initializer in Core so the mapping has a single owner.

- ID: S5
  Axis: Standards
  Severity: nit
  Location: LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:246-305 (the whole `plan` method), :262
  What: `plan` is about 60 lines and does four jobs: swipe bookkeeping, decision, performing the step, and building the outcome. `var running: Bool = { if case .active = status { true } else { false } }()` is an immediately-invoked closure that is hard to read.
  Why: Smell (judgement): hard to read and change; also Divergent Change.
  Fix: Extract `perform(_ step:)`, which returns the action and running flag. Give `LiveActivityStatus` an `isActive` helper, or use a one-line `if case`.

- ID: S6
  Axis: Standards
  Severity: nit
  Location: project.yml:57
  What: `aps-environment: development` is fixed for both Debug and Release. A Release or TestFlight build would register sandbox tokens against a production topic.
  Why: Best practice for APNs entitlements. Mitigated because ADR 0001 and the setup are sandbox-only for v1 (the wizard sets `APNS_ENV` to sandbox), so this is deferred rather than wrong.
  Fix: Add a comment tying it to `APNS_ENV=sandbox`, or key it per configuration when a Release build is wanted.

- ID: S7
  Axis: Standards
  Severity: nit
  Location: project.yml:410, with LabHubCore/Package.swift (swift-tools 6.4)
  What: The app targets build with `SWIFT_VERSION: "6.0"` while the package uses a 6.4 tools version. They agree on the Swift 6 language mode, so this is only a mismatch in the declared minor version.
  Why: Consistency (CODEBASE.md Modules).
  Fix: Match the declared version, or leave a comment that 6.0 is the language mode.

- ID: S8
  Axis: Standards
  Severity: nit
  Location: .gitignore:13-14
  What: `**/Secrets.xcconfig` already matches the repo root, so the second line `Secrets.xcconfig` is redundant. I checked: the example file is not ignored, and Config/ and App/ copies are.
  Why: Redundancy.
  Fix: Delete line 14.

- ID: S9
  Axis: Standards
  Severity: nit
  Location: /Users/tmwang7324/Documents/Obsidian-Notes/.github/scripts/feed_changed_push.py:36, 39, 44
  What: `HEX.match` with `^...$` accepts a trailing newline, though the token is already stripped. `main(argv=None)` takes an argument it never reads, which is speculative generality. In the test file, `test_push_step_gets_the_secrets_and_variables` asserts `assertIn(name, text)` after the stricter `assertIn(f"{name}: ${{{{ ", text)`, so the second assert adds nothing.
  Why: Defensive parsing; smell Speculative Generality.
  Fix: Use `HEX.fullmatch(token)` and drop the `^$`. Remove the unused `argv` (the test calls `main([])` and would need the same change). Delete the redundant assert (test_feed_changed_push.py:188-189).

Other issues noticed (not standards findings):
- Scripts/setup-wizard.sh:355 tells the user to "tap Copy next to the token" in the app's Config section. App/Views/RootView.swift:21-28 has no Copy control. That depends on #19 and should be reconciled there.
- Scripts/setup-wizard.sh:241: a failed `brew install xcodegen` aborts the whole wizard through `set -e`. Likewise, a failed `xcodegen` at :343 aborts it silently without adding to SKIPPED.
- Scripts/setup-wizard.sh:298-300: the `.p8` path prompt does not expand `~`, so a typed `~/Downloads/x.p8` falls to SKIPPED.
- AppModel.swift:55-63: `refresher.refresh` runs the Live Activity planner inside the refresher. A late, older outcome that `AppModel` drops via the ticket check has therefore already driven the controller. This is probably a Spec-axis question for #17 and #18.

Codebase corrections:
- CODEBASE.md "Outside the package" says "No project.yml, app target or widget target yet", and the Gotchas say "`xcodegen` is not installed". Both are stale: project.yml, App/, Widget/ and Shared/ exist, and XcodeGen 2.49 is installed.
- The Gotcha ".gitignore ignores only the root Config/Secrets.xcconfig" is stale: `**/Secrets.xcconfig` is now ignored at any depth.
- The test count is now 306 tests in 43 suites, not 253 in 36.
- Modules has no entry for `LiveActivityPlan.swift`: `LiveActivityPlan`, `LiveActivityText`, `LiveActivityPhoneState`, `LiveActivityOutcome` and the `LiveActivityPlanner` actor, nor for `Refresher`'s new `liveActivity:` parameter, `liveActivityText(for:)` and `RefreshOutcome.liveActivity`.

Codebase gaps: I had no map for App/, Widget/, Shared/ or Scripts/setup-wizard.sh, so I read them directly. I used Grep for `loadCache`, `Secrets` and `fileName`, and `git check-ignore` to confirm the ignore rules.

### Layer 2 Spec report

## Spec

Scope: spec #8 as covered by tickets #17, #18, #13 in lab-hub-ios (d3b5699..HEAD, line numbers from HEAD dc71521), and vault ticket #20 (Obsidian-Notes commit e955d89, `.github/` only). `cd LabHubCore && swift test` passed (306 tests, 43 suites). The vault suite passed (77 tests, run with `python3 -I -m unittest discover -s .`). I did not run `xcodegen` or `xcodebuild`, so the #18 build and simulator criteria are unverified by me.

Vault ticket #20 matches its contract. I found no findings there.
- The push step runs after the publish step (`feed.yml:52-60`). A later step doesn't run if an earlier one fails, so it only follows a successful publish.
- A missing or blank `APNS_DEVICE_TOKEN` gives a notice and exit 0. A non-hex token is refused without echoing it.
- The payload is `{"aps":{"content-available":1},"lab_hub":"feed_changed"}`, which is tested to hold no plan fields (ADR 0002).
- It reuses `apns.send` with `push_type="background"`, priority 5 and the bare topic.

#17 phone-state fields and values match the vault Action (`live_activity_tick.py:98-113`). `started_at` always carries a numeric offset. The content-state shape and the `waiting` kind lookup also match.

Summary: 8 findings (P1 to P8): 0 must-fix, 5 should-fix, 3 nit. The worst is P1: the Live Activity planner sends a controller update every minute while in the "can't refresh" state (#17, story 30, "update when running").

- ID: P1
  Axis: Spec
  Severity: should-fix
  Location: LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:29-30, LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:72-74
  What: The can't-refresh content state is built with `start` and `end` both set to the refresh instant. `decide` only skips an update when the running content is exactly equal to the new content. So every refresh while can't-refresh holds (every `.clockTick`, once a minute with the app open) sees different times and calls `controller.update`. The vault's own can't-refresh push uses the last ended block's id and times (`live_activity_tick.py:138-139,178-181`), which the app will also never equal. The tests never refresh twice in the can't-refresh state.
  Why: #17 "Content state from the Moment: ... can't refresh → cant_refresh" and "update when running"; story 30.
  Fix: Treat two `cantRefresh` states as equal in `decide`, comparing phase only. Or use a time that doesn't change between refreshes. Add a test where two refreshes in a row with a running can't-refresh activity make no controller call. Also fix the comment at line 19, which says the vault sends an empty id. It sends the last ended block when one exists.

- ID: P2
  Axis: Spec
  Severity: should-fix
  Location: LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:226-234, LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:66-78, LabHubCore/Tests/LabHubCoreTests/LiveActivityPlanTests.swift:397-427
  What: The swipe rule gets re-armed by the same old dismissal. A launch or foreground clears `suppressed` (line 226). If that launch has nothing to start (can't refresh or nothing left, `decide` returns `.none` at lines 68-70 and 75), the controller still reports `.dismissed`. The next clock tick or pull to refresh sets `suppressed = true` again (line 230). The feed then arrives and the start is blocked, although the user opened the app after the swipe. The tests only cover launch with a block in hand.
  Why: Story 31, "stays away until I open the app"; #17 "Swipe rule: a reported dismissal suppresses start until the next app launch or foreground".
  Fix: Remember that a dismissal was already seen at launch or foreground (for example `acknowledgedDismissal`, reset when status becomes `.active` or `.none`). Then a non-launch refresh only suppresses on a new dismissal. Add a test: launch with `.dismissed` and a cantRefresh moment, then a pull with a block current, which should start.

- ID: P3
  Axis: Spec
  Severity: should-fix
  Location: LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:84-93, LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:110-132, LabHubCore/Sources/LabHubCore/Refresher.swift:130-133
  What: The text lookup returns only text and a fetch flag. The `isStale` value on the resolved Moment is dropped, so the Live Activity view has no way to mark a stale block. The lookup also resolves at `content.start`, so staleness would be judged at the block's start, not now.
  Why: Story 19, "each surface marks the block as possibly out of date". #17 owns the text lookup the view calls.
  Fix: Add an additive `isStale` field to `LiveActivityText`. Compute it from the cached feed at the instant the caller passes in (a new `at:` parameter). Test that a stale cache gives `isStale` true with the text intact.

- ID: P4
  Axis: Spec
  Severity: should-fix
  Location: Scripts/setup-wizard.sh:220-232, Scripts/setup-wizard.sh:205, Scripts/setup-wizard.sh:266-283
  What: #13 asks the script to run `AppConfig.validate` through a check. The script instead re-implements the rules in bash (`check_value`, "mirrors"). It could drift from `AppConfig.validate`. `xc_get` also doesn't strip trailing `//` comments the way `AppConfig.parseXCConfig` does, so a value with a trailing comment would be judged on different text than the app sees.
  Why: #13 "the script runs `AppConfig.validate` through a check and shows which values are still placeholders, never the token".
  Fix: Add a small executable in the LabHubCore package that reads an xcconfig with `parseXCConfig` and `validate`, and prints key + reason only. Call it from stage 3. If the Swift check is unwanted, note the duplication in a comment and add a test pinning the bash rules to the Swift cases.

- ID: P5
  Axis: Spec
  Severity: should-fix
  Location: Scripts/setup-wizard.sh:302-303, Scripts/setup-wizard.sh:284-288
  What: Stage 4 sets the `APNS_TEAM_ID` and `APNS_TOPIC` secrets straight from `xc_get`, without checking the value. If stage 3 skipped a key (a bad value, "not written"), the `YOUR_..._HERE` placeholder is pushed to the vault repo as the secret. APNs pushes would then fail with a hard-to-trace error.
  Why: #13 "set `APNS_KEY_P8`, `APNS_KEY_ID`, `APNS_TEAM_ID`, `APNS_TOPIC` ... with `gh secret set`", which must carry real values.
  Fix: Run `check_value` on both values first. If either is not usable, add a SKIPPED entry and skip the secret instead of setting a placeholder.

- ID: P6
  Axis: Spec
  Severity: nit
  Location: LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:36-41, LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:236-238, LabHubCore/Tests/LabHubCoreTests/LiveActivityPlanTests.swift:235-250
  What: "Buttons stay after the work block ends until the next block takes over" is only shown for the pure function `showsButtons(content)`. In the planner, when the app is open, the first refresh after a work block ends turns the Moment into waiting or break content, and the planner sends that update straight away. In the gap case ("waiting"), the buttons vanish at the block's end, before the next block starts. The vault Action does the same at its next tick (`live_activity_tick.py:70-75,184`). Stories 23 and 24 pull in different directions here, and the tests don't pin the app-open behaviour either way.
  Why: Story 24; #17 "Buttons only for a work block, including after it ends, until the next block takes over".
  Fix: Decide and record the intent. If buttons must outlive the block while the app is open, skip the update to a `waiting` state until the next block starts. Otherwise state in the ticket and the test comment that "next block takes over" includes the waiting state.

- ID: P7
  Axis: Spec
  Severity: nit
  Location: LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:276-282
  What: For an activity the app didn't start (one started by the vault's push-to-start), `startedAt` is nil, so the report carries no `started_at`. The Action then plans no restart (`live_activity_tick.py:127-129`). A push-started activity would therefore never be restarted before iOS's 8-hour limit.
  Why: Story 33, "restart the Live Activity before iOS's limit".
  Fix: This is outside #17's AC, but the gap should be passed to #19 and #22. For example, record the first instant the planner sees `.active` with no known start, and test the gap.

- ID: P8
  Axis: Spec
  Severity: nit
  Location: Scripts/setup-wizard.sh:354, Scripts/setup-wizard.sh:310-314, Scripts/setup-wizard.sh:371-381, App/Views/RootView.swift:21-28, Shared/LabHubActivityAttributes.swift:11-15, Shared/LabHubStores.swift:8-48
  What: Three small mismatches.
  - Stage 8 tells the user to "tap Copy next to the token" in the app's Config section, but #18's Config section only lists OK/Missing rows with no Copy button. That depends on #19.
  - Stages 5 and 10 (set `APNS_ENV`, enable the tick workflow) go beyond #13's listed AC.
  - #18 owns `Shared/**` as empty, but two real files were added there.
  Why: #13 "Manual token path" and "Owns: Scripts/setup-wizard.sh"; #18 "Owns: ... `Shared/**` (empty)".
  Fix: Mark the Copy step as arriving with #19, or hide it until then. Keep stages 5 and 10 only if the owner agrees. Move the two Shared files to #22/#21's slice, or note the early addition in the report.

Other issues:
- `CODEBASE.md:42` says `.gitignore` ignores only the root `Config/Secrets.xcconfig`. It now ignores `**/Secrets.xcconfig` (`.gitignore:12-14`; the bare `Secrets.xcconfig` line there is redundant).
- `CODEBASE.md` is stale on XcodeGen, the project, `App/`, `Widget/`, `Shared/`, `LiveActivityPlan.swift` and the test count (now 306).
- Not verified: the #18 build and simulator criteria, and the #13 "runs end to end on this Mac" check. I ran no `xcodegen`, `xcodebuild` or setup script.
- The #13 stage 6 write check creates and deletes a throwaway repo variable on the vault. I didn't verify the GitHub API call format.

Codebase corrections: `CODEBASE.md:42` (see above) is wrong now. The test count and the "project doesn't exist / XcodeGen not installed" notes are out of date. `CODEBASE.md:14` lists `AppConfig.parseXCConfig`, which the wizard doesn't use. The Live Activity types, `LiveActivityPlan.swift`, `LiveActivityPlanner` and `RefreshOutcome.liveActivity` are not listed.

Codebase gaps: I read the vault's `live_activity_tick.py` and `apns.py` directly. I read the ADRs (0002, 0003) directly. I searched the repo for the xcodegen/App/Widget/Shared layout, because `CODEBASE.md` doesn't cover it.

