import Foundation
import Testing
@testable import LabHubCore

// Seam 2: the app-core refresh entry point deciding what the Live Activity does and shows (#17).
// One group of tests per acceptance criterion. Stand-ins for the network, the cache and ActivityKit;
// placeholder text only, this repo is public.

private let planMarker = "PLAN-TEXT-MARKER-XYZ"
private let inBlock1 = ny("2026-11-20 10:00")        // block 1 of feed-2026-11-20: 09:30-10:30
private let beforeBlock1 = ny("2026-11-20 09:00")     // block 1 is still to come
private let betweenBlocks = ny("2026-11-20 10:35")    // blocks 1 and 2 are done or not started
private let nothingLeftAt = ny("2026-11-20 12:00")    // after block 3, the feed is still fresh
private let wayTooLate = ny("2026-11-23 10:00")       // the feed is stale and has nothing left

private let block1 = LiveActivityContentState(blockID: "2026-11-20#1", start: ny("2026-11-20 09:30"),
                                              end: ny("2026-11-20 10:30"), kind: .work, phase: .block)
private let block2 = LiveActivityContentState(blockID: "2026-11-20#2", start: ny("2026-11-20 10:40"),
                                              end: ny("2026-11-20 11:10"), kind: .work, phase: .block)

private struct Rig {
    let refresher: Refresher
    let controller: FakeLiveActivityController
    let planner: LiveActivityPlanner
    let store: FakeFeedStore
    let recorder: LogRecorder

    /// What the controller was asked to change (status reads left out).
    var changes: [FakeLiveActivityController.Call] { controller.calls.filter { $0 != .status } }
}

private func rig(feed: Data? = nil, status: LiveActivityStatus = .none, swipeReportable: Bool = false,
                 startedAt: Date? = nil) throws -> Rig {
    let controller = FakeLiveActivityController(status: status)
    let recorder = LogRecorder()
    let body = try feed ?? Fixture.data("feed-2026-11-20")
    let store = FakeFeedStore(cached: CachedFeed(body: body, fetchedAt: ny("2026-11-20 06:05"), etag: "\"e\""))
    let planner = LiveActivityPlanner(controller: controller, swipeReportable: swipeReportable,
                                      startedAt: startedAt, log: recorder.log)
    // No scripted answers: every fetch fails, so each refresh falls back to the cached feed.
    let refresher = Refresher(transport: FakeFeedTransport(), store: store, liveActivity: planner, log: recorder.log)
    return Rig(refresher: refresher, controller: controller, planner: planner, store: store, recorder: recorder)
}

// MARK: - Content state from the Moment

@Suite("Live Activity: content state from the Moment")
struct LiveActivityContentTests {
    @Test("a work block gives phase block, with the block's id, times and kind")
    func workBlock() async throws {
        let r = try rig()
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        #expect(outcome.liveActivity?.content == block1)
    }

