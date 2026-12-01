import SwiftUI
import PortiKit

struct ConfirmationView: View {
    let pending: PanelModel.Confirmation
    let busy: Bool
    let cancel: () -> Void
    let confirm: () -> Void

    var body: some View {
        let process = pending.plan.listener
        VStack(alignment: .leading, spacing: 10) {
            Text("\(pending.force ? "Force quit" : "Stop") \(process.projectName)?")
                .font(.headline)
            Text("\(process.command)   PID \(String(process.pid))")
                .font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary)
            if let directory = process.directory {
                Text(directory).font(.caption).lineLimit(1).truncationMode(.middle).help(directory)
            }
            Text("Affected TCP ports").font(.callout.weight(.medium))
            ScrollView {
                Text(pending.plan.ports.map(String.init).joined(separator: ", "))
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: pending.plan.ports.count > 8 ? 52 : 18)
            Text(pending.force ? "This ends the process immediately. Unsaved work may be lost."
                               : "The process will receive a request to exit gracefully.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                Button(pending.force ? "Force Quit" : "Stop Process", action: confirm)
                    .buttonStyle(.borderedProminent)
                    .tint(PanelTheme.danger)
            }
            .disabled(busy)
        }
        .padding(18)
    }
}
