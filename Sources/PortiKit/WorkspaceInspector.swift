import Foundation

public struct ServerDetails: Sendable {
    public let cpu: Double
    public let memory: Int64
    public let started: Date
    public let workspace: GitWorkspace?
    public let agent: String?
    public let terminal: String?
    public let cleanupCandidate: Bool
}

public struct WorkspaceInspector: Sendable {
    private let worker = SerialWorker()
    public init() {}

    public func inspect(_ listeners: [PortListener]) async throws -> [PortListener.ID: ServerDetails] {
        try await worker.run { try Self.details(listeners, cancellation: $0) }
    }

    static func details(_ listeners: [PortListener], cancellation: CancellationProbe) throws -> [PortListener.ID: ServerDetails] {
        let table = try ProcessTable.read(cancellation)
        var byPID: [Int32: ServerDetails] = [:]
        var workspaces: [String: GitWorkspace?] = [:]
        var agents: [Int32: String?] = [:]
        for listener in listeners where byPID[listener.pid] == nil {
            try cancellation.check()
            guard let identity = listener.identity, let row = table.rows[listener.pid],
                  identity == SystemListeners.identity(listener.pid) else { continue }
            var git: GitWorkspace?
            if let path = listener.directory {
                if let cached = workspaces[path] { git = cached }
                else { git = GitWorkspace.find(path); workspaces[path] = .some(git) }
            }
            let chain = table.ancestors(of: row.pid)
            let agent = chain.lazy.compactMap { ancestor -> String? in
                if let cached = agents[ancestor.pid] { return cached }
                let name = Launcher.agent(ancestor)
                agents[ancestor.pid] = .some(name)
                return name
            }.first
            let terminal = chain.lazy.compactMap(Launcher.terminal).first
            let candidate = listener.canStop && listener.directory != nil && agent == nil && terminal == nil
                && Launcher.isDetachedDevServer(row, arguments: row.parent == 1 ? ProcessTable.arguments(row.pid) : [])
            byPID[row.pid] = ServerDetails(cpu: row.cpu, memory: row.memory,
                                          started: Date(timeIntervalSince1970: Double(identity.startedSeconds)),
                                          workspace: git, agent: agent, terminal: terminal, cleanupCandidate: candidate)
        }
        var activeRoots = Set<String>()
        var protectedOwners = Set<Int32>()
        // Treat every other service in the same checkout as an active stack.
        for row in listeners {
            let details = byPID[row.pid]
            if details?.cleanupCandidate != true, let path = details?.workspace?.directory ?? row.directory {
                activeRoots.insert(path)
            }
            if [2375, 2376, 3306, 5432, 5433, 6379, 6380, 27017].contains(row.port) { protectedOwners.insert(row.pid) }
        }
        let detached = byPID.filter { $0.value.cleanupCandidate }
        if !detached.isEmpty {
            // A busy server, a launch agent or a server with an established client is in use.
            let launched = try LocalCommand.run("/bin/launchctl", arguments: ["list"], cancellation: cancellation)
            let sockets = try LocalCommand.run("/usr/sbin/lsof", arguments: [
                "-nP", "-a", "-p", detached.keys.map(String.init).joined(separator: ","),
                "-iTCP", "-sTCP:ESTABLISHED", "-Fp"
            ], cancellation: cancellation)
            let noSockets = sockets.status == 1 && sockets.output.isEmpty && sockets.error.isEmpty
            if launched.status != 0 || !(sockets.status == 0 || noSockets) || !sockets.error.isEmpty {
                protectedOwners.formUnion(detached.keys)
            } else {
                for line in String(decoding: launched.output, as: UTF8.self).split(separator: "\n") {
                    if let first = line.split(whereSeparator: \.isWhitespace).first, let pid = Int32(first) {
                        protectedOwners.insert(pid)
                    }
                }
                for line in String(decoding: sockets.output, as: UTF8.self).split(separator: "\n")
                    where line.first == "p" {
                    if let pid = Int32(line.dropFirst()) { protectedOwners.insert(pid) }
                }
            }
            for row in table.rows.values where Launcher.agent(row) != nil {
                if let dir = SystemListeners.directory(row.pid) {
                    activeRoots.insert(GitWorkspace.find(dir)?.directory ?? dir)
                }
            }
            for (pid, info) in detached where info.cpu >= 1 { protectedOwners.insert(pid) }
        }
        var result: [PortListener.ID: ServerDetails] = [:]
        for row in listeners {
            guard let info = byPID[row.pid] else { continue }
            let active = (info.workspace?.directory ?? row.directory).map(activeRoots.contains) == true
            result[row.id] = ServerDetails(cpu: info.cpu, memory: info.memory, started: info.started,
                                           workspace: info.workspace, agent: info.agent, terminal: info.terminal,
                                           cleanupCandidate: info.cleanupCandidate && !active && !protectedOwners.contains(row.pid))
        }
        return result
    }

    public func containers() async throws -> [RuntimeContainer] {
        try await worker.run { try ContainerDiscovery.list($0) }
    }

    /// Count running agent sessions with recent CPU activity, including their child commands.
    public func workingAgents() async throws -> Int {
        try await worker.run { cancellation in
            let table = try ProcessTable.read(cancellation)
            let agents = Set(table.rows.values.filter { Launcher.agent($0) != nil }.map(\.pid))
            var active = Set<Int32>()
            for process in table.rows.values where process.cpu >= 0.5 {
                if let agent = table.ancestors(of: process.pid).first(where: { agents.contains($0.pid) }) {
                    active.insert(agent.pid)
                }
            }
            return active.count
        }
    }
}

extension PortListener {
    public var browserURL: URL? {
        let hosts = addresses.compactMap { $0.split(separator: " ").last.map(String.init) }
        guard let host = hosts.first(where: { $0 == "*" || $0 == "127.0.0.1" || $0 == "[::1]" }) ?? hosts.first else { return nil }
        let local = host == "*" ? (addresses.contains("IPv4 *") ? "127.0.0.1" : "[::1]") : host
        return URL(string: "\(port == 443 || port == 8443 ? "https" : "http")://\(local):\(port)")
    }
}
