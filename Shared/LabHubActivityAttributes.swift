// The Live Activity's attributes, compiled into both the app (which starts the activity) and the widget
// extension (which draws it). The type name is load-bearing: the vault Action sends push-to-start with
// the attributes type `LabHubActivityAttributes`, so renaming it breaks pushes (ADR 0003).
//
// There are no fixed attributes; everything that changes is `LiveActivityContentState` (block id and times,
// never plan text).

import ActivityKit
import LabHubCore

struct LabHubActivityAttributes: ActivityAttributes {
    typealias ContentState = LiveActivityContentState

    init() {}
}
