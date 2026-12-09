// Carries "open the what-happened form" from the intent (which runs in the app process) to the app's
// view. The extension compiles this file too but never calls it. The app shows `WhatHappenedView` while
// `pending` is set (see App/LiveActivity/WhatHappenedView.swift).

import Foundation
import Observation

@MainActor
@Observable
final class WhatHappenedRouter {
    static let shared = WhatHappenedRouter()

    struct Request: Identifiable, Equatable {
        let id = UUID()
        /// Only the block id: the form sends it with the note, and never needs plan text itself.
        let blockID: String
    }

    /// Set when the button is pressed; the app clears it when the screen is dismissed.
    var pending: Request?

    func show(blockID: String) {
        pending = Request(blockID: blockID)
    }
}
