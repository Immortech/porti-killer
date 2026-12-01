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
        let result = try LocalCommand.run("/usr/sbin/lsof", arguments: [
            "-nP", "-a", "-u", String(uid), "-iTCP", "-sTCP:LISTEN", "-Fpcuftn0"
        ], cancellation: cancellation)
        if result.status == 0 { return result.output }
        if result.status == 1 && result.output.isEmpty && result.error.isEmpty { return Data() }
        throw PortError.scan(result.error.isEmpty ? "lsof exited with status \(result.status)." : result.error)
    }
}

struct CommandResult {
    let status: Int32
    let output: Data
    let error: String
}

enum LocalCommand {
    static func run(_ path: String, arguments: [String], cancellation: CancellationProbe,
                    timeout: Duration = .seconds(5)) throws -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.environment = ["LC_ALL": "C", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                               "HOME": FileManager.default.homeDirectoryForCurrentUser.path]
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        try process.run()
        defer {
            // This is our own helper process. Cancellation or a timeout must also end the scan.
            if process.isRunning {
                _ = Darwin.kill(process.processIdentifier, SIGKILL)
                process.waitUntilExit()
            }
        }

        let streams = [output.fileHandleForReading, errors.fileHandleForReading]
        var descriptors = streams.map { pollfd(fd: $0.fileDescriptor, events: Int16(POLLIN), revents: 0) }
        var bytes = [Data(), Data()]
        var buffer = [UInt8](repeating: 0, count: 16_384)
        let deadline = ContinuousClock.now + timeout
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
                    guard bytes[index].count + length <= 16 * 1024 * 1024 else { throw PortError.scan("Output exceeded the scan limit.") }
                    bytes[index].append(contentsOf: buffer.prefix(length))
                } else if length == 0 {
                    descriptors[index].fd = -1
                } else if errno != EINTR {
                    throw PortError.scan(String(cString: strerror(errno)))
                }
            }
        } while descriptors.contains(where: { $0.fd >= 0 }) || process.isRunning

        let error = String(decoding: bytes[1], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return CommandResult(status: process.terminationStatus, output: bytes[0], error: error)
    }
}