    @Test("a break gives phase block with kind break")
    func breakBlock() async throws {
        let r = try rig()
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: ny("2026-11-19 18:00"))
        let content = try #require(outcome.liveActivity?.content)
        #expect(content.blockID == "2026-11-19#4")
        #expect(content.kind == .break)
        #expect(content.phase == .block)
    }

    @Test("waiting gives phase waiting, naming the next block")
    func waiting() async throws {
        let r = try rig()
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: betweenBlocks)
        var expected = block2
        expected.phase = .waiting
        #expect(outcome.liveActivity?.content == expected)
    }

    @Test("waiting for a break gives the next block's kind, which the Moment does not carry")
    func waitingForABreak() async throws {
        let feed = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#2") { $0["kind"] = "break" }
        let r = try rig(feed: feed)
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: betweenBlocks)
        #expect(outcome.liveActivity?.content?.kind == .break)
        #expect(outcome.liveActivity?.content?.phase == .waiting)
    }

    @Test("can't refresh gives phase cant_refresh and names no block")
    func cantRefresh() async throws {
        let r = try rig(status: .active(block1))
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: wayTooLate)
        #expect(outcome.moment == .cantRefresh)
        let content = try #require(outcome.liveActivity?.content)
        #expect(content.phase == .cantRefresh)
        #expect(content.blockID == "")
        #expect(r.changes == [.update(content)])
    }

    @Test("two refreshes in a row with can't refresh showing make no controller call")
    func cantRefreshHoldsQuietly() async throws {
        var shown = block1
        shown.phase = .cantRefresh
        let r = try rig(status: .active(shown))
        _ = await r.refresher.refresh(trigger: .clockTick, at: wayTooLate)
        _ = await r.refresher.refresh(trigger: .clockTick, at: wayTooLate.addingTimeInterval(60))
        #expect(r.changes.isEmpty)
    }

    @Test("nothing left has no content and ends a running activity")
    func nothingLeftEnds() async throws {
        let r = try rig(status: .active(block1))
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: nothingLeftAt)
        #expect(outcome.moment == .nothingLeft)
        #expect(outcome.liveActivity?.content == nil)
        #expect(outcome.liveActivity?.action == .ended)
        #expect(r.changes == [.end])
    }

    @Test("nothing left with no activity running does nothing")
    func nothingLeftWithNoActivity() async throws {
        let r = try rig()
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: nothingLeftAt)
        #expect(outcome.liveActivity?.action == .unchanged)
        #expect(r.changes.isEmpty)
    }

    @Test("a refresher built without a Live Activity returns no Live Activity outcome")
    func withoutLiveActivity() async throws {
        let store = FakeFeedStore(cached: CachedFeed(body: try Fixture.data("feed-2026-11-20"),
                                                     fetchedAt: ny("2026-11-20 06:05"), etag: nil))
        let refresher = Refresher(transport: FakeFeedTransport(), store: store, log: LogRecorder().log)
        let outcome = await refresher.refresh(trigger: .appLaunch, at: inBlock1)
        #expect(outcome.liveActivity == nil)
    }
}

// MARK: - Start and update

@Suite("Live Activity: start and update")
struct LiveActivityStartUpdateTests {
    @Test("opening the app with a block current starts the activity")
    func startsWithBlockCurrent() async throws {
        let r = try rig()
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        #expect(r.changes == [.start(block1)])
        #expect(outcome.liveActivity?.action == .started)
    }

    @Test("opening the app with a block to come starts the activity, however far off")
    func startsWithBlockToCome() async throws {
        let r = try rig()
        _ = await r.refresher.refresh(trigger: .appLaunch, at: ny("2026-11-20 06:30"))
        var expected = block1
        expected.phase = .waiting
        #expect(r.changes == [.start(expected)])
    }

    @Test("launch, foreground, pull to refresh and a clock tick may start it")
    func startingTriggers() async throws {
        for trigger in [RefreshTrigger.appLaunch, .foreground, .pullToRefresh, .clockTick] {
            let r = try rig()
            _ = await r.refresher.refresh(trigger: trigger, at: inBlock1)
            #expect(r.changes == [.start(block1)], "\(trigger) should start it")
        }
    }

    @Test("a widget timeline or a feed-changed push never starts it: the app is not on screen")
    func nonStartingTriggers() async throws {
        for trigger in [RefreshTrigger.widgetTimeline, .feedChangedPush] {
            let r = try rig()
            let outcome = await r.refresher.refresh(trigger: trigger, at: inBlock1)
            #expect(r.changes.isEmpty, "\(trigger) must not start it")
            #expect(outcome.liveActivity?.action == .unchanged)
        }
    }

    @Test("with nothing left or can't refresh, none running means no start")
    func noStartWithoutABlock() async throws {
        for instant in [nothingLeftAt, wayTooLate] {
            let r = try rig()
            _ = await r.refresher.refresh(trigger: .appLaunch, at: instant)
            #expect(r.changes.isEmpty)
        }
    }

