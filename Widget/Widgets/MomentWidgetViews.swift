// The lock screen face of a Moment: one rectangular widget (the only family; inline and circular were
// dropped 2026-12-07 to keep the lock screen uncluttered). Display only: a tap opens the app (a widget
// does that by default).
//
// Every Moment case is drawn. Staleness shows as an exclamation mark and "May be out of
// date"; a private block's Moment already holds only "Busy", so the text is drawn as given and nothing
// private can appear here.

import LabHubCore
import SwiftUI
import WidgetKit

/// What a Moment looks like, independent of the family: pure mapping, so each family reads the same facts.
struct MomentFace {
    let symbol: String
    /// One word for the kind: "Work", "Break", "Next".
    let label: String
    /// The block's text, or the state's one-line message.
    let text: String
    let start: Date?
    let end: Date?
    let isStale: Bool
    /// A waiting Moment says "at <start>" instead of "until <end>".
    let isWaiting: Bool

    init(_ moment: Moment) {
        switch moment {
        case .inBlock(let text, _, let start, let end, let isStale):
            self.init(symbol: "briefcase.fill", label: "Work", text: text, start: start, end: end, isStale: isStale, isWaiting: false)
        case .inBreak(let text, _, let start, let end, let isStale):
            self.init(symbol: "cup.and.saucer.fill", label: "Break", text: text, start: start, end: end, isStale: isStale, isWaiting: false)
        case .waiting(let text, _, let start, let end, let isStale):
            self.init(symbol: "clock.fill", label: "Next", text: text, start: start, end: end, isStale: isStale, isWaiting: true)
        case .nothingLeft:
            self.init(symbol: "checkmark.circle.fill", label: "Done", text: "Nothing left", start: nil, end: nil, isStale: false, isWaiting: false)
        case .cantRefresh:
            self.init(symbol: "exclamationmark.triangle.fill", label: "Can't refresh", text: "Open Lab Hub", start: nil, end: nil, isStale: false, isWaiting: false)
        }
    }

    private init(symbol: String, label: String, text: String, start: Date?, end: Date?, isStale: Bool, isWaiting: Bool) {
        self.symbol = symbol
        self.label = label
        self.text = text
        self.start = start
        self.end = end
        self.isStale = isStale
        self.isWaiting = isWaiting
    }

    /// The time the line shows: the start for a waiting block, the end otherwise.
    var keyTime: Date? { isWaiting ? start : end }
    var timeWord: String { isWaiting ? "at" : "until" }
}

struct MomentWidgetView: View {
    let entry: MomentEntry

    var body: some View {
        RectangularMomentView(face: MomentFace(entry.moment))
    }
}

struct RectangularMomentView: View {
    let face: MomentFace

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: face.symbol)
                Text(face.label).font(.headline)
                if face.isStale {
                    Spacer(minLength: 0)
                    Image(systemName: "exclamationmark.circle")
                }
            }
            Text(face.text)
                .font(.body)
                .lineLimit(2)
            if let time = face.keyTime {
                Text("\(face.timeWord) \(time, format: .dateTime.hour().minute())")
                    .font(.caption)
            }
            if face.isStale {
                Text("May be out of date")
                    .font(.caption2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetAccentable()
    }
}

// MARK: - Preview: every Moment case on the timeline (stale and private included).

private let previewEntries = MomentSamples.all.enumerated().map { index, moment in
    MomentEntry(date: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(index)), moment: moment)
}

#Preview("Rectangular", as: .accessoryRectangular) {
    MomentWidget()
} timeline: {
    for entry in previewEntries { entry }
}
