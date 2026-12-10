import SpigotKit
import SwiftUI

extension Color {
    static let spigotGreen = Color(nsColor: .systemGreen)
    static let tilePalette: [Color] = [
        Color(hex: 0xFF7139), Color(hex: 0x5B5BD6), Color(hex: 0x111214),
        Color(hex: 0x177245), Color(hex: 0x1D5FD6), Color(hex: 0x6E6E73),
    ]
}

func tileColor(for token: String) -> Color {
    let sum = token.unicodeScalars.reduce(0) { $0 + Int($1.value) }
    return Color.tilePalette[abs(sum) % Color.tilePalette.count]
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

struct TileView: View {
    let token: String
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(tileColor(for: token))
            Text(String(token.prefix(2)).uppercased())
                .font(.system(size: size * 0.36, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

struct ChipView: View {
    var systemImage: String?
    var imageColor: Color = .spigotGreen
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(imageColor)
            }
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

struct SectionLabel: View {
    let title: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .tracking(1)
                .foregroundStyle(.secondary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            }
        }
    }
}

struct ArtifactRowView: View {
    let name: String
    let kind: String
    var isExecutable: Bool = false

    /// SF Symbol describing what this artifact installs, replacing the
    /// generic checkmark that used to lead every row.
    private static func systemImage(for kind: String) -> String {
        switch kind {
        case "app": return "app.badge"
        case "pkg": return "shippingbox"
        case "binary", "command_wrapper": return "terminal"
        case "font": return "textformat"
        case "suite": return "folder"
        case "qlplugin": return "magnifyingglass"
        case "prefpane": return "gearshape"
        case "screen_saver": return "rectangle.on.rectangle"
        case "service": return "gearshape.2"
        case "dictionary": return "book"
        case "keyboard_layout": return "keyboard"
        case "input_method": return "character.bubble"
        case "colorpicker": return "eyedropper.halffull"
        case "audio_unit_plugin", "vst_plugin", "vst3_plugin": return "waveform"
        case "manpage": return "doc.text"
        case "bash_completion", "zsh_completion", "fish_completion",
             "generate_completions_from_executable": return "list.bullet.rectangle"
        case "installer": return "wrench.and.screwdriver"
        case "app_image": return "photo"
        case "artifact": return "doc"
        default: return "doc"
        }
    }

    private static func iconColor(for kind: String) -> Color {
        switch kind {
        case "app": return .spigotGreen
        case "binary", "command_wrapper": return Color(nsColor: .systemBlue)
        case "pkg", "installer": return .spigotOrange
        case "font": return Color(nsColor: .systemPurple)
        case "audio_unit_plugin", "vst_plugin", "vst3_plugin",
             "screen_saver", "colorpicker": return Color(nsColor: .systemPink)
        case "qlplugin": return Color(nsColor: .systemTeal)
        case "manpage", "dictionary", "bash_completion", "zsh_completion",
             "fish_completion", "generate_completions_from_executable": return .secondary
        default: return .secondary
        }
    }


    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: Self.systemImage(for: kind))
                .font(.system(size: 14))
                .foregroundStyle(Self.iconColor(for: kind))
                .frame(width: 20)
            Text(name + (isExecutable ? "*" : ""))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
            Spacer()
            Text(kind)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(nsColor: .controlColor))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }
}

struct DetailRowView: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                .frame(width: 140, alignment: .leading)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
            Spacer()
        }
    }
}

/// Top-aligned empty state for the list columns. ContentUnavailableView
/// centers itself in the leftover height, which looks lost in a narrow
/// column under a header; this hugs the top instead.
struct EmptyStateView: View {
    let title: String
    let systemImage: String
    var description: String?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
            Text(title)
                .font(.system(size: 17, weight: .semibold))
            if let description {
                Text(description)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.top, 36)

        Spacer(minLength: 0)
    }
}

// MARK: - Search column

