import SpigotKit
import SwiftUI

struct TasksButtonView: View {
    @ObservedObject var model: TasksViewModel
    var onCancelTask: (ActivityTask) -> Void
    var onDismissTask: (ActivityTask) -> Void
    var onDismissCompleted: () -> Void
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
            TasksPopoverView(model: model, onCancelTask: onCancelTask, onDismissTask: onDismissTask, onDismissCompleted: onDismissCompleted)
        }
    }
}
