import SpigotKit
import SwiftUI

struct InstallingView: View {
    @ObservedObject var model: InstallViewModel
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
        return [
            Step(title: "Download from \(host)", stage: .downloading, doneLabel: "Done"),
            Step(title: "Check SHA-256 signature", stage: .checking, doneLabel: "Verified"),
            Step(title: "Extract disk image", stage: .extracting, doneLabel: "Done"),
            Step(title: "Install artifacts", stage: .installing, doneLabel: "Done"),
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
