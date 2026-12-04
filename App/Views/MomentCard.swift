// The current Moment, one card. It switches over every Moment case with no default, so a new case
// breaks the build here. Text comes from the Moment, which already applies the private rule ("Busy").

import LabHubCore
import SwiftUI

struct MomentCard: View {
    let moment: Moment
    let problem: RefreshProblem?

    var body: some View {
        let shown = Presentation(moment)
        VStack(alignment: .leading, spacing: 6) {
            Text(shown.heading)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
            Text(shown.title)
                .font(.title2.bold())
            if let detail = shown.detail {
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if shown.isStale {
                Label("The feed may be out of date", systemImage: "clock.badge.exclamationmark")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if let problem {
                Label(problem.message, systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// What to say for each case.
    private struct Presentation {
        var heading: String
        var title: String
        var detail: String?
        var isStale = false

        init(_ moment: Moment) {
            switch moment {
            case .inBlock(let text, _, _, let end, let isStale):
                self.init(heading: "In a block", title: text, detail: "Until \(Self.time(end))", isStale: isStale)
            case .inBreak(let text, _, _, let end, let isStale):
                self.init(heading: "Break", title: text, detail: "Until \(Self.time(end))", isStale: isStale)
            case .waiting(let text, _, let start, let end, let isStale):
                self.init(heading: "Next block", title: text, detail: "\(Self.time(start)) to \(Self.time(end))", isStale: isStale)
            case .nothingLeft:
                self.init(heading: "Nothing left", title: "Nothing left today", detail: nil)
            case .cantRefresh:
                self.init(heading: "Can't refresh", title: "No usable plan", detail: "Pull down to try again.")
            }
        }

        private init(heading: String, title: String, detail: String?, isStale: Bool = false) {
            self.heading = heading
            self.title = title
            self.detail = detail
            self.isStale = isStale
        }

        private static func time(_ date: Date) -> String {
            date.formatted(date: .omitted, time: .shortened)
        }
    }
}

// MARK: - Previews (every Moment case, stale and private)

private enum PreviewTimes {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let end = start.addingTimeInterval(50 * 60)
}

private func previewCard(_ moment: Moment, problem: RefreshProblem? = nil) -> some View {
    MomentCard(moment: moment, problem: problem).padding()
}

#Preview("In block") {
    previewCard(.inBlock(text: "Write the report", blockID: "2026-11-20#1", start: PreviewTimes.start, end: PreviewTimes.end))
}

#Preview("In block, stale") {
    previewCard(.inBlock(text: "Write the report", blockID: "2026-11-20#1", start: PreviewTimes.start, end: PreviewTimes.end, isStale: true))
}

#Preview("In block, private") {
    previewCard(.inBlock(text: "Busy", blockID: "2026-11-20#2", start: PreviewTimes.start, end: PreviewTimes.end))
}

#Preview("In break") {
    previewCard(.inBreak(text: "Lunch", blockID: "2026-11-20#3", start: PreviewTimes.start, end: PreviewTimes.end))
}

#Preview("In break, stale") {
    previewCard(.inBreak(text: "Lunch", blockID: "2026-11-20#3", start: PreviewTimes.start, end: PreviewTimes.end, isStale: true))
}

#Preview("Waiting") {
    previewCard(.waiting(text: "Review notes", blockID: "2026-11-20#4", start: PreviewTimes.start, end: PreviewTimes.end))
}

#Preview("Waiting, stale") {
    previewCard(.waiting(text: "Review notes", blockID: "2026-11-20#4", start: PreviewTimes.start, end: PreviewTimes.end, isStale: true))
}

#Preview("Waiting, private") {
    previewCard(.waiting(text: "Busy", blockID: "2026-11-20#5", start: PreviewTimes.start, end: PreviewTimes.end))
}

#Preview("Nothing left") {
    previewCard(.nothingLeft)
}

#Preview("Can't refresh") {
    previewCard(.cantRefresh, problem: .tokenRejected)
}

#Preview("In block with a refresh problem") {
    previewCard(.inBlock(text: "Write the report", blockID: "2026-11-20#1", start: PreviewTimes.start, end: PreviewTimes.end),
                problem: .networkFailure)
}
