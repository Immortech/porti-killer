import AppKit
import Combine
import SwiftUI

@MainActor
final class MenuBarController: NSResponder, NSApplicationDelegate, NSPopoverDelegate {
    private let model = PanelModel()
    private let popover = NSPopover()
    private var item: NSStatusItem?
    private var preview: NSPanel?
    private var host: NSHostingController<PortPanel>?
    private var tracking: NSTrackingArea?
    private var escapeMonitor: Any?
    private var hoverTask: Task<Void, Never>?
    private var leaveTask: Task<Void, Never>?
    private var observation: AnyCancellable?
    private var previousApp: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.item = item
        guard let button = item.button else { return }
        let icon = NSImage(systemSymbolName: "point.3.connected.trianglepath.dotted",
                           accessibilityDescription: "Porti Killer")
        icon?.isTemplate = true
        if let icon { button.image = icon } else { button.title = "PK" }
        button.target = self
        button.action = #selector(clickIcon)
        button.setAccessibilityLabel("Porti Killer")
        button.setAccessibilityHelp("Inspect listening ports")
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited],
                                  owner: self, userInfo: nil)
        button.addTrackingArea(area)
        tracking = area
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.behavior = .transient
        popover.delegate = self
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        observation = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.resize() }
        }
    }

    override func mouseEntered(with event: NSEvent) {
        guard !popover.isShown, preview == nil else { return }
        hoverTask?.cancel()
        hoverTask = Task {
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard !popover.isShown, let rect = buttonRect, rect.contains(NSEvent.mouseLocation) else { return }
            showPreview()
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoverTask?.cancel()
    }

    private var buttonRect: NSRect? {
        guard let button = item?.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    private func newHost() -> NSHostingController<PortPanel> {
        NSHostingController(rootView: PortPanel(model: model, quit: { NSApp.terminate(nil) }))
    }

    private func showPreview() {
        guard let buttonRect, let screen = item?.button?.window?.screen else { return }
        model.open(pinned: false)
        let controller = newHost()
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.ignoresMouseEvents = true
        panel.contentViewController = controller
        controller.view.wantsLayer = true
        controller.view.layer?.cornerRadius = 12
        controller.view.layer?.masksToBounds = true
        host = controller
        preview = panel
        position(panel, near: buttonRect, screen: screen)
        // The preview never orders itself key or activates this accessory app.
        panel.orderFrontRegardless()
        leaveTask = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
                guard let preview, let rect = self.buttonRect else { return }
                let mouse = NSEvent.mouseLocation
                guard !rect.insetBy(dx: -2, dy: -4).contains(mouse),
                      !preview.frame.insetBy(dx: -2, dy: -4).contains(mouse) else { continue }
                dismissPreview()
                model.close()
                return
            }
        }
    }

    private func dismissPreview() {
        leaveTask?.cancel()
        leaveTask = nil
        preview?.orderOut(nil)
        preview = nil
        host = nil
    }

    @objc private func clickIcon() {
        hoverTask?.cancel()
        guard let button = item?.button else { return }
        if popover.isShown {
            closeAndRestoreFocus()
            return
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        dismissPreview()
        model.open(pinned: true)
        let controller = newHost()
        host = controller
        popover.contentViewController = controller
        popover.contentSize = controller.view.fittingSize
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53, let self, self.popover.isShown else { return event }
            self.closeAndRestoreFocus()
            return nil
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        previousApp = nil
        host = nil
        model.close()
    }

    private func closeAndRestoreFocus() {
        let previous = previousApp
        popover.performClose(nil)
        if let previous, previous.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previous.activate()
        }
    }

    private func resize() {
        guard let host else { return }
        host.view.layoutSubtreeIfNeeded()
        if let preview, let screen = item?.button?.window?.screen, let rect = buttonRect {
            position(preview, near: rect, screen: screen)
        } else if popover.isShown {
            popover.contentSize = host.view.fittingSize
        }
    }

    private func position(_ panel: NSPanel, near button: NSRect, screen: NSScreen) {
        guard let host else { return }
        let size = host.view.fittingSize
        let bounds = screen.visibleFrame
        let x = min(max(button.midX - size.width / 2, bounds.minX + 5), bounds.maxX - size.width - 5)
        panel.setFrame(NSRect(x: x, y: button.minY - size.height - 3,
                              width: size.width, height: size.height), display: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.awake.set(.off)
        hoverTask?.cancel()
        dismissPreview()
        model.close()
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        if let tracking { item?.button?.removeTrackingArea(tracking) }
        if let item { NSStatusBar.system.removeStatusItem(item) }
    }
}