    @Test("a running activity is updated, not started again")
    func updatesWhenRunning() async throws {
        let r = try rig(status: .active(block1))
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: ny("2026-11-20 10:45"))
        #expect(r.changes == [.update(block2)])
        #expect(outcome.liveActivity?.action == .updated)
    }

    @Test("a running activity already showing the right content is left alone")
    func noChangeNoCall() async throws {
        let r = try rig(status: .active(block1))
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: inBlock1)
        #expect(r.changes.isEmpty)
        #expect(outcome.liveActivity?.action == .unchanged)
    }

    @Test("a feed-changed push updates a running activity")
    func pushUpdates() async throws {
        let r = try rig(status: .active(block1))
        _ = await r.refresher.refresh(trigger: .feedChangedPush, at: ny("2026-11-20 10:45"))
        #expect(r.changes == [.update(block2)])
    }

    @Test("a start the system refuses is reported as failed and logged without plan text")
    func failedStart() async throws {
        let feed = try Fixture.mutatedFirstBlock("feed-2026-11-20") { $0["task"] = planMarker }
        let r = try rig(feed: feed)
        r.controller.startError = FakeError.activityRefused
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        #expect(outcome.liveActivity?.action == .failed)
        #expect(outcome.liveActivity?.phoneState.activity == LiveActivityPhoneState.Activity.none)
        #expect(!r.recorder.messages(.error, .activity).isEmpty)
        #expect(r.recorder.entries.allSatisfy { !$0.message.contains(planMarker) })
    }
}

// MARK: - Buttons

@Suite("Live Activity: buttons")
struct LiveActivityButtonTests {
    @Test("a work block shows the buttons")
    func workBlockHasButtons() async throws {
        let r = try rig()
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        #expect(outcome.liveActivity?.showsButtons == true)
    }

    @Test("a break, waiting and can't refresh show no buttons")
    func nothingElseHasButtons() async throws {
        for instant in [ny("2026-11-19 18:00"), betweenBlocks, wayTooLate] {
            let r = try rig()
            let outcome = await r.refresher.refresh(trigger: .appLaunch, at: instant)
            #expect(outcome.liveActivity?.showsButtons == false, "at \(instant)")
        }
    }

    @Test("nothing left shows no buttons")
    func nothingLeftHasNoButtons() async throws {
        let r = try rig(status: .active(block1))
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: nothingLeftAt)
        #expect(outcome.liveActivity?.showsButtons == false)
    }

    @Test("after a work block ends the buttons stay, because they follow the content, not the clock")
    func buttonsStayAfterTheBlockEnds() {
        // The view is handed block1's content until a push or refresh replaces it. It must not hide
        // the buttons because the clock passed the block's end.
        #expect(LiveActivityPlan.showsButtons(for: block1))
        #expect(ny("2026-11-20 10:31") > block1.end)
        #expect(LiveActivityPlan.showsButtons(for: block1))
    }

    @Test("they follow the next block once it takes over: gone for a break, kept for another work block")
    func nextBlockTakesOver() {
        var next = block2
        next.kind = .break
        #expect(!LiveActivityPlan.showsButtons(for: next))
        #expect(LiveActivityPlan.showsButtons(for: block2))
    }

    @Test("a waiting or can't-refresh state shows none, even if its kind is work")
    func phaseGates() {
        var waiting = block1
        waiting.phase = .waiting
        var cant = block1
        cant.phase = .cantRefresh
        #expect(!LiveActivityPlan.showsButtons(for: waiting))
        #expect(!LiveActivityPlan.showsButtons(for: cant))
    }
}

// MARK: - Buttons through a gap

// "The next block takes over" means the next block's content (in block or in break). The waiting state
// is not a block taking over: while the app is open, a work block's content stays through the gap, so
// the buttons stay (spec #8, "Buttons stay after the work block ends until the next block takes over").
@Suite("Live Activity: a work block's content stays through a gap")
struct LiveActivityGapTests {
    private var breakContent: LiveActivityContentState {
        var content = block2
        content.kind = .break
        return content
    }

    @Test("a work block ending into a gap sends no update, and the buttons stay")
    func gapAfterWorkBlockHolds() async throws {
        for trigger in [RefreshTrigger.clockTick, .foreground, .pullToRefresh, .feedChangedPush] {
            let r = try rig(status: .active(block1))
            let outcome = await r.refresher.refresh(trigger: trigger, at: betweenBlocks)
            #expect(r.changes.isEmpty, "\(trigger) must not replace the work block with waiting")
            #expect(outcome.liveActivity?.action == .unchanged)
            #expect(outcome.liveActivity?.content == block1)
            #expect(outcome.liveActivity?.showsButtons == true)
            #expect(outcome.liveActivity?.phoneState.activity == .running)
        }
    }

