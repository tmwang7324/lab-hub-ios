# Codebase map

## Commands
- Test (322 tests in 45 suites as of 2026-12-06): `cd LabHubCore && swift test`
- Vault tests (81 as of 2026-12-07): `cd <vault>/.github/scripts && python3 -I -B -m unittest discover -s .`
- Generate the project and build unsigned: `xcodegen && xcodebuild -project LabHub.xcodeproj -scheme LabHub -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build` (requires `Config/Secrets.xcconfig`)
- Wizard syntax check: `bash -n Scripts/setup-wizard.sh`; the wizard itself requires human input.
- Run the resolver: `cd LabHubCore && swift run labhub-moment Tests/LabHubCoreTests/Fixtures/feed-2026-11-20.json --at 2026-11-20T10:00:00-05:00` (`--quiet` hides the log; exit 0 answered, 1 bad feed, 2 bad arguments)
- Also log to stderr: `LABHUB_LOG_STDERR=1`
- Sanitize a real feed into a fixture: `python3 -I Scripts/sanitize_feed.py real-feed.json > LabHubCore/Tests/LabHubCoreTests/Fixtures/feed-YYYY-MM-DD.json` (tests: `Scripts/test_sanitize_feed.py`)

## Modules (`LabHubCore/`, swift-tools 6.4, platforms iOS 27 and macOS 14)
- `Sources/LabHubCore/Feed.swift`: `Feed`, `Plan`, `Block`, `Block.Wire`; `Feed.decode(_:log:)`, `Feed.isStale(at:)`, `Feed.staleAfter` (26 h). All internal, not public.
- `Sources/LabHubCore/Moment.swift`: `Moment.resolve(feedData:at:log:)` is the public entry point. Private rule: `displayText(for:)` only. `inBlock`/`inBreak`/`waiting` carry `text, blockID, start, end, isStale` (`waiting` names the next block); `nothingLeft` and `cantRefresh` carry nothing.
- `Sources/LabHubCore/Contracts.swift`: the shared contract, **add only** (see its header comment). `FeedTransport.fetch(etag:)` (an HTTP error is a `FeedResponse`; only a network failure throws), `FeedResponse{status, body, etag, tokenExpiry}`, `FeedStore.load/save`, `CachedFeed{body, fetchedAt, etag}`, `TokenStore.read/write`, `LiveActivityController`, `LiveActivityStatus`, `LiveActivityContentState` (JSON keys `block_id,start,end,kind,phase`; dates always ISO 8601 text), `RefreshTrigger` (6 cases, snake_case raw values).
- `Sources/LabHubCore/AppConfig.swift`: `AppConfig.validate(_:log:)`, `AppConfig.parseXCConfig(_:)`, `AppConfig.Key` (5 keys, all required).
- `Sources/LabHubCore/Logging.swift`: `LabHubLog`, `LogSink`, `LogCategory` (`feed moment config network push cache activity widget`), subsystem `com.labhub.core`.
- `Sources/LabHubCore/Refresher.swift`: the app-core entry point. `Refresher.refresh(trigger:at:)` → `RefreshOutcome{moment, problem, cacheAge, tokenExpiry, liveActivity}`; the feed is decoded once per refresh (`resolution(...)` returns `(moment, feed)`); only `clockTick` skips the fetch (`RefreshTrigger.fetchesFeed`). Saves a 200 only if it decodes; 304 keeps the cache and its `fetchedAt` (so `cacheAge` = age since the body last changed). `RefreshProblem`: `tokenRejected notFound networkFailure unreadableFeed feedStale unexpectedResponse(status:)`, each with `.message`. A clock tick with nothing cached gives `.cantRefresh` with `problem == nil`: the app keeps the last problem. `FeedRequest.urlRequest(token:etag:)` is the one owner of the request shape.
- `Sources/LabHubCore/TokenSync.swift`: `TokenSync.sync(bundled:store:log:)` → `.replaced/.unchanged/.noBundledToken/.invalidBundledToken/.failed`; a placeholder or malformed bundled token (checked through `AppConfig.validate`) never overwrites the stored one. Logs under `config`: set, length, prefix only.
- `Sources/LabHubCore/URLSessionFeedTransport.swift`: production init is `URLSessionFeedTransport(tokenStore:)` or `(tokenProvider:)`; the token is read on every fetch and every request comes from `FeedRequest`. A nil/empty token returns a synthetic 401 without sending. `init(url:headers:)` is for tests and other feeds. Ephemeral session, `.reloadIgnoringLocalCacheData`. `tokenExpiry` mapped on every response; `body` 2xx only; ETag on 2xx and 304. `parseTokenExpiry` takes `yyyy-MM-dd HH:mm:ss UTC`, numeric offsets and ISO 8601.
- `Sources/LabHubCore/AppGroupFeedCache.swift`: `AppGroupFeedCache(directory:log:)`, one file `feed-cache.json` (body base64, `fetchedAt` as Double, etag), written `.atomic`. Missing or corrupt → `nil` (corrupt logs a warning); other read errors throw.
- `Sources/LabHubCore/KeychainTokenStore.swift`: `KeychainTokenStore(service:account:accessGroup:log:)`, one generic-password item, `kSecAttrAccessibleAfterFirstUnlock`; a non-nil group also sets `kSecUseDataProtectionKeychain`. Throws `KeychainError(status:)`. Logs under `config`.
- `Sources/LabHubCore/WidgetTimeline.swift`: `WidgetTimeline.entries(feedData:at:limit:log:)` → `[WidgetScheduleEntry{date, moment}]`: now, every future block start and end, and `generated_at + 26 h + 1 s` (because `isStale` uses `>`). Back-to-back blocks share one entry. No or undecodable feed → one `cantRefresh` entry. Capped at `WidgetTimeline.maxEntries` (60); the `now` entry is pinned and the oldest of the rest go first.
- `Sources/LabHubCore/LiveActivityPlan.swift`: `LiveActivityPlan` maps moments to content and resolves display text from the cached feed, including staleness and a fallback when a fetch is needed. `LiveActivityPlanner` decides starts and updates, tracks swipe suppression, holds work content through a gap, and returns `LiveActivityOutcome` and `LiveActivityPhoneState` for the vault. `Refresher` can invoke the planner and exposes `liveActivityText` and `RefreshOutcome.liveActivity`. `LiveActivityContentState.Kind.init(_: Block.Kind)` is the one Block-to-content kind mapping. `LiveActivityPlan.holdsWorkBlock(current:over:)` is the work-block-through-a-gap rule. The planner keeps no content of its own: `controller.status()` (`.active(current)`) is the only record of what the activity shows, so compare against that.
- `Sources/labhub-moment/main.swift`: CLI over `Moment.resolve`; switches over every `Moment` case, so a new case breaks it.

