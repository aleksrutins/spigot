import SpigotKit
import SwiftUI

struct InstalledColumnView: View {
    @ObservedObject var model: InstalledViewModel
    var onCleanCache: () async -> Void
    var isRemoving: (String) -> Bool
    var isCleaningCache: () -> Bool
    var loadInstalledDetail: (String) async -> Void
    @Binding var pendingRemoval: InstalledCaskRecord?

    var body: some View {
        VStack(spacing: 0) {
            if model.cacheBytes > 0 {
                cacheBanner
            }
            HStack {
                Text("Installed")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("\(model.installed.count) casks")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 8)

            if model.installed.isEmpty {
                EmptyStateView(
                    title: "No casks installed",
                    systemImage: "tray",
                    description: "Apps you install with Spigot will be tracked here."
                )
                Spacer(minLength: 0)
            } else {
                List(selection: $model.selectedInstalledToken) {
                    ForEach(model.installed, id: \.token) { record in
                        HStack(spacing: 12) {
                            TileView(token: record.token)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(record.friendlyName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                Text(record.token)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text(record.version.map { "\($0) · Installed" } ?? "Installed")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if isRemoving(record.token) {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(Color.red)
                            }
                            Button(role: .destructive) {
                                pendingRemoval = record
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundStyle(Color.red)
                            }
                            .buttonStyle(.borderless)
                            .disabled(isRemoving(record.token))
                            .help("Remove \(record.friendlyName)")
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .tag(Optional(record.token))
                    }
                }
                .listStyle(.plain)
                .onChange(of: model.selectedInstalledToken) { _, token in
                    if let token {
                        Task { await loadInstalledDetail(token) }
                    }
                }
            }

            HStack {
                Text("\(model.installed.count) packages")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private var cacheBanner: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(formatBytes(model.cacheBytes)) in cache")
                    .font(.system(size: 13, weight: .semibold))
                Text("~/.cache/spigot")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            }
            Spacer()
            Button {
                Task { await onCleanCache() }
            } label: {
                if isCleaningCache() {
                    ProgressView()
                        .controlSize(.small)
                        .tint(Color.red)
                        .frame(width: 30, height: 30)
                } else {
                    Image(systemName: "trash")
                        .foregroundStyle(Color.red)
                        .frame(width: 30, height: 30)
                }
            }
            .buttonStyle(.borderless)
            .disabled(isCleaningCache())
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .help("Delete the download cache")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}
