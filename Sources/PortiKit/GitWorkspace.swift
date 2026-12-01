import Foundation

public struct GitWorkspace: Hashable, Sendable {
    public let directory: String
    public let branch: String?
    public let isLinked: Bool

    static func find(_ path: String) -> Self? {
        let fm = FileManager.default
        var root = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        while root.path != "/" {
            let marker = root.appendingPathComponent(".git")
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: marker.path, isDirectory: &isDirectory) {
                var git = marker
                if !isDirectory.boolValue {
                    guard let text = smallFile(marker), text.hasPrefix("gitdir: ") else { return nil }
                    git = URL(fileURLWithPath: String(text.dropFirst(8)), isDirectory: true, relativeTo: root).standardizedFileURL
                }
                let head = smallFile(git.appendingPathComponent("HEAD"))
                let prefix = "ref: refs/heads/"
                let branch = head.flatMap { line in
                    if line.hasPrefix(prefix) { return String(line.dropFirst(prefix.count)) }
                    return line.allSatisfy(\.isHexDigit) && line.count >= 7 ? "Detached " + line.prefix(7) : nil
                }
                return Self(directory: root.path, branch: branch,
                            isLinked: fm.fileExists(atPath: git.appendingPathComponent("commondir").path))
            }
            root.deleteLastPathComponent()
        }
        return nil
    }

    private static func smallFile(_ url: URL) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber, size.intValue <= 8192,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
