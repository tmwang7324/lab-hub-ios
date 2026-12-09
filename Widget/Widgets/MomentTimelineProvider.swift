// The widget's timeline: refresh through the shared path, then lay out the schedule from the cached feed.
//
// 1. `Refresher.refresh(trigger: .widgetTimeline, at:)` fetches (with the shared Keychain token) and saves a
//    good feed. If it fails, the cached feed stays as it was.
// 2. `WidgetTimeline.entries` plans one entry for now and one for every later block start, block end and the
//    instant the feed turns stale, all from the cached feed, so the lock screen switches blocks with no network.
// A failed fetch never blanks the widget: the schedule is built from whatever the cache holds.
//
// Logs go under `widget` and hold counts and ids only, never plan text.

import Foundation
import LabHubCore
import WidgetKit

struct MomentTimelineProvider: TimelineProvider {
    /// How soon iOS is asked to call again. The schedule already covers every block change, so this is only
    /// to pick up a plan written meanwhile. It is the earliest time, not a promise: iOS gives a widget a daily
    /// reload budget (roughly 40 to 70), far below the 288 that 5 minutes would need, so real gaps are longer.
    static let refreshInterval: TimeInterval = 20 * 60

    func placeholder(in context: Context) -> MomentEntry {
        MomentEntry(date: .now, moment: MomentSamples.inBlock)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (MomentEntry) -> Void) {
        if context.isPreview {
            completion(MomentEntry(date: .now, moment: MomentSamples.inBlock))
            return
        }
        Task {
            // A snapshot must be quick: the cache only, no fetch.
            let environment = WidgetEnvironment.make()
            let entries = await environment.entries(at: .now)
            completion(entries.first ?? MomentEntry(date: .now, moment: .cantRefresh))
        }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<MomentEntry>) -> Void) {
        Task {
            let now = Date.now
            let environment = WidgetEnvironment.make()
            let outcome = await environment.refresher.refresh(trigger: .widgetTimeline, at: now)
            environment.log.info(.widget, "timeline requested: refresh gave \(outcome.problem == nil ? "no problem" : "a refresh problem"); using the cached feed")
            var entries = await environment.entries(at: now)
            if entries.isEmpty { entries = [MomentEntry(date: now, moment: .cantRefresh)] }
            let reloadAt = now.addingTimeInterval(Self.refreshInterval)
            completion(Timeline(entries: entries, policy: .after(reloadAt)))
        }
    }
}

/// The stores and refresher the widget extension builds for one call (the extension keeps no state between
/// timeline requests, and the Keychain token is read afresh on every fetch).
struct WidgetEnvironment: Sendable {
    let refresher: Refresher
    let store: AppGroupFeedCache
    let log: LabHubLog

    static func make(log: LabHubLog = .shared) -> WidgetEnvironment {
        let config = LabHubStores.configValues()
        let directory = LabHubStores.cacheDirectory(config: config, log: log)
        let tokenStore = LabHubStores.tokenStore(config: config, log: log)
        let store = AppGroupFeedCache(directory: directory, log: log)
        let refresher = Refresher(transport: URLSessionFeedTransport(tokenStore: tokenStore, log: log),
                                  store: store, log: log)
        return WidgetEnvironment(refresher: refresher, store: store, log: log)
    }

    /// The schedule from the cached feed at `now`. No cache, or one that can't be read, gives one
    /// Can't refresh entry (the schedule's own fallback).
    func entries(at now: Date) async -> [MomentEntry] {
        let body: Data?
        do {
            body = try await store.load()?.body
        } catch {
            log.error(.widget, "could not read the cached feed (\(type(of: error)))")
            body = nil
        }
        return WidgetTimeline.entries(feedData: body, at: now, log: log)
            .map { MomentEntry(date: $0.date, moment: $0.moment) }
    }
}
