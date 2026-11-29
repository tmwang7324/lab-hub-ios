# Orchestration: lock-screen-slice

Spec: #8 (tickets #9–#23)
Batch start SHA: <set at B1>
Status: planned

## Rules for this batch

- **Contract can grow, never break.** A ticket may add to the shared contract (#9: a protocol method, a trigger, a field), but only if it lists the addition in its report and the layer review checks it. Changing or removing anything existing needs its own small contract ticket, placed before the layer that needs it.
- **Vault tickets** (#11, #12, #20) change `tmwang7324/Obsidian-Notes`, which isn't in this repo's worktrees. The orchestrator builds them in the main session, one at a time, with the same Standards and Spec review as the others. #11 also changes this repo's `Scripts/sanitize_feed.py` and `FixtureLeakTests.swift`.
- **Human tickets** (#13, #23) aren't given to implementers. The orchestrator writes #13's guided script with the `wizard` skill, and the user runs it. #23 runs on the user's iPhone.
- **Logging:** every new piece logs under its category (`network`, `cache`, `push`, `activity`, `widget`) and never logs plan text or a token. Each review checks this.

## Layers

### Layer 0 (fixed point: )
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #9 Contract: app-core protocols, Live Activity state, stand-ins | `LabHubCore/Package.swift`, `Sources/LabHubCore/Logging.swift`, `Sources/LabHubCore/Contracts.swift`, `Tests/LabHubCoreTests/ContractsTests.swift`, `Tests/LabHubCoreTests/Fakes.swift` | none | todo |
| #10 Moment names its block | `Sources/LabHubCore/Moment.swift`, `Sources/labhub-moment/main.swift`, `Tests/LabHubCoreTests/{MomentTests,IntegrationTests,DiagnosticsTests,EndToEndTests}.swift` | none | todo |
| #11 Vault: `[private]` in the feed; sanitizer learns `private` | vault `.github/scripts/build_feed.py` and its tests; `Scripts/sanitize_feed.py`, `Tests/LabHubCoreTests/FixtureLeakTests.swift` | none | todo (main session) |
| #12 Vault: scheduled Action | vault `.github/scripts/{live_activity_tick,apns}.py` and their tests, `.github/workflows/live-activity-tick.yml` | none | todo (main session) |
| #13 Setup wizard (human) | `Scripts/setup-wizard.sh` | none | todo (human) |

### Layer 1 (fixed point: )
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #14 App core: fetch, cached feed, refresh problems | `Sources/LabHubCore/{Refresher,TokenSync}.swift` and their tests | #9, #10 | todo |
| #15 Real network, App Group cache, Keychain | `Sources/LabHubCore/{URLSessionFeedTransport,AppGroupFeedCache,KeychainTokenStore}.swift` and their tests | #9 | todo |
| #16 Widget schedule | `Sources/LabHubCore/WidgetTimeline.swift` and its test | #10 | todo |

### Layer 2 (fixed point: )
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #17 Live Activity decisions | `Sources/LabHubCore/LiveActivityPlan.swift` and its test; additive edits to `Refresher.swift` | #14 | todo |
| #18 Xcode project and app screen | `project.yml`, `App/**`, `Widget/**` (stubs), `Shared/**` (empty), `.gitignore` | #14, #15 | todo |
| #20 Vault: feed-changed push | vault `.github/workflows/feed.yml`, `.github/scripts/feed_changed_push.py` and its test | #12 | todo (main session) |

### Layer 3 (fixed point: )
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #19 Push tokens: register, show, refetch on push | `Sources/LabHubCore/PushTokenRegistrar.swift` and its test, `App/Push/**`, `App/Config/PushTokensSection.swift` | #12, #14, #18 | todo |
| #21 Lock screen widgets | `Widget/Widgets/**` | #16, #18 | todo |
| #22 Live Activity with buttons | `Widget/LiveActivity/**`, `App/LiveActivity/**`, `Shared/Intents/**` | #17, #18 | todo |

### Layer 4 (fixed point: )
| Ticket | Owns | Blocked by | Status |
|---|---|---|---|
| #23 On-phone checks (human) | `README.md` (findings) | #13, #19, #20, #21, #22 | todo (human) |

Paths without a prefix are under `LabHubCore/`.

## Review log