## Test helpers (`LabHubCore/Tests/LabHubCoreTests/`)
- `Fixture.swift`: `Fixture.data(_:)`, `Fixture.mutated/edited/mutatedDays/mutatedBlocks/mutatedBlock/mutatedFirstBlock`, `Fixture.withPrivateBlock(_:id:)`, `ny("2026-11-20 10:00")`
- `LogRecorder.swift`: `LogRecorder().log`, `.messages(level, category)`
- `Fakes.swift` (add only): `FakeFeedTransport(script:)`, `.enqueue(...)`, `.requestedETags` (an empty script throws `FakeError.scriptExhausted`); `FakeFeedStore`, `FakeTokenStore`, `FakeLiveActivityController`, each records `calls` and has `reset()`; `FakeError` = `offline diskFull keychainLocked activityRefused scriptExhausted`. Locked with `OSAllocatedUnfairLock`.
- `Fixtures/`: `feed-2026-11-10.json` (past midnight, overlap, mixed statuses), `feed-2026-11-20.json`, `feed-2026-11-23.json`, `block-choice-cases.json` (an identical copy of the vault's file; `BlockChoiceCasesTests` checks `Moment` against it)
- `URLSessionFeedTransportTests.swift`: `StubFeedURLProtocol.register { request in ... }` → `(url, session)` with a unique host per test (parallel-safe). For the token-based init (always `api.github.com`) use `StubFeedURLProtocol.registerRealHost(_:)`, inside a `.serialized` suite, re-registering in each test.
- `LabHubLog(sinks: [])` is a silent log, for resolving many instants without repeated lines.
- `FixtureLeakTests.swift` checks fixtures hold only placeholder text; `DiagnosticsTests.swift` checks logs never hold plan text.

## Outside the package
- `Config/Secrets.example.xcconfig` → copy to `Config/Secrets.xcconfig`
- `project.yml` generates the ignored `LabHub.xcodeproj`, app and widget targets; do not edit the generated project by hand. `App/` has the SwiftUI screen, app lifecycle and `AppModel`, which refreshes on launch, foreground, pull and minute ticks. `Widget/` contains placeholder widget and Live Activity implementations for #21 and #22. `Shared/` holds ActivityKit attributes and shared cache and Keychain setup.
- `Scripts/setup-wizard.sh` guides the human setup (#13); it has not been verified end to end. Its Copy step depends on #19.
- Feed generator: vault repo `tmwang7324/Obsidian-Notes`, `.github/scripts/build_feed.py` and `.github/workflows/feed.yml`; output is `feed.json` on its `feed` branch. `[private]` task prefix → `"private": true`. A task starting with `dinner`, `break`, `lunch` or `buffer` is a break (`BREAK_WORDS`, `build_feed.py:34`, prefix match, case ignored); "close" was removed 2026-12-07.
- Live Activity tick: vault `.github/scripts/{live_activity_tick,apns}.py`, `.github/workflows/live-activity-tick.yml`. **Disabled** until setup #13; turn on with `gh workflow enable "Live Activity tick" -R tmwang7324/Obsidian-Notes`. `LA_PHONE_STATE` = `{activity: running|none|dismissed|unknown, started_at, swipe_reportable}`; `started_at` needs a UTC offset or it is dropped (no 7 h restart); `dismissed` with `swipe_reportable` false counts as `none`; the restart is tried once. The push-to-start attributes type is `LabHubActivityAttributes` (the widget's type must match).
- Feed-changed push (#20): vault `.github/scripts/feed_changed_push.py` runs after publishing in `.github/workflows/feed.yml`. Push failures are best effort; cancellation between publishing and sending can still drop a push.

## Gotchas
- A guardrail hook needs `Tests/LabHubCoreTests/XTests.swift` to exist and be non-empty before `Sources/LabHubCore/X.swift` can be written.
- This repo is public (ADR 0004): no real plan text, ids or tokens in any commit.
- `.gitignore` ignores `Secrets.xcconfig` at any path.
- The decoder defaults a missing `private` to `false`.
- The vault's Obsidian git backup commits and pushes anything in the vault, half-done work included, within minutes.
- Worktree sub-agents branch from `origin/main`, not local `main`. If local `main` is ahead of origin, tell each implementer to `git reset --hard <base>` first (in sync at `3fa824d` on 2026-12-07).
- The Keychain shared-group path (`accessGroup` non-nil) can't run under unsigned `swift test` (`errSecMissingEntitlement`, -34018); tests use `accessGroup: nil`. The group path is first checked by on-phone test 5 (#23).
- The Edit hook needs a fresh Read of a file before every Edit, even right after one.
- `xcodegen` is installed (checked 2026-12-06). Installed SDKs include iOS 27.2 device and simulator.
