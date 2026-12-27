// The deadlines section under the timeline: overdue in red, then the next 14 days, then a count of the
// rest. Read-only: deadlines are ticked in Obsidian. Rows come from `DeadlineList.section`.

import LabHubCore
import SwiftUI

struct DeadlinesView: View {
    let section: DeadlineSection

    var body: some View {
        if section.isStale {
            Text("Deadlines may be out of date")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if section.overdue.isEmpty && section.upcoming.isEmpty {
            Text("No deadlines in the next 14 days")
                .foregroundStyle(.secondary)
        }
        ForEach(section.overdue + section.upcoming) { row in
            DeadlineRowView(row: row)
        }
        if section.laterCount > 0 {
            Text("\(section.laterCount) more after the next 14 days")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

struct DeadlineRowView: View {
    let row: DeadlineRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(row.dateLabel)
                .font(.caption.monospacedDigit())
                .foregroundStyle(row.isOverdue ? Color.red : Color.secondary)
                .frame(width: 80, alignment: .leading)
            Text(row.text)
                .foregroundStyle(row.isOverdue ? Color.red : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(Self.name(row.priority))
                .font(.caption)
                .foregroundStyle(row.isOverdue ? Color.red : Color.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(row.isOverdue ? "Overdue, " : "")\(row.dateLabel), \(row.text), \(Self.name(row.priority)) priority")
    }

    private static func name(_ priority: DeadlineRow.Priority) -> String {
        switch priority {
        case .high: "High"
        case .med: "Med"
        case .low: "Low"
        }
    }
}

// MARK: - Previews

#Preview("Deadlines") {
    List {
        Section("Deadlines") {
            DeadlinesView(section: DeadlineSection(
                overdue: [DeadlineRow(id: "1", dateLabel: "Thu Nov 19", text: "Send the form", priority: .high, isOverdue: true)],
                upcoming: [DeadlineRow(id: "2", dateLabel: "Today", text: "Read the paper", priority: .med, isOverdue: false)],
                laterCount: 3, isStale: true))
        }
    }
}

#Preview("Deadlines, empty window") {
    List {
        Section("Deadlines") {
            DeadlinesView(section: DeadlineSection(overdue: [], upcoming: [], laterCount: 2, isStale: false))
        }
    }
}
