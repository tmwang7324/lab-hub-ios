// The What happened? screen: an empty text field that sends nothing (spec #8, out of scope: writing text
// back to the vault). Presented from the app's root while `WhatHappenedRouter.shared.pending` is set.
// The text lives only in this view and is dropped when it closes. It is never logged.

import SwiftUI

struct WhatHappenedView: View {
    @State private var text = ""
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What happened?", text: $text, axis: .vertical)
                        .lineLimit(4...10)
                } footer: {
                    Text("Nothing is sent yet. This only shows how the screen will open.")
                }
            }
            .navigationTitle("What happened?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close", action: close)
                }
            }
        }
    }
}

/// Shows `WhatHappenedView` as a sheet while the router has a request. Attach with `.whatHappenedSheet()`.
struct WhatHappenedSheetModifier: ViewModifier {
    @Bindable var router: WhatHappenedRouter = .shared

    func body(content: Content) -> some View {
        content.sheet(item: $router.pending) { _ in
            WhatHappenedView { router.pending = nil }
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
    WhatHappenedView {}
}
