import Foundation
import XCTest
@testable import PortiKit

final class LiveListenerTests: XCTestCase {
    func testGracefulStopReleasesBothPortsAndLeavesAnotherProjectReachable() async throws {
        let project = try await LoopbackServer.start(name: "garden-web", ports: [0, 0])
        defer { project.cleanUp() }
        let sibling = try await LoopbackServer.start(name: "garden-api")
        defer { sibling.cleanUp() }
        let service = PortService()
        let rows = try await service.scan()
        let projectPorts = try project.ports()
        let siblingPort = try XCTUnwrap(sibling.ports().first)

        XCTAssertEqual(rows.map(\.port), rows.map(\.port).sorted())
        XCTAssertEqual(rows.filter { $0.pid == project.pid }.map(\.port), projectPorts.sorted())
        let selected = try XCTUnwrap(rows.first { $0.pid == project.pid && $0.port == projectPorts[0] })
        XCTAssertEqual(selected.directory.map { URL(fileURLWithPath: $0).lastPathComponent }, "garden-web")
        let other = try XCTUnwrap(rows.first { $0.pid == sibling.pid && $0.port == siblingPort })
        XCTAssertEqual(other.directory.map { URL(fileURLWithPath: $0).lastPathComponent }, "garden-api")

        let plan = try await service.prepareStop(selected)
        XCTAssertEqual(plan.ports, projectPorts.sorted())
        for port in projectPorts { try await project.assertReachable(port: port) }
        guard case .released = try await service.stop(plan) else {
            return XCTFail("The fixture continued listening after its default SIGTERM handler ran.")
        }
        let remaining = try await service.scan()
        XCTAssertFalse(remaining.contains { $0.pid == project.pid })
        XCTAssertTrue(remaining.contains { $0.id == other.id })
        try await sibling.assertReachable(port: siblingPort)
    }

    func testForceQuitReleasesAListenerThatReceivedAndIgnoredGracefulStop() async throws {
        let project = try await LoopbackServer.start(name: "persistent-server", ignoresTerm: true)
        defer { project.cleanUp() }
        let service = PortService()
        let port = try XCTUnwrap(project.ports().first)
        let rows = try await service.scan()
        let selected = try XCTUnwrap(rows.first { $0.pid == project.pid && $0.port == port })
        let plan = try await service.prepareStop(selected)
        guard case .stillListening = try await service.stop(plan) else {
            return XCTFail("The fixture should remain reachable until an explicit force quit.")
        }
        XCTAssertTrue(project.receivedTerm)
        try await project.assertReachable(port: port)
        let forcePlan = try await service.prepareStop(selected)
        guard case .released = try await service.stop(forcePlan, force: true) else {
            return XCTFail("The fixture retained its listener after force quit.")
        }
        let remaining = try await service.scan()
        XCTAssertFalse(remaining.contains { $0.pid == project.pid })
    }

    func testReplacementOnTheSamePortSurvivesAStaleConfirmation() async throws {
        let project = try await LoopbackServer.start(name: "first-server")
        defer { project.cleanUp() }
        let service = PortService()
        let port = try XCTUnwrap(project.ports().first)
        let rows = try await service.scan()
        let selected = try XCTUnwrap(rows.first { $0.pid == project.pid && $0.port == port })
        let plan = try await service.prepareStop(selected)
        try await project.shutDown()

        let replacement = try await LoopbackServer.start(name: "replacement-server", ports: [port])
        defer { replacement.cleanUp() }
        do {
            _ = try await service.stop(plan)
            XCTFail("Stopping through the stale confirmation should fail.")
        } catch PortError.stale {}
        try await replacement.assertReachable(port: port)
        let updated = try await service.scan()
        XCTAssertTrue(updated.contains { $0.pid == replacement.pid && $0.port == port })
    }
}

/// Child-owned loopback sockets with a parent-only shutdown pipe and a last-resort lifetime limit.
private final class LoopbackServer {
    private let process = Process()
    private let control = Pipe()
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let directory: URL
    private var readyFile: URL { directory.appendingPathComponent("ports.json") }
    var pid: Int32 { process.processIdentifier }
    var receivedTerm: Bool { FileManager.default.fileExists(atPath: directory.appendingPathComponent("received-term").path) }

    init(name: String) { directory = root.appendingPathComponent(name) }

    static func start(name: String, ports: [Int] = [0], ignoresTerm: Bool = false) async throws -> LoopbackServer {
        let python = URL(fileURLWithPath: "/usr/bin/python3")
        guard FileManager.default.isExecutableFile(atPath: python.path) else {
            throw XCTSkip("The live loopback fixture requires Apple's /usr/bin/python3.")
        }
        let server = LoopbackServer(name: name)
        do {
            try FileManager.default.createDirectory(at: server.directory, withIntermediateDirectories: true)
            server.process.executableURL = python
            server.process.currentDirectoryURL = server.directory
            server.process.arguments = ["-I", "-c", script, ignoresTerm ? "ignore" : "default"] + ports.map(String.init)
            server.process.standardInput = server.control
            try server.process.run()
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(5)
            while !FileManager.default.fileExists(atPath: server.readyFile.path) {
                guard server.process.isRunning, clock.now < deadline else {
                    throw FixtureError("The Python fixture failed to bind its sockets before the deadline.")
                }
                try await Task.sleep(for: .milliseconds(25))
            }
            return server
        } catch {
            server.cleanUp()
            throw error
        }
    }

    func ports() throws -> [Int] {
        try JSONDecoder().decode([Int].self, from: Data(contentsOf: readyFile))
    }

    func assertReachable(port: Int, file: StaticString = #filePath, line: UInt = #line) async throws {
        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)"))
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
        let (body, _) = try await URLSession.shared.data(for: request)
        XCTAssertEqual(String(decoding: body, as: UTF8.self), String(pid), file: file, line: line)
    }

    func shutDown() async throws {
        try? control.fileHandleForWriting.close()
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(3)
        while process.isRunning {
            guard clock.now < deadline else { throw FixtureError("The child did not exit after closing its control pipe.") }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    func cleanUp() {
        try? control.fileHandleForWriting.close()
        try? FileManager.default.removeItem(at: root)
    }

    private struct FixtureError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private static let script = #"""
    import json, os, pathlib, select, signal, socket, sys

    signal.alarm(30)
    if sys.argv[1] == "ignore":
        signal.signal(signal.SIGTERM, lambda *_: pathlib.Path("received-term").touch())

    sockets = []
    for port in sys.argv[2:]:
        listener = socket.socket()
        listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        listener.bind(("127.0.0.1", int(port)))
        listener.listen()
        sockets.append(listener)

    pathlib.Path("ports.tmp").write_text(json.dumps([s.getsockname()[1] for s in sockets]))
    os.replace("ports.tmp", "ports.json")
    while True:
        ready, _, _ = select.select([sys.stdin, *sockets], [], [])
        if sys.stdin in ready:
            break
        for listener in ready:
            client, _ = listener.accept()
            with client:
                client.settimeout(2)
                try:
                    client.recv(4096)
                    body = str(os.getpid()).encode()
                    client.sendall(b"HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: "
                                   + str(len(body)).encode() + b"\r\n\r\n" + body)
                except OSError:
                    pass
    """#
}
