// Everything the one app screen shows, as plain values, so every view can be previewed without a model,
// a network or a Keychain.

import Foundation
import LabHubCore

/// One line of the Config section: a Secrets.xcconfig key and whether `AppConfig.validate` accepted it.
/// It never holds a value, so the token cannot reach the screen through it.
struct ConfigRow: Identifiable, Equatable {
    let key: AppConfig.Key
    /// `nil` when the value is usable.
    let issue: AppConfig.Issue.Reason?

    var id: String { key.rawValue }
}

struct ScreenState: Equatable {
    var moment: Moment
    /// The last refresh problem. A clock tick that finds none leaves it as it was (see `AppModel`).
    var problem: RefreshProblem?
    /// Seconds since the cached feed's body last changed; `nil` when nothing is cached.
    var cacheAge: TimeInterval?
    var cachePath: String
    var config: [ConfigRow]
    /// `false` until the first refresh has answered.
    var hasRefreshed: Bool
    /// Every block of today's plan, the current one marked (`DayTimeline.rows`); empty with no cached plan.
    var timeline: [TimelineRow] = []
    /// The deadlines section (`DeadlineList.section`); `nil` (hidden) with no cached feed.
    var deadlines: DeadlineSection?
    /// How many taps the Event queue still has to send (`EventQueue.pendingCounts`).
    var pendingEvents = 0
    /// Blocks tapped Done or Skip and not yet answered by the feed, so the buttons give way to a "Marked" line.
    /// Keeps the tap time (`EventQueue.waitingMarks`) so "Marked done (late)" can be rebuilt after a refresh.
    var marked: [String: WaitingMark] = [:]
    /// Why the queue is holding taps, when it is (`EventQueue.lastProblem`).
    var sendProblem: SendProblem?
    /// One line about a tap that did not go through (not accepted, or the plan wasn't loaded). Cleared by the next tap.
    var notice: String?

    static let initial = ScreenState(moment: .cantRefresh, problem: nil, cacheAge: nil, cachePath: "", config: [], hasRefreshed: false)

    /// Rows for every key: the ones `issues` names carry their reason, the rest are fine.
    static func configRows(from issues: [AppConfig.Issue]) -> [ConfigRow] {
        AppConfig.Key.allCases.map { key in
            ConfigRow(key: key, issue: issues.first { $0.key == key }?.reason)
        }
    }
}
