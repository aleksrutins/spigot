import AppKit
import SpigotKit
import SwiftUI

/// Widths for the resizable list (middle) column.
private enum ListLayout {
    static let defaultWidth: CGFloat = 308
    static let minWidth: CGFloat = 200
    static let maxWidth: CGFloat = 600
    /// Keep the detail pane at least this wide when the window allows it,
    /// so a wide list can't squeeze it out at small window sizes. The
    /// stored width is only clamped for display; widening the window
    /// restores it.
    static let minDetailWidth: CGFloat = 320
    /// Width of the draggable divider between the list and detail columns.
    static let dividerWidth: CGFloat = 10

    /// The maximum list width in a region of the given width, leaving
    /// at least `minDetailWidth` for the detail pane when possible.
    static func maximumWidth(availableWidth: CGFloat) -> CGFloat {
        // A non-finite available width must never propagate into a frame.
        guard availableWidth.isFinite else { return Self.maxWidth }
        return min(Self.maxWidth, max(Self.minWidth, availableWidth - Self.minDetailWidth - Self.dividerWidth))
    }

    /// The list width to use given the width available to the
    /// list + divider + detail region.
    static func effectiveWidth(stored: Double, availableWidth: CGFloat) -> CGFloat {
        let storedWidth = CGFloat(stored)
        let safeStored = storedWidth.isFinite ? storedWidth : Self.defaultWidth
        return min(max(safeStored, Self.minWidth), Self.maximumWidth(availableWidth: availableWidth))
    }

    static func clampedWidth(_ width: CGFloat, availableWidth: CGFloat) -> CGFloat {
        min(max(width, Self.minWidth), Self.maximumWidth(availableWidth: availableWidth))
    }
}

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var pendingRemoval: InstalledCaskRecord?
    @AppStorage("listColumnWidth") private var listColumnWidth: Double = 308

    var body: some View {
        NavigationSplitView {
            List(selection: $model.section) {
                ForEach(SidebarSection.allCases) { section in
                    Label(section.title, systemImage: section.systemImage)
                        .tag(section)
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Spigot")
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    Divider()
                    TasksButtonView(
                        model: model.tasksModel,
                        onCancelTask: { model.installModel.cancelTask($0, tasks: model.tasksModel) },
                        onDismissTask: { model.tasksModel.dismiss($0) },
                        onDismissCompleted: { model.tasksModel.dismissCompleted() }
                    )
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                .background(Color(nsColor: .controlBackgroundColor))
            }
        } detail: {
            GeometryReader { proxy in
                let availableWidth = proxy.size.width
                let listWidth = ListLayout.effectiveWidth(
                    stored: listColumnWidth,
                    availableWidth: availableWidth
                )
                HStack(spacing: 0) {
                    middleColumn
                        .frame(width: listWidth)
                    ListColumnResizeHandle(
                        currentWidth: listWidth,
                        availableWidth: availableWidth,
                        width: $listColumnWidth
                    )
                    detailPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { model.installModel.installError != nil },
                set: { if !$0 { model.installModel.installError = nil } }
            )
        ) {
            Button("OK") { model.installModel.installError = nil }
        } message: {
            Text(model.installModel.installError ?? "")
        }
        .confirmationDialog(
            pendingRemoval.map { "Remove \($0.friendlyName)?" } ?? "Remove?",
            isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove \(pendingRemoval?.friendlyName ?? "cask")", role: .destructive) {
                if let pendingRemoval {
                    let token = pendingRemoval.token
                    Task { await model.remove(token: token) }
                }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        } message: {
            Text("This removes the cask's installed artifacts \u{2014} the same thing 'spigot remove' does. The download cache is kept.")
        }
    }

    @ViewBuilder
    private var middleColumn: some View {
        switch model.section {
        case .search:
            SearchColumnView(
                model: model.searchModel,
                isInstalled: { model.isInstalled($0) },
                isInstallingToken: { model.isActiveTask($0) }
            )
        case .installed:
            InstalledColumnView(
                model: model.installedModel,
                onCleanCache: { await model.cleanCache() },
                isRemoving: { model.isRemoving($0) },
                isCleaningCache: { model.isCleaningCache() },
                loadInstalledDetail: { token in
                    await model.installedModel.loadInstalledDetail(token: token, service: model.caskService)
                },
                pendingRemoval: $pendingRemoval
            )
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        switch model.section {
        case .search:
            if let token = model.searchModel.selectedToken, model.installModel.installingToken == token,
               let cask = model.searchModel.detail, cask.token == token {
                InstallingView(model: model.installModel, cask: cask)
            } else if let cask = model.searchModel.detail, cask.token == model.searchModel.selectedToken {
                CaskDetailView(model: model, installModel: model.installModel, cask: cask)
            } else if model.searchModel.detailLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "No cask selected",
                    systemImage: "magnifyingglass",
                    description: Text("Search for a cask to see its details.")
                )
            }
        case .installed:
            if let token = model.installedModel.selectedInstalledToken,
               let record = model.installedRecord(token) {
                InstalledDetailView(
                    record: record,
                    freshCask: model.installedModel.installedDetail?.token == token ? model.installedModel.installedDetail : nil,
                    onRemove: { pendingRemoval = record }
                )
            } else {
                ContentUnavailableView(
                    "Nothing installed",
                    systemImage: "tray",
                    description: Text("Install a cask from Search and it will be tracked here.")
                )
            }
        }
    }
}

/// A draggable divider between the list and detail columns. Dragging
/// updates the persisted `width`; double-clicking restores the default.
private struct ListColumnResizeHandle: View {
    /// The width actually on screen (the stored width clamped to the
    /// available space), so a drag starts from what's displayed even
    /// when the stored width was clamped by a small window.
    let currentWidth: CGFloat
    let availableWidth: CGFloat
    @Binding var width: Double

    @State private var dragStartWidth: CGFloat?
    @State private var isHovering = false

    var body: some View {
        ZStack {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
            if isHovering || dragStartWidth != nil {
                Rectangle()
                    .fill(Color.accentColor)
            }
        }
        .frame(width: 1)
        .frame(width: ListLayout.dividerWidth)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    let start = dragStartWidth ?? currentWidth
                    dragStartWidth = start
                    width = Double(ListLayout.clampedWidth(
                        start + value.translation.width,
                        availableWidth: availableWidth
                    ))
                }
                .onEnded { _ in dragStartWidth = nil }
        )
        .onTapGesture(count: 2) {
            width = Double(ListLayout.defaultWidth)
        }
        .onHover { hovering in
            isHovering = hovering
            if hovering {
                NSCursor.resizeLeftRight.push()
            } else {
                NSCursor.pop()
            }
        }
        .help("Drag to resize the list. Double-click to reset its width.")
        .accessibilityLabel("List width")
        .accessibilityValue("(Int(currentWidth)) points")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                width = Double(ListLayout.clampedWidth(
                    currentWidth + 16,
                    availableWidth: availableWidth
                ))
            case .decrement:
                width = Double(ListLayout.clampedWidth(
                    currentWidth - 16,
                    availableWidth: availableWidth
                ))
            @unknown default:
                break
            }
        }
    }
}
