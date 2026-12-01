import Darwin
import Foundation
import XCTest
@testable import PortiKit

final class WorkspaceTests: XCTestCase {
    func testLinkedWorktreeResolvesRelativeMetadataAndDetachedHead() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let checkout = root.appendingPathComponent("feature")
        let child = checkout.appendingPathComponent("frontend")
        let metadata = root.appendingPathComponent("repo/.git/worktrees/feature")
        for dir in [child, metadata] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        try "gitdir: ../repo/.git/worktrees/feature\n".write(to: checkout.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        try "../..\n".write(to: metadata.appendingPathComponent("commondir"), atomically: true, encoding: .utf8)
        let head = metadata.appendingPathComponent("HEAD")
        try "ref: refs/heads/feature/menu\n".write(to: head, atomically: true, encoding: .utf8)
        let result = try XCTUnwrap(GitWorkspace.find(child.path))
        XCTAssertEqual(result.directory, checkout.path)
        XCTAssertTrue(result.isLinked)
        XCTAssertEqual(result.branch, "feature/menu")
        try "34abcde123456789\n".write(to: head, atomically: true, encoding: .utf8)
        XCTAssertEqual(GitWorkspace.find(child.path)?.branch, "Detached 34abcde")
    }

    func testOptionalContainerFormats() throws {
        let docker = Data(#"{"Names":"web","Image":"nginx","Ports":"127.0.0.1:8080->80/tcp"}"#.utf8)
        let apple = Data(#"[{"configuration":{"id":"dev","image":{"reference":"alpine"},"publishedPorts":[{"hostPort":8081,"containerPort":80}]}}]"#.utf8)
        XCTAssertEqual(ContainerDiscovery.dockerRows(docker).first?.ports, "127.0.0.1:8080->80/tcp")
        XCTAssertEqual(ContainerDiscovery.appleRows(apple).first?.name, "dev")
        XCTAssertEqual(ContainerDiscovery.appleRows(apple).first?.ports, "8081 → 80")
        XCTAssertTrue(ContainerDiscovery.appleRows(Data("[]".utf8)).isEmpty)
    }

    func testLauncherChainSeparatesAgentFromTerminalAndProtectsAttachedServer() {
        func row(_ pid: Int32, _ parent: Int32, _ command: String) -> ProcessRow {
            ProcessRow(pid: pid, parent: parent, cpu: 0, memory: 0, tty: "??", executable: command)
        }
        let node = row(102, 101, "/opt/homebrew/bin/node")
        let agent = row(101, 100, "/usr/local/bin/codex")
        let terminal = row(100, 1, "/Applications/Ghostty.app/Contents/MacOS/ghostty")
        let table = ProcessTable(rows: [102: node, 101: agent, 100: terminal])
        let chain = table.ancestors(of: 102)
        XCTAssertEqual(chain.compactMap(Launcher.agent).first, "Codex")
        XCTAssertEqual(chain.compactMap(Launcher.terminal).first, "Ghostty")
        XCTAssertFalse(Launcher.isDetachedDevServer(node, arguments: ["node", "/app/vite/bin/vite.js"]))
        XCTAssertFalse(Launcher.isDetachedDevServer(row(109, 1, "/usr/bin/postgres"), arguments: []))
        XCTAssertFalse(Launcher.isDetachedDevServer(row(110, 1, "/usr/bin/node"), arguments: ["node", "/app/portless.js"]))
    }

    // The launcher exits, leaving one detached disposable HTTP server. Its alarm survives exec.
    func testTidyRechecksActiveClientsThenStopsOnlyTheDetachedFixture() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: path) }
        let launcher = Process()
        launcher.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        launcher.arguments = ["-c", #"""
        import os, signal, subprocess, sys
        def prepare():
            os.setsid()
            signal.alarm(45)
        with open(os.devnull, "r+") as sink:
            child = subprocess.Popen([sys.executable, "-m", "http.server", "0", "--bind", "127.0.0.1"],
                                     stdin=sink, stdout=sink, stderr=sink, preexec_fn=prepare)
            print(child.pid)
        """#]
        launcher.currentDirectoryURL = path
        let pipe = Pipe()
        launcher.standardOutput = pipe
        try launcher.run()
        launcher.waitUntilExit()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        let pid = try XCTUnwrap(Int32(String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)))
        let identity = try XCTUnwrap(SystemListeners.identity(pid))
        defer { if SystemListeners.identity(pid) == identity { try? SystemListeners.signal(identity, SIGTERM) } }
        let service = PortService()
        let inspector = WorkspaceInspector()
        var target: PortListener?
        for _ in 0..<35 {
            let rows = try await service.scan()
            if let row = rows.first(where: { $0.pid == pid }), try await inspector.inspect(rows)[row.id]?.cleanupCandidate == true {
                target = row
                break
            }
            try await Task.sleep(for: .milliseconds(150))
        }
        let row = try XCTUnwrap(target)
        let plan = try await service.prepareStop(row)
        let snapshot = try await inspector.inspect([row])
        XCTAssertGreaterThan(try XCTUnwrap(snapshot[row.id]?.memory), 0)
        XCTAssertNotNil(row.browserURL)
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        XCTAssertGreaterThanOrEqual(fd, 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(row.port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let connected = withUnsafePointer(to: &address) { address in
            address.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        XCTAssertEqual(connected, 0)
        do {
            _ = try await service.tidy(plan)
            XCTFail("Cleanup should skip a server that acquired a client after review")
        } catch PortError.protectedServer {}
        close(fd)
        try await Task.sleep(for: .milliseconds(150))
        guard case .released = try await service.tidy(plan) else { return XCTFail("The detached fixture should exit") }
    }
}
