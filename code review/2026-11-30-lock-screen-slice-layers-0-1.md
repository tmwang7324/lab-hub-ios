# Code review report: lock-screen-slice, Layers 0 and 1

Date: 2026-11-30. Spec: #8.

## Summary

**Waiting on:** nothing. Every finding is fixed or left, and #9–#12 and #14–#16 are closed.

| Layer | Tickets | Reviewed range | Spec findings | Standards findings |
|---|---|---|---|---|
| 0 | #9–#12 | here `3bfb796..70ed840`; vault `70b031b~1..005485b` (`.github/` only) | 6: 4 fixed, 2 left | 5: 2 fixed, 3 left |
| 1 | #14–#16 | `d19e592..c7a6918` | 7: 6 fixed, 1 left | 6: 3 fixed by the Spec fixes, 3 left |

## Where things stand

- **Built:** #14 (the Refresher and token sync), #15 (network, cache and Keychain) and #16 (the widget schedule). They are merged on local `main`, and all 253 Swift tests pass. The vault's 66 tests pass after the Layer 0 Spec and Standards fixes.
- **CODEBASE.md:** maps all of Layer 1 (`e640149`).
- **Not pushed:** local `main` is 14 commits ahead of `origin/main`, which is still at `3bfb796`. Implementer worktrees start from `origin/main`, so each Layer 1 implementer had to reset itself to the right commit. Pushing `main` would fix this.
- **Closed:** #14–#16, after the Standards choices.
- **Not re-reviewed:** the Spec fix commits (`9de6331` here, `eaafded` in the vault) passed the tests but had no second review.
- **Standards file:** `docs/agents/standards.md` does not exist yet. Both Standards reviewers checked against CLAUDE.md, CODEBASE.md, the ADRs and the batch rules. The first `rule` tag creates the file.

## Spec findings

### Layer 0 (fixed in vault `eaafded`)

