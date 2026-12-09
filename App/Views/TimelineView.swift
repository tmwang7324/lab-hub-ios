// The whole day at a glance: every block of today's plan with its time, task and status, the current
// block in orange. Rows come from `DayTimeline.rows`, which already applies the private rule ("Busy").

import LabHubCore
import SwiftUI

struct DayTimelineView: View {
    let rows: [TimelineRow]

    var body: some View {
        if rows.isEmpty {
            Text("No plan for today")
                .foregroundStyle(.secondary)
        } else {
            ForEach(rows) { row in
                TimelineRowView(row: row)
            }
        }
    }
}

struct TimelineRowView: View {
    let row: TimelineRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(Self.time(row.start))\u{2013}\(Self.time(row.end))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(row.isCurrent ? .orange : .secondary)
                .frame(width: 112, alignment: .leading)
            Text(row.text)
                .font(row.isCurrent ? .body.bold() : .body)
                .foregroundStyle(row.isCurrent ? .orange : (row.isBreak ? .secondary : .primary))
                .frame(maxWidth: .infinity, alignment: .leading)
            Label(Self.name(row.status), systemImage: Self.symbol(row.status))
                .labelStyle(.iconOnly)
                .foregroundStyle(row.isCurrent ? .orange : Self.tint(row.status))
        }
        .listRowBackground(row.isCurrent ? Color.orange.opacity(0.15) : nil)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Self.time(row.start)) to \(Self.time(row.end)), \(row.text), \(Self.name(row.status))\(row.isCurrent ? ", current" : "")")
    }

    private static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private static func name(_ status: TimelineRow.Status) -> String {
        switch status {
        case .planned: "Planned"
        case .done: "Done"
        case .failed: "Failed"
        case .skipped: "Skipped"
        case .missed: "Missed"
        }
    }

    private static func symbol(_ status: TimelineRow.Status) -> String {
        switch status {
        case .planned: "circle"
        case .done: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .skipped: "arrow.uturn.right.circle"
        case .missed: "questionmark.circle"
        }
    }

    private static func tint(_ status: TimelineRow.Status) -> Color {
        switch status {
        case .planned: .secondary
        case .done: .green
        case .failed: .red
        case .skipped: .secondary
        case .missed: .yellow
        }
    }
}

// MARK: - Previews

private func previewRow(_ id: Int, _ text: String, _ status: TimelineRow.Status, current: Bool = false, isBreak: Bool = false) -> TimelineRow {
    let start = Date(timeIntervalSince1970: 1_800_000_000 + Double(id) * 3600)
    return TimelineRow(blockID: "2026-11-20#\(id)", start: start, end: start.addingTimeInterval(3000),
                       text: text, status: status, isBreak: isBreak, isCurrent: current)
}

#Preview("Timeline, mid-day") {
    List {
        Section("Today") {
            DayTimelineView(rows: [
                previewRow(1, "Write the report", .done),
                previewRow(2, "Busy", .failed),
                previewRow(3, "Review the notes", .planned, current: true),
                previewRow(4, "Lunch", .planned, isBreak: true),
                previewRow(5, "Read the paper", .missed),
                previewRow(6, "Tidy the desk", .skipped),
            ])
        }
    }
}

#Preview("Timeline, no plan") {
    List { Section("Today") { DayTimelineView(rows: []) } }
}
