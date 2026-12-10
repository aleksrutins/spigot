import SpigotKit
import SwiftUI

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

