// Done, Failed and Skipped on the current work block, and the line that says a tap is still waiting to be
// sent. Buttons show only inside a work block: never in a break, while waiting, or with nothing left.
// Failed opens the what-happened form (the form sends the Failed event, #30).

import LabHubCore
import SwiftUI

struct BlockButtonsView: View {
    let moment: Moment
    /// Blocks tapped in this session, so a block can't be marked twice by accident.
    let marked: [String: TapStatus]
    let mark: (TapStatus) -> Void
    let openWhatHappened: (String) -> Void

    var body: some View {
        if case .inBlock(_, let blockID, _, _, _) = moment {
            if let status = marked[blockID] {
                Label("Marked \(Self.name(status))", systemImage: "checkmark.circle")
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

/// "2 taps are waiting to be sent", shown only while the queue holds something.
struct PendingTapsView: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Label(count == 1 ? "1 tap is waiting to be sent" : "\(count) taps are waiting to be sent", systemImage: "arrow.up.circle")
                .font(.footnote)
                .foregroundStyle(.orange)
        }
    }
}

// MARK: - Previews

private let previewStart = Date(timeIntervalSince1970: 1_800_000_000)

#Preview("Buttons in a work block") {
    List {
        BlockButtonsView(moment: .inBlock(text: "Write the report", blockID: "2026-11-20#1", start: previewStart, end: previewStart.addingTimeInterval(3000)),
                         marked: [:], mark: { _ in }, openWhatHappened: { _ in })
        PendingTapsView(count: 2)
    }
}

#Preview("Marked, and no buttons in a break") {
    List {
        BlockButtonsView(moment: .inBlock(text: "Write the report", blockID: "2026-11-20#1", start: previewStart, end: previewStart.addingTimeInterval(3000)),
                         marked: ["2026-11-20#1": .done], mark: { _ in }, openWhatHappened: { _ in })
        BlockButtonsView(moment: .inBreak(text: "Lunch", blockID: "2026-11-20#2", start: previewStart, end: previewStart.addingTimeInterval(3000)),
                         marked: [:], mark: { _ in }, openWhatHappened: { _ in })
    }
}