    @Test("the next block starting after the gap replaces the held work block")
    func nextBlockAfterGapUpdates() async throws {
        let r = try rig(status: .active(block1))
        _ = await r.refresher.refresh(trigger: .clockTick, at: betweenBlocks)
        #expect(r.changes.isEmpty)
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:45"))
        // The held content was not forgotten: the update compares against the work block.
        #expect(r.changes == [.update(block2)])
        #expect(outcome.liveActivity?.action == .updated)
    }

    @Test("a break after the work block takes over as today")
    func breakAfterWorkBlockUpdates() async throws {
        let feed = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#2") { $0["kind"] = "break" }
        let r = try rig(feed: feed, status: .active(block1))
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:45"))
        #expect(r.changes == [.update(breakContent)])
        #expect(outcome.liveActivity?.showsButtons == false)
    }

    @Test("can't refresh after a work block still replaces it")
    func cantRefreshAfterWorkBlockUpdates() async throws {
        let r = try rig(status: .active(block1))
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: wayTooLate)
        let content = try #require(outcome.liveActivity?.content)
        #expect(content.phase == .cantRefresh)
        #expect(r.changes == [.update(content)])
    }

    @Test("nothing left after a work block still ends the activity")
    func nothingLeftAfterWorkBlockEnds() async throws {
        let r = try rig(status: .active(block1))
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: nothingLeftAt)
        #expect(outcome.liveActivity?.action == .ended)
        #expect(r.changes == [.end])
    }

    @Test("waiting after a break updates as today")
    func waitingAfterBreakUpdates() async throws {
        var earlierBreak = block1
        earlierBreak.kind = .break
        let r = try rig(status: .active(earlierBreak))
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: betweenBlocks)
        var expected = block2
        expected.phase = .waiting
        #expect(r.changes == [.update(expected)])
        #expect(outcome.liveActivity?.action == .updated)
    }

    @Test("the first content after launch is waiting: it starts as today")
    func firstContentWaitingStarts() async throws {
        let r = try rig()
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: betweenBlocks)
        var expected = block2
        expected.phase = .waiting
        #expect(r.changes == [.start(expected)])
        #expect(outcome.liveActivity?.action == .started)
    }

    @Test("the hold is logged under activity with the block id and no plan text")
    func holdIsLogged() async throws {
        let feed = try Fixture.mutatedFirstBlock("feed-2026-11-20") { $0["task"] = planMarker }
        let r = try rig(feed: feed, status: .active(block1))
        _ = await r.refresher.refresh(trigger: .clockTick, at: betweenBlocks)
        #expect(!r.recorder.messages(.info, .activity).filter { $0.contains(block1.blockID) }.isEmpty)
        #expect(r.recorder.entries.allSatisfy { !$0.message.contains(planMarker) })
    }
}

// MARK: - Kind mapping

@Suite("Live Activity: block kind mapping")
struct LiveActivityKindMappingTests {
    @Test("a feed block's kind maps to the content state's kind, one to one")
    func mapsEveryKind() {
        #expect(LiveActivityContentState.Kind(Block.Kind.work) == .work)
        #expect(LiveActivityContentState.Kind(Block.Kind.break) == .break)
    }
}

// MARK: - Text lookup

@Suite("Live Activity: text lookup")
struct LiveActivityTextTests {
    private let zone = TimeZone(identifier: "America/New_York")!

    private func lookup(_ content: LiveActivityContentState, feed: Data?) -> LiveActivityText {
        LiveActivityPlan.text(for: content, cachedFeed: feed, at: inBlock1, timeZone: zone, log: LogRecorder().log)
    }

