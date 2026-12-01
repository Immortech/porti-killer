import Darwin
import Foundation
import os

struct CancellationProbe: Sendable {
    private let cancelled = OSAllocatedUnfairLock(initialState: false)

    func cancel() { cancelled.withLock { $0 = true } }
    func check() throws {
        if cancelled.withLock({ $0 }) { throw CancellationError() }
    }
}

struct SerialWorker: Sendable {
    private let queue = DispatchQueue(label: "PortiKit.listener-operations", qos: .userInitiated)

    func run<T: Sendable>(_ operation: @escaping @Sendable (CancellationProbe) throws -> T) async throws -> T {
        let probe = CancellationProbe()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    continuation.resume(with: Result {
                        try probe.check()
                        return try operation(probe)
                    })
                }
            }
        } onCancel: { probe.cancel() }
    }
}

enum LsofCommand {
    static func read(uid: uid_t, cancellation: CancellationProbe) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        process.arguments = ["-nP", "-a", "-u", String(uid), "-iTCP", "-sTCP:LISTEN", "-Fpcuftn0"]
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        try process.run()
        defer {
            // This is our own lsof child. Cancellation or a timeout must also end the scan.
            if process.isRunning {
                _ = Darwin.kill(process.processIdentifier, SIGKILL)
                process.waitUntilExit()
            }
        }

        let streams = [output.fileHandleForReading, errors.fileHandleForReading]
        var descriptors = streams.map { pollfd(fd: $0.fileDescriptor, events: Int16(POLLIN), revents: 0) }
        var bytes = [Data(), Data()]
        var buffer = [UInt8](repeating: 0, count: 16_384)
        let deadline = ContinuousClock.now + .seconds(5)
        repeat {
            try cancellation.check()
            guard ContinuousClock.now < deadline else { throw PortError.scan("The scan timed out. Try again.") }
            let count = poll(&descriptors, nfds_t(descriptors.count), 50)
            if count < 0 {
                if errno == EINTR { continue }
                throw PortError.scan(String(cString: strerror(errno)))
            }
            for index in descriptors.indices where descriptors[index].revents != 0 {
                let length = Darwin.read(descriptors[index].fd, &buffer, buffer.count)
                if length > 0 {
                    bytes[index].append(contentsOf: buffer.prefix(length))
                } else if length == 0 {
                    descriptors[index].fd = -1
                } else if errno != EINTR {
                    throw PortError.scan(String(cString: strerror(errno)))
                }
            }
        } while descriptors.contains(where: { $0.fd >= 0 }) || process.isRunning

        if process.terminationStatus == 0 { return bytes[0] }
        let error = String(decoding: bytes[1], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        // The bundled lsof exits 1 without output when a selection matches no files.
        if process.terminationStatus == 1 && bytes[0].isEmpty && error.isEmpty { return Data() }
        throw PortError.scan(error.isEmpty ? "lsof exited with status \(process.terminationStatus)." : error)
    }
}
