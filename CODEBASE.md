# Codebase map

## Commands
- Test (all, 156 tests in 20 suites as of 2026-11-30): `cd LabHubCore && swift test`
- Vault tests (58 as of 2026-11-30): `cd <vault>/.github/scripts && python3 -I -m unittest discover -s .`
- Run the resolver: `cd LabHubCore && swift run labhub-moment Tests/LabHubCoreTests/Fixtures/feed-2026-11-20.json --at 2026-11-20T10:00:00-05:00` (`--quiet` hides the log; exit 0 answered, 1 bad feed, 2 bad arguments)
- Also log to stderr: `LABHUB_LOG_STDERR=1`
- Sanitize a real feed into a fixture: `python3 -I Scripts/sanitize_feed.py real-feed.json > LabHubCore/Tests/LabHubCoreTests/Fixtures/feed-YYYY-MM-DD.json` (tests: `Scripts/test_sanitize_feed.py`)

## Modules (`LabHubCore/`, swift-tools 6.0, platforms iOS 17 and macOS 14)
- `Sources/LabHubCore/Feed.swift`: `Feed`, `Plan`, `Block`, `Block.Wire`; `Feed.decode(_:log:)`, `Feed.isStale(at:)`, `Feed.staleAfter` (26 h). All internal, not public.
- `Sources/LabHubCore/Moment.swift`: `Moment.resolve(feedData:at:log:)` is the public entry point. Private rule: `displayText(for:)` only. `inBlock`/`inBreak`/`waiting` carry `text, blockID, start, end, isStale` (`waiting` names the next block); `nothingLeft` and `cantRefresh` carry nothing.
- `Sources/LabHubCore/Contracts.swift`: the shared contract, **add only** (see its header comment). `FeedTransport.fetch(etag:)` (an HTTP error is a `FeedResponse`; only a network failure throws), `FeedResponse{status, body, etag, tokenExpiry}`, `FeedStore.load/save`, `CachedFeed{body, fetchedAt, etag}`, `TokenStore.read/write`, `LiveActivityController`, `LiveActivityStatus`, `LiveActivityContentState` (JSON keys `block_id,start,end,kind,phase`; dates always ISO 8601 text), `RefreshTrigger` (6 cases, snake_case raw values).
- `Sources/LabHubCore/AppConfig.swift`: `AppConfig.validate(_:log:)`, `AppConfig.parseXCConfig(_:)`, `AppConfig.Key` (5 keys, all required).
- `Sources/LabHubCore/Logging.swift`: `LabHubLog`, `LogSink`, `LogCategory` (`feed moment config network push cache activity widget`), subsystem `com.labhub.core`.
- `Sources/labhub-moment/main.swift`: CLI over `Moment.resolve`; switches over every `Moment` case, so a new case breaks it.

## Test helpers (`LabHubCore/Tests/LabHubCoreTests/`)
- `Fixture.swift`: `Fixture.data(_:)`, `Fixture.mutated/edited/mutatedDays/mutatedBlocks/mutatedBlock/mutatedFirstBlock`, `Fixture.withPrivateBlock(_:id:)`, `ny("2026-11-20 10:00")`
- `LogRecorder.swift`: `LogRecorder().log`, `.messages(level, category)`
- `Fakes.swift` (add only): `FakeFeedTransport(script:)`, `.enqueue(...)`, `.requestedETags` (an empty script throws `FakeError.scriptExhausted`); `FakeFeedStore`, `FakeTokenStore`, `FakeLiveActivityController`, each records `calls` and has `reset()`; `FakeError` = `offline diskFull keychainLocked activityRefused scriptExhausted`. Locked with `OSAllocatedUnfairLock`.
- `Fixtures/`: `feed-2026-11-10.json` (past midnight, overlap, mixed statuses), `feed-2026-11-20.json`, `feed-2026-11-23.json`, `block-choice-cases.json` (an identical copy of the vault's file; `BlockChoiceCasesTests` checks `Moment` against it)
- `FixtureLeakTests.swift` checks fixtures hold only placeholder text; `DiagnosticsTests.swift` checks logs never hold plan text.

## Outside the package
- `Config/Secrets.example.xcconfig` → copy to `Config/Secrets.xcconfig`
- No `project.yml`, app target or widget target yet.
- Feed generator: vault repo `tmwang7324/Obsidian-Notes`, `.github/scripts/build_feed.py` and `.github/workflows/feed.yml`; output is `feed.json` on its `feed` branch. `[private]` task prefix → `"private": true`.
- Live Activity tick: vault `.github/scripts/{live_activity_tick,apns}.py`, `.github/workflows/live-activity-tick.yml`. **Disabled** until setup #13; turn on with `gh workflow enable "Live Activity tick" -R tmwang7324/Obsidian-Notes`. `LA_PHONE_STATE` = `{activity: running|none|dismissed|unknown, started_at, swipe_reportable}`. The push-to-start attributes type is `LabHubActivityAttributes` (the widget's type must match).

## Gotchas
- A guardrail hook needs `Tests/LabHubCoreTests/XTests.swift` to exist and be non-empty before `Sources/LabHubCore/X.swift` can be written.
- This repo is public (ADR 0004): no real plan text, ids or tokens in any commit.
- `.gitignore` ignores only the root `Config/Secrets.xcconfig`, not a copy elsewhere.
- The decoder defaults a missing `private` to `false`.
- The vault's Obsidian git backup commits and pushes anything in the vault, half-done work included, within minutes.
- `xcodegen` is not installed (checked 2026-11-29). Installed SDKs: iOS 27.2 device and simulator.
