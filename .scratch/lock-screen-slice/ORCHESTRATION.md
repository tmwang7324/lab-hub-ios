# Orchestration: lock-screen-slice

Spec: #8 (tickets #9–#23)
Batch start SHA: 3bfb796
Status: done (agent work); #23 is the user's on-phone checks

## Rules for this batch

- **Contract can grow, never break.** A ticket may add to the shared contract (#9: a protocol method, a trigger, a field), but only if it lists the addition in its report and the layer review checks it. Changing or removing anything existing needs its own small contract ticket, placed before the layer that needs it.
- **Vault tickets** (#11, #12, #20) change `tmwang7324/Obsidian-Notes`, which isn't in this repo's worktrees. The orchestrator builds them in the main session, one at a time, with the same Standards and Spec review as the others. #11 also changes this repo's `Scripts/sanitize_feed.py` and `FixtureLeakTests.swift`.
- **Human tickets** (#13, #23) aren't given to implementers. The orchestrator writes #13's guided script with the `wizard` skill, and the user runs it. #23 runs on the user's iPhone.
- **Logging:** every new piece logs under its category (`network`, `cache`, `push`, `activity`, `widget`) and never logs plan text or a token. Each review checks this.

## Layers

### Layer 0 (fixed point: 3bfb796)
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #9 Contract: app-core protocols, Live Activity state, stand-ins | `LabHubCore/Package.swift`, `Sources/LabHubCore/Logging.swift`, `Sources/LabHubCore/Contracts.swift`, `Tests/LabHubCoreTests/ContractsTests.swift`, `Tests/LabHubCoreTests/Fakes.swift` | none | done (`c17279b`), reviewed 2026-11-30 |
| #10 Moment names its block | `Sources/LabHubCore/Moment.swift`, `Sources/labhub-moment/main.swift`, `Tests/LabHubCoreTests/{MomentTests,IntegrationTests,DiagnosticsTests,EndToEndTests}.swift` | none | done (`875f8c0`), reviewed 2026-11-30 |
| #11 Vault: `[private]` in the feed; sanitizer learns `private` | vault `.github/scripts/build_feed.py` and its tests; `Scripts/sanitize_feed.py`, `Tests/LabHubCoreTests/FixtureLeakTests.swift` | none | done (vault `70b031b`, here `6e09e15`), reviewed 2026-11-30 |
| #12 Vault: scheduled Action | vault `.github/scripts/{live_activity_tick,apns}.py` and their tests, `.github/workflows/live-activity-tick.yml` | none | done (vault `26027e5` + `005485b`, here `70ed840`), reviewed 2026-11-30; workflow disabled until #13 |
| #13 Setup wizard (human) | `Scripts/setup-wizard.sh` | none | script written (`a04807d`, fixes `361c6e9`, `3fa824d`), reviewed with Layer 2, closed 2026-12-07; user runs it |

### Layer 1 (fixed point: d19e592)
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #14 App core: fetch, cached feed, refresh problems | `Sources/LabHubCore/{Refresher,TokenSync}.swift` and their tests | #9, #10 | done (`d2eefc5`, fixes `9de6331`), reviewed |
| #15 Real network, App Group cache, Keychain | `Sources/LabHubCore/{URLSessionFeedTransport,AppGroupFeedCache,KeychainTokenStore}.swift` and their tests | #9 | done (`e6a1152`, fixes `9de6331`), reviewed |
| #16 Widget schedule | `Sources/LabHubCore/WidgetTimeline.swift` and its test | #10 | done (`6dace86`, fixes `9de6331`), reviewed |

### Layer 2 (fixed point: d3b5699)
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #17 Live Activity decisions | `Sources/LabHubCore/LiveActivityPlan.swift` and its test; additive edits to `Refresher.swift` | #14 | done (`e5e7836`, merged `d5f2981`; fixes `5208b07`, `3fa824d`), reviewed, closed 2026-12-07 |
| #18 Xcode project and app screen | `project.yml`, `App/**`, `Widget/**` (stubs), `Shared/**` (empty), `.gitignore` | #14, #15 | done (`a3a4303`, merged `dc71521`), reviewed, closed 2026-12-07 |
| #20 Vault: feed-changed push | vault `.github/workflows/feed.yml`, `.github/scripts/feed_changed_push.py` and its test | #12 | done (vault `e955d89`, restored `174d4ba`, fix `e57f2e1`), reviewed, closed 2026-12-07 |

### Layer 3 (fixed point: 6bde5c0)
Orchestrator choices (2026-12-07): P7 goes to #19 only (add-only change in `LiveActivityPlan.swift` + test). Edits to shared app files (`App/Views/RootView.swift`, `App/LabHubApp.swift`, `App/AppModel.swift`, `Widget/LabHubWidgetBundle.swift`, `project.yml`, Info.plists, entitlements) are reported by implementers and applied by the orchestrator after merge.

| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #19 Push tokens: register, show, refetch on push | `Sources/LabHubCore/PushTokenRegistrar.swift` and its test, `App/Push/**`, `App/Config/PushTokensSection.swift` | #12, #14, #18 | done (`30376e6`, merged `d43e836`; wiring `55589bb`; fixes `6fc838f` merged `deea1bc`), reviewed, closed 2026-12-07 |
| #21 Lock screen widgets | `Widget/Widgets/**` | #16, #18 | done (`1ab332f`, merged `8d916cc`; rectangular only `7771ff2`), reviewed, closed 2026-12-07 |
| #22 Live Activity with buttons | `Widget/LiveActivity/**`, `App/LiveActivity/**`, `Shared/Intents/**` | #17, #18 | done (`f876c6e`, merged `ba47f39`; fixes `6fc838f` merged `deea1bc`), reviewed, closed 2026-12-07 |

### Layer 4 (fixed point: )
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #23 On-phone checks (human) | `README.md` (findings) | #13, #19, #20, #21, #22 | todo (human) |

Paths without a prefix are under `LabHubCore/`.

## Resume notes (2026-11-29)

- **#12, vault:** committed in vault backup `26027e5` (auto, already pushed) and fix `005485b`. The `apns` import under `python3 -I` is fixed and tested, and a run with no tokens ends cleanly. `__pycache__` is untracked and gitignored, which is a vault `.gitignore` edit outside #12's owned files. 58 vault tests pass.
- **#12, here:** `70ed840`, `BlockChoiceCasesTests.swift` and `Fixtures/block-choice-cases.json`, an identical copy of the vault's file. 156 Swift tests pass.
- **#12, on GitHub:** the tick workflow went live through the auto-backup and failed 5 runs with the import bug. It is now **disabled** (`gh workflow disable "Live Activity tick" -R tmwang7324/Obsidian-Notes`), at the user's choice. Turn it back on with `gh workflow enable` after #13.
- **Vault gotcha for CODEBASE.md:** the Obsidian git backup commits and pushes anything in the vault, including half-done work, within minutes.
- **#12 choices to report at review:**
  - `LA_PHONE_STATE` JSON is `{activity: running|none|dismissed|unknown, started_at, swipe_reportable}`. `unknown` only updates, so pushes never stack activities. `dismissed` sends nothing.
  - Restart in the first tick of each 7 h window since `started_at`.
  - The push-to-start attributes type is named `LabHubActivityAttributes` (#22 must match). It's sent with no alert.
  - The sender uses the runner's `openssl` and `curl --http2`, with the config on stdin.
- **#11 note:** it added `Scripts/test_sanitize_feed.py`, which is not in its owned list.
- **Next:** B4 curate for Layer 0 (CODEBASE.md, mark #9–#12 on the tracker), then Layer 1 (#14–#16). #13 (the wizard) is still todo.
- **2026-11-30:** Layer 0 curated (CODEBASE.md updated, #9–#12 closed). Layer 1 started.

## Resume notes (2026-11-30)

- Layers 0 and 1 are built, reviewed and closed (#9–#12, #14–#16). Vault fixes: `eaafded`, `e1684a3`. 253 Swift and 66 vault tests pass.
- Local `main` is not pushed, so new worktrees still start from `origin/main` (`3bfb796`).
- Review report, including open run issues: `code review/2026-11-30-lock-screen-slice-layers-0-1.md` (not committed).
- **Next:** Layer 2 (#17, #18, #20). #13 (the wizard) is still todo.

## Resume notes (2026-12-07)

- Layer 2 is built, reviewed and closed (#13 script, #17, #18, #20). `main` = `origin/main` = `3fa824d` (another session squashed the fixes after `39b57ac` into it and pushed). 322 Swift and 81 vault tests pass; unsigned build passes.
- Review report: `code review/2026-12-04-lock-screen-slice-layer-2.md` (now committed).
- **Next:** Layer 3 (#19, #21, #22), fixed point = HEAD at start. P7 (push-started activity has no `started_at`) goes to #19 and #22.

## Review log

### Layer 0
Skipped at the user's request (2026-11-29), to save tokens. Reopened at the user's request (2026-11-30): reviewing `3bfb796..70ed840` here and vault `70b031b~1..005485b` (`.github/` only). Running alongside Layer 1's implementers.

| Finding | Axis | Choice | Reason | Rule |
|---|---|---|---|---|
| P1 | Spec | fixed (auto, vault `eaafded`) | `dismissed` with `swipe_reportable` false now starts like `none` | |
| P2 | Spec | fixed (auto, documented) | Retrying a missed restart would stack a second activity; one-shot restart documented as a known limit, test added. A real heal needs the app to report a fresh `started_at` (#19) | |
| P3 | Spec | fixed (auto, vault `eaafded`) | One provider token per run; `iat` floored to a 20-min slot | |
| P4 | Spec | fixed (auto, vault `eaafded`) | 1:00 run accepted until 1:20 | |
| P5 | Spec | leave | Both copies identical today and the file says so; a cross-repo check has nowhere to run | |
| P6 | Spec | leave | Reviewer's fix is "keep both": the test and guard are wanted | |
| S1 | Standards | fix (vault `e1684a3`) | a start time with no offset is dropped instead of crashing the tick | |
| S3 | Standards | fix (vault `e1684a3`) | block id on the failure line; pushes picked by token | |
| S2, S4, S5 | Standards | leave | user's choice (2026-11-30) | |

### Layer 1 (fixed point `d19e592`, merged at `c7a6918`, 237 tests)
| Finding | Axis | Choice | Reason | Rule |
|---|---|---|---|---|
| P1 | Spec | fixed (auto, `9de6331`) | token expiry mapped on every HTTP response, not just 2xx | |
| P2 | Spec | fixed (auto, `9de6331`) | transport builds requests from `FeedRequest` (one owner) | |
| P3 | Spec | fixed (auto, `9de6331`) | `RefreshProblem` for a stale feed; clock-tick `nil` documented (app holds last problem) | |
| P4 | Spec | fixed (auto, `9de6331`) | placeholder/malformed bundled token never overwrites a stored one | |
| P5 | Spec | leave | Keychain group path needs an entitlement unsigned tests lack; covered by phone test 5; noted in CODEBASE.md | |
| P6 | Spec | fixed (auto, doc only, `9de6331`) | `cacheAge` = age since body last changed | |
| P7 | Spec | fixed (auto, `9de6331`) | cap pins the `now` entry | |
| S1–S3 | Standards | fixed by Spec P2, P1, P7 (`9de6331`) | re-checked 2026-11-30 | |
| S4–S6 | Standards | leave | user's choice (2026-11-30) | |

### Layer 2 (fixed point `d3b5699`, fixes squashed in `3fa824d`, 322 tests)
| Finding | Axis | Choice | Reason | Rule |
|---|---|---|---|---|
| P1–P3 | Spec | fixed (auto, `5208b07`) | can't refresh updates once; swipe not re-armed by an old dismissal; `isStale` on Live Activity text | |
| P4 | Spec | partly fixed (`361c6e9`), rest left | user's choice (2026-12-06): bash copy of five rules kept, labelled "change both together" | |
| P5 | Spec | fixed (auto, `361c6e9`) | no placeholder pushed as a secret | |
| P6 | Spec | fix (`3fa824d`) | user chose: buttons stay through a gap until the next block | |
| P7 | Spec | carried | to #19 and #22 | |
| P8 | Spec | settled | Copy step marked #19; stages 5 and 10 approved; `Shared/` kept | |
| S1 | Standards | fix (`5208b07`) | started before the choice; user then chose fix | |
| S2 | Standards | fix (`3fa824d`) | token out of argv | |
| S3 | Standards | fix (vault `e57f2e1`) | push step `continue-on-error`; cancel case noted | |
| S4 | Standards | fix (`3fa824d`) | one decode; one owner for the kind mapping | |
| S5–S9 | Standards | leave | not selected by the user (2026-12-06) | |

### Layer 3 (fixed point `6bde5c0`, Spec fixes merged at `deea1bc`, 357 tests)
| Finding | Axis | Choice | Reason | Rule |
|---|---|---|---|---|
| P1 | Spec | fixed (auto, `6fc838f`) | controller's persisted start date is the single source of `started_at`; planner P7 change reverted, old test passes unchanged | |
| P2 | Spec | fixed (auto, `6fc838f`) | push-started activity records the earlier of first sighting and block start (`LiveActivityPlan.conservativeStart`) | |
| P3 | Spec | fixed (auto, `6fc838f`) | stale label inline; estimated ~130 pt, unmeasured | |
| P4 | Spec | leave | `dynamicIsland` required by the API; small | |
| S1 | Standards | fixed by P1 (`6fc838f`) | | |
| S2–S10 | Standards | deferred | user reviewing by hand after the explainer (2026-12-07) | |
| scope | — | user's choice | lock screen widget rectangular only (`7771ff2`), noted on #21 | |
