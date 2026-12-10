import SpigotKit
import SwiftUI

// MARK: - Previews

#if DEBUG
#Preview("Search — empty") {
    SearchColumnView(model: SearchViewModel(), isInstalled: { _ in false }, isInstallingToken: { _ in false })
        .frame(width: 308, height: 668)
}

#Preview("Search — empty (Dark)") {
    SearchColumnView(model: SearchViewModel(), isInstalled: { _ in false }, isInstallingToken: { _ in false })
        .frame(width: 308, height: 668)
        .preferredColorScheme(.dark)
}

#Preview("Installed — empty") {
    InstalledColumnView(
        model: InstalledViewModel(),
        onCleanCache: {},
        isRemoving: { _ in false },
        isCleaningCache: { false },
        loadInstalledDetail: { _ in },
        pendingRemoval: .constant(nil)
    )
    .frame(width: 308, height: 668)
}

#Preview("Installed — empty (Dark)") {
    InstalledColumnView(
        model: InstalledViewModel(),
        onCleanCache: {},
        isRemoving: { _ in false },
        isCleaningCache: { false },
        loadInstalledDetail: { _ in },
        pendingRemoval: .constant(nil)
    )
    .frame(width: 308, height: 668)
    .preferredColorScheme(.dark)
}

#Preview("Tasks — installing") {
    TasksPopoverView(
        model: {
            let model = TasksViewModel()
            model.tasks = [
                ActivityTask(
                    id: UUID(), kind: .install, token: "firefox", friendlyName: "Firefox",
                    stageText: "Downloading https://download-installer.cdn.mozilla.net/firefox.dmg", fraction: 0.5, cancellable: true
                ),
                ActivityTask(
                    id: UUID(), kind: .remove, token: "stats", friendlyName: "Stats",
                    stageText: "Removing Stats.app", fraction: nil, cancellable: true
                ),
            ]
            return model
        }(),
        onCancelTask: { _ in },
        onDismissTask: { _ in },
        onDismissCompleted: {}
    )
}

#Preview("Sidebar tasks button") {
    TasksButtonView(
        model: {
            let model = TasksViewModel()
            model.tasks = [
                ActivityTask(
                    id: UUID(), kind: .install, token: "firefox", friendlyName: "Firefox",
                    stageText: "Downloading", fraction: 0.5, cancellable: true
                )
            ]
            return model
        }(),
        onCancelTask: { _ in },
        onDismissTask: { _ in },
        onDismissCompleted: {}
    )
    .frame(width: 240)
    .padding()
}

#Preview("Cask detail") {
    CaskDetailView(
        model: AppModel(),
        installModel: InstallViewModel(),
        cask: Cask(
            token: "firefox",
            name: ["Firefox"],
            desc: "Web browser",
            url: "https://download-installer.cdn.mozilla.net/pub/firefox/releases/143.0.1/mac/en-US/Firefox%20143.0.1.dmg",
            sha256: "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
            artifacts: [
                .object(["app": .array([.string("Firefox.app")])]),
                .object(["binary": .array([.string("firefox")])]),
            ],
            version: "143.0.1",
            homepage: "https://www.mozilla.org/firefox/"
        )
    )
    .frame(width: 800, height: 668)
}

#Preview("Search rows") {
    VStack(spacing: 0) {
        ForEach([
            CaskSearchEntry(token: "firefox", name: ["Firefox"], desc: "Web browser"),
            CaskSearchEntry(token: "visual-studio-code", name: ["Visual Studio Code"], desc: "Open source code editor"),
            CaskSearchEntry(token: "keepingyouawake", name: ["KeepingYouAwake"], desc: "App to prevent your Mac from going to sleep"),
        ], id: \.token) { entry in
            SearchRowView(entry: entry, isInstalled: entry.token == "firefox", isInstalling: entry.token == "visual-studio-code")
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            Divider()
        }
        Spacer()
    }
    .frame(width: 308, height: 400)
}

