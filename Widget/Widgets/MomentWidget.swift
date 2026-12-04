// PLACEHOLDER owned by ticket #21 (inline, rectangular and circular lock screen widgets).
// Replace the provider and view; keep the type name `MomentWidget`, which the bundle lists.

import SwiftUI
import WidgetKit

struct PlaceholderEntry: TimelineEntry {
    let date: Date
}

struct PlaceholderProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlaceholderEntry { PlaceholderEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (PlaceholderEntry) -> Void) {
        completion(PlaceholderEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<PlaceholderEntry>) -> Void) {
        completion(Timeline(entries: [PlaceholderEntry(date: .now)], policy: .never))
    }
}

struct MomentWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LabHubMoment", provider: PlaceholderProvider()) { _ in
            Text("Lab Hub")
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Lab Hub")
        .description("Where you are in today's plan.")
        .supportedFamilies([.accessoryInline, .accessoryRectangular, .accessoryCircular])
    }
}
