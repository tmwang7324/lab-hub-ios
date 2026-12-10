// The Live Activity's three buttons (spec #8, #29, #30). This file is compiled into the app and the widget
// extension: the extension draws `Button(intent:)`, and the system runs `perform()` in the app process
// because these are `LiveActivityIntent`s.
//
// Done and Skipped queue a Block event for the block and try to send it for a few seconds (the tap is saved
// first, so it survives the process ending). Failed opens the app to the what-happened form, which sends the
// Failed event with its note. Logs name the block id and nothing else (never plan text, ADR 0003).

import AppIntents
import LabHubCore

struct DoneIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Done"

    @Parameter(title: "Block")
    var blockID: String

    @Parameter(title: "Task digest")
    var taskDigest: String

    @Parameter(title: "Matching tasks")
    var originalTaskCount: Int?

    init() { blockID = ""; taskDigest = ""; originalTaskCount = nil }
    init(blockID: String, expectedIdentity: BlockIdentity? = nil) {
        self.blockID = blockID
        self.taskDigest = expectedIdentity?.taskDigest ?? ""
        self.originalTaskCount = expectedIdentity?.originalTaskCount
    }

    func perform() async throws -> some IntentResult {
        guard let expected = renderedIdentity(blockID: blockID, digest: taskDigest, count: originalTaskCount) else { return .result() }
        await EventQueueHost.markFromIntent(blockID: blockID, status: .done, expectedIdentity: expected)
        return .result()
    }
}

struct SkippedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Skipped"

    @Parameter(title: "Block")
    var blockID: String

    @Parameter(title: "Task digest")
    var taskDigest: String

    @Parameter(title: "Matching tasks")
    var originalTaskCount: Int?

    init() { blockID = ""; taskDigest = ""; originalTaskCount = nil }
    init(blockID: String, expectedIdentity: BlockIdentity? = nil) {
        self.blockID = blockID
        self.taskDigest = expectedIdentity?.taskDigest ?? ""
        self.originalTaskCount = expectedIdentity?.originalTaskCount
    }

    func perform() async throws -> some IntentResult {
        guard let expected = renderedIdentity(blockID: blockID, digest: taskDigest, count: originalTaskCount) else { return .result() }
        await EventQueueHost.markFromIntent(blockID: blockID, status: .skipped, expectedIdentity: expected)
        return .result()
    }
}

struct FailedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Failed"
    /// Opens the app (after an unlock if the phone is locked), where the what-happened form shows.
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Block")
    var blockID: String

    @Parameter(title: "Task digest")
    var taskDigest: String

    @Parameter(title: "Matching tasks")
    var originalTaskCount: Int?

    init() { blockID = ""; taskDigest = ""; originalTaskCount = nil }
    init(blockID: String, expectedIdentity: BlockIdentity? = nil) {
        self.blockID = blockID
        self.taskDigest = expectedIdentity?.taskDigest ?? ""
        self.originalTaskCount = expectedIdentity?.originalTaskCount
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        LabHubLog.shared.info(.activity, "button Failed pressed for \(blockID)")
        guard let expected = renderedIdentity(blockID: blockID, digest: taskDigest, count: originalTaskCount),
              await EventQueueHost.canMark(blockID: blockID, expectedIdentity: expected) else { return .result() }
        WhatHappenedRouter.shared.show(blockID: blockID, expectedIdentity: expected)
        return .result()
    }
}

/// An intent carries only the rendered digest/count, never the task or note. Older buttons with no
/// captured identity cannot establish which task was shown and therefore do not mark a replacement.
private func renderedIdentity(blockID: String, digest: String, count: Int?) -> BlockIdentity? {
    let parts = blockID.split(separator: "#", omittingEmptySubsequences: false)
    guard parts.count == 2, let row = Int(parts[1]), row > 0,
          digest.count == 64, digest.allSatisfy({ $0.isHexDigit }),
          let count, count > 0 else { return nil }
    return BlockIdentity(planDate: String(parts[0]), taskDigest: digest.lowercased(), row: row,
                         originalTaskCount: count)
}
