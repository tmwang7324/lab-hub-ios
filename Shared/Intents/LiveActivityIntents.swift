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

    init() { blockID = "" }
    init(blockID: String) { self.blockID = blockID }

    func perform() async throws -> some IntentResult {
        await EventQueueHost.markFromIntent(blockID: blockID, status: .done)
        return .result()
    }
}

struct SkippedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Skipped"

    @Parameter(title: "Block")
    var blockID: String

    init() { blockID = "" }
    init(blockID: String) { self.blockID = blockID }

    func perform() async throws -> some IntentResult {
        await EventQueueHost.markFromIntent(blockID: blockID, status: .skipped)
        return .result()
    }
}

struct FailedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Failed"
    /// Opens the app (after an unlock if the phone is locked), where the what-happened form shows.
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Block")
    var blockID: String

    init() { blockID = "" }
    init(blockID: String) { self.blockID = blockID }

    @MainActor
    func perform() async throws -> some IntentResult {
        LabHubLog.shared.info(.activity, "button Failed pressed for \(blockID)")
        WhatHappenedRouter.shared.show(blockID: blockID)
        return .result()
    }
}
