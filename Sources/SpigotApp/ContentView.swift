import SpigotKit
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel
    @State private var pendingRemoval: InstalledCaskRecord?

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
            HStack(spacing: 0) {
                middleColumn
                    .frame(width: 308)
                Divider()
                detailPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
