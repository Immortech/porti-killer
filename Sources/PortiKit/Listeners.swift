import Darwin
import Foundation

struct ProcessIdentity: Hashable, Sendable {
    let pid: Int32
    let owner: uid_t
    let startedSeconds: UInt64
    let startedMicroseconds: UInt64
}

public struct PortListener: Identifiable, Hashable, Sendable {
    public struct ID: Hashable, Sendable {
        let pid: Int32
        let port: Int
        let identity: ProcessIdentity?
    }

    public let port: Int
    public let pid: Int32
    public let command: String
    public let directory: String?
    public let addresses: [String]
    let identity: ProcessIdentity?

    public var id: ID { ID(pid: pid, port: port, identity: identity) }
    public var canStop: Bool {
        guard let identity else { return false }
        return pid > 1 && pid != getpid() && identity.owner == getuid()
    }

    /// Creates a display fixture whose invented start time cannot pass a live identity check.
    public static func sample(port: Int, pid: Int32, command: String, directory: String) -> Self {
        let identity = ProcessIdentity(pid: pid, owner: getuid(), startedSeconds: 0, startedMicroseconds: 0)
        return Self(port: port, pid: pid, command: command, directory: directory,
                    addresses: ["IPv4 127.0.0.1"], identity: identity)
    }
}

public struct StopPlan: Identifiable, Sendable {
    public let listener: PortListener
    public let ports: [Int]
    public var id: PortListener.ID { listener.id }

    public init(listener: PortListener, ports: [Int]) {
        self.listener = listener
        self.ports = ports
    }
}

public enum StopOutcome: Sendable {
    case released
    case stillListening
    case changed(StopPlan)
}

enum PortError: Error, LocalizedError {
    case unavailable, stale, busy, forceRequiresStop, sharedPort, protectedServer
    case scan(String), signal(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: return "macOS could not verify that this process belongs to you."
        case .stale: return "This listener has changed or exited. Refresh and select it again."
        case .protectedServer: return "This server is now protected and was skipped."
        case .busy: return "A stop is already in progress for this process."
        case .forceRequiresStop: return "Try a graceful stop before using Force Quit."
        case .sharedPort: return "The selected listener closed. Another process is listening on this port."
        case .scan(let reason): return "Could not read listening ports. " + reason
        case .signal(let reason): return "Could not stop the process. " + reason
        }
    }
}

struct ProcessOperations: Sendable {
    let scan: @Sendable (CancellationProbe) throws -> [PortListener]
    let identity: @Sendable (Int32) -> ProcessIdentity?
    let signal: @Sendable (ProcessIdentity, Int32) throws -> Void
    var gracePeriod: Duration = .seconds(1)

    static let system = Self(scan: SystemListeners.scan, identity: SystemListeners.identity,
                             signal: SystemListeners.signal)
}

public actor PortService {
    private let operations: ProcessOperations
    private let worker = SerialWorker()
    private var pending = Set<ProcessIdentity>()
    private var forceEligible = Set<PortListener.ID>()

    public init() { operations = .system }
    init(operations: ProcessOperations) { self.operations = operations }

    public func scan() async throws -> [PortListener] {
        let read = operations.scan
        let rows = try await worker.run(read)
        forceEligible.formIntersection(rows.map(\.id))
        return rows
    }

    public func prepareStop(_ listener: PortListener) async throws -> StopPlan {
        try Self.plan(for: listener, rows: await scan())
    }

    public func stop(_ plan: StopPlan, force: Bool = false) async throws -> StopOutcome {
        try await stop(plan, force: force, cleanup: false)
    }

    public func tidy(_ plan: StopPlan) async throws -> StopOutcome {
        try await stop(plan, force: false, cleanup: true)
    }

    private func stop(_ plan: StopPlan, force: Bool, cleanup: Bool) async throws -> StopOutcome {
        let selected = plan.listener
        guard selected.canStop, let expected = selected.identity else { throw PortError.unavailable }
        guard !force || forceEligible.contains(selected.id) else { throw PortError.forceRequiresStop }
        guard pending.insert(expected).inserted else { throw PortError.busy }
        defer { pending.remove(expected) }

        let system = operations
        let revisedPlan: StopPlan? = try await worker.run { cancellation in
            let rows = try system.scan(cancellation)
            var current = try Self.plan(for: selected, rows: rows)
            if cleanup {
                let details = try WorkspaceInspector.details(rows, cancellation: cancellation)
                guard details[selected.id]?.cleanupCandidate == true else { throw PortError.protectedServer }
                current = try Self.plan(for: selected, rows: system.scan(cancellation))
            }
            guard current.ports == plan.ports else { return current }
            try cancellation.check()
            guard system.identity(selected.pid) == expected else { throw PortError.stale }
            try system.signal(expected, force ? SIGKILL : SIGTERM)
            return nil
        }
        if let revisedPlan { return .changed(revisedPlan) }
        forceEligible.remove(selected.id)

        try await Task.sleep(for: system.gracePeriod)
        let rows = try await scan()
        if let same = rows.first(where: { $0.id == selected.id }) {
            guard same.addresses == selected.addresses else { throw PortError.stale }
            forceEligible.insert(selected.id)
            return .stillListening
        }
        if rows.contains(where: { $0.port == selected.port }) { throw PortError.sharedPort }
        return .released
    }

    public func hasExited(_ listener: PortListener) -> Bool {
        guard let expected = listener.identity else { return false }
        if let current = operations.identity(listener.pid) { return current != expected }
        return Darwin.kill(listener.pid, 0) == -1 && errno == ESRCH
    }

    private static func plan(for listener: PortListener, rows: [PortListener]) throws -> StopPlan {
        guard listener.canStop else { throw PortError.unavailable }
        guard let current = rows.first(where: { $0.id == listener.id }),
              current.addresses == listener.addresses else { throw PortError.stale }
        let ports = Set(rows.lazy.filter { $0.identity == current.identity }.map(\.port))
        return StopPlan(listener: current, ports: ports.sorted())
    }
}
