// The Live Activity: the big lock screen view and the Dynamic Island (spec #8, ADR 0003).
// Keep the type name `LabHubLiveActivity`, which the widget bundle lists.
//
// The content state holds a block id and times only. The text is looked up in the App Group cache and
// shaped by `LiveActivityPresentation`. Done, Failed and What happened? show for a work block only
// (`LiveActivityPlan.showsButtons`), including after it ends, until the next block's content replaces it.
// The lock screen view stays under 160 points tall.

import ActivityKit
import AppIntents
import LabHubCore
import SwiftUI
import WidgetKit

struct LabHubLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LabHubActivityAttributes.self) { context in
            LiveActivityLockScreenView(presentation: Self.presentation(for: context))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .activityBackgroundTint(nil)
        } dynamicIsland: { context in
            let shown = Self.presentation(for: context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(shown.label)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let end = shown.countdownEnd {
                        Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                            .monospacedDigit()
                            .frame(maxWidth: 64, alignment: .trailing)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(shown.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if shown.showsButtons {
                        LiveActivityButtons(blockID: shown.blockID, expectedIdentity: shown.expectedIdentity)
                    } else if let detail = shown.detail {
                        Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                Image(systemName: shown.isCantRefresh ? "exclamationmark.triangle" : "checklist")
            } compactTrailing: {
                if let end = shown.countdownEnd {
                    Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                        .monospacedDigit()
                        .frame(maxWidth: 44)
                }
            } minimal: {
                Image(systemName: "checklist")
            }
        }
    }

    private static func presentation(for context: ActivityViewContext<LabHubActivityAttributes>) -> LiveActivityPresentation {
        LiveActivityPresentation.make(content: context.state, cachedFeed: LiveActivityCacheReader.cachedFeed(),
                                      activityEnded: context.isStale)
    }
}

// MARK: - Lock screen view

struct LiveActivityLockScreenView: View {
    let presentation: LiveActivityPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(presentation.label)
                    .font(.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let end = presentation.countdownEnd {
                    Text(timerInterval: Date.now...max(end, .now), countsDown: true)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 80, alignment: .trailing)
                }
            }
            // One line when there are buttons, so the view stays under 160 points.
            Text(presentation.title)
                .font(.title3.bold())
                .lineLimit(presentation.showsButtons ? 1 : 2)
                .minimumScaleFactor(0.8)
            if presentation.detail != nil || presentation.isFeedStale {
                // The stale warning shares the detail line instead of adding a row, so the view stays short.
                HStack(spacing: 4) {
                    if let detail = presentation.detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if presentation.isFeedStale {
                        Text(presentation.detail == nil ? "May be out of date" : "\u{00B7} May be out of date")
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                            .fixedSize()
                            .layoutPriority(1)
                    }
                }
            }
            if presentation.showsButtons {
                LiveActivityButtons(blockID: presentation.blockID, expectedIdentity: presentation.expectedIdentity)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Buttons

/// Done and Skipped run in the app and queue the tap; Failed opens the app to the what-happened form.
struct LiveActivityButtons: View {
    let blockID: String
    let expectedIdentity: BlockIdentity?

    var body: some View {
        HStack(spacing: 8) {
            Button(intent: DoneIntent(blockID: blockID, expectedIdentity: expectedIdentity)) { pill("Done") }
            Button(intent: FailedIntent(blockID: blockID, expectedIdentity: expectedIdentity)) { pill("Failed") }
            Button(intent: SkippedIntent(blockID: blockID, expectedIdentity: expectedIdentity)) { pill("Skipped") }
        }
        .buttonStyle(.plain)
    }

    private func pill(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity, minHeight: 32)
            .padding(.horizontal, 6)
            .background(Capsule().fill(.tint.opacity(0.25)))
    }
}

// MARK: - Previews (placeholder text only; this repo is public)

private enum PreviewTimes {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let end = start.addingTimeInterval(50 * 60)
}

private func lockScreenPreview(label: String, title: String, detail: String?, countdown: Bool = false, buttons: Bool = false,
                     stale: Bool = false, cantRefresh: Bool = false) -> some View {
    LiveActivityLockScreenView(presentation: LiveActivityPresentation(
        label: label, title: title, detail: detail,
        countdownEnd: countdown ? Date.now.addingTimeInterval(25 * 60) : nil,
        showsButtons: buttons, isFeedStale: stale, blockID: "2026-11-20#1", isCantRefresh: cantRefresh))
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(width: 360)
}

#Preview("Work block") {
    lockScreenPreview(label: "Work block", title: "Write the report", detail: "Until 10:00 AM", countdown: true, buttons: true)
}

#Preview("Work block, feed stale") {
    lockScreenPreview(label: "Work block", title: "Write the report", detail: "Until 10:00 AM", countdown: true, buttons: true, stale: true)
}

#Preview("Work block, private") {
    lockScreenPreview(label: "Work block", title: "Busy", detail: "Until 10:00 AM", countdown: true, buttons: true)
}

#Preview("Work block ended, next up") {
    lockScreenPreview(label: "Ended \u{00B7} 10:00 AM", title: "Write the report",
            detail: "Next: Lunch \u{00B7} 10:00 AM", buttons: true)
}

#Preview("Break") {
    lockScreenPreview(label: "Break", title: "Lunch", detail: "Until 10:00 AM", countdown: true)
}

#Preview("Break, feed stale") {
    lockScreenPreview(label: "Break", title: "Lunch", detail: "Until 10:00 AM", countdown: true, stale: true)
}

#Preview("Waiting for the next block") {
    lockScreenPreview(label: "Next block", title: "Review notes", detail: "10:00 AM to 10:50 AM")
}

#Preview("Waiting, private") {
    lockScreenPreview(label: "Next block", title: "Busy", detail: "10:00 AM to 10:50 AM")
}

#Preview("Cached times differ (fallback text)") {
    lockScreenPreview(label: "Work block", title: "Block \u{00B7} until 10:00 AM", detail: "Until 10:00 AM", countdown: true, buttons: true)
}

#Preview("Can't refresh") {
    lockScreenPreview(label: "Lab Hub", title: LiveActivityPlan.cantRefreshText, detail: nil, cantRefresh: true)
}

#Preview("On the lock screen", as: .content, using: LabHubActivityAttributes()) {
    LabHubLiveActivity()
} contentStates: {
    LiveActivityContentState(blockID: "2026-11-20#1", start: PreviewTimes.start, end: PreviewTimes.end,
                             kind: .work, phase: .block)
    LiveActivityContentState(blockID: "", start: PreviewTimes.start, end: PreviewTimes.start,
                             kind: .work, phase: .cantRefresh)
}