    @Test("a cached block with the same id and times gives its text, with no fetch")
    func matchGivesText() throws {
        let result = lookup(block1, feed: try Fixture.data("feed-2026-11-20"))
        #expect(result == LiveActivityText(text: "Task 1", fetchRequested: false))
    }

    @Test("a matching private block gives Busy")
    func privateGivesBusy() throws {
        let feed = try Fixture.withPrivateBlock("feed-2026-11-20", id: "2026-11-20#1")
        let result = lookup(block1, feed: feed)
        #expect(result == LiveActivityText(text: "Busy", fetchRequested: false))
    }

    @Test("a waiting state finds the text of the block still to come")
    func waitingFindsText() throws {
        var waiting = block2
        waiting.phase = .waiting
        let result = lookup(waiting, feed: try Fixture.data("feed-2026-11-20"))
        #expect(result == LiveActivityText(text: "Task 2", fetchRequested: false))
    }

    @Test("a break's text comes from the cache too")
    func breakFindsText() throws {
        let feed = try Fixture.data("feed-2026-11-20")
        let content = LiveActivityContentState(blockID: "2026-11-19#4", start: ny("2026-11-19 17:45"),
                                               end: ny("2026-11-19 18:45"), kind: .break, phase: .block)
        #expect(lookup(content, feed: feed) == LiveActivityText(text: "Break 4", fetchRequested: false))
    }

