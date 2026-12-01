import Foundation
import PortiKit

enum ServerSort: String, CaseIterable {
    case port = "Port", name = "Project", cpu = "CPU", memory = "Memory", uptime = "Uptime"
}
enum ServerGroup: String, CaseIterable {
    case none = "None", project = "Project", agent = "Agent", source = "Terminal"
}

struct CleanupItem: Identifiable {
    let plan: StopPlan
    let memory: Int64
    var id: PortListener.ID { plan.id }
}

enum PanelFormat {
    static func memory(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .memory)
    }
    static func uptime(_ start: Date) -> String {
        let seconds = max(0, Int(-start.timeIntervalSinceNow))
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        return "\(seconds / 3600)h \((seconds % 3600) / 60)m"
    }
}

extension PanelModel {
    struct Section: Identifiable {
        let id: String
        let rows: [PortListener]
    }

    var sections: [Section] {
        let filtered = listeners.filter { row in
            let info = details[row.id]
            return query.isEmpty || [String(row.port), String(row.pid), row.projectName, row.command,
                                     row.directory, info?.agent, info?.terminal, info?.workspace?.branch]
                .compactMap { $0 }.contains { $0.localizedCaseInsensitiveContains(query) }
        }
        let sorted = filtered.sorted { lhs, rhs in
            let l = details[lhs.id], r = details[rhs.id]
            switch sort {
            case .name where lhs.projectName != rhs.projectName:
                return lhs.projectName.localizedStandardCompare(rhs.projectName) == .orderedAscending
            case .cpu where l?.cpu != r?.cpu: return (l?.cpu ?? -1) > (r?.cpu ?? -1)
            case .memory where l?.memory != r?.memory: return (l?.memory ?? -1) > (r?.memory ?? -1)
            case .uptime where l?.started != r?.started: return (l?.started ?? .distantFuture) < (r?.started ?? .distantFuture)
            default: return (lhs.port, lhs.pid) < (rhs.port, rhs.pid)
            }
        }
        let groups = Dictionary(grouping: sorted) { row in
            switch group {
            case .none: return ""
            case .agent: return details[row.id]?.agent ?? "Unattributed"
            case .source: return details[row.id]?.terminal ?? "Unknown terminal"
            case .project: return details[row.id]?.workspace?.directory ?? row.directory ?? row.projectName
            }
        }
        return groups.keys.sorted().map { Section(id: $0, rows: groups[$0] ?? []) }
    }
}