struct SearchColumnView: View {
    @ObservedObject var model: AppModel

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
                            isInstalled: model.isInstalled(entry.token),
                            isInstalling: model.isActiveTask(entry.token)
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

// MARK: - Installed column (registry-backed, source of truth)

struct InstalledColumnView: View {
    @ObservedObject var model: AppModel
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
                            if model.removingToken == record.token {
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
                            .disabled(model.removingToken == record.token)
                            .help("Remove \(record.friendlyName)")
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .tag(Optional(record.token))
                    }
                }
                .listStyle(.plain)
                .onChange(of: model.selectedInstalledToken) { _, token in
                    if let token {
                        Task { await model.loadInstalledDetail(token: token) }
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
                Task { await model.cleanCache() }
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(Color.red)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.borderless)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .help("Delete the download cache")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

// MARK: - Detail panes

struct CaskDetailView: View {
    @ObservedObject var model: AppModel
    let cask: Cask
    @State private var showJSON = false

    var friendlyName: String { cask.name.first ?? cask.token }
    var isInstalled: Bool { model.isInstalled(cask.token) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                metaChips
                artifactsSection
                if let sha = cask.sha256, sha != "no_check", !sha.isEmpty {
                    Text("Verified against the checksum published by Homebrew before anything is installed. Casks with no checksum are refused.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                detailsSection
                Spacer(minLength: 40)
                actions
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $showJSON) {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(cask.token) — artifacts")
                    .font(.headline)
                ScrollView {
                    Text(cask.artifacts.map { $0.jsonString() }.joined(separator: "\n\n"))
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Spacer()
                    Button("Done") { showJSON = false }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(minWidth: 520, minHeight: 360)
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            TileView(token: cask.token, size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(friendlyName)
                    .font(.system(size: 26, weight: .bold))
                Text("\(cask.token)\(cask.desc.map { " · \($0)" } ?? "")")
                    .font(.system(size: 14))
                    .italic()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                if let version = cask.version {
                    Text(version)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color(nsColor: .controlColor))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                if isInstalled {
                    Label("Installed", systemImage: "checkmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.spigotGreen)
                } else if model.isActiveTask(cask.token) {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.spigotOrange)
                        Text(model.installingToken == cask.token ? "Installing…" : "Queued")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Button("Install \(friendlyName)") {
                        model.install(cask)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.spigotOrange)
                }
            }
        }
    }

    private var metaChips: some View {
        HStack(spacing: 8) {
            if let sha = cask.sha256, sha != "no_check", !sha.isEmpty {
                ChipView(systemImage: "checkmark", title: "SHA-256 verified")
            }
            let kind = artifactFileEntries(in: cask.artifacts).first?.kind ?? "cask"
            let ext = cask.url.flatMap { URL(string: $0)?.pathExtension.uppercased() }.flatMap { $0.isEmpty ? nil : $0 }
            ChipView(title: [ext, kind].compactMap { $0 }.joined(separator: " · "))
            if isInstalled {
                ChipView(systemImage: "checkmark", title: "Installed")
            }
            Button("View cask JSON") { showJSON = true }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private var artifactsSection: some View {
        let entries = artifactFileEntries(in: cask.artifacts)
        let hasApp = entries.contains { $0.kind == "app" }
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(
                title: "ARTIFACTS",
                trailing: "\(entries.count) artifact\(entries.count == 1 ? "" : "s")"
                    + (hasApp ? " · /Applications" : "")
            )
            ForEach(entries, id: \.name) { entry in
                ArtifactRowView(name: entry.name, kind: entry.kind, isExecutable: entry.isExecutable)
            }
        }
    }

    private var detailsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "DETAILS")
            if let homepage = cask.homepage, !homepage.isEmpty {
                DetailRowView(
                    label: "Homepage",
                    value: URL(string: homepage).flatMap { $0.host(percentEncoded: false) } ?? homepage
                )
            }
            DetailRowView(label: "Source", value: "Homebrew Cask API")
        }
    }

    private var actions: some View {
        EmptyView()
    }
}

struct InstallingView: View {
    @ObservedObject var model: AppModel
    let cask: Cask

    var friendlyName: String { cask.name.first ?? cask.token }
    var host: String { cask.url.flatMap { URL(string: $0)?.host(percentEncoded: false) } ?? "the network" }

    private struct Step: Identifiable {
        var id: String { title }
        let title: String
        let stage: InstallStage
        let doneLabel: String
    }

    private var steps: [Step] {
        let entries = artifactFileEntries(in: cask.artifacts)
        let primary = entries.first(where: { $0.kind == "app" })?.name ?? entries.first?.name ?? "artifacts"
        return [
            Step(title: "Download from \(host)", stage: .downloading, doneLabel: "Done"),
            Step(title: "Check SHA-256 signature", stage: .checking, doneLabel: "Verified"),
            Step(title: "Extract disk image", stage: .extracting, doneLabel: "Done"),
            Step(title: "Install \(primary) to /Applications", stage: .installing, doneLabel: "Done"),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                TileView(token: cask.token, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Installing \(friendlyName)")
                        .font(.system(size: 24, weight: .bold))
                    Text([cask.version, "from \(host)"].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") {
                    model.cancelInstall()
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }

            HStack(alignment: .center, spacing: 12) {
                if let fraction = model.downloadFraction {
                    Text("\(Int(fraction * 100))%")
                        .font(.system(size: 36, weight: .bold))
                } else {
                    ProgressView()
                }
                Text(stageCaption)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.top, 28)

            ProgressView(value: model.downloadFraction ?? 0)
                .tint(.spigotOrange)
                .padding(.top, 14)

            Text("STEPS")
                .font(.system(size: 11, weight: .semibold))
                .tracking(1)
                .foregroundStyle(.secondary)
                .padding(.top, 24)
                .padding(.bottom, 10)

            VStack(spacing: 4) {
                ForEach(steps) { step in
                    stepRow(step)
                }
            }
            Spacer(minLength: 40)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var stageCaption: String {
        switch model.installStage {
        case .downloading:
            return "Downloading\u{2026}"
        case .checking: return "Checking signature\u{2026}"
        case .extracting: return "Extracting\u{2026}"
        case .installing: return "Installing\u{2026}"
        case nil: return "Working\u{2026}"
        }
    }

    @ViewBuilder
    private func stepRow(_ step: Step) -> some View {
        let current = model.installStage ?? .downloading
        let state: String = step.stage < current ? "done" : (step.stage == current ? "active" : "pending")
        HStack(spacing: 12) {
            Group {
                if state == "done" {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.spigotGreen)
                } else if state == "active" {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.spigotOrange)
                } else {
                    Image(systemName: "circle")
                        .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                }
            }
            .frame(width: 20)
            Text(step.title)
                .font(.system(size: 14, weight: state == "active" ? .semibold : .medium))
                .foregroundStyle(state == "pending" ? .secondary : .primary)
            Spacer()
            Text(state == "done" ? step.doneLabel : (state == "active" ? "Running" : "Pending"))
                .font(.system(size: 12))
                .foregroundStyle(state == "done" ? Color.spigotGreen : (state == "active" ? Color.spigotOrange : .secondary))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(state == "active" ? Color.spigotOrange.opacity(0.08) : Color.clear)
        )
    }
}

struct InstalledDetailView: View {
    let record: InstalledCaskRecord
    let freshCask: Cask?
    let onRemove: () -> Void

    var friendlyName: String { record.friendlyName }
    var desc: String? { freshCask?.desc ?? record.desc }
    var version: String? { freshCask?.version ?? record.version }

    private struct ArtifactItem: Identifiable {
        var id: String { name + kind }
        let name: String
        let kind: String
        let isExecutable: Bool
    }

    private var artifacts: [ArtifactItem] {
        if let freshCask {
            return artifactFileEntries(in: freshCask.artifacts).map {
                ArtifactItem(name: $0.name, kind: $0.kind, isExecutable: $0.isExecutable)
            }
        }
        return record.artifacts.map {
            ArtifactItem(name: $0.name, kind: $0.kind, isExecutable: $0.isExecutable)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 16) {
                    TileView(token: record.token, size: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(friendlyName)
                            .font(.system(size: 26, weight: .bold))
                        Text("\(record.token)\(desc.map { " · \($0)" } ?? "")")
                            .font(.system(size: 14))
                            .italic()
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let version {
                        Text(version)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color(nsColor: .controlColor))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    Button(role: .destructive, action: onRemove) {
                        Text("Remove")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }

                HStack(spacing: 8) {
                    ChipView(systemImage: "checkmark", title: "Installed")
                    if let kind = artifacts.first?.kind {
                        ChipView(title: kind)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(
                        title: "ARTIFACTS",
                        trailing: "\(artifacts.count) artifact\(artifacts.count == 1 ? "" : "s")"
                    )
                    ForEach(artifacts) { item in
                        ArtifactRowView(name: item.name, kind: item.kind, isExecutable: item.isExecutable)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(title: "DETAILS")
                    if let homepage = freshCask?.homepage, !homepage.isEmpty {
                        DetailRowView(
                            label: "Homepage",
                            value: URL(string: homepage).flatMap { $0.host(percentEncoded: false) } ?? homepage
                        )
                    }
                    DetailRowView(label: "Source", value: "Homebrew Cask API")
                    DetailRowView(
                        label: "Installed",
                        value: record.installedAt.formatted(date: .abbreviated, time: .shortened)
                    )
                }
                Spacer(minLength: 40)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}


// MARK: - Tasks

struct TasksPopoverView: View {
    @ObservedObject var model: AppModel

    private func isTerminal(_ status: TaskStatus) -> Bool {
        switch status {
        case .finished, .failed, .cancelled: return true
        case .queued, .running: return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Tasks")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if model.tasks.contains(where: { isTerminal($0.status) }) {
                    Button("Dismiss All") { model.dismissCompletedTasks() }
                        .buttonStyle(.borderless)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            if model.tasks.isEmpty {
                Text("No tasks")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.tasks) { task in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            statusIcon(task)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(titleVerb(task)) \(task.friendlyName)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                Text(task.stageText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            trailingButton(task)
                        }
                        if let fraction = task.fraction {
                            ProgressView(value: fraction)
                                .tint(task.kind == .install ? .spigotOrange : .red)
                        }
                    }
                    .padding(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                    )
                }
            }
        }
        .padding(14)
        .frame(width: 340)
    }

    private func titleVerb(_ task: ActivityTask) -> String {
        switch task.status {
        case .queued: task.kind == .install ? "Installing" : "Removing"
        case .running: task.kind == .install ? "Installing" : "Removing"
        case .finished: task.kind == .install ? "Installed" : "Removed"
        case .failed: task.kind == .install ? "Install failed" : "Remove failed"
        case .cancelled: "Cancelled"
        }
    }

    @ViewBuilder
    private func statusIcon(_ task: ActivityTask) -> some View {
        switch task.status {
        case .queued:
            Image(systemName: "clock")
                .foregroundStyle(.secondary)
        case .running:
            ProgressView()
                .controlSize(.small)
                .tint(task.kind == .install ? .spigotOrange : .red)
        case .finished:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.spigotGreen)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(Color.red)
        case .cancelled:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func trailingButton(_ task: ActivityTask) -> some View {
        switch task.status {
        case .queued, .running:
            if task.cancellable {
                Button("Cancel") { model.cancelTask(task) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
            }
        case .finished, .failed, .cancelled:
            Button("Dismiss") { model.dismissTask(task) }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
        }
    }
}

struct TasksButtonView: View {
    @ObservedObject var model: AppModel
    @State private var showingTasks = false

    var body: some View {
        Button {
            showingTasks = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet")
                Text("Tasks")
                Spacer()
                if !model.tasks.isEmpty {
                    if model.tasks.contains(where: { $0.status == .queued || $0.status == .running }) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.spigotOrange)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.spigotGreen)
                    }
                    Text("\(model.tasks.count)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.spigotOrange)
                        .clipShape(Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tasks, \(model.tasks.count) running")
        .popover(isPresented: $showingTasks, arrowEdge: .top) {
            TasksPopoverView(model: model)
        }
    }
}

// MARK: - Root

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
                    TasksButtonView(model: model)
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
                get: { model.installError != nil },
                set: { if !$0 { model.installError = nil } }
            )
        ) {
            Button("OK") { model.installError = nil }
        } message: {
            Text(model.installError ?? "")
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
            Text("This removes the cask's installed artifacts — the same thing 'spigot remove' does. The download cache is kept.")
        }
    }

    @ViewBuilder
    private var middleColumn: some View {
        switch model.section {
        case .search:
            SearchColumnView(model: model)
        case .installed:
            InstalledColumnView(model: model, pendingRemoval: $pendingRemoval)
        }
    }

    @ViewBuilder
    private var detailPane: some View {
        switch model.section {
        case .search:
            if let token = model.selectedToken, model.installingToken == token,
               let cask = model.detail, cask.token == token {
                InstallingView(model: model, cask: cask)
            } else if let cask = model.detail, cask.token == model.selectedToken {
                CaskDetailView(model: model, cask: cask)
            } else if model.detailLoading {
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
            if let token = model.selectedInstalledToken,
               let record = model.installedRecord(token) {
                InstalledDetailView(
                    record: record,
                    freshCask: model.installedDetail?.token == token ? model.installedDetail : nil,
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

// MARK: - Previews

#if DEBUG
#Preview("Search — empty") {
    SearchColumnView(model: AppModel())
        .frame(width: 308, height: 668)
}

#Preview("Search — empty (Dark)") {
    SearchColumnView(model: AppModel())
        .frame(width: 308, height: 668)
        .preferredColorScheme(.dark)
}

#Preview("Installed — empty") {
    InstalledColumnView(model: AppModel(), pendingRemoval: .constant(nil))
        .frame(width: 308, height: 668)
}

#Preview("Installed — empty (Dark)") {
    InstalledColumnView(model: AppModel(), pendingRemoval: .constant(nil))
        .frame(width: 308, height: 668)
        .preferredColorScheme(.dark)
}

#Preview("Tasks — installing") {
    TasksPopoverView(model: {
        let model = AppModel()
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
    }())
}

#Preview("Sidebar tasks button") {
    TasksButtonView(model: {
        let model = AppModel()
        model.tasks = [
            ActivityTask(
                id: UUID(), kind: .install, token: "firefox", friendlyName: "Firefox",
                stageText: "Downloading", fraction: 0.5, cancellable: true
            )
        ]
        return model
    }())
    .frame(width: 240)
    .padding()
}


#Preview("Cask detail") {
    CaskDetailView(
        model: AppModel(),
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
    TasksPopoverView(model: {
        let model = AppModel()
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
        ]
        return model
    }())
}


#Preview("Sidebar tasks button — all finished") {
    TasksButtonView(model: {
        let model = AppModel()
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
    }())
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
