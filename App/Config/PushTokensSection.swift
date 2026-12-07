// The Config screen's push token list: each variable the app writes to the vault repo, its current value
// and write status, a Copy button for the value and one for the `gh variable set` command, so a token
// can be set by hand when the automatic write fails. Tokens are shown here on purpose and never logged.

import LabHubCore
import SwiftUI
import UIKit

struct PushTokensSection: View {
    let rows: [PushTokenRow]

    var body: some View {
        Section {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.variable.rawValue).font(.subheadline)
                        Spacer()
                        Text(Self.status(row.status))
                            .font(.caption)
                            .foregroundStyle(Self.color(row.status))
                    }
                    Text(row.value ?? "Not issued yet")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .textSelection(.enabled)
                    HStack {
                        Button("Copy") { UIPasteboard.general.string = row.value }
                            .disabled(row.value == nil)
                        Button("Copy command") { UIPasteboard.general.string = row.variable.ghCommand(value: row.value) }
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
        } header: {
            Text("Push tokens")
        } footer: {
            Text("The app writes these to the vault repo's variables itself. To set one by hand, paste the copied command into a terminal: gh variable set NAME --repo \(VariablesRequest.repository) --body 'value'")
        }
    }

    private static func status(_ status: PushTokenRow.Status) -> String {
        switch status {
        case .waiting: "Waiting"
        case .written: "Written"
        case .failed(let why): "Failed: \(why)"
        }
    }

    private static func color(_ status: PushTokenRow.Status) -> Color {
        switch status {
        case .waiting: .secondary
        case .written: .green
        case .failed: .red
        }
    }
}

#Preview("Push tokens") {
    List {
        PushTokensSection(rows: [
            PushTokenRow(variable: .deviceToken, value: "abcd0123", status: .written),
            PushTokenRow(variable: .environment, value: "sandbox", status: .written),
            PushTokenRow(variable: .pushToStartToken, value: nil, status: .waiting),
            PushTokenRow(variable: .updateToken, value: "11223344", status: .failed("GitHub answered 403")),
            PushTokenRow(variable: .phoneState, value: #"{"activity":"none","started_at":null,"swipe_reportable":false}"#, status: .written),
        ])
    }
}
