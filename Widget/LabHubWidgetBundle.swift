// The widget extension's entry point. It only lists the two widgets, so #21 and #22 never share a file:
// #21 owns Widgets/MomentWidget.swift (type `MomentWidget`), #22 owns LiveActivity/LabHubLiveActivity.swift
// (type `LabHubLiveActivity`). Keep those type names.

import SwiftUI
import WidgetKit

@main
struct LabHubWidgetBundle: WidgetBundle {
    var body: some Widget {
        MomentWidget()
        LabHubLiveActivity()
    }
}
