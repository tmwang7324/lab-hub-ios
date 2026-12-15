// The what-happened form (#30, #53): a text field and Submit. Submitting marks the block skipped and sends the
// note with it; an empty note just marks it. Presented from the app's root while
// `WhatHappenedRouter.shared.pending` is set. The text lives in this view until it is handed to the Event
// queue (which keeps it until the vault has it). It is never logged.

import LabHubCore
import SwiftUI

struct WhatHappenedView: View {
    @State private var text = ""
    let blockID: String
    /// Marks the block skipped with the note (nil for an empty note).
    let submit: (String, String?) -> Void
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What happened?", text: $text, axis: .vertical)
                        .lineLimit(4...10)
                } footer: {
                    Text("Submitting marks this block skipped. Leave it empty to just mark it. Cancel marks nothing.")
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

/// Shows `WhatHappenedView` as a sheet while the router has a request. Attach with `.whatHappenedSheet()`.
struct WhatHappenedSheetModifier: ViewModifier {
    @Bindable var router: WhatHappenedRouter = .shared

    func body(content: Content) -> some View {
        content.sheet(item: $router.pending) { request in
            WhatHappenedView(blockID: request.blockID, submit: { blockID, note in
                AppModel.shared.mark(blockID: blockID, status: .skipped, note: note,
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
