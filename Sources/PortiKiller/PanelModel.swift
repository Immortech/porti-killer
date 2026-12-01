import Foundation
import PortiKit
import SwiftUI

@MainActor
final class PanelModel: ObservableObject {
    struct Confirmation {
        let plan: StopPlan
        let force: Bool
    }

    @Published var pinned = false
    @Published private(set) var listeners: [PortListener] = []
    @Published private(set) var loaded = false
    @Published private(set) var scanError: String?
    @Published private(set) var notice: String?
    @Published private(set) var confirmation: Confirmation?
    @Published private(set) var busy = false
    @Published private(set) var forceOffered: Set<PortListener.ID> = []
    @Published var expanded: PortListener.ID?

    private let service = PortService()
    private var session: UUID?
    private var polling: Task<Void, Never>?
    private var action: Task<Void, Never>?

    func open(pinned: Bool) {
        self.pinned = pinned
        guard session == nil else { return }
        session = UUID()
        listeners = []
        loaded = false
        scanError = nil
        notice = nil
        refresh()
    }

    func close() {
        session = nil
        polling?.cancel()
        polling = nil
        action?.cancel()
        action = nil
        busy = false
        pinned = false
        confirmation = nil
        expanded = nil
    }

    func refresh() {
        guard let session else { return }
        polling?.cancel()
        polling = Task {
            while !Task.isCancelled {
                if !busy {
                    do {
                        let found = try await service.scan()
                        guard !Task.isCancelled, self.session == session else { return }
                        listeners = found
                        let ids = Set(found.map(\.id))
                        forceOffered.formIntersection(ids)
                        if let expanded, !ids.contains(expanded) { self.expanded = nil }
                        loaded = true
                        scanError = nil
                    } catch {
                        guard !Task.isCancelled, self.session == session else { return }
                        scanError = error.localizedDescription
                    }
                }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    func prepare(_ listener: PortListener) {
        guard pinned, !busy, confirmation == nil, scanError == nil, listener.canStop,
              let session else { return }
        let force = forceOffered.contains(listener.id)
        notice = nil
        busy = true
        action = Task {
            do {
                let plan = try await service.prepareStop(listener)
                guard !Task.isCancelled, self.session == session else { return }
                confirmation = Confirmation(plan: plan, force: force)
            } catch {
                guard !Task.isCancelled, self.session == session else { return }
                notice = error.localizedDescription
            }
            busy = false
            refresh()
        }
    }

    func cancelConfirmation() {
        guard !busy else { return }
        confirmation = nil
        notice = nil
    }

    func confirm() {
        guard pinned, !busy, let pending = confirmation, let session else { return }
        busy = true
        notice = nil
        action = Task {
            do {
                let outcome = try await service.stop(pending.plan, force: pending.force)
                guard !Task.isCancelled, self.session == session else { return }
                confirmation = nil
                switch outcome {
                case .released:
                    forceOffered.remove(pending.plan.listener.id)
                    notice = "The selected process released port \(pending.plan.listener.port)."
                case .stillListening:
                    forceOffered.insert(pending.plan.listener.id)
                    notice = "Port \(pending.plan.listener.port) is still listening."
                case let .changed(updated):
                    confirmation = Confirmation(plan: updated, force: pending.force)
                    notice = "The listening ports changed. Review the updated list."
                }
            } catch {
                guard !Task.isCancelled, self.session == session else { return }
                confirmation = nil
                notice = error.localizedDescription
            }
            busy = false
            refresh()
        }
    }

    // This fixture has no polling session, so actions and scans cannot run.
    static func screenshot() -> PanelModel {
        let model = PanelModel()
        model.pinned = true
        model.loaded = true
        model.listeners = [
            .sample(port: 3000, pid: 48271, command: "node", directory: "/Projects/garden-web"),
            .sample(port: 3001, pid: 48312, command: "node", directory: "/Projects/garden-api"),
            .sample(port: 5173, pid: 51784, command: "vite", directory: "/Projects/workshop"),
        ]
        return model
    }
}

extension PortListener {
    var projectName: String {
        guard let directory, !directory.isEmpty else { return command }
        let folder = URL(fileURLWithPath: directory).lastPathComponent
        return folder.isEmpty ? directory : folder
    }
}
