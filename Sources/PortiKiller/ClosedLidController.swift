import Combine
import Foundation
import PortiKit

@MainActor
final class ClosedLidController: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var message: String?
    private var session: UUID?
    private var leaseInput: FileHandle?
    private var lease: Process?
    private var monitor: Task<Void, Never>?

    func enable(until deadline: Date?) {
        guard session == nil else { return }
        do {
            let token = UUID()
            let boot = try LidPowerSession.bootSession()
            let pipe = Pipe()
            let lease = Process()
            lease.executableURL = URL(fileURLWithPath: "/bin/cat")
            lease.standardInput = pipe
            lease.standardOutput = FileHandle.nullDevice
            lease.standardError = FileHandle.nullDevice
            try lease.run()
            self.lease = lease
            leaseInput = pipe.fileHandleForWriting
            session = token
            enabled = true
            message = "Waiting for administrator approval…"
            let install = try LidPowerSession.installation(app: getpid(), lease: lease.processIdentifier,
                                                          owner: getuid(), boot: boot, id: token, deadline: deadline)
            let auth = Process()
            auth.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            auth.arguments = ["-e", Self.authorization, install]
            auth.standardInput = FileHandle.nullDevice
            auth.standardOutput = FileHandle.nullDevice
            auth.standardError = FileHandle.nullDevice
            auth.terminationHandler = { [weak self] process in
                Task { @MainActor in
                    guard let self, self.session == token else { return }
                    if process.terminationStatus == 0 { self.watch(token) }
                    else {
                        self.disable()
                        self.message = "Lid helper unavailable. Approval may have been cancelled or another session is active."
                    }
                }
            }
            try auth.run()
        } catch {
            disable()
            message = "Could not start the lid helper: " + error.localizedDescription
        }
    }

    private static let authorization = """
    on run argv
        do shell script (item 1 of argv) with administrator privileges with prompt "Allow Porti Killer to manage closed-lid sleep for this keep-awake session?"
    end run
    """

    func disable() {
        session = nil
        monitor?.cancel()
        monitor = nil
        // Closing the writer also happens if the app crashes. The root watcher detects lease exit.
        try? leaseInput?.close()
        leaseInput = nil
        lease = nil
        enabled = false
        message = nil
    }

    private func watch(_ id: UUID) {
        monitor = Task {
            let url = URL(fileURLWithPath: LidPowerSession.statePath + "/status")
            var misses = 0
            while session == id, !Task.isCancelled {
                let status = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
                if status == id.uuidString + " awake" {
                    message = "Closed-lid keep-awake is active."
                    misses = 0
                } else if status == id.uuidString + " waiting" {
                    message = "Lid helper is waiting for agent activity."
                    misses = 0
                } else {
                    misses += 1
                    if misses >= 6 {
                        disable()
                        message = "The lid helper did not confirm this session."
                        return
                    }
                    message = "Starting lid helper…"
                }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }
}
