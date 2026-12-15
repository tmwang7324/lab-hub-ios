// Carries "open the what-happened form" from the intent (which runs in the app process) to the app's
// view. The extension compiles this file too but never calls it. The app shows `WhatHappenedView` while
// `pending` is set (see App/LiveActivity/WhatHappenedView.swift).

import Foundation
import LabHubCore
import Observation

@MainActor
@Observable
final class WhatHappenedRouter {
    static let shared = WhatHappenedRouter()

    struct Request: Identifiable, Equatable {
        let id = UUID()
        /// The block id and optional digest snapshot; the form never needs task text itself.
        let blockID: String
        /// The identity displayed by a Live Activity, retained while the note is being written.
        var expectedIdentity: BlockIdentity? = nil
        /// What Submit sends: `.skipped` for Skip, `.done` for Done on a block that was skipped earlier.
        var status: TapStatus = .skipped
    }

    /// Set when the button is pressed; the app clears it when the screen is dismissed.
    var pending: Request?

    func show(blockID: String, expectedIdentity: BlockIdentity? = nil, status: TapStatus = .skipped) {
        pending = Request(blockID: blockID, expectedIdentity: expectedIdentity, status: status)
    }
}
