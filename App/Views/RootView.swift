// The one screen: the Moment, today's timeline, the deadlines, the Config section and the cached feed's age and location.
// Pull to refresh calls `refresh`. Nothing here ever shows the token.

import LabHubCore
import SwiftUI

struct RootView: View {
    let state: ScreenState
    let refresh: () async -> Void
    /// Done on a block (the current card or a timeline row). Skip opens the what-happened form instead.
    var mark: (String, TapStatus) -> Void = { _, _ in }
    var openWhatHappened: (String) -> Void = { _ in }
    /// Done on a block the plan shows skipped: opens the what-happened form, which sends Done.
    var doneAfterSkip: (String) -> Void = { _ in }

    var body: some View {
        NavigationStack {
            List {
                Section("Now") {
                    if state.hasRefreshed {
                        MomentCard(moment: state.moment, problem: state.problem)
                        BlockButtonsView(moment: state.moment, marked: state.marked, timeline: state.timeline, mark: mark, openWhatHappened: openWhatHappened)
                        PendingTapsView(count: state.pendingEvents, problem: state.sendProblem, notice: state.notice)
                    } else {
                        ProgressView("Loading")
                    }
                }
                Section("Today") {
                    if state.hasRefreshed {
                        DayTimelineView(rows: state.timeline, marked: state.marked, mark: mark, skip: openWhatHappened,
                                        doneAfterSkip: doneAfterSkip)
                    } else {
                        ProgressView("Loading")
                    }
                }
                if state.hasRefreshed, let deadlines = state.deadlines {
                    Section("Deadlines") {
                        DeadlinesView(section: deadlines)
                    }
                }
                Section("Config") {
                    ForEach(state.config) { row in
                        LabeledContent(row.key.rawValue) {
                            Text(Self.status(row.issue))
                                .foregroundStyle(row.issue == nil ? .green : .red)
                        }
                    }
                }
                PushTokensSection(rows: PushTokenCenter.shared.rows)
                Section("Cached feed") {
                    LabeledContent("Age", value: Self.age(state.cacheAge))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Location").font(.subheadline)
                        Text(state.cachePath)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
            .navigationTitle("Lab Hub")
            .refreshable { await refresh() }
        }
    }

    private static func status(_ issue: AppConfig.Issue.Reason?) -> String {
        switch issue {
        case nil: "OK"
        case .missing: "Missing"
        case .placeholder: "Placeholder"
        case .malformed: "Malformed"
        }
    }

    private static func age(_ seconds: TimeInterval?) -> String {
        guard let seconds else { return "Nothing cached" }
        if seconds < 60 { return "Just now" }
        return Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated, maximumUnitCount: 2)) + " ago"
    }
}

// MARK: - Previews

#Preview("Screen, in a block") {
    RootView(
        state: ScreenState(
            moment: .inBlock(text: "Write the report", blockID: "2026-11-20#1",
                             start: Date(timeIntervalSince1970: 1_800_000_000),
                             end: Date(timeIntervalSince1970: 1_800_003_000)),
            problem: nil, cacheAge: 420, cachePath: "/private/var/mobile/Containers/Shared/AppGroup/ABC/feed-cache.json",
            config: ScreenState.configRows(from: []), hasRefreshed: true),
        refresh: {})
}

#Preview("Screen, config problems and can't refresh") {
    RootView(
        state: ScreenState(
            moment: .cantRefresh, problem: .tokenRejected, cacheAge: nil,
            cachePath: "/private/var/mobile/Containers/Shared/AppGroup/ABC/feed-cache.json",
            config: [
                ConfigRow(key: .appleTeamID, issue: nil),
                ConfigRow(key: .bundleID, issue: nil),
                ConfigRow(key: .appGroup, issue: .missing),
                ConfigRow(key: .keychainGroup, issue: .malformed),
                ConfigRow(key: .githubToken, issue: .placeholder),
            ],
            hasRefreshed: true),
        refresh: {})
}
