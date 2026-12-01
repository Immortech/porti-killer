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
    @Published private(set) var hasProcessDetails = false
    @Published private(set) var scanError: String?
    @Published private(set) var notice: String?
    @Published private(set) var confirmation: Confirmation?
    @Published private(set) var busy = false
    @Published private(set) var forceOffered: Set<PortListener.ID> = []
    @Published var expanded: PortListener.ID?

    @Published private(set) var details: [PortListener.ID: ServerDetails] = [:]
    @Published private(set) var containers: [RuntimeContainer] = []
    @Published private(set) var cleanup: [CleanupItem]?
    @Published var selectedCleanup: Set<PortListener.ID> = []
    @Published var query = ""
    @Published var sort: ServerSort = .port
    @Published var group: ServerGroup = .none
    let awake = AwakeController()
    private let inspector = WorkspaceInspector()
    private let service = PortService()
    private var session: UUID?
    private var polling: Task<Void, Never>?
    private var action: Task<Void, Never>?

    func open(pinned: Bool) {
        self.pinned = pinned
        guard session == nil else { return }
        session = UUID()
        listeners = []
        details = [:]
        hasProcessDetails = false
        containers = []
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
        cleanup = nil
        selectedCleanup = []
        query = ""
    }

    func refresh() {
        guard let session else { return }
        polling?.cancel()
        polling = Task {
            var nextContainerScan = Date.distantPast
            while !Task.isCancelled {
                if !busy {
                    do {
                        let found = try await service.scan()
                        guard !Task.isCancelled, self.session == session else { return }
                        let context = try? await inspector.inspect(found)
                        guard !Task.isCancelled, self.session == session, !busy else { return }
                        hasProcessDetails = context != nil
                        details = context ?? [:]
                        listeners = found
                        let ids = Set(found.map(\.id))
                        forceOffered.formIntersection(ids)
                        if let expanded, !ids.contains(expanded) { self.expanded = nil }
                        loaded = true
                        scanError = nil
                        if pinned && Date.now >= nextContainerScan {
                            let running = try await inspector.containers()
                            guard !Task.isCancelled, self.session == session else { return }
                            containers = running
                            nextContainerScan = Date.now.addingTimeInterval(12)
                        }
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
        cleanup = nil
        selectedCleanup = []
        notice = nil
    }

    func reviewCleanup() {
        guard pinned, !busy, scanError == nil, loaded, hasProcessDetails else { return }
        var owners = Set<Int32>()
        cleanup = listeners.compactMap { row in
            guard let detail = details[row.id], detail.cleanupCandidate,
                  owners.insert(row.pid).inserted else { return nil }
            return CleanupItem(plan: StopPlan(listener: row, ports: listeners.filter { $0.pid == row.pid }.map(\.port)),
                               memory: detail.memory)
        }
        selectedCleanup = Set(cleanup?.map(\.id) ?? [])
        notice = nil
    }

    func confirmCleanup() {
        guard let session, let cleanup, !busy else { return }
        let items = cleanup.filter { selectedCleanup.contains($0.id) }
        guard !items.isEmpty else { return }
        busy = true
        action = Task {
            var stopped = 0
            var residentBytes: Int64 = 0
            var skipped = [String]()
            for item in items {
                guard !Task.isCancelled else { return }
                do {
                    switch try await service.tidy(item.plan) {
                    case .released:
                        stopped += 1
                        if await service.hasExited(item.plan.listener) { residentBytes += item.memory }
                    case .stillListening, .changed: skipped.append(item.plan.listener.projectName)
                    }
                } catch { skipped.append(item.plan.listener.projectName) }
            }
            guard !Task.isCancelled, self.session == session else { return }
            self.cleanup = nil
            selectedCleanup = []
            busy = false
            notice = "Stopped \(stopped) of \(items.count)."
            if residentBytes > 0 { notice? += " Exited processes previously used " + PanelFormat.memory(residentBytes) + "." }
            if !skipped.isEmpty { notice? += " Skipped or still listening: " + skipped.joined(separator: ", ") + "." }
            refresh()
        }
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

    static func capture(projectsUnder directory: String) async throws -> PanelModel {
        let model = PanelModel()
        let root = URL(fileURLWithPath: directory).resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let rows = try await model.service.scan().filter { listener in
            guard let path = listener.directory else { return false }
            return URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.pathComponents.starts(with: root)
        }
        model.listeners = rows
        model.details = try await model.inspector.inspect(rows)
        model.pinned = true
        model.hasProcessDetails = true
        model.loaded = true
        return model
    }

    // This fixture has no polling session, so actions and scans cannot run.
    static func screenshot() -> PanelModel {
        let model = PanelModel()
        model.pinned = true
        model.hasProcessDetails = true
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