| ID | Finding | Outcome |
|---|---|---|
| P1 | A swipe report that can't be trusted still blocked the Live Activity | Fixed: with `swipe_reportable` false, `dismissed` now starts like `none` |
| P2 | The 7-hour restart is tried only once | Documented as a known limit, with a test. A retry would start a second activity. A real fix needs the app to report a new start time (#19) |
| P3 | A new APNs sign-in token for every push | Fixed: one per run, with its time rounded to a 20-minute slot |
| P4 | A late 1:00 AM run was skipped | Fixed: accepted until 1:20 |
| P5 | Nothing keeps the two copies of `block-choice-cases.json` identical | Left: identical today, and a cross-repo check has nowhere to run |
| P6 | A test file and a guard go beyond #11 | Left: the reviewer's fix was to keep both |

### Layer 1 (fixed in `9de6331`)

| ID | Finding | Outcome |
|---|---|---|
| P1 | Token expiry dropped on 304 and error responses | Fixed: read from every response |
| P2 | The real transport did not use `FeedRequest` | Fixed: it builds every request through it and reads the token on each fetch |
| P3 | A stale feed gave Can't refresh with no reason | Fixed: new `feedStale` reason. A clock tick with nothing cached still has none, and the app keeps the last one |
| P4 | A placeholder token could overwrite a good stored one | Fixed: placeholder and malformed tokens are skipped |
| P5 | The shared Keychain group path is untested | Left: unsigned tests lack the entitlement. Checked on the phone (#23) |
| P6 | Cache age keeps growing across 304s | Documented as the time since the feed last changed |
| P7 | The widget schedule limit could drop "now" | Fixed: "now" is always kept |

## Standards findings

All choices are made. No finding was tagged as a rule.

| Layer | ID | Severity | What | Status | Suggested |
|---|---|---|---|---|---|
| 0 | S1 | should-fix | The tick crashes if the phone's start time has no time zone | Fixed (vault `e1684a3`) | |
| 0 | S2 | should-fix | The device token goes into curl's settings unchecked | Left, your choice | |
| 0 | S3 | should-fix | A failed push is not logged with its block id (the whole-payload filter is not a bug, see below) | Fixed (vault `e1684a3`) | |
| 0 | S4 | nit | `actions/checkout@v4` is pinned to a moving tag | Left, your choice | |
| 0 | S5 | nit | The fakes may not need `@unchecked Sendable` | Left, your choice | |
| 1 | S1 | should-fix | Duplicate request builder | Fixed by Spec P2 | |
| 1 | S2 | should-fix | Expiry dropped on 304 and error responses | Fixed by Spec P1 | |
| 1 | S3 | nit | The limit drops "now"; a parameter name shadows a static | Fixed by Spec P7 | |
| 1 | S4 | nit | `refresh()` is long and repeats its log prefix | Left, your choice | |
| 1 | S5 | nit | Each fetch and cache read is logged twice | Left, your choice | |
| 1 | S6 | nit | Keychain `service` and `delete()` are public without need | Left, your choice | |

### Findings left or fixed after review, in full

Vault paths are relative to the Obsidian-Notes repo. Line numbers are as reviewed: vault `005485b` and here `70ed840` for Layer 0, `c7a6918` for Layer 1. "Now" gives the current lines for findings that were left.

#### Layer 0, S1 (should-fix)

- **Location:** `.github/scripts/live_activity_tick.py:108-120` (`due_restart`; the subtraction is at `:117`)
- **What:** `started_at` comes from the `LA_PHONE_STATE` variable, which the app writes. With no UTC offset, `fromisoformat` returns a naive datetime, and subtracting it from the aware `now` raises `TypeError`. Only `ValueError` is caught. The reviewer reproduced it: the whole tick crashes and no push goes out. No test covers a missing offset.
- **Why:** `parse_phone_state` promises that anything unreadable is unknown. A persistent bad value would stop every run.
- **Fix:** Parse `started_at` once in `parse_phone_state`. If it is naive or unparseable, set it to `None` (or assume New York time). Catch `(ValueError, TypeError)` in `due_restart`. Add a test with `"2026-11-30T01:00:00"`.
- **Status:** fixed in vault `e1684a3`. A start time that is unreadable or has no offset is now dropped, so no restart is planned from it. The crash was reproduced by a new test first.

#### Layer 0, S2 (should-fix)

- **Location:** `.github/scripts/apns.py:111-119` (curl config in `send`; the token at `:112`, the topic at `:115`). Now `:127-135`
- **What:** `device_token` and `topic_suffix` are written into a curl config file with no check on their characters. A token holding a quote or newline could add curl directives such as `output =`, `header =` or `url =`. The risk is low because the app writes these variables, but it is an injection path.
- **Why:** Validate input before putting it into a config or command language.
- **Fix:** Reject a `device_token` that does not match `^[0-9a-fA-F]+$`, raising `ApnsError` without echoing the value, and add a test. Also reject `"`, `\`, CR and LF in `config.topic`.

#### Layer 0, S3 (should-fix)

- **Location:** `.github/scripts/live_activity_tick.py:209-212` (the filter) and `:227` (the failure line), in `main`
- **What:** The failure line has the APNs status and reason but not the block id. The `p not in missing` filter compares whole payload dicts, so two equal pushes count as one.
- **Why:** A judgement call: the filter is fragile, and every failure should be traceable.
- **Fix:** Split the pushes with a list comprehension on `os.environ.get(p["token"])`, and put the block id in the failure line.
- **Status:** fixed in vault `e1684a3`, at your request. Both the filter and the failure line changed.
- **Correction after checking (2026-11-30):** the filter gives the right result. Equal payloads have the same `token`, so they are always both missing or both present. Changing it is only a readability choice. The block id is a small gap: the run's first log line already lists each push with its block id.

#### Layer 0, S4 (nit)

- **Location:** `.github/workflows/live-activity-tick.yml:48` (`actions/checkout@v4`), same line now
- **What:** The action is pinned to a moving tag, in a job whose next step holds `APNS_KEY_P8`.
- **Why:** GitHub Actions security hardening.
- **Fix:** Pin to a full commit SHA with the tag in a comment, and keep the secrets scoped to the one step.

#### Layer 0, S5 (nit)

- **Location:** `LabHubCore/Tests/LabHubCoreTests/Fakes.swift:18`, `:45`, `:88`, `:131` (the four fakes), same lines now
- **What:** Each stores only a `let` `OSAllocatedUnfairLock<State>`, which is already `Sendable` when `State` is. `@unchecked` may be unneeded, and it hides future unsafe properties from the compiler.
- **Why:** Prefer checked `Sendable` under Swift 6 concurrency.
- **Fix:** Drop `@unchecked`, keeping it only where the compiler objects.

#### Layer 1, S4 (nit)

- **Location:** `LabHubCore/Sources/LabHubCore/Refresher.swift:108-161` (`refresh(trigger:at:)`). Now `:119-172`
- **What:** About 60 lines with three levels of nesting, repeating the `"refresh (<trigger>): "` log prefix in eight messages.
- **Why:** Duplicated code (judgement call).
- **Fix:** Add a small helper that prepends the prefix, and move the status switch into a private method.

#### Layer 1, S5 (nit)

- **Location:** `LabHubCore/Sources/LabHubCore/URLSessionFeedTransport.swift:38`, `:60`; `LabHubCore/Sources/LabHubCore/AppGroupFeedCache.swift:42`, `:57`; `LabHubCore/Sources/LabHubCore/Refresher.swift:116`, `:119`, `:129`, `:170`. Now `LabHubCore/Sources/LabHubCore/URLSessionFeedTransport.swift:85`, `:110`; `LabHubCore/Sources/LabHubCore/AppGroupFeedCache.swift:42`, `:57`; `LabHubCore/Sources/LabHubCore/Refresher.swift:127`, `:130`, `:139`, `:181`
- **What:** Each fetch logs status, byte count, ETag and expiry twice. Cache load and save are also logged twice.
- **Why:** Duplicated code (judgement call). Nothing sensitive is logged.
- **Fix:** Keep the detailed line in the transport and cache, and have the Refresher log only its decision.

#### Layer 1, S6 (nit)

- **Location:** `LabHubCore/Sources/LabHubCore/KeychainTokenStore.swift:20-22` (`service`), `:99-105` (`delete()`), same lines now
- **What:** `service` is public while `account` and `accessGroup` are private. `delete()` is public, is not in `TokenStore`, and only tests use it.
- **Why:** Unneeded and inconsistent public surface.
- **Fix:** Make `service` private or internal, and make `delete()` internal unless the app needs it.

## Other issues found in the run

### Open

| Issue | What it affects | Next step |
|---|---|---|
| Implementer worktrees start from `origin/main` (`3bfb796`), 14 commits behind local `main` | Each Layer 1 implementer began without Layer 0's code and had to reset itself | Push `main`, or keep telling implementers to reset to the base commit |
| No `docs/agents/standards.md` | Standards reviews have no standards file | Created by the first `rule` tag |
| The Spec fixes were not re-reviewed | `9de6331` and vault `eaafded` and `e1684a3` have only passing tests behind them | Include them in the Layer 2 review if wanted |
| APNs sign-in token reuse holds only within one run. ES256 signatures differ on each signing, so separate runs get different tokens even in the same 20-minute slot, which the Layer 0 P3 suggestion assumed they would not | #20's feed-changed push could send a second token close to a tick's. Apple's refresh limit was not checked against its documentation | Settle in #20 |
| Whether a push-to-start works with no alert is unconfirmed | Live Activity start | Check on the phone (#23) |
| The Keychain shared-group path cannot run in unsigned tests | The widget reading the token | Check on the phone (#23) |
| The 7-hour restart is tried only once | The Live Activity can end mid-day | Needs the app to report a new start time (#19) |
| The device token is written into `curl`'s config unchecked (Layer 0 S2, left) | An unexpected value in the token variable could add `curl` settings | Revisit if anything but the app will write it |
| "Live Activity tick" workflow is disabled | No Live Activity pushes | Turn on after setup (#13) |
| The vault's auto-backup pushes anything in the vault within minutes; `eaafded` is already on its `origin/main` | Half-done vault work goes live | Keep vault edits complete and tested before leaving them |

### Carry into later tickets

- #17 and #18: a clock tick with nothing cached gives no refresh problem, so the app must keep the last one.
- #18: build the transport with `URLSessionFeedTransport(tokenStore:)`. `RefreshProblem` and `TokenSync.Result` have new cases, and `WidgetTimeline.entries` takes `limit:`.

### Outside a ticket's owned files

- #11 added `Scripts/test_sanitize_feed.py` (kept, Layer 0 P6).
- #12 edited the vault's `.gitignore` to ignore `__pycache__`.

### Resolved or worked around

- The Layer 1 S1 fix left the `FeedRequest` doc comment naming an initializer that does not exist (`init(token:...)`). Found when S1 and S2 were re-checked on 2026-11-30; comment corrected. S1 and S2 are otherwise confirmed fixed (253 tests pass). `init(url:headers:)` still builds its own request, for tests and other feeds only.
- The tick workflow failed 5 runs on an import bug before this run; fixed in vault `005485b`.
- `CODEBASE.md` listed the wrong Swift tools version and iOS platform; corrected.
- `ORCHESTRATION.md` still showed Layer 0 as unreviewed and Layer 1 as running; corrected.
- A hook requires a fresh read before every edit, so parallel edits to `CODEBASE.md` failed; redone as one write and noted there.
- `python3 -I -m unittest test_x` fails in the vault scripts folder; use `unittest discover`.
- The auto mode safety check returned no verdict once when starting a reviewer; the retry worked.
- Several assistant replies were cut off mid-stream and resumed.

## Layer 1: full reports

Both reviewers looked at `d19e592..c7a6918`, before the Spec fixes. The text is theirs; only absolute paths are shortened to repo-relative ones, and on 2026-12-04 each Location line was replaced with exact line numbers at `c7a6918`. For each finding's status now, see the tables above.

### Layer 1 Standards report

Axis run: Standards only. I read the diff `d19e592...HEAD` (6 sources, 6 test files), `Contracts.swift` and `Logging.swift`. I checked them against CLAUDE.md, CODEBASE.md, the ADRs and the batch rules in ORCHESTRATION.md: contract is add-only, every piece logs under its category, and nothing logs a token or plan text. There is no `docs/agents/standards.md`, so the Fowler smell baseline applies. `cd LabHubCore && swift test` passes (237 tests, 35 suites).

Checked and clean:
- **Contract:** no edits to `Contracts.swift`. The only addition is the `RefreshTrigger.fetchesFeed` extension, which sits in `Refresher.swift`.
- **Logging categories:** all five new pieces log under a category. The Keychain store and TokenSync use `config`, which the file headers justify because there is no keychain category.
- **Tokens and plan text:** nothing logs a token or plan text. Errors are logged by type or code only. TokenSync logs a token's length and known prefix, which `Logging.swift` rule 2 allows. The tests use placeholder tokens and text, and some assert that no log line contains them.
- **Public repo (ADR 0004):** no secrets or personal text in the new files.

Summary: 6 Standards findings (2 should-fix, 4 nit). The worst is S1, a duplicated and unused request builder in `Refresher.swift` whose comment describes a design the code doesn't follow. S2, which drops the token expiry on 304 responses, is a close second.

- **ID:** S1
  - **Axis:** Standards
  - **Severity:** should-fix
  - **Location:** LabHubCore/Sources/LabHubCore/Refresher.swift:12-40 (`FeedRequest`), against LabHubCore/Sources/LabHubCore/URLSessionFeedTransport.swift:31-36
  - **What:** `FeedRequest.urlRequest(token:etag:)` builds the GET request (URL, Accept header, bearer token, If-None-Match, cache policy). `URLSessionFeedTransport.fetch` builds the same request again from a `url` and a `headers` dictionary. Nothing in production code calls `FeedRequest`; only `FeedRequestTests` do. The `FeedRequest` doc comment says "the real transport builds its `URLRequest` here", but the transport doesn't. The two builders can drift apart, and the tested one isn't the one that runs. `FeedRequest.url` also force-unwraps `parts.url!`.
  - **Why:** Smell baseline, Duplicated Code and Speculative Generality (judgement call). The comment is also wrong against the code, which is a documentation-accuracy standard.
  - **Fix:** Pick one owner. Either give `URLSessionFeedTransport` a `token`-based init that calls `FeedRequest.urlRequest`, or delete `FeedRequest` and move its constants and tests next to the transport. Correct the doc comment either way. If it stays, make `url` return `URL?` or add a comment saying the force-unwrap is safe on constants.

- **ID:** S2
  - **Axis:** Standards
  - **Severity:** should-fix
  - **Location:** LabHubCore/Sources/LabHubCore/URLSessionFeedTransport.swift:55-59 (the `tokenExpiry: ok ? expiry : nil` mapping, at :58)
  - **What:** The token expiry is kept only for 2xx responses. A 304 is the usual answer to a conditional refresh, and 401 and 403 are exactly when the expiry matters. Both come back with `tokenExpiry == nil`, so `RefreshOutcome.tokenExpiry` is almost always `nil` after the first fetch. The `FeedResponse` contract says "when the response said". `Refresher` also reads the field on every response. The test "a 304 and an HTTP error come back as responses with no body" doesn't assert the expiry, so the gap isn't tested.
  - **Why:** Correctness against the documented contract in `Contracts.swift` (`FeedResponse.tokenExpiry`) and the `RefreshOutcome.tokenExpiry` doc, which reads the last response's header. Not tied to a single ticket line, so the Spec axis may cover it too.
  - **Fix:** Always pass `expiry` through. Keep `body` and `etag` as `nil` for non-2xx, or for 304 only. Add a test that a 304 carrying the header maps the expiry.

- **ID:** S3
  - **Axis:** Standards
  - **Severity:** nit
  - **Location:** LabHubCore/Sources/LabHubCore/WidgetTimeline.swift:67-68 (`kept = Array(all.suffix(limit))`), parameter at :37, static at :22
  - **What:** The cap drops the oldest entries first, as ticket #16 asks. The entry at `now` is the oldest, so it is the first one dropped. A capped schedule then starts in the future and nothing covers the present. The default cap of 60 makes that unlikely for one day of blocks. A caller passing a small `maxEntries` would hit it. The parameter name also shadows the static `maxEntries`.
  - **Why:** Judgement call: a defensive-design and naming-clarity concern, not a documented standard.
  - **Fix:** Keep the `now` entry and drop from the middle or the far future. If "oldest first" is meant literally, say in the doc comment that a capped schedule may not cover `now`. Rename the parameter to `limit` or `cap`.

- **ID:** S4
  - **Axis:** Standards
  - **Severity:** nit
  - **Location:** LabHubCore/Sources/LabHubCore/Refresher.swift:108-161 (`refresh(trigger:at:)`)
  - **What:** The method is about 60 lines with three levels of nesting. It repeats the log prefix `"refresh (\(trigger.rawValue)): "` in eight messages and builds each message by hand.
  - **Why:** Smell baseline, Duplicated Code (judgement call).
  - **Fix:** Add a small local `note` or `fail` helper that prepends the prefix. Move the status switch into a private `interpret(response:...)` method.

- **ID:** S5
  - **Axis:** Standards
  - **Severity:** nit
  - **Location:** LabHubCore/Sources/LabHubCore/URLSessionFeedTransport.swift:38, :60 and LabHubCore/Sources/LabHubCore/AppGroupFeedCache.swift:42, :57, with LabHubCore/Sources/LabHubCore/Refresher.swift:116, :119, :129, :170
  - **What:** Each fetch logs status, byte count, ETag and expiry twice, once in the transport and once in `Refresher`. Cache load and save are also logged in both the cache and `Refresher`. The lines add noise under `network` and `cache`, and they will drift apart.
  - **Why:** Smell baseline, Duplicated Code (judgement call). Nothing sensitive is logged, so the logging rules are met.
  - **Fix:** Keep the detailed line in the component that has the facts (transport and cache). Have `Refresher` log only the decision it made.

- **ID:** S6
  - **Axis:** Standards
  - **Severity:** nit
  - **Location:** LabHubCore/Sources/LabHubCore/KeychainTokenStore.swift:20-22 and :99-105
  - **What:** `service` is `public let` while `account` and `accessGroup` are `private`. `delete()` is public API but is not in `TokenStore`, and its doc says only the tests use it. `itemCount()` is already internal.
  - **Why:** Smell baseline, Speculative Generality. It also makes the public surface inconsistent.
  - **Fix:** Make `service` private, or keep it internal for the tests, since the tests use `@testable import`. Make `delete()` internal unless the app needs it.

Codebase corrections: none found. The CODEBASE.md entries I used matched the code.
Codebase gaps: CODEBASE.md did not say who calls `FeedRequest` or whether `URLSessionFeedTransport` is meant to use it, so I grepped for usages. I also grepped for the `AppConfig.tokenPrefixes` definition.

### Layer 1 Spec report

Spec: GitHub issue #8, via tickets #14, #15 and #16. I ran `swift test` and it passes (237 tests in 35 suites). I mapped every acceptance criterion to code and tests. All are met on the literal wording. The findings below are mismatches between layers, gaps the criteria don't pin down, and judgement calls.

**Summary: 7 Spec findings (0 must-fix, 4 should-fix, 3 nit). Worst: P1, the real transport drops the token expiry header on 304 and error responses, which is the common case.**

- **ID:** P1
  - **Axis:** Spec
  - **Severity:** should-fix
  - **Location:** LabHubCore/Sources/LabHubCore/URLSessionFeedTransport.swift:57-58 (the `ok ? ... : nil` mapping of `etag` and `tokenExpiry`)
  - **What:** The transport sets `tokenExpiry` only for 2xx responses. `RefresherTokenExpiryTests` ("returned from a 304 too", "and from an error response") expect the Refresher to return the expiry from a 304 and from errors, using a fake transport that supplies it. `transportReturnsHTTPErrorsAsResponses` asserts the real transport gives `nil` for 304, 401, 403, 404 and 500. Once the app and widget are wired up, most polls will be conditional and come back 304. So the expiry would almost never reach the Refresher, although both tickets' tests suggest it should. The `body` and `etag` choice is fine. Only the expiry is the problem.
  - **Why:** #14 "Token expiry header is read and returned". #15 "maps status, body, ETag and the token expiry header". Story 12 and the "no warning UI in this slice" note both assume the expiry is available.
  - **Fix:** Map `tokenExpiry` from the header on every HTTP response. Keep `body` and `etag` 2xx-only, or ETag on 304 too. Change the transport test for 304 and the error statuses to assert the expiry comes through when the header is present.

- **ID:** P2
  - **Axis:** Spec
  - **Severity:** should-fix
  - **Location:** LabHubCore/Sources/LabHubCore/Refresher.swift:14-40 (`FeedRequest`) and LabHubCore/Sources/LabHubCore/URLSessionFeedTransport.swift:23-36
  - **What:** The transport is not wired to `FeedRequest`. Nothing in production code calls `FeedRequest.urlRequest`. The #14 criterion "Request: GET `repos/.../contents/feed.json?ref=feed`, raw media type, bearer token, `If-None-Match`" is therefore tested only on a helper nobody uses. The real request is whatever URL and headers the caller later passes to `URLSessionFeedTransport(url:headers:)`. The transport also rebuilds the cache policy and `If-None-Match` itself, which duplicates `FeedRequest`. It takes the token inside a fixed `headers` dictionary at construction, but the token store is async. A token that is replaced mid-process, or a widget that reads the Keychain late, needs a new transport.
  - **Why:** #14 request criterion, plus story 4 and story 15 (the real fetch path). It doesn't break either ticket on its own, because #15's criterion is "sends the headers it is given". The gap only matters when #18 wires the pieces together.
  - **Fix:** Close it in #18, or add one now. The simplest change is an additive `URLSessionFeedTransport.init(token:...)` or `init(baseRequest:)` that builds from `FeedRequest.urlRequest(token:etag:)`. Then add a test that runs the real transport against the stub URL protocol and checks the full request shape. If it is left for #18, record it in the #18 ticket so it isn't missed.

- **ID:** P3
  - **Axis:** Spec
  - **Severity:** should-fix
  - **Location:** LabHubCore/Sources/LabHubCore/Refresher.swift:110-154 (problem only set inside the fetch branch) and :180-192 (`moment(fresh:cached:problem:at:)`)
  - **What:** `problem` stays `nil` in two cases that still give `.cantRefresh`:
    - A `clockTick` with no cache. The doc comment says there is "no reason to report" when no fetch was made.
    - A successful 200 for a stale feed with no current or future block.
    If the app takes each outcome literally, Can't refresh shows with no one-line reason on every minute tick. It shows the reason only on the tick right after a fetch, and only if the app keeps it from earlier. The enum has no case for "stale feed", and the criterion lists only four problems.
  - **Why:** #14 "No usable feed → Can't refresh with a refresh problem: token rejected, not found, network failure, unreadable feed". CONTEXT.md, Can't refresh: "The app shows it with a one-line refresh problem saying why". Story 10.
  - **Fix:** Decide and document it. Either the app holds the last problem across clock ticks, which belongs in #17/#18 and should be said in the ticket. Or the Refresher keeps the last problem. If it is the first, add a comment and a ticket note. Also decide the wording for the stale-feed case. A new `RefreshProblem` case could be added to the contract, since adding is allowed.

- **ID:** P4
  - **Axis:** Spec
  - **Severity:** should-fix
  - **Location:** LabHubCore/Sources/LabHubCore/TokenSync.swift:24-26 (only `isEmpty` is guarded)
  - **What:** Only an empty bundled token is skipped. A non-empty placeholder or malformed value from the secrets file differs from the stored token, so it would overwrite a valid Keychain token. That silently breaks the widget, which reads only the Keychain copy. `AppConfig.validate` already knows placeholder and malformed values and treats them as config problems.
  - **Why:** Story 12 and the #8 line "A missing or placeholder secrets value is a config problem". #14's literal rule "bundled token differs → replaced" is met, so this is a gap in the criteria rather than a breach.
  - **Fix:** Treat a bundled token that `AppConfig` flags as placeholder or malformed like the empty case. Return `.noBundledToken`, or a new result case, and add a test.

- **ID:** P5
  - **Axis:** Spec
  - **Severity:** nit
  - **Location:** LabHubCore/Sources/LabHubCore/KeychainTokenStore.swift:37-49 (`identity`) and LabHubCore/Tests/LabHubCoreTests/KeychainTokenStoreTests.swift:13
  - **What:** The tests run with `accessGroup: nil`, so the shared-group path is never exercised. That path sets `kSecAttrAccessGroup` and `kSecUseDataProtectionKeychain`. It needs an entitlement that an unsigned `swift test` lacks. The #15 criterion "in the given group" is met only on trust. The implementer's choice is reasonable, and the #8 phone test 5 covers the group end to end.
  - **Why:** #15 "reads, writes and replaces one item in the given group". ADR 0001, the shared Keychain access group.
  - **Fix:** Say in CODEBASE.md (Gotchas) and the #15 report that the group path is unverified until phone test 5. Optionally make `identity` internal and test that its attribute dictionary carries the group.

- **ID:** P6
  - **Axis:** Spec
  - **Severity:** nit
  - **Location:** LabHubCore/Sources/LabHubCore/Refresher.swift:137-138 (the 304 branch) and :159 (the `cacheAge:` line)
  - **What:** A 304 leaves `fetchedAt` unchanged, so `cacheAge` keeps growing even though the server just confirmed the cache is current. Story 3 ("the cached feed's age") would show "3 hours old" for a feed that was validated a minute ago. This follows the contract ("fetchedAt: when the phone fetched it") and was a deliberate choice. It is not wrong against the criteria.
  - **Why:** Story 3 and the Cached feed definition in CONTEXT.md.
  - **Fix:** Leave it, but name it in the code comment or CODEBASE.md as "age since the body last changed". If the display should show the last check, a later ticket can add a `lastCheckedAt`. The contract currently only allows adding fields.

- **ID:** P7
  - **Axis:** Spec
  - **Severity:** nit
  - **Location:** LabHubCore/Sources/LabHubCore/WidgetTimeline.swift:67-68 (`all.suffix(limit)`)
  - **What:** "Oldest dropped first" can drop the `now` entry in an over-long feed. The timeline then has no entry for the current instant, and the widget has nothing correct to show until the first kept entry. It meets #16 literally and is tested. With the default 60 and the fixtures it cannot happen. The tests "the list is capped at 60 entries by default" and "a small cap keeps only the newest entries" confirm the behaviour.
  - **Why:** #16 "The list is capped (oldest dropped first) and the cap is tested", against the #8 requirement that the lock screen is correct now.
  - **Fix:** Either accept it, or keep the `now` entry pinned and drop the oldest of the rest. If pinned, say so in the doc comment and add a test.

Also noted but not worth its own ID: `KeychainTokenStore.delete()` is `public` though only tests use it, and it is not in `TokenStore`. It could be internal, like `itemCount()`.

Checked and fine (all with passing tests):
- #14 triggers. Only `clockTick` skips the fetch.
- Request shape in `FeedRequest`: path, `ref=feed`, raw media type, bearer token, conditional header.
- A 304 keeps the cache and the cached ETag.
- Save only when the response decodes. An unreadable response leaves the cache alone (story 9).
- Problem mapping: 401 and 403, 404, network failure, unreadable feed, other status, and a 304 with nothing cached.
- No token or plan text in problems or logs, checked with the log recorder.
- Token sync: replaced, saved, unchanged (no write), and no token value in the logs, only set, length and prefix.
- #15 transport maps status, body, ETag and expiry, and returns HTTP errors as responses. Stub URL protocol only.
- #15 cache: atomic write, round trip, a missing or corrupt file is no cache.
- #15 Keychain: read, write, replace one item, test-only service and cleanup.
- #16 entries (now, future starts and ends, stale instant), one entry for back-to-back blocks, past midnight, no feed or undecodable bytes gives one Can't refresh entry, and the cap.
- The stale entry sits at `generated_at + 26 h + 1 s`. That is correct, because `isStale` uses `>`, and a test checks it.

Codebase corrections: none found. The CODEBASE.md entries that exist were not wrong.
Codebase gaps: CODEBASE.md has no entries for this layer's modules (Refresher and `FeedRequest`, TokenSync, URLSessionFeedTransport, AppGroupFeedCache, KeychainTokenStore, WidgetTimeline). I had to read the sources and tests directly. The working-tree edit to CODEBASE.md is one line and does not cover them. It should also record the unexercised Keychain group path (P5) and the transport and `FeedRequest` wiring gap (P2).

## Sources

The review log is in `.scratch/lock-screen-slice/ORCHESTRATION.md`.
