import SpigotKit
import SwiftUI

struct CaskDetailView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var installModel: InstallViewModel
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
                        Text(installModel.installingToken == cask.token ? "Installing…" : "Queued")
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
