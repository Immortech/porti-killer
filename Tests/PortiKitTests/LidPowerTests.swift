import Foundation
import XCTest
@testable import PortiKit

/// Runs the actual launchd job body against a private state directory and a fake pmset.
/// No test installs a daemon, requests administrator access or changes the Mac's power policy.
final class LidPowerTests: XCTestCase {
    func testLeaseActivityAndDisconnectRestoreThePreviousSetting() throws {
        let job = try Job()
        defer { job.close() }
        try job.write("assertion", "on")
        try job.start()
        try job.wait { job.read("state/status").contains("awake") }
        XCTAssertEqual(job.read("setting"), "1")
        try job.write("assertion", "off")
        try job.wait { job.read("state/status").contains("waiting") }
        XCTAssertEqual(job.read("setting"), "0")
        try job.write("assertion", "on")
        try job.wait { job.read("state/status").contains("awake") }
        try job.leasePipe.fileHandleForWriting.close()
        try job.wait { !job.worker.isRunning }
        XCTAssertEqual(job.worker.terminationStatus, 0)
        XCTAssertEqual(job.read("setting"), "0")
        XCTAssertFalse(job.exists("daemon.plist"))
    }

    func testPreexistingSleepOverrideSurvivesTimerExpiry() throws {
        let job = try Job()
        defer { job.close() }
        try job.write("setting", "1")
        try job.write("assertion", "on")
        try job.start(deadline: Int(Date.now.timeIntervalSince1970) + 2)
        try job.wait { job.read("state/status").contains("awake") }
        XCTAssertFalse(job.exists("state/owned"))
        try job.wait { !job.worker.isRunning }
        XCTAssertEqual(job.read("setting"), "1")
        XCTAssertFalse(job.exists("calls"))
    }

    func testRecoveryAfterRebootRestoresJournalBeforeRemovingJob() throws {
        let job = try Job()
        defer { job.close() }
        try job.write("setting", "1")
        try job.write("state/owned", "")
        try job.start(boot: UUID())
        try job.wait { !job.worker.isRunning }
        XCTAssertEqual(job.worker.terminationStatus, 0)
        XCTAssertEqual(job.read("setting"), "0")
        XCTAssertFalse(job.exists("daemon.plist"))
    }

    func testAdministratorPayloadContainsOnlySystemShellAndBoundLease() throws {
        let boot = try LidPowerSession.bootSession()
        let session = UUID()
        let install = try LidPowerSession.installation(app: 123, lease: 456, owner: 501, boot: boot, id: session, deadline: nil)
        let line = try XCTUnwrap(install.components(separatedBy: "\n").first { $0.contains("base64 -D") })
        let parts = line.components(separatedBy: "'")
        let data = try XCTUnwrap(Data(base64Encoded: parts[3]))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let args = try XCTUnwrap(plist["ProgramArguments"] as? [String])
        XCTAssertEqual(Array(args.prefix(3)), ["/bin/sh", "-c", LidPowerSession.watcher])
        XCTAssertEqual(Array(args.suffix(6)), ["123", "456", "501", boot.uuidString, session.uuidString, "0"])
        XCTAssertEqual(plist["RunAtLoad"] as? Bool, true)
        XCTAssertEqual((plist["KeepAlive"] as? [String: Bool])?["SuccessfulExit"], false)
    }

    private final class Job {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let worker = Process()
        let lease = Process()
        let leasePipe = Pipe()
        let session = UUID()

        init() throws {
            try FileManager.default.createDirectory(at: root.appendingPathComponent("state"), withIntermediateDirectories: true)
            try write("daemon.plist", "test")
            try write("setting", "0")
            try write("assertion", "off")
            let fake = #"""
            #!/bin/sh
            set -eu
            if [ "$1" = "-a" ]; then
                printf '%s' "$3" > "$TEST_ROOT/setting"
                printf '%s\n' "$3" >> "$TEST_ROOT/calls"
            elif [ "$#" = 2 ]; then
                if [ "$(/bin/cat "$TEST_ROOT/assertion")" = "on" ]; then
                    printf 'pid %s(PortiKiller): [1] 00:01 PreventUserIdleSystemSleep named: "Porti Killer keep awake"\n' "$TEST_APP"
                fi
            else
                echo 'System-wide power settings:'
                printf ' SleepDisabled  %s\n' "$(/bin/cat "$TEST_ROOT/setting")"
            fi
            """#
            try write("power", fake)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.appendingPathComponent("power").path)
            lease.executableURL = URL(fileURLWithPath: "/bin/cat")
            lease.standardInput = leasePipe
            lease.standardOutput = FileHandle.nullDevice
            try lease.run()
        }

        func start(boot: UUID? = nil, deadline: Int = 0) throws {
            let script = LidPowerSession.watcher
                .replacingOccurrences(of: LidPowerSession.statePath, with: root.appendingPathComponent("state").path)
                .replacingOccurrences(of: LidPowerSession.plistPath, with: root.appendingPathComponent("daemon.plist").path)
                .replacingOccurrences(of: "/usr/bin/pmset", with: root.appendingPathComponent("power").path)
                .replacingOccurrences(of: "/bin/sleep 2", with: "/bin/sleep 0.05")
            worker.executableURL = URL(fileURLWithPath: "/bin/sh")
            worker.environment = ["TEST_ROOT": root.path, "TEST_APP": String(getpid()), "PATH": "/bin:/usr/bin"]
            worker.arguments = ["-c", script, "test", String(getpid()), String(lease.processIdentifier), String(getuid()),
                                try (boot ?? LidPowerSession.bootSession()).uuidString, session.uuidString, String(deadline)]
            try worker.run()
        }

        func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent(name).path) }
        func read(_ name: String) -> String { (try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        func write(_ name: String, _ text: String) throws { try text.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8) }
        func wait(_ condition: () -> Bool) throws {
            let end = Date.now.addingTimeInterval(6)
            while !condition() {
                if Date.now > end { throw CocoaError(.executableRuntimeMismatch) }
                Thread.sleep(forTimeInterval: 0.025)
            }
        }
        func close() {
            try? leasePipe.fileHandleForWriting.close()
            if worker.isRunning { worker.terminate(); worker.waitUntilExit() }
            if lease.isRunning { lease.waitUntilExit() }
            try? FileManager.default.removeItem(at: root)
        }
    }
}
