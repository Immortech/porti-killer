import AppKit
import SwiftUI

@main
enum PortiKillerApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.first == "--capture-preview" {
            guard arguments.count == 2 else {
                FileHandle.standardError.write(Data("Usage: PortiKiller --capture-preview output.png\n".utf8))
                exit(2)
            }
            do {
                try capturePreview(at: URL(fileURLWithPath: arguments[1]))
                return
            } catch {
                FileHandle.standardError.write(Data("Screenshot failed: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
        let delegate = MenuBarController()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    @MainActor
    private static func capturePreview(at url: URL) throws {
        let root = PortPanel(model: .screenshot(), quit: {})
            .environment(\.colorScheme, .light)
        let host = NSHostingView(rootView: root)
        let size = host.fittingSize
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: url, options: .atomic)
    }
}