    @Test("cached times that differ from the push give the fallback and ask for a fetch")
    func timesDifferFallsBack() throws {
        let moved = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#1") {
            $0["end"] = "2026-11-20T10:45:00-05:00"
        }
        let result = lookup(block1, feed: moved)
        #expect(result == LiveActivityText(text: "Block \u{00B7} until 10:30 AM", fetchRequested: true))
    }

    @Test("a changed start also falls back")
    func startDiffersFallsBack() throws {
        let moved = try Fixture.mutatedBlock("feed-2026-11-20", id: "2026-11-20#1") {
            $0["start"] = "2026-11-20T09:45:00-05:00"
        }
        #expect(lookup(block1, feed: moved).fetchRequested)
    }

    @Test("a block missing from the cache gives the fallback and asks for a fetch")
    func missingBlockFallsBack() throws {
        let unknown = LiveActivityContentState(blockID: "2026-11-20#9", start: ny("2026-11-20 13:00"),
                                               end: ny("2026-11-20 14:15"), kind: .work, phase: .block)
        let result = lookup(unknown, feed: try Fixture.data("feed-2026-11-20"))
        #expect(result == LiveActivityText(text: "Block \u{00B7} until 2:15 PM", fetchRequested: true))
    }

    @Test("no cached feed, or one that can't be read, gives the fallback and asks for a fetch")
    func noCacheFallsBack() {
        #expect(lookup(block1, feed: nil).fetchRequested)
        #expect(lookup(block1, feed: Data("not json".utf8)).fetchRequested)
    }

    @Test("the fallback's end time reads in the given zone, with 12 as noon and midnight")
    func fallbackTimeFormat() {
        var noon = block1
        noon.end = ny("2026-11-20 12:05")
        var midnight = block1
        midnight.end = ny("2026-11-21 00:30")
        #expect(lookup(noon, feed: nil).text == "Block \u{00B7} until 12:05 PM")
        #expect(lookup(midnight, feed: nil).text == "Block \u{00B7} until 12:30 AM")
        let utc = LiveActivityPlan.text(for: noon, cachedFeed: nil, timeZone: TimeZone(identifier: "UTC")!, log: LogRecorder().log)
        #expect(utc.text == "Block \u{00B7} until 5:05 PM")
    }

    @Test("can't refresh points to the app and asks for no fetch")
    func cantRefreshText() {
        var cant = block1
        cant.phase = .cantRefresh
        let result = lookup(cant, feed: nil)
        #expect(result.text == LiveActivityPlan.cantRefreshText)
        #expect(!result.fetchRequested)
    }

    @Test("the refresher reads the cache itself, so the view asks it, not the disk")
    func refresherLooksUpFromTheStore() async throws {
        let r = try rig()
        #expect(await r.refresher.liveActivityText(for: block1, timeZone: zone).text == "Task 1")
        let moved = LiveActivityContentState(blockID: "2026-11-20#1", start: block1.start,
                                             end: ny("2026-11-20 11:00"), kind: .work, phase: .block)
        #expect(await r.refresher.liveActivityText(for: moved, timeZone: zone).fetchRequested)
    }

    @Test("a stale cache gives isStale true with the text intact, judged at the given instant")
    func staleCacheMarksStale() throws {
        let feed = try Fixture.data("feed-2026-11-20")
        let stale = LiveActivityPlan.text(for: block1, cachedFeed: feed, at: wayTooLate, timeZone: zone, log: LogRecorder().log)
        #expect(stale == LiveActivityText(text: "Task 1", fetchRequested: false, isStale: true))
        let fresh = LiveActivityPlan.text(for: block1, cachedFeed: feed, at: inBlock1, timeZone: zone, log: LogRecorder().log)
        #expect(fresh == LiveActivityText(text: "Task 1", fetchRequested: false, isStale: false))
        #expect(!fresh.isStale)
    }

    @Test("the fallback also says when the cache is stale")
    func staleFallback() throws {
        let unknown = LiveActivityContentState(blockID: "2026-11-20#9", start: ny("2026-11-20 13:00"),
                                               end: ny("2026-11-20 14:15"), kind: .work, phase: .block)
        let result = LiveActivityPlan.text(for: unknown, cachedFeed: try Fixture.data("feed-2026-11-20"), at: wayTooLate,
                                           timeZone: zone, log: LogRecorder().log)
        #expect(result.fetchRequested)
        #expect(result.isStale)
    }

    @Test("the refresher passes the instant on, so the view's lookup can mark a stale block")
    func refresherStaleLookup() async throws {
        let r = try rig()
        #expect(await r.refresher.liveActivityText(for: block1, at: wayTooLate, timeZone: zone).isStale)
        #expect(await !r.refresher.liveActivityText(for: block1, at: inBlock1, timeZone: zone).isStale)
    }

    @Test("the refresher logs a cache read error under cache and falls back")
    func refresherLogsCacheError() async throws {
        struct Boom: Error {}
        let r = try rig()
        r.store.loadError = Boom()
        let result = await r.refresher.liveActivityText(for: block1, at: inBlock1, timeZone: zone)
        #expect(result.fetchRequested)
        #expect(!r.recorder.messages(.error, .cache).isEmpty)
    }

    @Test("a lookup logs the block id and the outcome, never plan text")
    func lookupLogsNoPlanText() throws {
        let feed = try Fixture.mutatedFirstBlock("feed-2026-11-20") { $0["task"] = planMarker }
        let recorder = LogRecorder()
        let result = LiveActivityPlan.text(for: block1, cachedFeed: feed, timeZone: zone, log: recorder.log)
        #expect(result.text == planMarker)
        let lines = recorder.messages(nil, .activity)
        #expect(lines.contains { $0.contains("2026-11-20#1") })
        #expect(recorder.entries.allSatisfy { !$0.message.contains(planMarker) })
    }
}

// MARK: - Swipe rule

@Suite("Live Activity: swipe rule")
struct LiveActivitySwipeTests {
    @Test("a reported dismissal stops a pull to refresh from starting it again")
    func dismissalSuppressesStart() async throws {
        let r = try rig(status: .dismissed, swipeReportable: true)
        let outcome = await r.refresher.refresh(trigger: .pullToRefresh, at: inBlock1)
        #expect(r.changes.isEmpty)
        #expect(outcome.liveActivity?.action == .suppressed)
    }

    @Test("the suppression holds across later refreshes, even once the phone reports no activity")
    func suppressionPersists() async throws {
        let r = try rig(status: .dismissed, swipeReportable: true)
        _ = await r.refresher.refresh(trigger: .pullToRefresh, at: inBlock1)
        r.controller.currentStatus = .none
        _ = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:01"))
        _ = await r.refresher.refresh(trigger: .pullToRefresh, at: ny("2026-11-20 10:02"))
        #expect(r.changes.isEmpty)
    }

