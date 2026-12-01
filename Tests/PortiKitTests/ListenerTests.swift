import Darwin
import Foundation
import XCTest
import os
@testable import PortiKit

final class ListenerTests: XCTestCase {
    private let pid: Int32 = 86_211
    private var owner: uid_t { getuid() }

    private func listener(port: Int = 3000, birth: UInt64 = 123, uid: uid_t? = nil) -> PortListener {
        let identity = ProcessIdentity(pid: pid, owner: uid ?? owner, startedSeconds: birth, startedMicroseconds: 8)
        return PortListener(port: port, pid: pid, command: "node", directory: "/tmp/chapter",
                            addresses: ["IPv4 127.0.0.1"], identity: identity)
    }

    private struct Fixture: Sendable {
        struct State: Sendable {
            var rows: [PortListener]
            var identity: ProcessIdentity?
            var signals: [Int32] = []
        }

        let state: OSAllocatedUnfairLock<State>
        var signals: [Int32] { state.withLock { $0.signals } }

        init(_ rows: [PortListener]) {
            state = OSAllocatedUnfairLock(initialState: State(rows: rows, identity: rows.first?.identity))
        }

        func service() -> PortService {
            PortService(operations: ProcessOperations(scan: { _ in state.withLock { $0.rows } },
                                                      identity: { _ in state.withLock { $0.identity } },
                                                      signal: { _, signal in state.withLock { $0.signals.append(signal) } },
                                                      gracePeriod: .zero))
        }
    }

    func testParserGroupsSocketsAndFiltersOwnership() throws {
        let records = [
            ["p12", "cnode", "u\(owner)"],
            ["f3", "tIPv4", "n127.0.0.1:8000"],
            ["f4", "tIPv4", "n127.0.0.1:8000"],
            ["f5", "tIPv6", "n[::1]:8000"],
            ["f6", "tIPv4", "n*:3000"],
            ["p13", "cother", "u\(owner)"], ["f3", "tIPv4", "n*:8000"],
            ["p14", "cforeign", "u\(owner + 1)"], ["f3", "tIPv4", "n*:3001"],
            ["p15", "cchanged", "u\(owner)"], ["f3", "tIPv4", "n*:3002"]
        ]
        let raw = records.map { $0.joined(separator: "\0") + "\0\n" }.joined()
        let rows = SystemListeners.parse(Data(raw.utf8), uid: owner, identity: { pid in
            if pid == 13 { return nil }
            return ProcessIdentity(pid: pid, owner: pid == 15 ? self.owner + 1 : self.owner,
                                   startedSeconds: 5, startedMicroseconds: 45)
        }, directory: { _ in nil })
        XCTAssertEqual(rows.map(\.port), [3000, 8000, 8000])
        XCTAssertEqual(rows.map(\.pid), [12, 12, 13])
        XCTAssertEqual(rows[1].addresses, ["IPv4 127.0.0.1", "IPv6 [::1]"])
        XCTAssertNil(rows[0].directory)
        XCTAssertTrue(rows[0].canStop)
        XCTAssertFalse(rows[2].canStop)
    }

    func testChangedPortSetNeedsNewConfirmation() async throws {
        let selected = listener()
        let fixture = Fixture([selected, listener(port: 8080)])
        let service = fixture.service()
        let plan = try await service.prepareStop(selected)
        XCTAssertEqual(plan.ports, [3000, 8080])
        let added = listener(port: 5010)
        fixture.state.withLock { $0.rows.append(added) }
        guard case .changed(let revised) = try await service.stop(plan) else {
            return XCTFail("Expected a new confirmation before sending a signal")
        }
        XCTAssertEqual(revised.ports, [3000, 5010, 8080])
        XCTAssertTrue(fixture.signals.isEmpty)
    }

    func testStaleIdentityOrOwnerCannotReceiveSignals() async throws {
        let selected = listener()
        let fixture = Fixture([selected])
        let service = fixture.service()
        let plan = try await service.prepareStop(selected)
        for replacement in [listener(birth: 124), listener(uid: owner + 1)] {
            fixture.state.withLock { $0.identity = replacement.identity }
            do {
                _ = try await service.stop(plan)
                XCTFail("Expected final identity check to reject a replaced process")
            } catch PortError.stale {}
        }
        let reused = listener(birth: 124)
        fixture.state.withLock { $0.rows = [reused] }
        do {
            _ = try await service.stop(plan)
            XCTFail("Expected stale listener snapshot to be rejected")
        } catch PortError.stale {}
        XCTAssertTrue(fixture.signals.isEmpty)
    }

    func testForceRequiresGracefulAttemptAndRejectsReusedPID() async throws {
        let selected = listener()
        let fixture = Fixture([selected])
        let service = fixture.service()
        let plan = try await service.prepareStop(selected)
        do {
            _ = try await service.stop(plan, force: true)
            XCTFail("Expected force to require a verified surviving listener")
        } catch PortError.forceRequiresStop {}
        guard case .stillListening = try await service.stop(plan) else {
            return XCTFail("Expected the fixture to survive")
        }
        let forcePlan = try await service.prepareStop(selected)
        let reused = listener(birth: 124)
        fixture.state.withLock { $0.identity = reused.identity }
        do {
            _ = try await service.stop(forcePlan, force: true)
            XCTFail("Expected final identity check before force quit")
        } catch PortError.stale {}
        XCTAssertEqual(fixture.signals, [SIGTERM])
    }

    func testFailedDiscoveryCannotProduceAnEmptyConfirmation() async throws {
        let selected = listener()
        let service = PortService(operations: ProcessOperations(scan: { _ in throw PortError.scan("test failure") },
                                                                identity: { _ in nil },
                                                                signal: { _, _ in XCTFail("Unexpected signal") }))
        do {
            _ = try await service.prepareStop(selected)
            XCTFail("An unreadable snapshot cannot be treated as success")
        } catch PortError.scan {}
    }
}
