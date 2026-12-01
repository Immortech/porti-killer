import Combine
import Foundation
import IOKit.pwr_mgt
import PortiKit

@MainActor
final class AwakeController: ObservableObject {
    enum Mode: Equatable {
        case off, agents, until(Date)
    }

    @Published private(set) var mode: Mode = .off
    @Published private(set) var status = "Off"
    let lid = ClosedLidController()
    private let inspector = WorkspaceInspector()
    private var monitor: Task<Void, Never>?
    private var assertion: IOPMAssertionID = 0
    private var lastActivity: Date?

    func set(_ newMode: Mode) {
        lid.disable()
        monitor?.cancel()
        release()
        lastActivity = nil
        mode = newMode
        switch newMode {
        case .off: status = "Off"
        case .until(let deadline):
            guard deadline > .now else { set(.off); return }
            status = acquire() ? "Until " + deadline.formatted(date: .omitted, time: .shortened) : "Power request failed"
            monitor = Task {
                do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) } catch { return }
                set(.off)
            }
        case .agents:
            status = "Checking agents…"
            monitor = Task {
                while !Task.isCancelled {
                    do {
                        let count = try await inspector.workingAgents()
                        try Task.checkCancellation()
                        if count > 0 { lastActivity = .now }
                        if let lastActivity, Date.now.timeIntervalSince(lastActivity) < 90 {
                            status = acquire() ? (count > 0 ? "\(count) working " + (count == 1 ? "agent" : "agents") : "Recent agent activity") : "Power request failed"
                        } else {
                            release()
                            status = "Waiting for agents"
                        }
                    } catch {
                        guard !Task.isCancelled else { return }
                        release()
                        status = "Agent scan unavailable"
                    }
                    do { try await Task.sleep(for: .seconds(10)) } catch { return }
                }
            }
        }
    }

    private func acquire() -> Bool {
        if assertion != 0 { return true }
        var id: IOPMAssertionID = 0
        guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                          IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                          "Porti Killer keep awake" as CFString, &id) == kIOReturnSuccess else { return false }
        assertion = id
        return true
    }

    private func release() {
        if assertion != 0 { IOPMAssertionRelease(assertion); assertion = 0 }
    }
}
