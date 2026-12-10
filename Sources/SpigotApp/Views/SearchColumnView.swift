import SpigotKit
import SwiftUI

struct SearchColumnView: View {
    @ObservedObject var model: SearchViewModel
    var isInstalled: (String) -> Bool
    var isInstallingToken: (String) -> Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.query.isEmpty ? "Casks" : "Results for \u{201C}\(model.query)\u{201D}")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if !model.results.isEmpty {
                    Text("\(model.results.count) casks")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            if model.isLoadingEntries {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Loading cask list\u{2026}")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let searchError = model.searchError {
                EmptyStateView(
                    title: "Search failed",
                    systemImage: "exclamationmark.magnifyingglass",
                    description: searchError
                )
            } else if model.results.isEmpty {
                EmptyStateView(
                    title: model.query.isEmpty ? "Search casks" : "No matches",
                    systemImage: "magnifyingglass",
                    description: model.query.isEmpty
                        ? "Find .app and .pkg bundles in the Homebrew Cask API."
                        : "No cask token matches \u{201C}\(model.query)\u{201D}."
                )
            } else {
                List(selection: $model.selectedToken) {
                    ForEach(model.results, id: \.token) { entry in
                        SearchRowView(
                            entry: entry,
                            isInstalled: isInstalled(entry.token),
                            isInstalling: isInstallingToken(entry.token)
                        )
                            .tag(entry.token)
                    }
                }
                .listStyle(.plain)
            }
        }
        .searchable(text: $model.query, prompt: "Search")
        .task(id: model.query) {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            await model.performSearch()
        }
        .onChange(of: model.selectedToken) { _, token in
            if let token {
                Task { await model.loadDetail(token: token) }
            }
        }
    }
}

struct SearchRowView: View {
    let entry: CaskSearchEntry
    let isInstalled: Bool
    var isInstalling: Bool = false

    var friendlyName: String { entry.name.first ?? entry.token }

    var body: some View {
        HStack(spacing: 12) {
            TileView(token: entry.token)
            VStack(alignment: .leading, spacing: 2) {
                Text(friendlyName)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(entry.token)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(entry.desc ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if isInstalling {
                ProgressView()
                    .controlSize(.small)
                    .tint(.spigotOrange)
            } else if isInstalled {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.spigotGreen)
            }
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
    }
}
