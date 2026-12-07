// What the Live Activity view shows, as plain values, so every phase can be previewed without ActivityKit
// or a cache. `resolve` is the only place that reads the cache. It applies the text and private rules
// from LabHubCore (`LiveActivityPlan.text`, `Moment.resolve`), so the private rule lives only there.
//
// Text comes from the cached feed in the App Group, looked up by block id (ADR 0003). When the cached
// times don't match the push, the text is "Block · until <end>" (LabHubCore's fallback).

import Foundation
import LabHubCore

struct LiveActivityPresentation: Equatable {
    /// Small caps line above the title: "Work block", "Break", "Next block", "Ended · 10:00 AM".
    var label: String
    /// The block's text ("Busy" for a private block), or the can't-refresh sentence.
    var title: String
    /// One line under the title, e.g. "Until 10:00 AM" or "Next: Lunch · 12:00 PM".
    var detail: String?
    /// While a block is under way, a countdown to this end time (drawn by the system, no updates needed).
    var countdownEnd: Date?
    var showsButtons: Bool
    /// The cached feed is stale (CONTEXT.md, Stale feed): say the block may be out of date.
    var isFeedStale: Bool
    var blockID: String
    var isCantRefresh: Bool

    // MARK: Building it

    /// - Parameters:
    ///   - content: what the push or the app set.
    ///   - cachedFeed: the cached feed bytes, or `nil`.
    ///   - activityEnded: the activity's stale date passed (`ActivityViewContext.isStale`): the block is over.
    ///   - now: when the view is drawn.
    static func make(content: LiveActivityContentState, cachedFeed: Data?, activityEnded: Bool,
                     now: Date = Date(), timeZone: TimeZone = .current) -> LiveActivityPresentation {
        if content.phase == .cantRefresh {
            return LiveActivityPresentation(label: "Lab Hub", title: LiveActivityPlan.cantRefreshText, detail: nil,
                                            countdownEnd: nil, showsButtons: false, isFeedStale: false,
                                            blockID: content.blockID, isCantRefresh: true)
        }
        let looked = LiveActivityPlan.text(for: content, cachedFeed: cachedFeed, at: now, timeZone: timeZone)
        let ended = activityEnded || now >= content.end
        let buttons = LiveActivityPlan.showsButtons(for: content)
        let endTime = clock(content.end, in: timeZone)
        let startTime = clock(content.start, in: timeZone)

        var label: String
        var detail: String?
        var countdown: Date?
        if ended {
            label = "Ended \u{00B7} \(endTime)"
            detail = nextLine(after: content, cachedFeed: cachedFeed, timeZone: timeZone)
        } else {
            switch content.phase {
            case .block:
                label = content.kind == .work ? "Work block" : "Break"
                detail = "Until \(endTime)"
                countdown = content.end
            case .waiting:
                label = "Next block"
                detail = "\(startTime) to \(endTime)"
            case .cantRefresh:
                label = "Lab Hub"
            }
        }
        return LiveActivityPresentation(label: label, title: looked.text, detail: detail, countdownEnd: countdown,
                                        showsButtons: buttons, isFeedStale: looked.isStale,
                                        blockID: content.blockID, isCantRefresh: false)
    }

    /// `h:mm AM`, spelled out like LabHubCore's fallback text so the two read the same.
    static func clock(_ date: Date, in zone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour = parts.hour ?? 0
        let hour12 = hour % 12 == 0 ? 12 : hour % 12
        return "\(hour12):\(String(format: "%02d", parts.minute ?? 0)) \(hour < 12 ? "AM" : "PM")"
    }

    /// "Next: <text> · <time>" for what follows an ended block, from the cache with the private rule.
    /// `nil` when the cache can't say (the app fixes the activity when it opens).
    private static func nextLine(after content: LiveActivityContentState, cachedFeed: Data?,
                                 timeZone: TimeZone) -> String? {
        guard let cachedFeed else { return nil }
        guard let moment = try? Moment.resolve(feedData: cachedFeed, at: content.end, log: LabHubLog(sinks: [])) else { return nil }
        switch moment {
        case .inBlock(let text, _, let start, _, _), .inBreak(let text, _, let start, _, _), .waiting(let text, _, let start, _, _):
            return "Next: \(text) \u{00B7} \(clock(start, in: timeZone))"
        case .nothingLeft:
            return "Nothing left today"
        case .cantRefresh:
            return nil
        }
    }
}

// MARK: - Reading the cache

/// The cached feed's bytes, read synchronously: a Live Activity view can't await. This mirrors only the
/// `body` key of `AppGroupFeedCache`'s file (`Stored`), so a change to that file's format needs a change here.
enum LiveActivityCacheReader {
    private struct Stored: Decodable { var body: Data }

    static func cachedFeed(config: [String: String] = LabHubStores.configValues()) -> Data? {
        guard let group = config[AppConfig.Key.appGroup.rawValue],
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            return nil
        }
        let url = directory.appendingPathComponent(AppGroupFeedCache.fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? JSONDecoder().decode(Stored.self, from: data))?.body
    }
}
