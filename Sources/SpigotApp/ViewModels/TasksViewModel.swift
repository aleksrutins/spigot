import Foundation
import SwiftUI

@MainActor
final class TasksViewModel: ObservableObject {
    @Published var tasks: [ActivityTask] = []

    func append(_ task: ActivityTask) {
        tasks.append(task)
    }

    func update(id: UUID, _ stageText: String, fraction: Double?) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        // Drop late progress flushes for tasks that already finished:
        // they would otherwise resurrect the running stage text.
        guard !isTerminal(tasks[index].status) else { return }
        let trimmed = stageText.trimmingCharacters(in: .whitespacesAndNewlines)
        tasks[index].stageText = trimmed.isEmpty ? tasks[index].stageText : trimmed
        tasks[index].fraction = fraction ?? tasks[index].fraction
    }

    func complete(id: UUID, errorMessage: String?, wasCancelled: Bool) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        if wasCancelled {
            tasks[index].status = .cancelled
            tasks[index].stageText = "Cancelled"
            tasks[index].cancellable = false
        } else if let errorMessage {
            tasks[index].status = .failed(errorMessage)
            tasks[index].stageText = errorMessage
            tasks[index].cancellable = false
        } else {
            tasks[index].status = .finished
            tasks[index].stageText = "Finished"
            tasks[index].fraction = tasks[index].kind == .install ? 1 : tasks[index].fraction
            tasks[index].cancellable = false
        }
    }

    func dismiss(_ task: ActivityTask) {
        tasks.removeAll { $0.id == task.id }
    }

    func dismissCompleted() {
        tasks = tasks.filter { task in
            task.status == .queued || task.status == .running
        }
    }

    func removeQueuedInstall(token: String) {
        if let index = tasks.firstIndex(where: { $0.token == token && $0.kind == .install && $0.status == .queued }) {
            tasks.remove(at: index)
        }
    }

    var hasActive: Bool {
        tasks.contains { $0.status == .queued || $0.status == .running }
    }

    var hasCompleted: Bool {
        tasks.contains { isTerminal($0.status) }
    }

    func isTerminal(_ status: TaskStatus) -> Bool {
        switch status {
        case .finished, .failed, .cancelled: return true
        case .queued, .running: return false
        }
    }
}
