import Foundation

public struct RuntimeContainer: Hashable, Identifiable, Sendable {
    public let runtime: String
    public let name: String
    public let image: String
    public let ports: String
    public var id: String { runtime + "/" + name }
}

enum ContainerDiscovery {
    static func list(_ cancellation: CancellationProbe) throws -> [RuntimeContainer] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var result = [RuntimeContainer]()
        if let docker = ["/usr/local/bin/docker", "/opt/homebrew/bin/docker",
                         "/Applications/Docker.app/Contents/Resources/bin/docker"].first(where: fm.isExecutableFile),
           let socket = [home + "/.docker/run/docker.sock", "/var/run/docker.sock",
                         home + "/.orbstack/run/docker.sock"].first(where: fm.fileExists) {
            let args = ["--host", "unix://" + socket, "ps", "--format", "{{json .}}"]
            if let command = try? LocalCommand.run(docker, arguments: args, cancellation: cancellation, timeout: .seconds(2)),
               command.status == 0 {
                result += dockerRows(command.output)
            }
        }
        try cancellation.check()
        if let apple = ["/usr/local/bin/container", "/opt/homebrew/bin/container"].first(where: fm.isExecutableFile),
           let command = try? LocalCommand.run(apple, arguments: ["list", "--format", "json"], cancellation: cancellation, timeout: .seconds(2)),
           command.status == 0 {
            result += appleRows(command.output)
        }
        try cancellation.check()
        return result.sorted { ($0.runtime, $0.name) < ($1.runtime, $1.name) }
    }

    static func dockerRows(_ data: Data) -> [RuntimeContainer] {
        data.split(separator: 10).compactMap { line in
            guard let row = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                  let name = row["Names"] as? String else { return nil }
            return RuntimeContainer(runtime: "Docker", name: name, image: row["Image"] as? String ?? "",
                                    ports: row["Ports"] as? String ?? "")
        }
    }

    static func appleRows(_ data: Data) -> [RuntimeContainer] {
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return rows.compactMap { row in
            guard let config = row["configuration"] as? [String: Any], let name = config["id"] as? String else { return nil }
            let image = config["image"] as? [String: Any]
            let ports = (config["publishedPorts"] as? [[String: Any]] ?? []).compactMap { port -> String? in
                guard let host = port["hostPort"] as? Int, let guest = port["containerPort"] as? Int else { return nil }
                return "\(host) → \(guest)"
            }
            return RuntimeContainer(runtime: "Apple containers", name: name, image: image?["reference"] as? String ?? "",
                                    ports: ports.joined(separator: ", "))
        }
    }
}
