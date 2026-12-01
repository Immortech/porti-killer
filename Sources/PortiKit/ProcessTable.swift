import Darwin
import Foundation

struct ProcessRow {
    let pid: Int32
    let parent: Int32
    let cpu: Double
    let memory: Int64
    let tty: String
    let executable: String
    var name: String { URL(fileURLWithPath: executable).lastPathComponent.lowercased() }
}

struct ProcessTable {
    let rows: [Int32: ProcessRow]
    static func read(_ cancellation: CancellationProbe) throws -> Self {
        let result = try LocalCommand.run("/bin/ps", arguments: [
            "-axww", "-o", "uid=,pid=,ppid=,pcpu=,rss=,tty=,comm="
        ], cancellation: cancellation)
        guard result.status == 0 else { throw PortError.scan("Process information is unavailable.") }
        var rows: [Int32: ProcessRow] = [:]
        for line in String(decoding: result.output, as: UTF8.self).split(separator: "\n") {
            let parts = line.drop(while: \.isWhitespace).split(maxSplits: 6, whereSeparator: \.isWhitespace)
            guard parts.count == 7, UInt32(parts[0]) == getuid(), let pid = Int32(parts[1]),
                  let parent = Int32(parts[2]), let cpu = Double(parts[3]), let kb = Int64(parts[4]) else { continue }
            rows[pid] = ProcessRow(pid: pid, parent: parent, cpu: cpu, memory: kb * 1024,
                                   tty: String(parts[5]), executable: parts[6].trimmingCharacters(in: .whitespaces))
        }
        return Self(rows: rows)
    }

    func ancestors(of pid: Int32) -> [ProcessRow] {
        var chain: [ProcessRow] = []
        var next = pid
        var visited: Set<Int32> = []
        while next > 1, visited.insert(next).inserted, let row = rows[next] {
            chain.append(row)
            next = row.parent
        }
        return chain
    }

    // Inspect only argv. Environment values and shell command bodies never enter the UI.
    static func arguments(_ pid: Int32) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4, size <= 4_194_304 else { return [] }
        var data = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &data, &size, nil, 0) == 0, size > 4 else { return [] }
        let argc = data.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc > 0, let end = data[4..<size].firstIndex(of: 0) else { return [] }
        var bytes = data[(end + 1)..<size].drop(while: { $0 == 0 })
        var args: [String] = []
        for _ in 0..<min(argc, 24) {
            guard let stop = bytes.firstIndex(of: 0) else { break }
            args.append(String(decoding: bytes[..<stop], as: UTF8.self))
            bytes = bytes[(stop + 1)...]
        }
        return args
    }
}

enum Launcher {
    static let agents = ["claude": "Claude Code", "codex": "Codex", "cursor-agent": "Cursor",
                         "agent-cli": "Cursor", "gemini": "Gemini", "copilot": "GitHub Copilot",
                         "amp": "Amp", "aider": "Aider", "cline": "Cline"]

    static func agent(_ row: ProcessRow) -> String? {
        if let agent = agents[row.name], !row.executable.contains(".app/Contents/MacOS/") { return agent }
        // GUI brokers stay resident across sessions. Only CLI workers denote an agent.
        guard ["node", "bun", "python", "python3"].contains(row.name),
              let script = ProcessTable.arguments(row.pid).dropFirst().first, !script.hasPrefix("-") else { return nil }
        let path = script.lowercased()
        if path.contains("/@anthropic-ai/claude-code/") { return "Claude Code" }
        if path.contains("/@openai/codex/") { return "Codex" }
        if path.contains("/@google/gemini-cli/") { return "Gemini" }
        return agents[URL(fileURLWithPath: path).lastPathComponent]
    }

    static func terminal(_ row: ProcessRow) -> String? {
        if row.name.hasPrefix("tmux") { return "tmux" }
        let apps = [("terminal.app", "Terminal"), ("iterm.app", "iTerm2"), ("iterm2.app", "iTerm2"),
                    ("ghostty.app", "Ghostty"), ("warp.app", "Warp"), ("cursor.app", "Cursor"),
                    ("visual studio code.app", "VS Code"), ("zed.app", "Zed"), ("codex.app", "Codex")]
        let parts = row.executable.lowercased().split(separator: "/")
        return apps.first { parts.contains(Substring($0.0)) }?.1
    }

    static func isDetachedDevServer(_ row: ProcessRow, arguments: [String]) -> Bool {
        guard row.parent == 1, row.tty == "??" else { return false }
        let args = Array(arguments.dropFirst())
        if ["python", "python3"].contains(row.name) { return args.starts(with: ["-m", "http.server"]) }
        if ["vite", "next"].contains(row.name) { return row.name == "vite" || args.first == "dev" }
        guard ["node", "bun"].contains(row.name), let script = args.first, !script.hasPrefix("-") else { return false }
        return script.hasSuffix("/vite/bin/vite.js") || (script.hasSuffix("/next/dist/bin/next") && args.dropFirst().first == "dev")
    }
}
