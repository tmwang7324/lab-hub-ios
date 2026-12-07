// Placeholder Moments for previews and the gallery. This repo is public (ADR 0004): placeholder text only,
// never real plan text.

import Foundation
import LabHubCore

enum MomentSamples {
    private static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static var end: Date { start.addingTimeInterval(90 * 60) }

    static let inBlock = Moment.inBlock(text: "Sample task", blockID: "2026-01-01#1", start: start, end: end)
    static let inBlockStale = Moment.inBlock(text: "Sample task", blockID: "2026-01-01#1", start: start, end: end, isStale: true)
    static let inBlockPrivate = Moment.inBlock(text: "Busy", blockID: "2026-01-01#2", start: start, end: end)
    static let inBreak = Moment.inBreak(text: "Sample break", blockID: "2026-01-01#3", start: start, end: end)
    static let inBreakStale = Moment.inBreak(text: "Sample break", blockID: "2026-01-01#3", start: start, end: end, isStale: true)
    static let waiting = Moment.waiting(text: "Sample next task", blockID: "2026-01-01#4", start: start, end: end)
    static let waitingStale = Moment.waiting(text: "Sample next task", blockID: "2026-01-01#4", start: start, end: end, isStale: true)
    static let waitingPrivate = Moment.waiting(text: "Busy", blockID: "2026-01-01#5", start: start, end: end)

    /// Every case, stale and private included, in the order the previews show them.
    static let all: [Moment] = [inBlock, inBlockStale, inBlockPrivate, inBreak, inBreakStale,
                                waiting, waitingStale, waitingPrivate, .nothingLeft, .cantRefresh]
}
