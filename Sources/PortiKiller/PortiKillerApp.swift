import AppKit
import SwiftUI

@main
enum PortiKillerApp {
    @MainActor
    static func main() async {
        NSApplication.shared.setActivationPolicy(.accessory)
        let arguments = Array(CommandLine.arguments.dropFirst())
        if arguments.first == "--capture-preview" {
            guard (2...3).contains(arguments.count) else {
                FileHandle.standardError.write(Data("Usage: PortiKiller --capture-preview output.png [projects-directory]\n".utf8))
                exit(2)
            }
            do {
                let model: PanelModel
                if arguments.count == 3 {
                    model = try await PanelModel.capture(projectsUnder: arguments[2])
                } else {
                    model = PanelModel.screenshot()
                }
                try capturePreview(model: model, at: URL(fileURLWithPath: arguments[1]))
                return
            } catch {
                FileHandle.standardError.write(Data("Screenshot failed: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
        }
        runMenuBar()
    }

    @MainActor
    private static func runMenuBar() {
        let application = NSApplication.shared
        let delegate = MenuBarController()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }

    @MainActor
    private static func capturePreview(model: PanelModel, at url: URL) throws {
        let root = PortPanel(model: model, quit: {})
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: root)
        let size = host.fittingSize
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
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
