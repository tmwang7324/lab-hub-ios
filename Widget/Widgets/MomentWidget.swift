// The lock screen widgets (#21): inline, rectangular and circular faces of the current Moment.
// The bundle lists this type by name (`MomentWidget`); keep it. A tap opens the app, which is what a
// widget without a deep link does.

import SwiftUI
import WidgetKit

struct MomentWidget: Widget {
    static let kind = "LabHubMoment"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: MomentTimelineProvider()) { entry in
            MomentWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Lab Hub")
        .description("Where you are in today's plan.")
        .supportedFamilies([.accessoryInline, .accessoryRectangular, .accessoryCircular])
    }
}
