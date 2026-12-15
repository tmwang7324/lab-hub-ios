// Done and Skip on the current work block, and the line that says a tap is still waiting to be sent.
// Buttons show only inside a work block: never in a break, while waiting, or with nothing left. Skip opens
// the what-happened form (the form sends the Skipped event, #53). The timeline rows offer the same two
// buttons for any block that can still be marked (`TimelineRowView`).

import LabHubCore
import SwiftUI

struct BlockButtonsView: View {
    let moment: Moment
    /// Blocks with a tap waiting or tapped in this session, so a block can't be marked twice by accident.
    let marked: [String: WaitingMark]
    /// Today's rows: a block the plan already shows as answered gets no buttons either (after a restart, say).
    let timeline: [TimelineRow]
    let mark: (String, TapStatus) -> Void
    let openWhatHappened: (String) -> Void

    var body: some View {
        if case .inBlock(_, let blockID, _, _, _) = moment {
            let row = timeline.first { $0.blockID == blockID }
            if let row, !row.canMark {
                // The plan's status is final and replaces any "Marked" line.
                Label("The plan has this block as \(String(describing: row.status))", systemImage: "checkmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if let waiting = marked[blockID] {
                MarkedLabel(waiting: waiting, end: row?.end)
            } else {
                BlockActionButtons(done: { mark(blockID, .done) }, skip: { openWhatHappened(blockID) })
            }
        }
    }
}

/// Done and Skip side by side. Skip opens the what-happened form; it marks nothing by itself.
struct BlockActionButtons: View {
    let done: () -> Void
    let skip: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button("Done", action: done).tint(.green)
            Button("Skip", action: skip).tint(.gray)
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity)
    }
}

/// "Marked done", "Marked done (late)" or "Marked skipped": a tap that is waiting for the feed to show it.
/// The late test is the phone's copy of the vault's minute rule (`LateDone`) and only picks the words; the
/// vault decides what is recorded. Without the block's end it says plain "Marked done".
struct MarkedLabel: View {
    let waiting: WaitingMark
    let end: Date?

    var body: some View {
        Label(Self.text(waiting, end: end), systemImage: "checkmark.circle")
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    static func text(_ waiting: WaitingMark, end: Date?) -> String {
        switch waiting.status {
        case .done:
            if let end, let zone = TimeZone(identifier: "America/New_York"),
               LateDone.isLateDone(tappedAt: waiting.tappedAt, end: end, timeZone: zone) {
                return "Marked done (late)"
            }
            return "Marked done"
        case .skipped: return "Marked skipped"
        case .failed: return "Marked failed"  // only an older build's queued tap; nothing here creates it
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
                         marked: [:], timeline: [], mark: { _, _ in }, openWhatHappened: { _ in })
        PendingTapsView(count: 2, problem: .tokenRejected, notice: nil)
    }
}

#Preview("Marked, and no buttons in a break") {
    List {
        BlockButtonsView(moment: .inBlock(text: "Write the report", blockID: "2026-11-20#1", start: previewStart, end: previewStart.addingTimeInterval(3000)),
                         marked: ["2026-11-20#1": WaitingMark(status: .done, tappedAt: previewStart)], timeline: [], mark: { _, _ in }, openWhatHappened: { _ in })
        BlockButtonsView(moment: .inBreak(text: "Lunch", blockID: "2026-11-20#2", start: previewStart, end: previewStart.addingTimeInterval(3000)),
                         marked: [:], timeline: [], mark: { _, _ in }, openWhatHappened: { _ in })
        PendingTapsView(count: 0, problem: nil, notice: "The vault did not accept a tap.")
    }
}
