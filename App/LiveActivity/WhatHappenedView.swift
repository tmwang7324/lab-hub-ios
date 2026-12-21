// The what-happened form (#30, #53): a text field and Submit. Submitting marks the block skipped and sends the
// note with it; an empty note just marks it. Opened by Done on a block that was skipped earlier, it marks the
// block done instead, and the vault records failed when the tap is after the block's end (ADR 0008). Presented from the app's root while
// `WhatHappenedRouter.shared.pending` is set. The text lives in this view until it is handed to the Event
// queue (which keeps it until the vault has it). It is never logged.

import LabHubCore
import SwiftUI

struct WhatHappenedView: View {
    @State private var text = ""
    let blockID: String
    /// What Submit marks: `.skipped`, or `.done` for a block that was skipped earlier.
    var status: TapStatus = .skipped
    /// The block's end, to say whether a Done will be recorded as failed. Nil: no prediction.
    var end: Date? = nil
    /// Marks the block with the note (nil for an empty note).
    let submit: (String, String?) -> Void
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What happened?", text: $text, axis: .vertical)
                        .lineLimit(4...10)
                } footer: {
                    Text(Self.footer(status: status, end: end, now: .now))
                }
            }
            .navigationTitle("What happened?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: close)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Submit") {
                        submit(blockID, WhatHappenedNote.normalized(text))
                        close()
                    }
                }
            }
        }
    }
}

extension WhatHappenedView {
    /// The form's footer: what Submit will record. For a Done, the late test is the phone's copy of the
    /// vault's minute rule (`LateDone`); the vault makes the real call.
    static func footer(status: TapStatus, end: Date?, now: Date) -> String {
        switch status {
        case .done:
            if let end, let zone = TimeZone(identifier: "America/New_York"),
               LateDone.isLateDone(tappedAt: now, end: end, timeZone: zone) {
                return "It's past this block's end, so Submitting records it as failed (finished late). The note is added under your Skip note; that one stays. Cancel marks nothing."
            }
            return "Submitting marks this block done. The note is added under your Skip note; that one stays. Cancel marks nothing."
        case .skipped, .failed:
            return "Submitting marks this block skipped. Leave it empty to just mark it. Cancel marks nothing."
        }
    }
}

/// Shows `WhatHappenedView` as a sheet while the router has a request. Attach with `.whatHappenedSheet()`.
struct WhatHappenedSheetModifier: ViewModifier {
    @Bindable var router: WhatHappenedRouter = .shared

    func body(content: Content) -> some View {
        content.sheet(item: $router.pending) { request in
            WhatHappenedView(blockID: request.blockID, status: request.status,
                             end: AppModel.shared.state.timeline.first { $0.blockID == request.blockID }?.end,
                             submit: { blockID, note in
                AppModel.shared.mark(blockID: blockID, status: request.status, note: note,
                                     expectedIdentity: request.expectedIdentity)
            }, close: { router.pending = nil })
        }
    }
}

extension View {
    /// One line in `LabHubApp`: `RootView(...).whatHappenedSheet()`.
    func whatHappenedSheet() -> some View {
        modifier(WhatHappenedSheetModifier())
    }
}

#Preview("What happened?") {
    WhatHappenedView(blockID: "2026-11-20#1", submit: { _, _ in }, close: {})
}