#Preview("Installed rows") {
    VStack(spacing: 0) {
        ForEach([
            InstalledCaskRecord(token: "firefox", name: ["Firefox"], desc: "Web browser", version: "143.0.1", installedAt: Date(), artifacts: []),
            InstalledCaskRecord(token: "visual-studio-code", name: ["Visual Studio Code"], desc: "Code editor", version: "1.105.0", installedAt: Date(), artifacts: []),
        ], id: \.token) { record in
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
                Button(role: .destructive) {} label: {
                    Image(systemName: "trash").foregroundStyle(Color.red)
                }
                .buttonStyle(.borderless)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            Divider()
        }
        Spacer()
    }
    .frame(width: 308, height: 400)
}

#Preview("Tasks — queued and finished") {
    TasksPopoverView(
        model: {
            let model = TasksViewModel()
            model.tasks = [
                ActivityTask(
                    id: UUID(), kind: .install, token: "delta", friendlyName: "Delta",
                    stageText: "Downloading", fraction: 0.62, cancellable: true, status: .running
                ),
                ActivityTask(
                    id: UUID(), kind: .install, token: "zed", friendlyName: "Zed",
                    stageText: "Queued", fraction: nil, cancellable: true, status: .queued
                ),
                ActivityTask(
                    id: UUID(), kind: .install, token: "firefox", friendlyName: "Firefox",
                    stageText: "Finished", fraction: 1, cancellable: false, status: .finished
                ),
                ActivityTask(
                    id: UUID(), kind: .remove, token: "stats", friendlyName: "Stats",
                    stageText: "Checksum mismatch", fraction: nil, cancellable: false,
                    status: .failed("Checksum mismatch — the download doesn't match the published SHA-256.")
                ),
                ActivityTask(
                    id: UUID(), kind: .cleanCache, token: "cache", friendlyName: "Cache",
                    stageText: "Finished", fraction: nil, cancellable: false, status: .finished
                ),
            ]
            return model
        }(),
        onCancelTask: { _ in },
        onDismissTask: { _ in },
        onDismissCompleted: {}
    )
}

#Preview("Sidebar tasks button — all finished") {
    TasksButtonView(
        model: {
            let model = TasksViewModel()
            model.tasks = [
                ActivityTask(
                    id: UUID(), kind: .install, token: "zed", friendlyName: "Zed",
                    stageText: "Finished", fraction: 1, cancellable: false, status: .finished
                ),
                ActivityTask(
                    id: UUID(), kind: .install, token: "font-zed-sans", friendlyName: "Zed Sans",
                    stageText: "Finished", fraction: 1, cancellable: false, status: .finished
                ),
            ]
            return model
        }(),
        onCancelTask: { _ in },
        onDismissTask: { _ in },
        onDismissCompleted: {}
    )
    .frame(width: 240)
    .padding()
}

#Preview("Artifact icons") {
    VStack(spacing: 10) {
        ArtifactRowView(name: "Firefox.app", kind: "app")
        ArtifactRowView(name: "Example.pkg", kind: "pkg")
        ArtifactRowView(name: "firefox", kind: "binary", isExecutable: true)
        ArtifactRowView(name: "_wrapper", kind: "command_wrapper", isExecutable: true)
        ArtifactRowView(name: "Inter-Regular.ttf", kind: "font")
        ArtifactRowView(name: "QuickLookPlugin.qlgenerator", kind: "qlplugin")
        ArtifactRowView(name: "Example.prefpane", kind: "prefpane")
        ArtifactRowView(name: "MyScreensaver.saver", kind: "screen_saver")
        ArtifactRowView(name: "WordNet.dictionary", kind: "dictionary")
        ArtifactRowView(name: "Example.audioplugin", kind: "audio_unit_plugin")
        ArtifactRowView(name: "example.1", kind: "manpage")
        ArtifactRowView(name: "_example", kind: "zsh_completion")
        ArtifactRowView(name: "installer.sh", kind: "installer")
        ArtifactRowView(name: "data.bin", kind: "artifact")
    }
    .padding(20)
    .frame(width: 560)
}
#endif
