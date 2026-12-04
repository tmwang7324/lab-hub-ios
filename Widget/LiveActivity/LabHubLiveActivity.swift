// PLACEHOLDER owned by ticket #22 (the Live Activity's lock screen view and Dynamic Island).
// Replace the views; keep the type name `LabHubLiveActivity`, which the bundle lists.

import ActivityKit
import SwiftUI
import WidgetKit

struct LabHubLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LabHubActivityAttributes.self) { _ in
            Text("Lab Hub")
                .padding()
        } dynamicIsland: { _ in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) { Text("Lab Hub") }
            } compactLeading: {
                Text("LH")
            } compactTrailing: {
                EmptyView()
            } minimal: {
                Text("LH")
            }
        }
    }
}
