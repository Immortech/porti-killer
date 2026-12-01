import PortiKit
import SwiftUI

struct PortPanel: View {
    @ObservedObject var model: PanelModel
    let quit: () -> Void
    static let width: CGFloat = 548
    @State private var searching = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.title2).foregroundStyle(PanelTheme.mint).frame(width: 40, height: 40)
                    .modifier(GlassSurface(radius: 13)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Porti Killer").font(PanelTheme.title)
                    Text("Local development servers").font(.callout).foregroundStyle(PanelTheme.secondary)
                }
                Spacer()
                if model.pinned && model.cleanup == nil && model.confirmation == nil {
                    Button { model.reviewCleanup() } label: {
                        Label("Tidy up", systemImage: "sparkles").foregroundStyle(PanelTheme.ink)
                            .padding(.horizontal, 13).frame(height: 32).modifier(GlassSurface(radius: 16))
                    }.buttonStyle(.plain).disabled(!model.loaded || !model.hasProcessDetails || model.busy || model.scanError != nil)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 14)

            if let notice = model.notice {
                Text(notice).font(.callout).padding(.horizontal, 18).padding(.vertical, 8)
                    .accessibilityLabel("Status: \(notice)")
            }
            Divider()
            if let pending = model.confirmation {
                ConfirmationView(pending: pending, busy: model.busy, cancel: model.cancelConfirmation, confirm: model.confirm)
            } else if let items = model.cleanup {
                CleanupReview(model: model, items: items)
            } else {
                if let message = model.scanError {
                    HStack { Text(message); Spacer(); if model.pinned { Button("Retry", action: model.refresh) } }
                        .padding(14).font(.callout)
                }
                if model.loaded && !model.hasProcessDetails && model.scanError == nil {
                    Text("Process details unavailable. Retrying…")
                        .font(.callout).foregroundStyle(PanelTheme.secondary).padding(.horizontal, 18).padding(.top, 8)
                }
                listToolbar
                if searching && model.pinned {
                    TextField("Search ports, projects, or agents", text: $model.query)
                        .textFieldStyle(.roundedBorder).focused($searchFocused).padding(.horizontal, 18).padding(.bottom, 7)
                }
                listBody
            }
            Divider()
            HStack(spacing: 12) {
                if model.pinned {
                    AwakeMenu(controller: model.awake)
                    Spacer()
                    iconButton("Refresh ports", "arrow.clockwise", action: model.refresh)
                        .disabled(model.busy || model.confirmation != nil || model.cleanup != nil).keyboardShortcut("r")
                    iconButton("Quit Porti Killer", "power", action: quit).keyboardShortcut("q")
                } else {
                    Text("Click the menu bar icon to manage servers").font(.caption)
                    Spacer()
                }
            }
            .foregroundStyle(PanelTheme.secondary)
            .frame(height: 40).padding(.horizontal, 18)
        }
        .frame(width: Self.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background { PanelBackdrop() }
        .environment(\.colorScheme, .dark)
    }

    private var listToolbar: some View {
        HStack(spacing: 9) {
            Text("Listening ports").font(.headline)
            if model.loaded { Text(String(model.listeners.count)).font(.callout.monospacedDigit()).foregroundStyle(PanelTheme.secondary) }
            if model.scanError != nil && model.loaded { Text("Stale").font(.caption) }
            Spacer()
            if model.pinned {
                iconButton("Search servers", "magnifyingglass") {
                    searching.toggle()
                    if searching { Task { @MainActor in searchFocused = true } } else { model.query = "" }
                }.keyboardShortcut("f")
                Menu {
                    Picker("Sort by", selection: $model.sort) {
                        ForEach(ServerSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Group by", selection: $model.group) {
                        ForEach(ServerGroup.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: { Image(systemName: "slider.horizontal.3") }
                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Sort and group servers").help("Sort and group servers")
            }
        }.padding(.horizontal, 18).frame(height: 40)
    }

    @ViewBuilder private var listBody: some View {
        let sections = model.sections
        let rowCount = sections.reduce(0) { $0 + $1.rows.count }
        let extraHeight = model.expanded == nil ? 0 : 172
        let hasExtras = model.pinned && (!model.containers.isEmpty || model.details.values.contains { $0.workspace?.isLinked == true })
        if !model.loaded && model.scanError == nil {
            HStack { ProgressView().controlSize(.small); Text("Looking for listening ports…") }.padding(18)
        } else if model.loaded {
            if rowCount > 0 {
                HStack(spacing: 12) {
                    Text("Port").frame(width: 61, alignment: .leading)
                    Text("Project").frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 10) {
                        Text("CPU").frame(width: 51, alignment: .trailing)
                        Text("Memory").frame(width: 68, alignment: .trailing)
                    }
                    if model.pinned { Color.clear.frame(width: 65, height: 1) }
                }.font(.caption).foregroundStyle(PanelTheme.secondary).padding(.horizontal, 18).padding(.bottom, 6)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if rowCount == 0 {
                        Text(model.query.isEmpty ? "No listening ports" : "No matching servers").padding(.vertical, 14)
                    }
                    ForEach(sections) { section in
                        if !section.id.isEmpty {
                            Text(section.id).font(.callout.bold()).lineLimit(1).truncationMode(.middle).padding(.vertical, 6)
                        }
                        ForEach(section.rows) { row in
                            Divider()
                            ListenerRow(listener: row, model: model)
                        }
                    }
                    if hasExtras { RuntimeSections(model: model) }
                }.padding(.horizontal, 18)
            }.frame(height: min(380, CGFloat(max(48, rowCount * 58 + extraHeight + (model.group == .none ? 0 : sections.count * 28) + (hasExtras ? 98 : 0)))))
        }
    }

    private func iconButton(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 24, height: 26) }
            .buttonStyle(.borderless).help(title).accessibilityLabel(title)
    }
}
