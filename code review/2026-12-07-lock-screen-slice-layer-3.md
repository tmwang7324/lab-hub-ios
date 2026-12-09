# Code review: lock-screen-slice, Layer 3 (#19, #21, #22)

Spec: #8. Range reviewed: `6bde5c0...55589bb`. Line numbers are at `55589bb` unless a finding says otherwise.

## Where things stand

- **Built and merged:**
  - #19 push tokens + carried finding P7: `30376e6`, merged in `d43e836`
  - #21 lock screen widgets: `1ab332f`, merged in `8d916cc`
  - #22 Live Activity with buttons: `f876c6e`, merged in `ba47f39`
  - Orchestrator wiring: `55589bb`. The Refresher now gets `LiveActivityHost.planner`. `AppDelegate` passes the host's token and phone-state streams into `PushTokenCenter`. `PushTokenCenter.didRefresh` became `phoneState(_:)`, so LA_PHONE_STATE has one writer. The What happened? sheet is added in `LabHubApp`, and `PushTokensSection` in `RootView`.
- **Tests at `55589bb`:** `swift test` ran 357 tests in 52 suites. 2 issues fail, both in the old P7 test (see Other issues). The unsigned simulator build succeeded.
- **Spec fixes:** P1–P3 fixed in `6fc838f`, merged in `deea1bc`. `swift test`: 357 tests in 52 suites, 0 issues. The old P7 test passes unchanged. The fix implementer's unsigned build succeeded.
- **Scope change (user's choice):** the lock screen widget is rectangular only. Inline and circular were dropped in `7771ff2` (`Widget/Widgets/MomentWidget.swift:18`, `Widget/Widgets/MomentWidgetViews.swift:56-62`), and the build succeeded. The change is noted on #21.
- **Standards:** S1 fixed by P1. S2–S10 deferred: you're reviewing them by hand after the explainer.
- **Closed:** #19, #21, #22 (2026-12-07). Left: #23, your on-phone checks.
- **Not run:** simulator, Xcode previews, phone. That's #23.

## Spec findings

| ID | Severity | What | Location (at `55589bb`) | Status |
|---|---|---|---|---|
| P1 | must-fix | The planner's first-sighting `started_at` is memory-only. A relaunch reports the relaunch time and overrides the controller's persisted date, so the restart can come after 8 h | `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:280-285, 342-343`; `App/LiveActivity/LiveActivityHost.swift:49-55`; `App/LiveActivity/ActivityKitController.swift:111-113, 181-184, 199-209`; `App/Push/AppDelegate.swift:30-31` | fixed (auto, `6fc838f`). The controller's persisted date is the single source; the planner P7 change was reverted |
| P2 | should-fix | A push-started activity's first sighting can be hours late | `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:282-285`; `App/LiveActivity/ActivityKitController.swift:113` | fixed (auto, `6fc838f`). `LiveActivityPlan.conservativeStart(firstSeen:blockStart:)`, with 3 tests |
| P3 | should-fix | The 160 pt limit is unchecked; the worst case is about 156 pt | `Widget/LiveActivity/LabHubLiveActivity.swift:70-118, 164-179` | fixed (auto, `6fc838f`). The stale label is inline; estimated about 130 pt, not measured |
| P4 | nit | A Dynamic Island layout was added beyond #22 | `Widget/LiveActivity/LabHubLiveActivity.swift:22-58` | left. `dynamicIsland` is required by the API, and the layout is small |

### Spec report (verbatim)

Spec axis, fixed point 6bde5c0 to HEAD 55589bb, spec #8 with tickets #19, #21, #22 and carried finding P7. I ran this myself and started no other agents. I did not edit any files.

Summary: 4 findings (1 must-fix, 2 should-fix, 1 nit). The worst is P1: the P7 fix reports a wrong `started_at` after every relaunch, so the vault can plan the 7 h restart too late (story 33).

Coverage checked and found implemented:
- **#19 acceptance criteria.** The registrar does a create-or-update through the variables API with the #12 names (`PushTokenRegistrar.swift:21-26, 190-219`). Unchanged values are skipped by digest (`PushTokenRegistrar.swift:193-196`). Logs go under `push` with status only. A feed-changed push runs the refresh with the `.feedChangedPush` trigger (`App/Push/AppDelegate.swift:44-52`). Tokens show with Copy and the `gh variable set` command (`App/Config/PushTokensSection.swift:30-47`). Tests exist in `PushTokenRegistrarTests.swift`.
- **#21 acceptance criteria.** The provider uses `.widgetTimeline`, then `WidgetTimeline.entries` (`Widget/Widgets/MomentTimelineProvider.swift:41-50`). The three families draw every Moment case, stale and private included, and each family has a `#Preview` (`MomentWidgetViews.swift:141-163`). A tap opens the app by default. It logs under `widget`.
- **#22 acceptance criteria.** Buttons show only for a work block, including after it ends (`LiveActivityPresentation.swift:42`). The Done and Failed intents log the block id only (`Shared/Intents/LiveActivityIntents.swift:22, 37`). What happened? opens an empty text sheet (`App/LiveActivity/WhatHappenedView.swift`). The host does start, update and end, and exposes token and phone-state streams.

Test run: `cd LabHubCore && swift test` gives 357 tests, 2 issues, both inside the known stale test (see Other issues).

- ID: P1
  Axis: Spec
  Severity: must-fix
  Location: LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:280-285, 342-343; App/LiveActivity/LiveActivityHost.swift:49-55; App/LiveActivity/ActivityKitController.swift:111-113, 181-184, 199-209; App/Push/AppDelegate.swift:30-31
  What: The P7 fix gives a running activity `startedAt = instant` on first sighting inside the planner. That value is in memory only: `LiveActivityHost.planner` is built with no `startedAt` (`LiveActivityHost.swift:29`), so every relaunch (including a background launch from a feed-changed push) restarts the clock at the relaunch time. The planner now always supplies a non-nil `startedAt` for a running activity. That makes the fallback in `didRefresh` (`LiveActivityHost.swift:51-52`) dead code, and that fallback is the one that reads the controller's persisted start date. The persisted date is saved per activity id in UserDefaults and is correct for activities the app started. Two writers then publish different `started_at` values to `LA_PHONE_STATE`. `ActivityKitController` event publishes use the persisted date (`ActivityKitController.swift:117, 133, 183`), and `didRefresh` publishes the planner's value (`LiveActivityHost.swift:55`). The relaunch-time value arrives last and wins in the variable. Example: the app started an activity at 07:30, the app is relaunched at 11:00, and the vault is told 11:00. It then plans the restart for 18:00, which is about 10.5 h after the real start, past iOS's 8 h limit, so the activity dies mid-day.
  Why: Story 33 ("restart the Live Activity before iOS's limit") and the spec's lifecycle decision "Restarts: before iOS's 8-hour limit". Also the carried P7, which this change was meant to fix.
  Fix: Make the controller's persisted start date the single source for `started_at`. In `didRefresh`, when the state is `.running`, prefer `await controller.phoneState().startedAt` and fall back to the planner's value only when that is nil. Or seed `LiveActivityPlanner(startedAt:)` from the persisted date for the running activity. Add a test where a known start earlier than the first sighting survives a planner re-created at relaunch.

- ID: P2
  Axis: Spec
  Severity: should-fix
  Location: LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:282-285; App/LiveActivity/ActivityKitController.swift:113
  What: For a push-started activity, the first sighting is only when the app first noticed it, not when iOS started it. If the app was not running, or the push started it hours before the app next opens, `started_at` is late by that gap. The same late value is used by the controller's fallback at `ActivityKitController.swift:113`. So even after P1, the restart for such an activity can come after the 8 h limit.
  Why: Story 33 and the carried P7.
  Fix: Use a conservative lower bound for a sighted-but-unstarted activity: the earlier of the first sighting and the content state's `start` (the block start), or the vault's own push time if it is available in `LA_PHONE_STATE`. Or accept the limitation explicitly in the report and in `CODEBASE.md`. Either way it needs a decision, not silence.

- ID: P3
  Axis: Spec
  Severity: should-fix
  Location: Widget/LiveActivity/LabHubLiveActivity.swift:70-118, 164-179 (previews)
  What: The ticket requires the lock screen view to be under 160 points. Nothing checks this, and the heaviest case is close to the limit. That case is a work block with the stale label, a detail line, the buttons and 12 pt vertical padding. By estimate it is about 156 pt at default Dynamic Type. Larger Dynamic Type, or a two-line title when it has no buttons, would exceed it.
  Why: #22 acceptance criterion "Live Activity view for each phase, stale and private, under 160 points". Spec "UI work happens in Xcode previews and the simulator", and no simulator check has been run.
  Fix: Measure the "Work block, feed stale" preview at default and larger text sizes in the simulator. If it is tight, drop the separate stale row by folding "May be out of date" into the detail line, or reduce the padding.

- ID: P4
  Axis: Spec
  Severity: nit
  Location: Widget/LiveActivity/LabHubLiveActivity.swift:22-58
  What: The change adds a full Dynamic Island layout (expanded, compact and minimal regions). #22 asks only for "the big lock screen view", and the spec's Live Activity section never mentions the Dynamic Island. This is unrequested scope, though it is small and `dynamicIsland` is required by the API.
  Why: Spec #8 Solution and #22 "What to build" (lock screen view only).
  Fix: Keep it if wanted, but say so in the ticket report. The minimal version would be one compact view with no buttons.

## Standards findings

| ID | Severity | What | Location (at `55589bb`) | Status |
|---|---|---|---|---|
| S1 | should-fix | Two sources for the start time; the host fallback is dead code | `App/LiveActivity/LiveActivityHost.swift:29, 49-54`; `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:280-285`; `App/LiveActivity/ActivityKitController.swift:111-118, 181-184` | fixed by Spec P1 (`6fc838f`) |
| S2 | should-fix | `APNS_ENV` comes from `#if DEBUG`, but the entitlement is always `development` | `App/Push/PushTokenCenter.swift:46-53`; `project.yml:57` | deferred (user reviewing by hand) |
| S3 | should-fix | Tokens are copied to the general pasteboard with no `localOnly` or expiry | `App/Config/PushTokensSection.swift:29, 31` | deferred (user reviewing by hand) |
| S4 | should-fix | `clock` is duplicated in the widget | `Widget/LiveActivity/LiveActivityPresentation.swift:70-78`; `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:174-182` | deferred (user reviewing by hand) |
| S5 | should-fix | The cache reader fails silently and copies the cache format by hand | `Widget/LiveActivity/LiveActivityPresentation.swift:85, 101-112` | deferred (user reviewing by hand) |
| S6 | nit | Header comments are stale after the wiring | `App/LiveActivity/LiveActivityHost.swift:1-15`; `App/Push/PushTokenCenter.swift:4-8`; `App/LiveActivity/ActivityKitController.swift:4, 33` | deferred (user reviewing by hand) |
| S7 | nit | Saved start dates are never pruned | `App/LiveActivity/ActivityKitController.swift:111-118, 125-134, 211-215` | deferred (user reviewing by hand) |
| S8 | nit | The footer hand-writes the `gh` command | `App/Config/PushTokensSection.swift:40`; `LabHubCore/Sources/LabHubCore/PushTokenRegistrar.swift:28-33` | deferred (user reviewing by hand) |
| S9 | nit | Lock screen strings are hand-written in three places | `Widget/Widgets/MomentWidgetViews.swift:33, 35`; `App/Views/MomentCard.swift:56`; `LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:27` | deferred (user reviewing by hand) |
| S10 | nit | An in-flight marker can be cleared by the wrong call; test fakes are outside `Fakes.swift` | `LabHubCore/Sources/LabHubCore/PushTokenRegistrar.swift:190-199`; `LabHubCore/Tests/LabHubCoreTests/PushTokenRegistrarTests.swift:13-57` | deferred (user reviewing by hand) |

### Standards report (verbatim)

Standards review of `git diff 6bde5c0...HEAD` (HEAD = 55589bb). Line numbers are from HEAD.

Sources used: `AGENTS.md`, `CLAUDE.md`, `CONTEXT.md`, `docs/adr/0002` to `0004`, the logging rules in `LabHubCore/Sources/LabHubCore/Logging.swift:1-20`, the Gotchas in `CODEBASE.md`, and the Fowler smell baseline. Each smell is a judgement call.

No leaks found in the new code. Logging goes under `push`, `activity`, `widget` and `network`. No plan text or token value reaches a log. Fixtures and previews use placeholder text only (ADR 0004). I ran `cd LabHubCore && swift test`: 357 tests in 52 suites, 1 failing. The failure is the known test `LiveActivityPlanTests.swift:651-658`.

**Summary: 10 findings (0 must-fix, 5 should-fix, 5 nit). The worst is S1: after P7 the Live Activity host's start-time fallback is dead code, and the app relaunch resets the reported `started_at`.**

- ID: S1
  Axis: Standards
  Severity: should-fix
  Location: App/LiveActivity/LiveActivityHost.swift:29, App/LiveActivity/LiveActivityHost.swift:49-54, LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:280-285, App/LiveActivity/ActivityKitController.swift:111-118, App/LiveActivity/ActivityKitController.swift:181-184
  What: P7 now gives the planner a start time for every running activity, so the host fallback `state.startedAt == nil` never fires. The controller keeps its own persisted start dates (`startDates()`), but nothing reads them any more. The planner is built without `startedAt:` (line 29), so its value is the first sighting in the current process. After a relaunch, a long-running activity reports the relaunch time as its start, and the vault's 7 h restart moves later. The planner's own comment says the app should persist `startedAt` and pass it back in. This is two sources of truth for one fact, plus dead code.
  Why: Smell baseline: Duplicated Code and Speculative Generality (dead branch). `LiveActivityPlan.swift:247-248` states the persistence contract. ADR 0003 (the restart before the 8 h limit) depends on a correct `started_at`.
  Fix: Choose one source. Build the planner with the controller's persisted start for the running activity, or let the host overwrite `phoneState.startedAt` with `controller.phoneState().startedAt` whenever it is known, preferring the persisted date. Then delete the now-unreachable `== nil` guard, or invert it.

- ID: S2
  Axis: Standards
  Severity: should-fix
  Location: App/Push/PushTokenCenter.swift:46-53, project.yml:57
  What: The APNs environment is chosen by `#if DEBUG` (sandbox) versus production. The entitlement is `aps-environment: development` for every configuration. A Release build installed from Xcode therefore carries a sandbox token but registers `APNS_ENV=production`, so the vault would push to the wrong APNs host. The APNs key is sandbox-only (project memory).
  Why: ADR 0002 (the variable pair `APNS_DEVICE_TOKEN` and `APNS_ENV` must agree). Best practice: derive the environment from what actually signs the build.
  Fix: Read the environment from one source. Either make `project.yml` set `aps-environment` per configuration and keep `#if DEBUG`, or read the embedded provisioning entitlement at runtime. Add a comment tying the two together.

- ID: S3
  Axis: Standards
  Severity: should-fix
  Location: App/Config/PushTokensSection.swift:29, App/Config/PushTokensSection.swift:31
  What: Push tokens, the `LA_PHONE_STATE` JSON and a `gh` command that embeds them go to `UIPasteboard.general` with no options. The general pasteboard is readable by other apps and syncs through Universal Clipboard. A device token alone cannot send pushes (ADR 0002), but the push-to-start and update tokens are credentials for pushing to the phone.
  Why: Security best practice for iOS credentials (CODEBASE.md `LA_PUSH_TO_START_TOKEN` and `LA_UPDATE_TOKEN` handling; the code comments call tokens credentials).
  Fix: Use `UIPasteboard.general.setItems([[UTType.plainText.identifier: value]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])` in one small helper used by both buttons.

- ID: S4
  Axis: Standards
  Severity: should-fix
  Location: Widget/LiveActivity/LiveActivityPresentation.swift:70-78, LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:174-182
  What: `LiveActivityPresentation.clock(_:in:)` is a line-for-line copy of `LiveActivityPlan.clock(_:in:)`. The comment admits it ("spelled out like LabHubCore's fallback text so the two read the same"). The core copy is internal, so the widget could not call it.
  Why: Smell baseline: Duplicated Code. ADR 0003: one rule lives in `LabHubCore`.
  Fix: Make `LiveActivityPlan.clock` `public` and call it from the presentation. Delete the copy.

- ID: S5
  Axis: Standards
  Severity: should-fix
  Location: Widget/LiveActivity/LiveActivityPresentation.swift:101-112, Widget/LiveActivity/LiveActivityPresentation.swift:85
  What: `LiveActivityCacheReader.cachedFeed` swallows every failure with `try?` and logs nothing. A missing App Group, a missing file and a corrupt file all come out as `nil`, which then shows as the fallback text. `nextLine` uses a silent `LabHubLog(sinks: [])`. The reader also mirrors the cache file format by hand (`Stored`), which the comment admits.
  Why: Orchestration rule: every new piece logs under its category (`cache`, `widget`). `AppGroupFeedCache` already logs a corrupt file as a warning (CODEBASE.md `AppGroupFeedCache`).
  Fix: Log under `cache` or `widget` for the three failure cases (no group, unreadable, undecodable), with no body. Better, add a small public synchronous loader on `AppGroupFeedCache` and use it, so the format has one owner.

- ID: S6
  Axis: Standards
  Severity: nit
  Location: App/LiveActivity/LiveActivityHost.swift:1-15, App/Push/PushTokenCenter.swift:4-8, App/LiveActivity/ActivityKitController.swift:4, App/LiveActivity/ActivityKitController.swift:33
  What: Comments describe the pre-wiring state. `LiveActivityHost` still says AppModel "should build its Refresher with `liveActivity:`" and "If it isn't wired…", and has a "FOR #19" block. 55589bb wired it (`App/AppModel.swift:35`, `App/AppModel.swift:64`). `PushTokenCenter.swift:8` names an `AppModel.refresh: didRefresh(_:)` call that does not exist on this class, and the phone state arrives through `AppDelegate.swift:30-32`.
  Why: Smell baseline: Mysterious Name and stale comments. CODEBASE.md is meant to stay current, and comments should match it.
  Fix: Rewrite the headers to describe the wired flow: `AppDelegate` is the only consumer of the three streams, and `AppModel` passes the planner to `Refresher`.

- ID: S7
  Axis: Standards
  Severity: nit
  Location: App/LiveActivity/ActivityKitController.swift:111-118, App/LiveActivity/ActivityKitController.swift:125-134, App/LiveActivity/ActivityKitController.swift:211-215
  What: Start dates are removed only when a watcher sees `dismissed` or `ended`. An activity that ends while the app is not running leaves its entry in the `LiveActivityStartDates` dictionary in `UserDefaults` for good.
  Why: Best practice: do not let persisted state grow without a cleanup.
  Fix: In `beginObserving`, prune the dictionary to ids in `Activity.activities`.

- ID: S8
  Axis: Standards
  Severity: nit
  Location: App/Config/PushTokensSection.swift:40, LabHubCore/Sources/LabHubCore/PushTokenRegistrar.swift:28-33
  What: The footer hand-writes the `gh variable set NAME --repo … --body 'value'` shape that `PushVariable.ghCommand` already owns.
  Why: Smell baseline: Duplicated Code. `VariablesRequest` is already treated as the one owner of the request shape.
  Fix: Build the footer example from `PushVariable.deviceToken.ghCommand(value: nil)`.

- ID: S9
  Axis: Standards
  Severity: nit
  Location: Widget/Widgets/MomentWidgetViews.swift:33, Widget/Widgets/MomentWidgetViews.swift:35, App/Views/MomentCard.swift:56, LabHubCore/Sources/LabHubCore/LiveActivityPlan.swift:27
  What: User-facing strings are now hand-written in three places. "Nothing left" and "Open Lab Hub" in the widget differ from `LiveActivityPlan.cantRefreshText` ("Can't refresh. Open Lab Hub.") and from the Live Activity text "Nothing left today".
  Why: Smell baseline: Duplicated Code (the same lock screen wording kept by hand in several places). CONTEXT.md defines the `Nothing left` and `Can't refresh` Moments once.
  Fix: Put the lock screen strings for the two Moments in `LabHubCore` and read them from the app, widget and Live Activity. At minimum, align the widget wording with the Live Activity.

- ID: S10
  Axis: Standards
  Severity: nit
  Location: LabHubCore/Sources/LabHubCore/PushTokenRegistrar.swift:190-199, LabHubCore/Tests/LabHubCoreTests/PushTokenRegistrarTests.swift:13-57
  What: Two small points. (a) `register` tracks in-flight writes by digest. A second call with a different value for the same variable passes the check. When the first call finishes, its `defer` clears the marker that belongs to the second call, so two PATCHes for one variable can run in flight and finish out of order. (b) The test fakes `FakeVariablesTransport` and `FakeRegisteredValueStore` live in the test file. `CODEBASE.md` says fakes go in `Fakes.swift` ("add only").
  Why: (a) Best practice for actor re-entrancy. (b) Project convention in `CODEBASE.md` "Test helpers".
  Fix: (a) Clear the marker only when `inFlight[name] == digest`. (b) Move both fakes to `Fakes.swift` (add only).

## Other issues found in the run

- **The P7 test edit was blocked.** The #19 implementer's P7 fix makes `LabHubCore/Tests/LabHubCoreTests/LiveActivityPlanTests.swift:651-658` ("an activity the planner did not start is running with no start time") fail at lines 656 and 657, because that test asserts the old behaviour. The implementer's edit was denied by the permission check because the file is outside #19's owned files. The orchestrator did not apply it and asked the user. Spec P1's fix reverts the planner change, so the test passes as it is.
- **Two start-time sources.** The planner (`LiveActivityPlan.swift:280-285`) and `ActivityKitController` (`ActivityKitController.swift:111-118`) both record a start time. This is Spec P1 and Standards S1.
- **Overlapping work.** Both #19 and #22 built a phone-state reporting path. The orchestrator kept the host stream and removed `PushTokenCenter.didRefresh` (`55589bb`).
- **No standards file.** `docs/agents/standards.md` doesn't exist, so the Standards review used `AGENTS.md`, `CLAUDE.md` and the ADRs.
- **`PushTokensSection` placement.** It is its own "Push tokens" section (`App/Views/RootView.swift:29`), not inside "Config". This is a harmless reading of #19.
- **Unverified (from implementers and reviewers):**
  - Nothing has been rendered in the simulator or in previews.
  - The Live Activity height (under 160 pt) isn't measured.
  - The What happened? sheet hasn't been tried on a cold launch from the intent.
  - The GitHub variables API (PATCH 204 or 404, then POST 201) hasn't been run against real GitHub. The token needs Variables write permission.
  - `swipeReportable` stays `false` until on-phone test 4 (#23).
- **Tooling.** In worktree agents, Bash commands chained with `&&` and `||` were refused. One test-and-build call in the main session took over 600 s and was moved to the background. The Standards reviewer did not build the Xcode targets; the orchestrator's build at `55589bb` did.
