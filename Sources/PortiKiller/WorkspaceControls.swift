import PortiKit
import SwiftUI

struct AwakeMenu: View {
    @ObservedObject var controller: AwakeController
    @ObservedObject var lid: ClosedLidController
    init(controller: AwakeController) {
        self.controller = controller
        self.lid = controller.lid
    }

    var body: some View {
        Menu {
            Button { controller.set(.off) } label: { label("Off", selected: controller.mode == .off) }
            Button { controller.set(.agents) } label: { label("While agents work", selected: controller.mode == .agents) }
            Menu("Set a timer") {
                ForEach([15, 30, 60, 120, 240], id: \.self) { minutes in
                    Button("\(minutes) minutes") {
                        controller.set(.until(Date.now.addingTimeInterval(TimeInterval(minutes * 60))))
                    }
                }
            }
            Divider()
            Toggle("Keep awake with lid closed", isOn: Binding(get: { lid.enabled }, set: { on in
                if on {
                    let deadline: Date? = if case .until(let date) = controller.mode { date } else { nil }
                    lid.enable(until: deadline)
                } else { lid.disable() }
            }))
            .disabled(controller.mode == .off)
            if let message = lid.message { Text(message) }
            else { Text("Administrator approval applies to one session.") }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: controller.mode == .off ? "moon" : "cup.and.saucer")
                Text(verbatim: "Keep awake   " + controller.status)
            }.font(.callout)
        }
        .menuStyle(.borderlessButton).fixedSize()
        .accessibilityLabel("Keep awake, \(controller.status)")
    }

    @ViewBuilder private func label(_ title: String, selected: Bool) -> some View {
        if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
    }
}

struct RuntimeSections: View {
    @ObservedObject var model: PanelModel

    var body: some View {
        let worktrees = Set(model.details.values.compactMap(\.workspace).filter(\.isLinked)).sorted { $0.directory < $1.directory }
        if !worktrees.isEmpty {
            Divider()
            DisclosureGroup("Git worktrees (\(worktrees.count))") {
                ForEach(worktrees, id: \.directory) { tree in
                    item(tree.branch ?? "Detached worktree", tree.directory)
                }
            }.padding(.vertical, 7)
        }
        ForEach(["Docker", "Apple containers"], id: \.self) { runtime in
            let containers = model.containers.filter { $0.runtime == runtime }
            if !containers.isEmpty {
                Divider()
                DisclosureGroup("\(runtime) (\(containers.count))") {
                    ForEach(containers) { container in
                        item(container.name, [container.image, container.ports].filter { !$0.isEmpty }.joined(separator: "   "))
                    }
                }.padding(.vertical, 7)
            }
        }
    }

    private func item(_ title: String, _ description: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout.bold())
            Text(description).font(.caption).foregroundStyle(PanelTheme.secondary).textSelection(.enabled)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 3)
    }
}

struct CleanupReview: View {
    @ObservedObject var model: PanelModel
    let items: [CleanupItem]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(items.isEmpty ? "No stray servers found" : "Review stray servers").font(.headline)
            Text(items.isEmpty ? "Only detached development servers qualify for cleanup." :
                    "Selected servers will receive a graceful stop. Review every affected port below.")
                .font(.callout).foregroundStyle(PanelTheme.secondary)
            if !items.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(items) { item in
                            Toggle(isOn: Binding(get: { model.selectedCleanup.contains(item.id) }, set: { selected in
                                if selected { model.selectedCleanup.insert(item.id) } else { model.selectedCleanup.remove(item.id) }
                            })) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.plan.listener.projectName).font(.headline)
                                    Text("PID \(String(item.plan.listener.pid))   Ports " + item.plan.ports.map(String.init).joined(separator: ", ") + "   " + PanelFormat.memory(item.memory))
                                        .font(.caption.monospacedDigit())
                                }
                            }.toggleStyle(.checkbox)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: min(220, CGFloat(items.count) * 43))
            }
            HStack {
                Spacer()
                Button(items.isEmpty ? "Done" : "Cancel", action: model.cancelConfirmation)
                if !items.isEmpty {
                    Button("Stop selected (\(model.selectedCleanup.count))", action: model.confirmCleanup)
                        .buttonStyle(.borderedProminent).tint(PanelTheme.danger).disabled(model.selectedCleanup.isEmpty)
                }
            }
        }.disabled(model.busy).padding(18)
    }
}
