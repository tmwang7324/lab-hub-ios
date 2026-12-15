// The Live Activity's buttons: Done and Skip (spec #50, #53; Failed is gone, ADR 0008). This file is
// compiled into the app and the widget extension: the extension draws `Button(intent:)`, and the system runs `perform()` in the app process
// because these are `LiveActivityIntent`s.
//
// Done queues a Block event for the block and tries to send it for a few seconds (the tap is saved first, so
// it survives the process ending). Skip opens the app to the what-happened form, which sends the Skipped
// event with its note (empty allowed). Logs name the block id and nothing else (never plan text, ADR 0003).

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
    static let title: LocalizedStringResource = "Skip"
    /// Opens the app (after an unlock if the phone is locked), where the what-happened form shows. Submitting it
    /// marks the block skipped; closing it marks nothing.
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
        LabHubLog.shared.info(.activity, "button Skip pressed for \(blockID)")
        guard let expected = renderedIdentity(blockID: blockID, digest: taskDigest, count: originalTaskCount),
              await EventQueueHost.canMark(blockID: blockID, expectedIdentity: expected) else { return .result() }
        WhatHappenedRouter.shared.show(blockID: blockID, expectedIdentity: expected)
        return .result()
    }
}

/// Kept only so `Widget/LiveActivity/LabHubLiveActivity.swift` still compiles until it drops its Failed
/// button (#53). It now opens the Skip form; nothing creates `failed`. Delete with that button.
typealias FailedIntent = SkippedIntent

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
