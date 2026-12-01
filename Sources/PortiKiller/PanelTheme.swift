import SwiftUI

// Hallmark app screen. Dark Liquid Glass, SF typography, tabular ports and quiet chrome.
enum PanelTheme {
    static let base = Color(red: 0.064, green: 0.082, blue: 0.087)
    static let highlight = Color(red: 0.123, green: 0.159, blue: 0.163)
    static let mint = Color(red: 0.63, green: 0.89, blue: 0.80)
    static let edge = Color.white.opacity(0.13)
    static let secondary = Color(white: 0.75)
    static let ink = Color(white: 0.94)
    static let controlFill = Color(white: 0.25).opacity(0.55)
    static let danger = Color.red
    static let title = Font.system(size: 21, weight: .semibold)
    static let port = Font.system(size: 16, weight: .medium, design: .monospaced)
    static let mono = Font.system(size: 12, design: .monospaced)
}

struct GlassSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) var opaque
    let radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if opaque {
            content.background(PanelTheme.highlight, in: shape)
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                content.background(PanelTheme.controlFill, in: shape)
                    .glassEffect(.regular, in: shape)
                    .overlay { shape.strokeBorder(PanelTheme.edge, lineWidth: 0.7).allowsHitTesting(false) }
            } else {
                fallback(content, shape)
            }
            #else
            fallback(content, shape)
            #endif
        }
    }

    private func fallback(_ content: Content, _ shape: RoundedRectangle) -> some View {
        content.background(.regularMaterial, in: shape).overlay { shape.strokeBorder(PanelTheme.edge) }
    }
}


struct PanelBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) var opaque
    private let shell = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        if opaque {
            shell.fill(PanelTheme.base)
        } else {
            shell.fill(.ultraThinMaterial)
                .overlay {
                    shell.fill(LinearGradient(colors: [PanelTheme.highlight.opacity(0.91), PanelTheme.base.opacity(0.93)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .overlay { shell.strokeBorder(PanelTheme.edge, lineWidth: 0.7) }
        }
    }
}
