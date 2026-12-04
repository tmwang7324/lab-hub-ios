// STUB owned by ticket #22 (the app side of the Live Activity: start, update, end, buttons).
// `AppModel` calls `didRefresh` after every refresh, with the outcome that is now on screen, so #22 only
// fills this file. The attributes type is Shared/LabHubActivityAttributes.swift.

import LabHubCore

@MainActor
enum LiveActivityHost {
    static func didRefresh(_ outcome: RefreshOutcome, trigger: RefreshTrigger) async {}
}