    @Test("the next app launch starts it again")
    func launchClearsSuppression() async throws {
        let r = try rig(status: .dismissed, swipeReportable: true)
        _ = await r.refresher.refresh(trigger: .clockTick, at: inBlock1)
        r.controller.currentStatus = .none
        _ = await r.refresher.refresh(trigger: .appLaunch, at: ny("2026-11-20 10:05"))
        #expect(r.changes == [.start(block1)])
    }

    @Test("the next foreground starts it again")
    func foregroundClearsSuppression() async throws {
        let r = try rig(status: .dismissed, swipeReportable: true)
        _ = await r.refresher.refresh(trigger: .clockTick, at: inBlock1)
        r.controller.currentStatus = .none
        _ = await r.refresher.refresh(trigger: .foreground, at: ny("2026-11-20 10:05"))
        #expect(r.changes == [.start(block1)])
    }

    @Test("opening the app while the phone still reports the dismissal starts it at once")
    func launchWithDismissedStatusStarts() async throws {
        let r = try rig(status: .dismissed, swipeReportable: true)
        _ = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        #expect(r.changes == [.start(block1)])
    }

    @Test("a launch that had nothing to start has acknowledged the swipe: a later refresh starts")
    func acknowledgedDismissalDoesNotRearm() async throws {
        let r = try rig(status: .dismissed, swipeReportable: true)
        _ = await r.refresher.refresh(trigger: .appLaunch, at: wayTooLate)
        _ = await r.refresher.refresh(trigger: .pullToRefresh, at: inBlock1)
        #expect(r.changes == [.start(block1)])
    }

    @Test("a new dismissal after the activity ran again suppresses once more")
    func newDismissalSuppressesAfterAcknowledgement() async throws {
        let r = try rig(status: .dismissed, swipeReportable: true)
        _ = await r.refresher.refresh(trigger: .appLaunch, at: wayTooLate)
        r.controller.currentStatus = .active(block1)
        _ = await r.refresher.refresh(trigger: .clockTick, at: inBlock1)
        r.controller.currentStatus = .dismissed
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:05"))
        #expect(outcome.liveActivity?.action == .suppressed)
    }

    @Test("a dismissed activity is never updated or ended by a refresh")
    func dismissedNeverUpdatesOrEnds() async throws {
        let r = try rig(status: .dismissed, swipeReportable: true)
        _ = await r.refresher.refresh(trigger: .feedChangedPush, at: nothingLeftAt)
        #expect(r.changes.isEmpty)
    }

    @Test("a phone that reports no swipes never reaches the rule: no activity means a start")
    func unreportableSwipeStarts() async throws {
        let r = try rig(status: .none, swipeReportable: false)
        _ = await r.refresher.refresh(trigger: .pullToRefresh, at: inBlock1)
        #expect(r.changes == [.start(block1)])
    }
}

// MARK: - Phone state for the vault Action

@Suite("Live Activity: phone state")
struct LiveActivityPhoneStateTests {
    private func json(_ state: LiveActivityPhoneState, in zone: TimeZone? = nil) throws -> [String: Any] {
        let data = zone.map { state.jsonData(timeZone: $0) } ?? state.jsonData()
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("after a start it reports running, with the start time as ISO 8601 with a UTC offset")
    func runningAfterStart() async throws {
        let r = try rig()
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        let state = try #require(outcome.liveActivity?.phoneState)
        #expect(state.activity == .running)
        #expect(state.startedAt == inBlock1)

        let object = try json(state)
        #expect(Set(object.keys) == ["activity", "started_at", "swipe_reportable"])
        #expect(object["activity"] as? String == "running")
        #expect(object["swipe_reportable"] as? Bool == false)
        let text = try #require(object["started_at"] as? String)
        #expect(text == "2026-11-20T10:00:00-05:00")
    }

    @Test("a UTC start time still carries a numeric offset, not Z")
    func utcOffsetIsNumeric() throws {
        let state = LiveActivityPhoneState(activity: .running, startedAt: ny("2026-11-20 10:00"), swipeReportable: true)
        let text = try #require(try json(state, in: TimeZone(identifier: "UTC")!)["started_at"] as? String)
        #expect(text == "2026-11-20T15:00:00+00:00")
    }

    @Test("a later update keeps the start time")
    func updateKeepsStartedAt() async throws {
        let r = try rig()
        _ = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:45"))
        #expect(outcome.liveActivity?.action == .updated)
        #expect(outcome.liveActivity?.phoneState.activity == .running)
        #expect(outcome.liveActivity?.phoneState.startedAt == inBlock1)
    }

    @Test("an activity the planner did not start is running with no start time")
    func runningWithoutStartTime() async throws {
        let r = try rig(status: .active(block1))
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: inBlock1)
        #expect(outcome.liveActivity?.phoneState.activity == .running)
        #expect(outcome.liveActivity?.phoneState.startedAt == nil)
        #expect(try json(#require(outcome.liveActivity?.phoneState))["started_at"] is NSNull)
    }

