import Darwin
import Foundation

enum SystemListeners {
    private struct SocketKey: Hashable {
        let pid: Int32
        let port: Int
    }

    private struct Sockets {
        let command: String
        var addresses: Set<String>
    }

    static func scan(_ cancellation: CancellationProbe) throws -> [PortListener] {
        let uid = getuid()
        let output = try LsofCommand.read(uid: uid, cancellation: cancellation)
        try cancellation.check()
        return parse(output, uid: uid, identity: identity, directory: directory)
    }

    static func identity(_ pid: Int32) -> ProcessIdentity? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size,
              info.pbi_pid == UInt32(pid), info.pbi_start_tvsec > 0 else { return nil }
        return ProcessIdentity(pid: pid, owner: info.pbi_uid, startedSeconds: info.pbi_start_tvsec,
                               startedMicroseconds: info.pbi_start_tvusec)
    }

    static func directory(_ pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: &info.pvi_cdir.vip_path) { bytes in
            let path = bytes.prefix { $0 != 0 }
            return path.isEmpty ? nil : String(decoding: path, as: UTF8.self)
        }
    }

    static func signal(_ expected: ProcessIdentity, _ signal: Int32) throws {
        var task: mach_port_name_t = 0
        guard task_name_for_pid(mach_task_self_, expected.pid, &task) == KERN_SUCCESS else {
            throw PortError.unavailable
        }
        defer { mach_port_deallocate(mach_task_self_, task) }

        var token = audit_token_t()
        let capacity = MemoryLayout<audit_token_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let status = withUnsafeMutablePointer(to: &token) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(task, task_flavor_t(TASK_AUDIT_TOKEN), $0, &count)
            }
        }
        guard status == KERN_SUCCESS, count == capacity else { throw PortError.unavailable }
        guard identity(expected.pid) == expected else { throw PortError.stale }
        // The kernel checks the token's PID version even if this PID is recycled after our last read.
        let code = proc_signal_with_audittoken(&token, signal)
        if code == ESRCH { throw PortError.stale }
        guard code == 0 else { throw PortError.signal(String(cString: strerror(code))) }
    }

    static func parse(_ data: Data, uid: uid_t, identity: (Int32) -> ProcessIdentity?,
                      directory: (Int32) -> String?) -> [PortListener] {
        var sockets = [SocketKey: Sockets]()
        var pid: Int32?
        var owner: uid_t?
        var command = ""
        var family = ""
        for raw in data.split(separator: 0) {
            // lsof puts a newline between process/file records and NUL between fields.
            let field = String(decoding: raw.drop(while: { $0 == 10 }), as: UTF8.self)
            guard let tag = field.first else { continue }
            let value = String(field.dropFirst())
            switch tag {
            case "p":
                pid = Int32(value)
                owner = nil
                command = ""
                family = ""
            case "c": command = value
            case "u": owner = uid_t(value)
            case "f": family = ""
            case "t": family = value
            case "n":
                guard let pid, pid > 0, owner == uid, family == "IPv4" || family == "IPv6",
                      let separator = value.lastIndex(of: ":"),
                      let port = UInt16(value[value.index(after: separator)...]), port > 0 else { continue }
                let host = value[..<separator]
                let key = SocketKey(pid: pid, port: Int(port))
                let fallback = command.isEmpty ? "Process \(pid)" : command
                sockets[key, default: Sockets(command: fallback, addresses: [])].addresses.insert("\(family) \(host)")
            default: continue
            }
        }

        var rows: [PortListener] = []
        for (pid, group) in Dictionary(grouping: sockets, by: { $0.key.pid }) {
            let process = identity(pid)
            if let process, process.owner != uid { continue }
            let cwd = directory(pid)
            for (socket, record) in group {
                rows.append(PortListener(port: socket.port, pid: pid, command: record.command, directory: cwd,
                                         addresses: record.addresses.sorted(), identity: process))
            }
        }
        return rows.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    }
}
