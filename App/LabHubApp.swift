// The app's entry point. It starts the model at launch, refreshes on foreground, and ticks the clock once
// a minute while active (a tick re-resolves the Moment from the cache and never fetches).

import LabHubCore
import SwiftUI

@main
struct LabHubApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var wasInBackground = false

    private let model = AppModel.shared

    var body: some Scene {
        WindowGroup {
            RootView(state: model.state, refresh: {
                await model.refresh(.pullToRefresh)
            }, mark: { model.mark($1, blockID: $0) }, openWhatHappened: { WhatHappenedRouter.shared.show(blockID: $0) },
                    doneAfterSkip: { WhatHappenedRouter.shared.show(blockID: $0, status: .done) })
            .whatHappenedSheet()
            .task { await model.start() }
            .task(id: scenePhase == .active) {
                guard scenePhase == .active else { return }
                await runClock()
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background:
                    wasInBackground = true
                case .active where wasInBackground:
                    // Back from the background; a pass through inactive (control centre) does not fetch.
                    wasInBackground = false
                    Task { await model.refresh(.foreground) }
                default:
                    break
                }
            }
        }
    }

    /// Wakes at the top of every minute, so a block change shows on time.
    private func runClock() async {
        while !Task.isCancelled {
            let seconds = 60 - Date.now.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
            try? await Task.sleep(for: .seconds(seconds + 0.5))
            guard !Task.isCancelled else { return }
            await model.refresh(.clockTick)
        }
    }
}