    @Test("a start time the app knew from before is kept for a running activity")
    func startedAtFromTheApp() async throws {
        let earlier = ny("2026-11-20 08:00")
        let r = try rig(status: .active(block1), startedAt: earlier)
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: inBlock1)
        #expect(outcome.liveActivity?.phoneState.startedAt == earlier)
    }

    @Test("no activity running reports none and no start time")
    func noneWhenNothingRuns() async throws {
        let r = try rig()
        let outcome = await r.refresher.refresh(trigger: .clockTick, at: nothingLeftAt)
        #expect(outcome.liveActivity?.phoneState == LiveActivityPhoneState(activity: .none, startedAt: nil, swipeReportable: false))
    }

    @Test("ending reports none and forgets the start time")
    func noneAfterEnd() async throws {
        let r = try rig(status: .active(block1), startedAt: ny("2026-11-20 08:00"))
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: nothingLeftAt)
        #expect(outcome.liveActivity?.phoneState.activity == LiveActivityPhoneState.Activity.none)
        #expect(outcome.liveActivity?.phoneState.startedAt == nil)
    }

    @Test("a swiped-away activity reports dismissed, and keeps reporting it while suppressed")
    func dismissedReported() async throws {
        let r = try rig(status: .dismissed, swipeReportable: true)
        let first = await r.refresher.refresh(trigger: .pullToRefresh, at: inBlock1)
        #expect(first.liveActivity?.phoneState.activity == .dismissed)
        #expect(first.liveActivity?.phoneState.swipeReportable == true)
        #expect(try json(#require(first.liveActivity?.phoneState))["activity"] as? String == "dismissed")

        r.controller.currentStatus = .none
        let second = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:01"))
        #expect(second.liveActivity?.phoneState.activity == .dismissed)
    }

    @Test("the report says whether this phone can report a swipe")
    func swipeReportableFlag() async throws {
        let r = try rig(swipeReportable: true)
        let outcome = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        #expect(try json(#require(outcome.liveActivity?.phoneState))["swipe_reportable"] as? Bool == true)
    }

    @Test("every activity value matches one the vault Action reads")
    func activityValuesMatchTheVault() {
        #expect(LiveActivityPhoneState.Activity.allCases.map(\.rawValue).sorted() == ["dismissed", "none", "running", "unknown"])
    }
}

// MARK: - Logging

@Suite("Live Activity: logging")
struct LiveActivityLoggingTests {
    @Test("decisions log under the activity category with block ids, never plan text")
    func logsNoPlanText() async throws {
        let feed = try Fixture.mutatedFirstBlock("feed-2026-11-20") { $0["task"] = planMarker }
        let r = try rig(feed: feed)
        _ = await r.refresher.refresh(trigger: .appLaunch, at: inBlock1)
        _ = await r.refresher.refresh(trigger: .clockTick, at: ny("2026-11-20 10:45"))
        _ = await r.refresher.refresh(trigger: .appLaunch, at: nothingLeftAt)

        let lines = r.recorder.messages(nil, .activity)
        #expect(lines.contains { $0.contains("2026-11-20#1") })
        #expect(r.recorder.entries.allSatisfy { !$0.message.contains(planMarker) })
    }
}
