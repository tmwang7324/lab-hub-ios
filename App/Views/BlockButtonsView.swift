// Done, Failed and Skipped on the current work block, and the line that says a tap is still waiting to be
// sent. Buttons show only inside a work block: never in a break, while waiting, or with nothing left.
// Failed opens the what-happened form (the form sends the Failed event, #30).

import LabHubCore
import SwiftUI

struct BlockButtonsView: View {
    let moment: Moment
    /// Blocks with a tap waiting or tapped in this session, so a block can't be marked twice by accident.
    let marked: [String: TapStatus]
    /// Today's rows: a block the plan already shows as answered gets no buttons either (after a restart, say).
    let timeline: [TimelineRow]
    let mark: (TapStatus) -> Void
    let openWhatHappened: (String) -> Void

    var body: some View {
        if case .inBlock(_, let blockID, _, _, _) = moment {
            if let status = marked[blockID] {
                Label("Marked \(Self.name(status))", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if let answered = timeline.first(where: { $0.blockID == blockID && $0.status != .planned }) {
                Label("The plan has this block as \(String(describing: answered.status))", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) {
                    Button("Done") { mark(.done) }.tint(.green)
                    Button("Failed") { openWhatHappened(blockID) }.tint(.red)
                    Button("Skipped") { mark(.skipped) }.tint(.gray)
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private static func name(_ status: TapStatus) -> String {
        switch status {
        case .done: "Done"
        case .failed: "Failed"
        case .skipped: "Skipped"
        }
    }
}

/// "2 taps are waiting to be sent" while the queue holds something, with the reason when it is stuck, and
/// one line for a tap that did not go through.
struct PendingTapsView: View {
    let count: Int
    let problem: SendProblem?
    let notice: String?

    var body: some View {
        if count > 0 {
            VStack(alignment: .leading, spacing: 2) {
                Label(count == 1 ? "1 tap is waiting to be sent" : "\(count) taps are waiting to be sent", systemImage: "arrow.up.circle")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                if let problem {
                    Text(Self.explain(problem))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        if let notice {
            Label(notice, systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.red)
        }
    }

    static func explain(_ problem: SendProblem) -> String {
        switch problem {
        case .noToken: "No GitHub token is stored."
        case .tokenRejected: "GitHub refused the request. The token needs Actions read and write on the vault repo, and the log-block workflow must be on its main branch."
        case .offline: "Offline. It will try again."
        case .vault: "The vault has not confirmed it yet. It will try again."
        }
    }
}

// MARK: - Previews

private let previewStart = Date(timeIntervalSince1970: 1_800_000_000)

#Preview("Buttons in a work block") {
    List {
        BlockButtonsView(moment: .inBlock(text: "Write the report", blockID: "2026-11-20#1", start: previewStart, end: previewStart.addingTimeInterval(3000)),
                         marked: [:], timeline: [], mark: { _ in }, openWhatHappened: { _ in })
        PendingTapsView(count: 2, problem: .tokenRejected, notice: nil)
    }
}

#Preview("Marked, and no buttons in a break") {
    List {
        BlockButtonsView(moment: .inBlock(text: "Write the report", blockID: "2026-11-20#1", start: previewStart, end: previewStart.addingTimeInterval(3000)),
                         marked: ["2026-11-20#1": .done], timeline: [], mark: { _ in }, openWhatHappened: { _ in })
        BlockButtonsView(moment: .inBreak(text: "Lunch", blockID: "2026-11-20#2", start: previewStart, end: previewStart.addingTimeInterval(3000)),
                         marked: [:], timeline: [], mark: { _ in }, openWhatHappened: { _ in })
        PendingTapsView(count: 0, problem: nil, notice: "The vault did not accept a tap.")
    }
}
