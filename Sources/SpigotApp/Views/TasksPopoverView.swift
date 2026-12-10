import SpigotKit
import SwiftUI

struct TasksPopoverView: View {
    @ObservedObject var model: TasksViewModel
    var onCancelTask: (ActivityTask) -> Void
    var onDismissTask: (ActivityTask) -> Void
    var onDismissCompleted: () -> Void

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
                    Button("Dismiss All") { onDismissCompleted() }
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
        case .queued, .running:
            switch task.kind {
            case .install: return "Installing"
            case .remove: return "Removing"
            case .cleanCache: return "Clearing"
            }
        case .finished:
            switch task.kind {
            case .install: return "Installed"
            case .remove: return "Removed"
            case .cleanCache: return "Cleared"
            }
        case .failed:
            switch task.kind {
            case .install: return "Install failed"
            case .remove: return "Remove failed"
            case .cleanCache: return "Clear failed"
            }
        case .cancelled:
            return "Cancelled"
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
                Button("Cancel") { onCancelTask(task) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
            }
        case .finished, .failed, .cancelled:
            Button("Dismiss") { onDismissTask(task) }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
        }
    }
}
