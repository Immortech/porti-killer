import PortiKit
import SwiftUI

struct ListenerRow: View {
    let listener: PortListener
    @ObservedObject var model: PanelModel
    private var info: ServerDetails? { model.details[listener.id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if model.pinned {
                    Button { model.expanded = model.expanded == listener.id ? nil : listener.id } label: { identity }
                        .buttonStyle(.plain)
                        .accessibilityHint("Inspect process and listening addresses")
                } else { identity }
                HStack(spacing: 10) {
                    Text(info.map { $0.cpu.formatted(.number.precision(.fractionLength(1))) + "%" } ?? "—")
                        .frame(width: 51, alignment: .trailing)
                    Text(info.map { PanelFormat.memory($0.memory) } ?? "—")
                        .frame(width: 68, alignment: .trailing)
                }
                .font(PanelTheme.mono).foregroundStyle(PanelTheme.secondary)
                if model.pinned {
                    Button(model.forceOffered.contains(listener.id) ? "Force Quit" : "Stop") { model.prepare(listener) }
                        .controlSize(.small).frame(width: 65, alignment: .trailing)
                        .disabled(!listener.canStop || model.busy || model.scanError != nil)
                        .accessibilityLabel("Review stop for \(listener.projectName) on port \(String(listener.port))")
                }
            }
            .frame(height: 57)
            if model.expanded == listener.id && model.pinned {
                VStack(alignment: .leading, spacing: 7) {
                    LabeledContent("Process", value: "\(listener.command)   PID \(String(listener.pid))")
                    LabeledContent("Directory", value: listener.directory ?? "Unavailable")
                    LabeledContent("Listening on", value: listener.addresses.joined(separator: ", "))
                    if let branch = info?.workspace?.branch { LabeledContent("Git branch", value: branch) }
                    if let dir = info?.workspace, dir.isLinked { LabeledContent("Worktree", value: dir.directory) }
                    LabeledContent("Agent", value: info?.agent ?? "Unknown")
                    LabeledContent("Terminal", value: info?.terminal ?? "Unknown")
                    if let start = info?.started { LabeledContent("Uptime", value: PanelFormat.uptime(start)) }
                    if let url = listener.browserURL {
                        Link(destination: url) { Label("Open in browser", systemImage: "safari") }
                            .disabled(model.scanError != nil)
                    }
                }
                .font(.callout).textSelection(.enabled).padding(.bottom, 14)
            }
        }
    }

    private var identity: some View {
        HStack(spacing: 12) {
            Text(String(listener.port)).font(PanelTheme.port).foregroundStyle(PanelTheme.mint)
                .frame(width: 61, alignment: .leading)
                .accessibilityLabel("Port \(String(listener.port))")
            VStack(alignment: .leading, spacing: 4) {
                Text(listener.projectName).font(.headline).lineLimit(1).truncationMode(.middle)
                Text([info?.agent, info?.terminal, info?.workspace?.branch].compactMap { $0 }
                    .joined(separator: " / ").nonEmpty ?? "\(listener.command)   PID \(String(listener.pid))")
                    .font(.caption).foregroundStyle(PanelTheme.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

private extension String {
    var nonEmpty: Self? { isEmpty ? nil : self }
}
