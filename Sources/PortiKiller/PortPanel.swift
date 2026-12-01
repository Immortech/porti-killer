import AppKit
import PortiKit
import SwiftUI

struct PortPanel: View {
    @ObservedObject var model: PanelModel
    let quit: () -> Void
    static let width: CGFloat = 420
    private let accent = Color(red: 0.23, green: 0.55, blue: 0.44)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Color(red: 0.15, green: 0.26, blue: 0.24),
                                in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Porti Killer").font(.system(size: 20, weight: .semibold))
                    Text("Local TCP listeners").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if model.pinned {
                    Button(action: quit) {
                        Image(systemName: "power").frame(width: 26, height: 26)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Quit Porti Killer")
                    .accessibilityLabel("Quit Porti Killer")
                    .keyboardShortcut("q")
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 15)

            Divider()
            if let notice = model.notice {
                Text(notice)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .accessibilityLabel("Status: \(notice)")
            }
            if let pending = model.confirmation {
                ConfirmationView(pending: pending, busy: model.busy,
                                 cancel: model.cancelConfirmation, confirm: model.confirm)
            } else {
                if let message = model.scanError {
                    HStack {
                        Text(message).font(.callout)
                        Spacer()
                        if model.pinned { Button("Retry", action: model.refresh) }
                    }
                    .padding(14)
                }
                if !model.loaded && model.scanError == nil {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(0..<2) { _ in
                            HStack(spacing: 14) {
                                RoundedRectangle(cornerRadius: 3).frame(width: 48, height: 12)
                                RoundedRectangle(cornerRadius: 3).frame(width: 130, height: 12)
                            }
                        }
                    }
                    .foregroundStyle(.quaternary)
                    .padding(20)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Looking for listening ports")
                } else if model.loaded && model.listeners.isEmpty && model.scanError == nil {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No listening ports").font(.headline)
                        Text("Start a local server and its port will appear here.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .padding(18)
                } else if !model.listeners.isEmpty {
                    listenerList
                }
            }
            Divider()
            HStack(spacing: 7) {
                Circle()
                    .fill(model.scanError == nil && model.loaded ? accent : Color.secondary)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if model.pinned {
                    Button(action: model.refresh) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Refresh ports")
                    .accessibilityLabel("Refresh ports")
                    .keyboardShortcut("r")
                    .disabled(model.busy || model.confirmation != nil)
                } else {
                    Text("Click icon to manage")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 30)
            .padding(.horizontal, 18)
        }
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var footer: String {
        if model.scanError != nil { return model.loaded ? "Last scan is stale" : "Scan unavailable" }
        guard model.loaded else { return "Scanning…" }
        return model.listeners.count == 1 ? "1 listener" : "\(model.listeners.count) listeners"
    }

    private var listenerList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text("PORT").frame(width: 53, alignment: .leading)
                Text("PROJECT / PROCESS")
                Spacer()
            }
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.8)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.top, 11)
            .padding(.bottom, 4)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.listeners) { listener in
                        ListenerRow(listener: listener, model: model)
                        if listener.id != model.listeners.last?.id {
                            Divider().padding(.horizontal, 18)
                        }
                    }
                }
            }
            .frame(height: min(300, CGFloat(model.listeners.count) * 54
                               + CGFloat(max(0, model.listeners.count - 1))
                               + (model.expanded == nil ? 0 : 60)))
        }
    }
}

private struct ListenerRow: View {
    let listener: PortListener
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(String(listener.port))
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                    .frame(width: 53, alignment: .leading)
                    .accessibilityLabel("Port \(String(listener.port))")
                if model.pinned {
                    Button {
                        model.expanded = model.expanded == listener.id ? nil : listener.id
                    } label: {
                        project
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Show or hide the working directory and addresses")
                    .help(listener.directory ?? "Working directory unavailable")
                } else {
                    project
                }
                Spacer(minLength: 4)
                if model.pinned {
                    Button(model.forceOffered.contains(listener.id) ? "Force Quit" : "Stop") {
                        model.prepare(listener)
                    }
                    .controlSize(.small)
                    .disabled(!listener.canStop || model.busy || model.scanError != nil)
                    .accessibilityHint("Review affected ports for \(listener.projectName)")
                }
            }
            .frame(height: 54)
            if model.expanded == listener.id {
                VStack(alignment: .leading, spacing: 4) {
                    Text(listener.directory ?? "Working directory unavailable")
                        .truncationMode(.middle)
                    Text(listener.addresses.joined(separator: ", "))
                        .foregroundStyle(.secondary)
                }
                .font(.system(.caption, design: .monospaced))
                .lineLimit(1)
                .textSelection(.enabled)
                .frame(height: 60, alignment: .topLeading)
                .help(listener.directory ?? "Working directory unavailable")
            }
        }
        .padding(.horizontal, 18)
    }

    private var project: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(listener.projectName)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            Text("\(listener.command) · PID \(String(listener.pid))")
                .font(.system(size: 10, design: .monospaced))
                .lineLimit(1)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct ConfirmationView: View {
    let pending: PanelModel.Confirmation
    let busy: Bool
    let cancel: () -> Void
    let confirm: () -> Void

    var body: some View {
        let process = pending.plan.listener
        VStack(alignment: .leading, spacing: 10) {
            Text("\(pending.force ? "Force quit" : "Stop") \(process.projectName)?")
                .font(.headline)
            Text("\(process.command) · PID \(String(process.pid))")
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
                    .tint(.red)
            }
            .disabled(busy)
        }
        .padding(18)
    }
}
