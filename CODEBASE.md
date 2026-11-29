# Codebase map

## Commands
- Test (all, 134 tests in 15 suites as of 2026-11-29): `cd LabHubCore && swift test`
- Run the resolver: `cd LabHubCore && swift run labhub-moment Tests/LabHubCoreTests/Fixtures/feed-2026-11-20.json --at 2026-11-20T10:00:00-05:00` (`--quiet` hides the log; exit 0 answered, 1 bad feed, 2 bad arguments)
- Also log to stderr: `LABHUB_LOG_STDERR=1`
- Sanitize a real feed into a fixture: `python3 -I Scripts/sanitize_feed.py real-feed.json > LabHubCore/Tests/LabHubCoreTests/Fixtures/feed-YYYY-MM-DD.json`

## Modules (`LabHubCore/`, swift-tools 6.0, platforms iOS 17 and macOS 14)
- `Sources/LabHubCore/Feed.swift`: `Feed`, `Plan`, `Block`, `Block.Wire`; `Feed.decode(_:log:)`, `Feed.isStale(at:)`, `Feed.staleAfter` (26 h). All internal, not public.
- `Sources/LabHubCore/Moment.swift`: `Moment.resolve(feedData:at:log:)` is the public entry point. Private rule: `displayText(for:)` only. Cases carry text, times and `isStale`; no priority, block id or next block during a break.
- `Sources/LabHubCore/AppConfig.swift`: `AppConfig.validate(_:log:)`, `AppConfig.parseXCConfig(_:)`, `AppConfig.Key` (5 keys, all required).
- `Sources/LabHubCore/Logging.swift`: `LabHubLog`, `LogSink`, `LogCategory` (`network` and `push` unused so far; no `widget` yet), subsystem `com.labhub.core`.
- `Sources/labhub-moment/main.swift`: CLI over `Moment.resolve`; switches over every `Moment` case, so a new case breaks it.

## Test helpers (`LabHubCore/Tests/LabHubCoreTests/`)
- `Fixture.swift`: `Fixture.data(_:)`, `Fixture.mutated/edited/mutatedDays/mutatedBlocks/mutatedBlock/mutatedFirstBlock`, `Fixture.withPrivateBlock(_:id:)`, `ny("2026-11-20 10:00")`
- `LogRecorder.swift`: `LogRecorder().log`, `.messages(level, category)`
- `Fixtures/`: `feed-2026-11-10.json` (past midnight, overlap, mixed statuses), `feed-2026-11-20.json`, `feed-2026-11-23.json`
- `FixtureLeakTests.swift` checks fixtures hold only placeholder text; `DiagnosticsTests.swift` checks logs never hold plan text.

## Outside the package
- `Config/Secrets.example.xcconfig` → copy to `Config/Secrets.xcconfig`
- No `project.yml`, app target or widget target yet.
- Feed generator: vault repo `tmwang7324/Obsidian-Notes`, `.github/scripts/build_feed.py` and `.github/workflows/feed.yml`; output is `feed.json` on its `feed` branch.

## Gotchas
- A guardrail hook needs `Tests/LabHubCoreTests/XTests.swift` to exist and be non-empty before `Sources/LabHubCore/X.swift` can be written.
- This repo is public (ADR 0004): no real plan text, ids or tokens in any commit.
- `.gitignore` ignores only the root `Config/Secrets.xcconfig`, not a copy elsewhere.
- `Scripts/sanitize_feed.py` `KNOWN_BLOCK_KEYS` has no `private`, so it stops on a feed that writes it.
- `build_feed.py` writes no `private` field yet; the decoder defaults it to `false`.
- `xcodegen` is not installed (checked 2026-11-29). Installed SDKs: iOS 27.2 device and simulator.
