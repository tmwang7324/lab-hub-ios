// The Live Activity's three buttons (spec #8). This file is compiled into the app and the widget
// extension: the extension draws `Button(intent:)`, and the system runs `perform()` in the app process
// because these are `LiveActivityIntent`s.
//
// In this slice the buttons only record that they were pressed. Done and Failed write one line under
// `activity` with the block id and nothing else (never plan text, ADR 0003). What happened? opens the app
// to an empty text screen that sends nothing (`WhatHappenedRouter` carries the block id to it).

import AppIntents
import LabHubCore

struct DoneIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Done"

    @Parameter(title: "Block")
    var blockID: String

    init() { blockID = "" }
    init(blockID: String) { self.blockID = blockID }

    func perform() async throws -> some IntentResult {
        LabHubLog.shared.info(.activity, "button Done pressed for \(blockID)")
        return .result()
    }
}

struct FailedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Failed"

    @Parameter(title: "Block")
    var blockID: String

    init() { blockID = "" }
    init(blockID: String) { self.blockID = blockID }

    func perform() async throws -> some IntentResult {
        LabHubLog.shared.info(.activity, "button Failed pressed for \(blockID)")
        return .result()
    }
}

struct WhatHappenedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "What happened?"
    /// Opens the app (after an unlock if the phone is locked), where the text screen shows.
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Block")
    var blockID: String

    init() { blockID = "" }
    init(blockID: String) { self.blockID = blockID }

    @MainActor
    func perform() async throws -> some IntentResult {
        LabHubLog.shared.info(.activity, "button What happened? pressed for \(blockID)")
        WhatHappenedRouter.shared.show(blockID: blockID)
        return .result()
    }
}
